import Foundation
import Security

/// The App Group the app and its Siri extension share (`CallsignAppGroup` in each Info.plist).
enum AppGroup {
    static let id = Bundle.main.object(forInfoDictionaryKey: "CallsignAppGroup") as? String ?? "group.com.yourname.callsign"
    static let defaults = UserDefaults(suiteName: id) ?? .standard
}

/// Where the Mac mini's daemon is, and the secret it expects. Set once from the setup link (`bun run pair` on the Mac).
/// Kept in the App Group so the Siri extension, which takes spoken replies while the phone is locked, can reach it.
enum Pairing {
    private static let urlKey = "daemonURL"

    static var daemonURL: URL? {
        get { AppGroup.defaults.string(forKey: urlKey).flatMap(URL.init(string:)) }
        set { AppGroup.defaults.set(newValue?.absoluteString, forKey: urlKey) }
    }

    /// Moves a pairing made before the App Group existed (app-only defaults and keychain) into the shared one.
    static func migrateToAppGroup() {
        if AppGroup.defaults.string(forKey: urlKey) == nil, let old = UserDefaults.standard.string(forKey: urlKey) {
            AppGroup.defaults.set(old, forKey: urlKey)
        }
        if let secret = Keychain.read("deviceSecret") { Keychain.write("deviceSecret", secret) }
    }

    static var secret: String? {
        get { Keychain.read("deviceSecret") }
        set { Keychain.write("deviceSecret", newValue) }
    }

    static var isPaired: Bool { daemonURL != nil && secret != nil }

    /// callsign://setup?host=mac-mini.tailnet.ts.net&port=7717&secret=…
    /// (The older callsign://setup?url=http://…&secret=… form still works.)
    @discardableResult
    static func apply(setupLink: URL) -> Bool {
        guard setupLink.scheme == "callsign", setupLink.host == "setup",
              let items = URLComponents(url: setupLink, resolvingAgainstBaseURL: false)?.queryItems,
              let secret = items.first(where: { $0.name == "secret" })?.value, !secret.isEmpty
        else { return false }
        func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }
        let url: URL?
        if let host = value("host"), !host.isEmpty {
            url = URL(string: "http://\(host):\(value("port") ?? "7717")")
        } else {
            url = value("url").flatMap(URL.init(string:))
        }
        guard let url else { return false }
        daemonURL = url
        self.secret = secret
        return true
    }

    /// Finds a setup link anywhere in pasted text (it may come with other text around it).
    @discardableResult
    static func apply(pastedText text: String) -> Bool {
        guard let start = text.range(of: "callsign://") else { return false }
        let link = text[start.lowerBound...].prefix { !$0.isWhitespace && $0 != "\"" && $0 != ">" }
        return URL(string: String(link)).map { apply(setupLink: $0) } ?? false
    }
}

enum Keychain {
    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ key: String, _ value: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard let value else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        // Readable while the phone is locked (after the first unlock since boot), and by the Siri extension.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        add[kSecAttrAccessGroup as String] = AppGroup.id
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct InboxEvent: Codable, Identifiable, Sendable {
    let id: Int
    let sessionId: String?
    let kind: String
    let title: String
    let body: String
    let createdAt: Double
}

struct TaskSession: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let task: String
    let project: String?
    let state: String
    let lastVoice: String?
    let createdAt: Double?
    let updatedAt: Double
    let listening: Bool

    /// Waiting for the user: a question it's listening for an answer to, or a permission prompt.
    var needsYou: Bool { state == "needs_permission" || (state == "waiting" && listening) }
    var isWorking: Bool { state == "working" }
}

extension InboxEvent: Hashable {}

enum DaemonError: LocalizedError {
    case notPaired, unreachable, http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notPaired: "Callsign isn't connected to your Mac yet. Open the app and paste the setup link."
        case .unreachable: "The Mac mini didn't answer. Check that it's on and Tailscale is connected."
        case let .http(code, message): message.isEmpty ? "The Mac mini answered with an error (\(code))." : message
        }
    }
}

/// Talks to the daemon over the tailnet.
struct Daemon: Sendable {
    static let shared = Daemon()

    private func call(_ method: String, _ path: String, body: [String: Any]? = nil, timeout: TimeInterval = 15) async throws -> [String: Any] {
        guard let base = Pairing.daemonURL, let secret = Pairing.secret else { throw DaemonError.notPaired }
        // Not base.appending(path:): it percent-encodes the "?" of a query ("v1/events?since=0" → 404).
        let root = base.absoluteString.hasSuffix("/") ? base.absoluteString : base.absoluteString + "/"
        guard let url = URL(string: root + path) else { throw DaemonError.notPaired }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: req) } catch { throw DaemonError.unreachable }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        // Some answers that aren't 2xx still carry something to say (no project, launch failed).
        if !(200..<300).contains(code), json["speech"] == nil {
            throw DaemonError.http(code, json["error"] as? String ?? "")
        }
        return json
    }

    private func decode<T: Decodable>(_ type: T.Type, _ value: Any?) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: value ?? []))
    }

    func registerDevice(token: String) async throws {
        _ = try await call("POST", "v1/devices", body: ["token": token])
    }

    func health() async throws -> (away: Bool, language: String) {
        let j = try await call("GET", "v1/health")
        return (j["away"] as? Bool ?? false, j["language"] as? String ?? "en")
    }

    func setAway(_ away: Bool) async throws -> Bool {
        try await call("PUT", "v1/away", body: ["away": away])["away"] as? Bool ?? away
    }

    func events() async throws -> [InboxEvent] {
        try decode([InboxEvent].self, try await call("GET", "v1/events?since=0&limit=100")["events"])
    }

    func sessions() async throws -> [TaskSession] {
        try decode([TaskSession].self, try await call("GET", "v1/sessions")["sessions"])
    }

    /// Returns "delivered" or "queued".
    func reply(sessionId: String, text: String) async throws -> String {
        try await call("POST", "v1/reply", body: ["sessionId": sessionId, "text": text], timeout: 30)["status"] as? String ?? "queued"
    }

    /// An answer to whichever task was read aloud last. Returns what Siri should say.
    func answer(text: String) async throws -> String {
        let j = try await call("POST", "v1/reply", body: ["text": text], timeout: 30)
        let task = j["task"] as? String ?? "the task"
        return (j["status"] as? String) == "delivered" ? "Sent to \(task)." : "\(task) will get it as soon as it's listening."
    }

    /// Returns what Siri should say.
    func instruct(text: String, project: String?) async throws -> String {
        try await instructDetailed(text: text, project: project, spoken: true).speech
    }

    /// Starts a task; `started` is false when the daemon couldn't (no project, Orca failed).
    func instructDetailed(text: String, project: String?, spoken: Bool) async throws -> (started: Bool, task: String, speech: String) {
        var body: [String: Any] = ["text": text, "spoken": spoken]
        if let project, !project.isEmpty { body["project"] = project }
        let j = try await call("POST", "v1/instruct", body: body, timeout: 20)
        let status = j["status"] as? String ?? ""
        return (status == "started" || status == "starting", j["task"] as? String ?? text, j["speech"] as? String ?? "Sent to the Mac mini.")
    }

    func projects() async throws -> (names: [String], defaultProject: String?) {
        let j = try await call("GET", "v1/projects")
        return (j["projects"] as? [String] ?? [], j["defaultProject"] as? String)
    }
}
