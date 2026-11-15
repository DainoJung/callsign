import SwiftUI

struct VoiceView: View {
    @Environment(AppModel.self) private var model
    @Environment(VoiceModel.self) private var voice
    @State private var typing = false

    var body: some View {
        VStack(spacing: 0) {
            Header().padding(.horizontal, 20)
            Spacer(minLength: 8)
            Orb(phase: voice.phase, level: voice.phase == .listening ? voice.input.level : (voice.speaker.isSpeaking ? 0.5 : 0))
            VStack(spacing: 6) {
                Text(voice.phase.title).font(.largeTitle.bold())
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondary)
            }
            .padding(.top, 4)
            Group {
                switch voice.phase {
                case .ready: readyCard
                case .listening: listeningCard
                case .working: workingCard
                case .speaking: speakingCard
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .animation(.easeInOut(duration: 0.25), value: voice.phase)
            Spacer(minLength: 12)
            controls
            RunningBar().padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .sheet(isPresented: $typing) {
            TypeSheet(title: typeTitle) { text in
                Task { await voice.send(text, model: model, spoken: false) }
            }
        }
    }

    private var subtitle: String {
        if voice.phase == .ready { return "탭해서 말하고, 다시 탭하면 보내요" }
        if voice.phase == .listening, case let .answer(_, task) = voice.target { return "\(task)에 답하는 중" }
        return voice.phase.subtitle
    }

    private var typeTitle: String {
        if case let .answer(_, task) = voice.target { return "\(task)에 답하기" }
        return "새 작업"
    }

    // MARK: Cards

    private var readyCard: some View {
        VStack(spacing: 12) {
            if let problem = voice.problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Theme.attention)
                    .frame(maxWidth: .infinity, alignment: .leading).card(padding: 12)
            } else if let last = voice.result {
                VStack(alignment: .leading, spacing: 4) {
                    Text("마지막 결과 · \(last.title)").font(.caption.bold()).foregroundStyle(Theme.tertiary)
                    Text(last.body).font(.subheadline).lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading).card(padding: 12)
            }
            VStack(spacing: 12) {
                Label("무엇을 도와드릴까요?", systemImage: "sparkle").font(.subheadline).foregroundStyle(Theme.secondary)
                HStack(spacing: 8) {
                    Chip(title: "리서치 시작", icon: "magnifyingglass") { listen(prefix: "Research: ") }
                    Chip(title: "코드 수정", icon: "chevron.left.forwardslash.chevron.right") { listen(prefix: "Code change: ") }
                    Chip(title: "현황 요약", icon: "list.bullet.rectangle") { voice.speakSummary(model: model) }
                }
                if let project = model.project {
                    Text("새 작업은 \(project) 프로젝트로 가요").font(.caption).foregroundStyle(Theme.tertiary)
                }
            }
            .frame(maxWidth: .infinity).card(padding: 14)
        }
    }

