import Intents
import SwiftUI
import UIKit
import UserNotifications

@main
struct CallsignApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .onOpenURL { url in
                    if Pairing.apply(setupLink: url) { Task { await model.connect() } }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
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

    /// Siri's replies are handled in the app itself (launched in the background when needed).
    func application(_: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INSendMessageIntent ? SendMessageHandler() : nil
    }
}

@MainActor @Observable
final class AppModel {
    var events: [InboxEvent] = []
    var sessions: [TaskSession] = []
    var away = false
    var language = "en"
    var error: String?
    var paired = Pairing.isPaired

    func connect() async {
        paired = Pairing.isPaired
        if let token = UserDefaults.standard.string(forKey: "apnsToken") {
            try? await Daemon.shared.registerDevice(token: token)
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
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setAway(_ on: Bool) async {
        do { away = try await Daemon.shared.setAway(on) } catch { self.error = error.localizedDescription }
    }

    func reply(to session: TaskSession, _ text: String) async -> String {
        do {
            let status = try await Daemon.shared.reply(sessionId: session.id, text: text)
            await refresh()
            return status == "delivered" ? "Delivered." : "Queued: it'll be delivered if the task starts listening in the next 10 minutes."
        } catch {
            return error.localizedDescription
        }
    }
}
