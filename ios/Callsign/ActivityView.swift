import SwiftUI

/// What the Mac mini's sessions are doing, from the daemon: no made-up progress, only state and last word.
struct ActivityView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Header()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Activity").font(.largeTitle.bold())
                        Text("Mac mini에서 일하는 작업들").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    if !model.needsYou.isEmpty { attention }
                    stats
                    section("Working", sessions: model.working, empty: "지금 일하는 작업이 없어요.")
                    if !model.idle.isEmpty { section("Idle", sessions: model.idle, empty: "") }
                    if let error = model.error, !model.online {
                        Label(error, systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(Theme.danger)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .refreshable { await model.refresh() }
            .navigationDestination(for: TaskSession.self) { TaskDetailView(sessionId: $0.id) }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var attention: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Needs Your Attention", systemImage: "bolt.fill").font(.headline).foregroundStyle(Theme.attention)
                Spacer()
                Text("\(model.needsYou.count)").font(.caption.bold()).foregroundStyle(.black)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Theme.attention))
            }
            ForEach(model.needsYou) { s in
                NavigationLink(value: s) {
                    HStack(spacing: 12) {
                        IconTile(systemName: s.state == "needs_permission" ? "hand.raised.fill" : "questionmark.bubble.fill", tint: Theme.attention)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.task).font(.subheadline.bold()).foregroundStyle(.white)
                            Text(s.lastVoice ?? (s.state == "needs_permission" ? "허락을 기다려요" : "답을 기다려요"))
                                .font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer()
                        Ago(ms: s.updatedAt).font(.caption).foregroundStyle(Theme.tertiary)
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.tertiary)
                    }
                }
            }
        }
        .card(border: Theme.attention.opacity(0.6))
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.attention.opacity(0.06)))
    }

    private var stats: some View {
        HStack(spacing: 10) {
            StatTile(value: model.working.count, label: "Working", icon: "play.circle", tint: Theme.ok)
            StatTile(value: model.needsYou.count, label: "Need you", icon: "bell", tint: Theme.attention)
            StatTile(value: model.idle.count, label: "Idle", icon: "moon", tint: Theme.accent)
            StatTile(value: model.recentErrors.count, label: "Errors", icon: "exclamationmark.triangle", tint: Theme.danger)
        }
    }

    @ViewBuilder private func section(_ title: String, sessions: [TaskSession], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold())
            if sessions.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
            }
            ForEach(sessions) { s in
                NavigationLink(value: s) { SessionRow(session: s) }
            }
        }
    }
}

struct StatTile: View {
    let value: Int
    let label: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint).font(.title3)
            Text("\(value)").font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12, radius: 16)
        .accessibilityElement(children: .combine)
    }
}

struct SessionRow: View {
    let session: TaskSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                IconTile(systemName: ProjectIcon.name(for: session.project), tint: session.isWorking ? Theme.ok : Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.task).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(session.project ?? "—")
                        Text("·")
                        Ago(ms: session.updatedAt)
                    }
                    .font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                StateBadge(session: session)
            }
            if session.isWorking {
                BusyBar(tint: Theme.ok)
            } else if let voice = session.lastVoice {
                Text(voice).font(.caption).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.leading)
            }
        }
        .card(padding: 14, radius: 16)
    }
}

struct StateBadge: View {
    let session: TaskSession

    var body: some View {
        let (text, color): (String, Color) = switch true {
        case session.isWorking: ("Working", Theme.ok)
        case session.state == "needs_permission": ("Needs OK", Theme.attention)
        case session.needsYou: ("Waiting for you", Theme.attention)
        default: ("Idle", Theme.tertiary)
        }
        Text(text).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }
}