    private var listeningCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "waveform").foregroundStyle(VoicePhase.listening.color).font(.title3)
            Text(voice.input.transcript.isEmpty ? "듣고 있어요…" : voice.prefix + voice.input.transcript)
                .font(.title3)
                .foregroundStyle(voice.input.transcript.isEmpty ? Theme.tertiary : .white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.default, value: voice.input.transcript)
        }
        .card()
    }

    private var workingCard: some View {
        let session = model.session(voice.sessionId)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(systemName: ProjectIcon.name(for: session?.project ?? model.project), tint: Theme.working)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session?.task ?? voice.taskName).font(.headline).lineLimit(1)
                    Text(voice.sent).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Label(Self.elapsed(from: voice.sentAt, to: ctx.date), systemImage: "clock").font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.secondary)
                }
            }
            BusyBar(tint: Theme.working)
            VStack(alignment: .leading, spacing: 10) {
                StepRow(title: "보냄", state: .done)
                StepRow(title: session == nil ? "Mac mini에서 시작하는 중" : "작업 중", state: .active)
                StepRow(title: "결과 알려드리기", state: .pending)
            }
        }
        .card()
    }

    private var speakingCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "speaker.wave.2.fill").foregroundStyle(VoicePhase.speaking.color).font(.title3)
            VStack(alignment: .leading, spacing: 6) {
                Text(voice.result?.title ?? voice.taskName).font(.caption.bold()).foregroundStyle(Theme.tertiary)
                Text(voice.result?.body ?? "").font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    // MARK: Controls

    @ViewBuilder private var controls: some View {
        HStack(spacing: 34) {
            switch voice.phase {
            case .ready:
                Menu {
                    Picker("Project", selection: Binding(get: { model.project ?? "" }, set: { model.project = $0 })) {
                        ForEach(model.projects, id: \.self) { Text($0).tag($0) }
                    }
                } label: { SideButton(icon: "slider.horizontal.3") }
                .accessibilityLabel("Project for new tasks")
                BigButton(icon: "mic", color: VoicePhase.ready.color) { listen(prefix: "") }
                    .accessibilityLabel("Speak a new task")
                SideButton(icon: "keyboard") { voice.target = .newTask; voice.prefix = ""; typing = true }
                    .accessibilityLabel("Type a new task")
            case .listening:
                SideButton(icon: "xmark") { voice.cancelListening() }.accessibilityLabel("Cancel")
                BigButton(icon: "stop.fill", color: VoicePhase.listening.color) { Task { await voice.stopListening(model: model) } }
                    .accessibilityLabel("Stop and send")
                SideButton(icon: "keyboard") { voice.cancelListening(); typing = true }.accessibilityLabel("Type instead")
            case .working:
                SideButton(icon: "xmark") { voice.stopWatching() }.accessibilityLabel("Stop watching")
                BigButton(icon: "square.stack.3d.up", color: Theme.working, disabled: true) {}
                SideButton(icon: "list.bullet") { model.tab = .activity }.accessibilityLabel("Open Activity")
            case .speaking:
                SideButton(icon: "gobackward") { if let r = voice.result { voice.speaker.speak(r.body) } }
                    .accessibilityLabel("Play again")
                BigButton(icon: voice.speaker.isPaused ? "play.fill" : "pause.fill", color: VoicePhase.speaking.color) {
                    voice.speaker.togglePause()
                }
                .accessibilityLabel(voice.speaker.isPaused ? "Resume" : "Pause")
                SideButton(icon: "arrowshape.turn.up.left.fill") {
                    guard let r = voice.result, let id = r.sessionId else { return }
                    Task { await voice.startListening(for: .answer(sessionId: id, task: r.title), language: model.recognitionLanguage) }
                }
                .accessibilityLabel("Answer this task")
            }
        }
    }

    private func listen(prefix: String) {
        voice.prefix = prefix
        Task { await voice.startListening(for: .newTask, language: model.recognitionLanguage) }
    }

    static func elapsed(from: Date, to: Date) -> String {
        let s = max(0, Int(to.timeIntervalSince(from)))
        return s < 3600 ? String(format: "%dm %02ds", s / 60, s % 60) : String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
    }
}

// MARK: Pieces

struct BigButton: View {
    let icon: String
    let color: Color
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 88, height: 88)
                .background(Circle().fill(color.opacity(0.12)))
                .overlay(Circle().strokeBorder(color, lineWidth: 2.5))
                .shadow(color: color.opacity(0.7), radius: 16)
        }
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }
}

struct SideButton: View {
    let icon: String
    var action: (() -> Void)? = nil

    var body: some View {
        let label = Image(systemName: icon)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 52, height: 52)
            .background(Circle().fill(Theme.card))
            .overlay(Circle().strokeBorder(Theme.cardBorder))
        if let action { Button(action: action) { label } } else { label }
    }
}

struct Chip: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().strokeBorder(Theme.cardBorder))
        }
    }
}

struct StepRow: View {
    enum State { case done, active, pending }
    let title: String
    let state: State

    var body: some View {
        HStack(spacing: 12) {
            Group {
                switch state {
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ok)
                case .active: Image(systemName: "circle.circle.fill").foregroundStyle(Theme.working)
                case .pending: Image(systemName: "circle").foregroundStyle(Theme.tertiary)
                }
            }
            .font(.title3)
            Text(title).font(.subheadline)
            Spacer()
            Text(state == .done ? "완료" : state == .active ? "진행 중" : "대기 중")
                .font(.caption).foregroundStyle(state == .done ? Theme.ok : state == .active ? Theme.working : Theme.tertiary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "3 agents running ›": opens Activity.
struct RunningBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.tab = .activity } label: {
            HStack(spacing: 10) {
                Circle().fill(model.working.isEmpty ? Theme.tertiary : Theme.ok).frame(width: 8, height: 8)
                Text(summary).font(.subheadline).foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.secondary)
            }
            .card(padding: 14, radius: 16)
        }
    }

    private var summary: String {
        let w = model.working.count, n = model.needsYou.count
        let running = w == 1 ? "1 agent running" : "\(w) agents running"
        return n > 0 ? "\(running) · \(n) waiting for you" : running
    }
}

/// Typing instead of speaking.
struct TypeSheet: View {
    let title: String
    var initial = ""
    let send: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextField("무엇을 할까요?", text: $text, axis: .vertical)
                .font(.title3)
                .lineLimit(3...8)
                .focused($focused)
                .padding(20)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("보내기") { send(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .onAppear { text = initial; focused = true }
        }
        .presentationDetents([.medium])
    }
}
