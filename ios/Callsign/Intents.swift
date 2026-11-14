import AppIntents

/// "Hey Siri, give Callsign an instruction" → "What should the Mac mini do?" → "Render the coffee reel in Omni."
/// Also what the Action Button runs. Free text can't be part of the trigger phrase, so Siri asks for it.
struct InstructIntent: AppIntent {
    static let title: LocalizedStringResource = "Give an instruction"
    static let description = IntentDescription("Sends an instruction to an agent on your Mac mini.")
    static let openAppWhenRun = false

    @Parameter(title: "Instruction", requestValueDialog: "What should the Mac mini do?")
    var text: String

    @Parameter(title: "Project")
    var project: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let speech = try await Daemon.shared.instruct(text: text, project: project)
        return .result(dialog: "\(speech)")
    }
}

/// For a Shortcuts automation: "When I leave home, set Callsign away" (and back when I arrive).
struct SetAwayIntent: AppIntent {
    static let title: LocalizedStringResource = "Set away"
    static let description = IntentDescription("Away: agents' updates are read to you. At the desk: they stay quiet.")
    static let openAppWhenRun = false

    @Parameter(title: "Away", default: true)
    var away: Bool

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = try await Daemon.shared.setAway(away)
        return .result(dialog: now ? "Callsign will read updates to you." : "Callsign is quiet while you're at the desk.")
    }
}

struct CallsignShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: InstructIntent(),
            phrases: [
                "Give \(.applicationName) an instruction",
                "Tell \(.applicationName) something",
                "New task in \(.applicationName)",
            ],
            shortTitle: "Instruction",
            systemImageName: "waveform"
        )
        AppShortcut(
            intent: SetAwayIntent(),
            phrases: ["Set \(.applicationName) away", "I'm leaving with \(.applicationName)"],
            shortTitle: "Away",
            systemImageName: "figure.walk"
        )
    }
}
