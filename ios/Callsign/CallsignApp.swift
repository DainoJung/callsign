import Intents
import SwiftUI
import UIKit
import UserNotifications

@main
struct CallsignApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @State private var voice = VoiceModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .environment(voice)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if Pairing.apply(setupLink: url) { Task { await model.connect() } }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Pairing.migrateToAppGroup()
        #if DEBUG
        // Simulator screenshots: `simctl launch … -pairLink callsign://setup?…` pairs without the open-link prompt.
        if let i = CommandLine.arguments.firstIndex(of: "-pairLink"), i + 1 < CommandLine.arguments.count,
           let url = URL(string: CommandLine.arguments[i + 1]) {
            Pairing.apply(setupLink: url)
        }
        #endif
        #if DEBUG
        if CommandLine.arguments.contains("-screenshots") { return true }
        #endif
        INPreferences.requestSiriAuthorization { _ in }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async { application.registerForRemoteNotifications() }
        }
        return true
    }

    func application(_: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(token, forKey: "apnsToken")
        Task { try? await Daemon.shared.registerDevice(token: token) }
    }

    func application(_: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[callsign] push registration failed:", error)
    }

    /// Siri's spoken replies normally go to the CallsignIntents extension (it runs with the phone locked), but iOS
    /// may still forward them to the app (seen after the extension was added: an older registration), so the app
    /// handles them too.
    func application(_: UIApplication, handlerFor intent: INIntent) -> Any? {
        siriLog.notice("app handler for \(String(describing: type(of: intent)), privacy: .public)")
        return intent is INSendMessageIntent ? SendMessageHandler() : nil
    }
}

@MainActor @Observable
final class AppModel {
    var events: [InboxEvent] = []
    var sessions: [TaskSession] = []
    var projects: [String] = []
    var away = false
    var language = "en"
    var online = false
    var error: String?
    var paired = Pairing.isPaired
    var tab: AppTab = .voice

    /// The project new instructions go to (nil: the Mac mini's default).
    var project: String? = UserDefaults.standard.string(forKey: "project") {
        didSet { UserDefaults.standard.set(project, forKey: "project") }
    }

    /// What the in-app recognizer listens for: "ko-KR" or "en-US".
    var recognitionLanguage: String = UserDefaults.standard.string(forKey: "recognitionLanguage") ?? "ko-KR" {
        didSet { UserDefaults.standard.set(recognitionLanguage, forKey: "recognitionLanguage") }
    }

    var working: [TaskSession] { sessions.filter(\.isWorking) }
    var needsYou: [TaskSession] { sessions.filter(\.needsYou) }
    var idle: [TaskSession] { sessions.filter { !$0.isWorking && !$0.needsYou } }
    var recentErrors: [InboxEvent] {
        let dayAgo = (Date.now.timeIntervalSince1970 - 86400) * 1000
        return events.filter { $0.kind == "failed" && $0.createdAt > dayAgo }
    }

    func session(_ id: String?) -> TaskSession? { sessions.first { $0.id == id } }

    func connect() async {
        paired = Pairing.isPaired
        if let token = UserDefaults.standard.string(forKey: "apnsToken") {
            try? await Daemon.shared.registerDevice(token: token)
        }
        if let p = try? await Daemon.shared.projects() {
            projects = p.names
            if project == nil || !(p.names.contains(project ?? "")) { project = p.defaultProject ?? p.names.first }
        }
        await refresh()
    }

    func refresh() async {
        guard Pairing.isPaired else { return }
        do {
            let health = try await Daemon.shared.health()
            away = health.away
            language = health.language
            events = try await Daemon.shared.events()
            sessions = try await Daemon.shared.sessions()
            online = true
            error = nil
        } catch {
            online = false
            self.error = error.localizedDescription
        }
    }

    /// Keeps the screens current while the app is open.
    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func setAway(_ on: Bool) async {
        do { away = try await Daemon.shared.setAway(on) } catch { self.error = error.localizedDescription }
    }

    func reply(to sessionId: String, _ text: String) async -> String {
        do {
            let status = try await Daemon.shared.reply(sessionId: sessionId, text: text)
            await refresh()
            return status == "delivered" ? "보냈어요. 작업이 이어서 진행돼요." : "대기 중이에요. 작업이 답을 기다리기 시작하면 10분 안에 전달돼요."
        } catch {
            return error.localizedDescription
        }
    }
}

enum AppTab: Hashable { case voice, activity, inbox }
