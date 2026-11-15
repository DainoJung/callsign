import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(VoiceModel.self) private var voice

    var body: some View {
        if model.paired {
            @Bindable var m = model
            TabView(selection: $m.tab) {
                Tab("Voice", systemImage: "waveform", value: AppTab.voice) { VoiceView() }
                Tab("Activity", systemImage: "square.stack.3d.up", value: AppTab.activity) { ActivityView() }
                Tab("Inbox", systemImage: "tray", value: AppTab.inbox) { InboxView() }
                    .badge(model.needsYou.count)
            }
            .tint(Theme.accent)
            .task {
                #if DEBUG
                // Simulator screenshots: `-tab activity|inbox`, `-phase listening|working|speaking`.
                let args = CommandLine.arguments
                if let i = args.firstIndex(of: "-tab"), i + 1 < args.count {
                    model.tab = args[i + 1] == "inbox" ? .inbox : args[i + 1] == "activity" ? .activity : .voice
                }
                #endif
                await model.connect()
                #if DEBUG
                if let i = args.firstIndex(of: "-phase"), i + 1 < args.count { voice.preview(args[i + 1], model: model) }
                #endif
                await model.poll()
            }
            .onChange(of: model.events) { voice.track(model: model) }
            .onChange(of: model.sessions) { voice.track(model: model) }
        } else {
            SetupView()
        }
    }
}

/// The top bar on every tab: who we're talking to, whether it answers, Away (the headphones) and settings.
struct Header: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Theme.accent.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Callsign").font(.headline)
                HStack(spacing: 5) {
                    Circle().fill(model.online ? Theme.ok : Theme.danger).frame(width: 7, height: 7)
                    Text("Mac mini · \(model.online ? "Online" : "Offline")").font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button {
                Task { await model.setAway(!model.away) }
            } label: {
                Image(systemName: model.away ? "headphones.circle.fill" : "headphones")
                    .font(.system(size: 21))
                    .foregroundStyle(model.away ? Theme.accent : .white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(model.away ? "Away is on: updates are read to you" : "Away is off: updates stay quiet")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 20)).foregroundStyle(.white).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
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
            Orb(phase: .ready).frame(height: 230)
            Text("Connect to your Mac").font(.title2.bold())
            Text("On the Mac mini, run `bun run pair` in the callsign folder and scan the code it shows with the Camera. If the link reached this iPhone's clipboard instead, tap Paste.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondary)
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
                    Text("That isn't a Callsign setup link.").foregroundStyle(Theme.danger)
                    Text("Pasted: \(pastedPreview)").font(.footnote.monospaced()).foregroundStyle(Theme.secondary)
                    Text("The link should start with callsign://setup. If it doesn't, the Mac's clipboard didn't reach this iPhone.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                }
                .multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var m = model
        NavigationStack {
            Form {
                Section {
                    Toggle("Away: read updates to me", isOn: Binding(get: { model.away }, set: { on in Task { await model.setAway(on) } }))
                } footer: {
                    Text("Away: the Mac mini's tasks speak to you through the AirPods. Off: they stay quiet while you're at the desk.")
                }
                Section("Voice") {
                    Picker("I speak", selection: $m.recognitionLanguage) {
                        Text("한국어").tag("ko-KR")
                        Text("English").tag("en-US")
                    }
                    if !model.projects.isEmpty {
                        Picker("New tasks go to", selection: Binding(get: { model.project ?? "" }, set: { model.project = $0 })) {
                            ForEach(model.projects, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                Section("Mac mini") {
                    LabeledContent("Address", value: Pairing.daemonURL?.absoluteString ?? "—")
                    LabeledContent("Tasks speak in", value: model.language == "ko" ? "Korean" : "English")
                }
                Section("For hands-free use") {
                    Text("Settings → Notifications → Announce Notifications: on, and Callsign: on.")
                    Text("Action Button: Settings → Action Button → Shortcut → Callsign → Give an instruction.")
                    Text("Shortcuts → Automation: when you leave home, run \"Set away\"; when you arrive, turn it off.")
                    Text("After an announcement: \"Siri, answer Callsign\".")
                }
                .font(.footnote)
                Section {
                    Button("Disconnect", role: .destructive) {
                        Pairing.daemonURL = nil
                        Pairing.secret = nil
                        model.paired = false
                        dismiss()
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
