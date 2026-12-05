import SwiftUI

/// Decisions, updates, questions and errors from the Mac mini's tasks.
struct InboxView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", action = "Action", updates = "Updates", questions = "Questions", errors = "Errors"
        var id: String { rawValue }
    }

    /// The newest question or permission event of each task that's still waiting for the user.
    private var actions: [InboxEvent] {
        let waiting = Set(model.needsYou.map(\.id))
        var seen = Set<String>()
        return model.events.filter { e in
            guard let id = e.sessionId, waiting.contains(id), ["question", "permission"].contains(e.kind), !seen.contains(id) else { return false }
            seen.insert(id)
            return true
        }
    }

    private var updates: [InboxEvent] { model.events.filter { ["turn", "ack", "notice"].contains($0.kind) } }
    private var questions: [InboxEvent] { model.events.filter { $0.kind == "question" && !actions.contains($0) } }
    private var errors: [InboxEvent] { model.events.filter { $0.kind == "failed" } }

    private func count(_ f: Filter) -> Int {
        switch f {
        case .all: model.events.count
        case .action: actions.count
        case .updates: updates.count
        case .questions: questions.count
        case .errors: errors.count
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Header()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Inbox").font(.largeTitle.bold())
                        Text("작업들이 보낸 결정, 업데이트, 질문").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Filter.allCases) { f in
                                Button { filter = f } label: {
                                    Text("\(f.rawValue) \(count(f))")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(filter == f ? .white : Theme.secondary)
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(Capsule().fill(filter == f ? Theme.accent.opacity(0.25) : Theme.card))
                                        .overlay(Capsule().strokeBorder(filter == f ? Theme.accent : Theme.cardBorder))
                                }
                            }
                        }
                    }
                    if (filter == .all || filter == .action) && !actions.isEmpty {
                        group(title: "Needs Your Action", icon: "bolt.fill", tint: Theme.attention, events: actions, highlight: true)
                    }
                    if filter == .all || filter == .updates { group(title: "Updates", icon: nil, tint: .white, events: updates) }
                    if filter == .all || filter == .questions { group(title: "Questions", icon: nil, tint: .white, events: questions) }
                    if filter == .all || filter == .errors { group(title: "Errors", icon: nil, tint: .white, events: errors) }
                    if count(filter) == 0 {
                        Text("비어 있어요.").foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .refreshable { await model.refresh() }
            .navigationDestination(for: InboxEvent.self) { EventDetailView(event: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder private func group(title: String, icon: String?, tint: Color, events: [InboxEvent], highlight: Bool = false) -> some View {
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if let icon { Image(systemName: icon).foregroundStyle(tint) }
                    Text(title).font(.title3.bold()).foregroundStyle(tint)
                    Spacer()
                    if highlight {
                        Text("\(events.count)").font(.caption.bold()).foregroundStyle(.black)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Theme.attention))
                    }
                }
                ForEach(events.prefix(30)) { e in
                    NavigationLink(value: e) { EventRow(event: e, highlight: highlight) }
                }
            }
        }
    }
}

struct EventRow: View {
    let event: InboxEvent
    var highlight = false

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: EventStyle.icon(event.kind), tint: EventStyle.tint(event.kind))
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                Text(event.body).font(.caption).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 6) {
                Ago(ms: event.createdAt).font(.caption2).foregroundStyle(Theme.tertiary)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.tertiary)
            }
        }
        .card(padding: 14, border: highlight ? Theme.attention.opacity(0.7) : Theme.cardBorder, radius: 16)
    }
}