/// One task: what it is, what it said, and a way to answer it.
struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(VoiceModel.self) private var voice
    let sessionId: String
    @State private var typing = false
    @State private var sentNote: String?

    var body: some View {
        let session = model.session(sessionId)
        let events = model.events.filter { $0.sessionId == sessionId }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let session {
                    HStack(spacing: 12) {
                        IconTile(systemName: ProjectIcon.name(for: session.project), tint: Theme.ok, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.project ?? "Task").font(.headline)
                            StateBadge(session: session)
                        }
                    }
                    Text(session.task).font(.title.bold())
                    if let v = session.lastVoice { Text(v).font(.body).foregroundStyle(Theme.secondary) }
                    HStack(spacing: 0) {
                        InfoCell(icon: "folder", title: "프로젝트", value: session.project ?? "—")
                        Divider().frame(height: 34).overlay(Theme.cardBorder)
                        InfoCell(icon: "clock", title: "시작", value: session.createdAt.map { Self.time($0) } ?? "—")
                        Divider().frame(height: 34).overlay(Theme.cardBorder)
                        InfoCell(icon: "arrow.clockwise", title: "업데이트", value: Ago.text(ms: session.updatedAt))
                    }
                    .card(padding: 12)
                } else {
                    Text("이 작업은 끝났어요.").foregroundStyle(Theme.secondary)
                }
                if !events.isEmpty {
                    HStack {
                        Text("타임라인").font(.title3.bold())
                        Spacer()
                        Text("\(events.count)").foregroundStyle(Theme.secondary)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                            TimelineRow(event: e, isLast: i == events.count - 1)
                        }
                    }
                }
                if let sentNote { Text(sentNote).font(.footnote).foregroundStyle(Theme.secondary) }
            }
            .padding(20)
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button {
                    model.tab = .voice
                    Task { await voice.startListening(for: .answer(sessionId: sessionId, task: session?.task ?? "작업"), language: model.recognitionLanguage) }
                } label: {
                    Label("이 작업에 답하기", systemImage: "waveform")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(Capsule().fill(Theme.accent.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(Theme.accent, lineWidth: 2))
                }
                Button { typing = true } label: { SideButton(icon: "keyboard") }
                    .accessibilityLabel("Type an answer")
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .sheet(isPresented: $typing) {
            TypeSheet(title: "\(session?.task ?? "작업")에 답하기") { text in
                Task { sentNote = await model.reply(to: sessionId, text) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    static func time(_ ms: Double) -> String {
        Date(timeIntervalSince1970: ms / 1000).formatted(date: .omitted, time: .shortened)
    }
}

struct InfoCell: View {
    let icon: String
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption2).foregroundStyle(Theme.tertiary)
                Text(value).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct TimelineRow: View {
    let event: InboxEvent
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: EventStyle.icon(event.kind)).font(.subheadline).foregroundStyle(EventStyle.tint(event.kind))
                    .frame(width: 26, height: 26).background(Circle().fill(EventStyle.tint(event.kind).opacity(0.15)))
                if !isLast { Rectangle().fill(Theme.cardBorder).frame(width: 2).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(EventStyle.label(event.kind)).font(.caption.bold()).foregroundStyle(EventStyle.tint(event.kind))
                    Spacer()
                    Ago(ms: event.createdAt).font(.caption).foregroundStyle(Theme.tertiary)
                }
                Text(event.body).font(.subheadline)
            }
            .padding(.bottom, 16)
        }
    }
}

/// How each kind of event looks.
enum EventStyle {
    static func icon(_ kind: String) -> String {
        switch kind {
        case "question": "questionmark"
        case "permission": "hand.raised.fill"
        case "turn": "checkmark"
        case "failed": "exclamationmark"
        case "ack": "paperplane.fill"
        default: "info"
        }
    }

    static func tint(_ kind: String) -> Color {
        switch kind {
        case "question": Theme.attention
        case "permission": Theme.attention
        case "turn": Theme.ok
        case "failed": Theme.danger
        case "ack": Theme.accent
        default: Theme.secondary
        }
    }

    static func label(_ kind: String) -> String {
        switch kind {
        case "question": "질문"
        case "permission": "허락 요청"
        case "turn": "업데이트"
        case "failed": "실패"
        case "ack": "시작"
        default: "알림"
        }
    }
}
