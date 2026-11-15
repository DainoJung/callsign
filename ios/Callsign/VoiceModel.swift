import SwiftUI

/// The Voice screen's loop: listen → send (a new instruction, or an answer to one task) → watch the task on the
/// Mac mini → read its result aloud. Everything shown comes from the daemon; nothing is estimated.
@MainActor @Observable
final class VoiceModel {
    enum Target: Equatable {
        case newTask
        case answer(sessionId: String, task: String)
    }

    var phase: VoicePhase = .ready
    var target: Target = .newTask
    /// What was sent, shown in the card while working.
    var sent = ""
    var taskName = ""
    var sentAt = Date.distantPast
    var sessionId: String?
    /// The result read aloud (the task's spoken line).
    var result: InboxEvent?
    var problem: String?
    /// Put before what's spoken (the "리서치 시작" and "코드 수정" chips).
    var prefix = ""

    let input = SpeechInput()
    let speaker = Speaker()

    func startListening(for target: Target = .newTask, language: String) async {
        speaker.stop()
        problem = nil
        self.target = target
        phase = .listening
        await input.start(languageCode: language)
        if let p = input.problem { problem = p; phase = .ready }
    }

    func stopListening(model: AppModel) async {
        let heard = await input.stop()
        let text = heard.isEmpty ? "" : prefix + heard
        prefix = ""
        guard !text.isEmpty else {
            phase = .ready
            problem = problem ?? "아무 말도 듣지 못했어요."
            return
        }
        await send(text, model: model)
    }

    func cancelListening() {
        input.cancel()
        phase = .ready
    }

    /// Sends typed or spoken text to wherever `target` points.
    func send(_ text: String, model: AppModel, spoken: Bool = true) async {
        sent = text
        sentAt = .now
        result = nil
        problem = nil
        switch target {
        case .newTask:
            do {
                let r = try await Daemon.shared.instructDetailed(text: text, project: model.project, spoken: spoken)
                guard r.started else { problem = r.speech; phase = .ready; return }
                taskName = r.task
                sessionId = nil
                phase = .working
            } catch {
                problem = error.localizedDescription
                phase = .ready
            }
        case let .answer(id, task):
            taskName = task
            sessionId = id
            let msg = await model.reply(to: id, text)
            if msg.hasPrefix("보냈어요") || msg.hasPrefix("대기") { phase = .working } else { problem = msg; phase = .ready }
        }
    }

    /// Called on every refresh while working: finds the task's session, then its first update after we sent.
    func track(model: AppModel) {
        guard phase == .working else { return }
        let since = sentAt.timeIntervalSince1970 * 1000 - 2000
        if sessionId == nil {
            // The session a new instruction started: the first one in that project created after it was sent.
            sessionId = model.sessions
                .filter { ($0.createdAt ?? 0) >= since && ($0.project == model.project || model.project == nil) }
                .min { ($0.createdAt ?? 0) < ($1.createdAt ?? 0) }?.id
        }
        guard let sessionId else { return }
        if let e = model.events.first(where: {
            $0.sessionId == sessionId && $0.createdAt >= since && ["question", "turn", "failed", "permission"].contains($0.kind)
        }) {
            result = e
            taskName = e.title
            phase = .speaking
            speaker.speak(e.body) { [weak self] in
                guard let self, self.phase == .speaking else { return }
                self.phase = .ready
            }
        }
    }

    /// "현황 요약": what's running and what's waiting, said aloud from what the app already knows.
    func speakSummary(model: AppModel) {
        let w = model.working, n = model.needsYou
        var parts: [String] = []
        parts.append(w.isEmpty ? "지금 일하는 작업은 없어요." : "지금 \(w.count)개 작업이 일하고 있어요: \(w.prefix(3).map(\.task).joined(separator: ", ")).")
        if !n.isEmpty { parts.append("\(n.count)개가 답을 기다려요: \(n.prefix(3).map(\.task).joined(separator: ", ")).") }
        if !model.recentErrors.isEmpty { parts.append("오늘 실패한 작업이 \(model.recentErrors.count)개 있어요.") }
        let text = parts.joined(separator: " ")
        result = InboxEvent(id: -1, sessionId: nil, kind: "summary", title: "현황 요약", body: text, createdAt: Date.now.timeIntervalSince1970 * 1000)
        taskName = "현황 요약"
        phase = .speaking
        speaker.speak(text) { [weak self] in
            guard let self, self.phase == .speaking else { return }
            self.phase = .ready
        }
    }

    #if DEBUG
    /// Puts the screen in a phase with the newest real event, for simulator screenshots.
    func preview(_ name: String, model: AppModel) {
        let e = model.events.first { $0.sessionId != nil }
        sent = "Omni의 인스타그램 광고 실험 예산을 검토해줘"
        sentAt = .now.addingTimeInterval(-134)
        taskName = e?.title ?? "Task"
        sessionId = e?.sessionId
        switch name {
        case "listening": phase = .listening; input.transcript = sent
        case "working": phase = .working
        case "speaking": result = e; phase = .speaking
        default: break
        }
    }
    #endif

    func stopWatching() {
        speaker.stop()
        phase = .ready
    }
}