/// One event, and, while its task is waiting, the answers: approve, reject, or say something.
struct EventDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(VoiceModel.self) private var voice
    let event: InboxEvent
    @State private var pending: PendingAnswer?
    @State private var typing = false
    @State private var typedInitial = ""
    @State private var sentNote: String?

    struct PendingAnswer: Identifiable {
        let text: String
        let approve: Bool
        var id: String { text }
    }

    private var session: TaskSession? { model.session(event.sessionId) }
    private var canAnswer: Bool { session?.needsYou == true && ["question", "permission"].contains(event.kind) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if canAnswer {
                    Label("Needs Action", systemImage: "bolt.fill").font(.caption.bold()).foregroundStyle(Theme.attention)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.attention.opacity(0.15)))
                } else {
                    Label(EventStyle.label(event.kind), systemImage: EventStyle.icon(event.kind)).font(.caption.bold())
                        .foregroundStyle(EventStyle.tint(event.kind))
                }
                Text(event.title).font(.title.bold())
                HStack(spacing: 6) {
                    Image(systemName: ProjectIcon.name(for: session?.project))
                    Text(session?.project ?? "Callsign")
                    Text("·")
                    Ago(ms: event.createdAt)
                }
                .font(.subheadline).foregroundStyle(Theme.secondary)
                Text(event.body).font(.body).frame(maxWidth: .infinity, alignment: .leading).card()
                if let session, let v = session.lastVoice, v != event.body {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("이 작업의 최근 말").font(.caption.bold()).foregroundStyle(Theme.tertiary)
                        Text(v).font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                }
                if let sentNote { Label(sentNote, systemImage: "paperplane").font(.footnote).foregroundStyle(Theme.secondary) }
                if event.sessionId != nil {
                    NavigationLink { TaskDetailView(sessionId: event.sessionId!) } label: {
                        Label("작업 전체 보기", systemImage: "square.stack.3d.up").font(.subheadline)
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            if canAnswer {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button { pending = PendingAnswer(text: "No, don't do that.", approve: false) } label: {
                            Label("거절", systemImage: "xmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.cardBorder))
                        }
                        Button { pending = PendingAnswer(text: "Yes, go ahead.", approve: true) } label: {
                            Label("승인", systemImage: "checkmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.accent.opacity(0.35)))
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.accent, lineWidth: 1.5))
                        }
                    }
                    Button {
                        model.tab = .voice
                        Task { await voice.startListening(for: .answer(sessionId: event.sessionId!, task: event.title), language: model.recognitionLanguage) }
                    } label: {
                        Label("음성으로 답변하기", systemImage: "waveform").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.cardBorder))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .sheet(item: $pending) { p in
            ConfirmAnswerSheet(task: event.title, answer: p.text, approve: p.approve, listening: session?.listening == true) {
                Task { sentNote = await model.reply(to: event.sessionId!, p.text) }
            } edit: {
                typedInitial = p.text
                typing = true
            }
        }
        .sheet(isPresented: $typing) {
            TypeSheet(title: "\(event.title)에 답하기", initial: typedInitial) { text in
                Task { sentNote = await model.reply(to: event.sessionId!, text) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// "이 답을 보낼까요?": says exactly what will happen. Approving is an answer to the task, nothing more.
struct ConfirmAnswerSheet: View {
    let task: String
    let answer: String
    let approve: Bool
    let listening: Bool
    let send: () -> Void
    let edit: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: approve ? "checkmark" : "xmark")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 66, height: 66)
                .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 2))
                .shadow(color: Theme.accent.opacity(0.6), radius: 12)
                .padding(.top, 24)
            Text("이 답을 보낼까요?").font(.title2.bold())
            Text("작업에 아래 답을 그대로 보냅니다.").font(.subheadline).foregroundStyle(Theme.secondary)
            VStack(spacing: 0) {
                row(icon: "square.stack.3d.up", title: "받는 작업", value: task)
                Divider().overlay(Theme.cardBorder)
                row(icon: "text.bubble", title: "보낼 답", value: answer)
                Divider().overlay(Theme.cardBorder)
                row(icon: "bolt", title: "전달", value: listening ? "바로 전달되고 작업이 이어서 진행돼요" : "작업이 답을 기다리기 시작하면 전달돼요 (10분까지)")
            }
            .card(padding: 4)
            Spacer()
            Button {
                send()
                dismiss()
            } label: {
                Label(approve ? "승인하고 보내기" : "거절하고 보내기", systemImage: approve ? "checkmark" : "xmark")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Capsule().fill(Theme.accent.opacity(0.35)))
                    .overlay(Capsule().strokeBorder(Theme.accent, lineWidth: 1.5))
            }
            Button {
                dismiss()
                edit()
            } label: {
                Text("수정해서 보내기").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .overlay(Capsule().strokeBorder(Theme.cardBorder))
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Theme.background)
        .presentationDetents([.large])
    }

    private func row(icon: String, title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.secondary).frame(width: 22)
            Text(title).font(.subheadline.bold()).frame(width: 72, alignment: .leading)
            Text(value).font(.subheadline).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
    }
}
