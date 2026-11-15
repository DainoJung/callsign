import AppIntents

/// "Hey Siri, give Callsign an instruction" → "What should the Mac mini do?" → "Render the coffee reel in Omni."
/// Also what the Action Button runs. Free text can't be part of the trigger phrase, so Siri asks for it.
struct InstructIntent: AppIntent {
    static let title: LocalizedStringResource = "Give an instruction"
    static let description = IntentDescription("Sends an instruction to an agent on your Mac mini.")
    static let openAppWhenRun = false
    /// The phone is in a pocket, locked: these run without unlocking.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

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
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Away", default: true)
    var away: Bool

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = try await Daemon.shared.setAway(away)
        return .result(dialog: now ? "Callsign will read updates to you." : "Callsign is quiet while you're at the desk.")
    }
}

/// "Siri, answer Callsign" → "What's your answer?" → "Yes, upload it." Goes to the task read aloud last.
/// Siri doesn't take "Reply: …" after an announcement for Callsign (it treats it as a Messages request; Phase 0 V2),
/// so this is the spoken reply (PLAN.md's fallback for V2).
struct AnswerIntent: AppIntent {
    static let title: LocalizedStringResource = "Answer"
    static let description = IntentDescription("Answers the task Callsign read to you last.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Answer", requestValueDialog: "What's your answer?")
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        siriLog.notice("answer intent: \(text, privacy: .public)")
        let speech = try await Daemon.shared.answer(text: text)
        return .result(dialog: "\(speech)")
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
            intent: AnswerIntent(),
            phrases: [
                "Answer \(.applicationName)",
                "Reply to \(.applicationName)",
                "Reply with \(.applicationName)",
                "Answer with \(.applicationName)",
            ],
            shortTitle: "Answer",
            systemImageName: "arrowshape.turn.up.left"
        )
        AppShortcut(
            intent: SetAwayIntent(),
            phrases: ["Set \(.applicationName) away", "I'm leaving with \(.applicationName)"],
            shortTitle: "Away",
            systemImageName: "figure.walk"
        )
    }
}
