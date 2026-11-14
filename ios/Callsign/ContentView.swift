import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.paired {
            TabView {
                Tab("Tasks", systemImage: "waveform") { TasksView() }
                Tab("Inbox", systemImage: "tray") { InboxView() }
                Tab("Settings", systemImage: "gearshape") { SettingsView() }
            }
            .task { await model.connect() }
        } else {
            SetupView()
        }
    }
}

/// First run: scan the QR code `bun run pair` shows (the Camera opens the callsign:// link in the app), or paste the
/// link it also copied, when Universal Clipboard brings it over.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var failed = false
    /// The start of what was pasted when it wasn't a setup link, so a wrong clipboard shows itself.
    @State private var pastedPreview = ""

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 56))
            Text("Connect to your Mac").font(.title2.bold())
            Text("On the Mac mini, run `bun run pair` in the callsign folder and scan the code it shows with the Camera. If the link reached this iPhone's clipboard instead, tap Paste.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            // `pbcopy` puts the link on the clipboard as plain text, not as a URL item, so take text and parse it.
            PasteButton(payloadType: String.self) { texts in
                let text = texts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                Task { @MainActor in
                    failed = !Pairing.apply(pastedText: text)
                    pastedPreview = text.isEmpty ? "(nothing)" : String(text.prefix(40)) + (text.count > 40 ? "…" : "")
                    if !failed { await model.connect() }
                }
            }
            if failed {
                VStack(spacing: 6) {
                    Text("That isn't a Callsign setup link.").foregroundStyle(.red)
                    Text("Pasted: \(pastedPreview)").font(.footnote.monospaced()).foregroundStyle(.secondary)
                    Text("The link should start with callsign://setup. If it doesn't, the Mac's clipboard didn't reach this iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
            }
        }
        .padding(32)
    }
}

struct TasksView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Away: read updates to me", isOn: Binding(get: { model.away }, set: { on in Task { await model.setAway(on) } }))
                }
                if model.sessions.isEmpty {
                    Text("No tasks running on the Mac mini.").foregroundStyle(.secondary)
                }
                ForEach(model.sessions) { session in
                    NavigationLink { TaskDetailView(session: session) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(session.task).font(.headline)
                                Spacer()
                                StateBadge(state: session.state, listening: session.listening)
                            }
                            if let voice = session.lastVoice { Text(voice).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                        }
                    }
                }
                if let error = model.error { Text(error).foregroundStyle(.red).font(.footnote) }
            }
            .navigationTitle("Tasks")
            .refreshable { await model.refresh() }
        }
    }
}

struct StateBadge: View {
    let state: String
    let listening: Bool

    var body: some View {
        let (text, color): (String, Color) = switch state {
        case "working": ("Working", .blue)
        case "needs_permission": ("Needs OK", .orange)
        case "waiting": (listening ? "Waiting for you" : "Done", listening ? .green : .gray)
        default: (state, .gray)
        }
        Text(text).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }
}

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    let session: TaskSession
    @State private var text = ""
    @State private var result: String?

    var body: some View {
        List {
            if let voice = session.lastVoice { Section("Last update") { Text(voice) } }
            Section("Reply") {
                TextField("Your answer", text: $text, axis: .vertical)
                Button("Send") {
                    let t = text
                    Task {
                        result = await model.reply(to: session, t)
                        text = ""
                    }
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                if let result { Text(result).font(.footnote).foregroundStyle(.secondary) }
            }
            Section("History") {
                ForEach(model.events.filter { $0.sessionId == session.id }) { e in EventRow(event: e) }
            }
        }
        .navigationTitle(session.task)
    }
}

struct InboxView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List(model.events) { EventRow(event: $0) }
                .navigationTitle("Inbox")
                .refreshable { await model.refresh() }
        }
    }
}

struct EventRow: View {
    let event: InboxEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(event.title).font(.subheadline.bold())
                Spacer()
                Text(Date(timeIntervalSince1970: event.createdAt / 1000), style: .relative).font(.caption).foregroundStyle(.secondary)
            }
            Text(event.body).font(.subheadline)
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section("Mac mini") {
                    LabeledContent("Address", value: Pairing.daemonURL?.absoluteString ?? "—")
                    LabeledContent("Spoken language", value: model.language == "ko" ? "Korean" : "English")
                }
                Section("For hands-free use") {
                    Text("Settings → Notifications → Announce Notifications: on, and Callsign: on.")
                    Text("Settings → Apps → Callsign → Siri: allow \"Use with Ask Siri\".")
                    Text("Action Button: Settings → Action Button → Shortcut → Callsign → Give an instruction.")
                    Text("Shortcuts → Automation: when you leave home, run \"Set away\".")
                }
                .font(.footnote)
                Section {
                    Button("Disconnect", role: .destructive) {
                        Pairing.daemonURL = nil
                        Pairing.secret = nil
                        model.paired = false
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
