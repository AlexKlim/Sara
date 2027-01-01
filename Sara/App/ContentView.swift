import SwiftData
import SwiftUI

/// Root screen: the panel by day, the night clock by night, talking to Sara on top, "done" alerts over everything.
struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(Turn.latest) private var latestTurns: [Turn]
    @State private var home: Home
    @State private var conversation: Conversation
    /// The panel follows its saved JSON, so lists Sara adds and editor changes show up right away.
    @AppStorage("panel") private var panelData: Data?
    @State private var panel = Panel.load()
    @State private var showSettings = false
    /// A tap at night wakes the panel for a while.
    @State private var awakeUntil = Date.distantPast
    @State private var done: String?
    @AppStorage("haURL") private var haURL = ""
    @AppStorage("nightStart") private var nightStart = 23
    @AppStorage("nightEnd") private var nightEnd = 10
    @AppStorage("nightEnabled") private var nightEnabled = PowerSaver.isWallPanel
    @AppStorage("wakeEnabled") private var wakeEnabled = true

    init() {
        let home = Home()
        _home = State(initialValue: home)
        _conversation = State(initialValue: Conversation(home: home))
    }

    private var sara: Sara { conversation.sara }
    private var output: SpeechOutput { conversation.output }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            if NightMode(enabled: nightEnabled, start: nightStart, end: nightEnd).contains(timeline.date) && timeline.date > awakeUntil {
                NightView(home: home, panel: panel, endHour: nightEnd)
                    .onTapGesture { wakePanel() }
                    .onAppear { PowerSaver.shared.night = true }
            } else {
                let lastTurn = latestTurns.first { $0.chatID == sara.chatID }
                Group {
                    if !PowerSaver.isWallPanel {
                        PhoneView(home: home, panel: panel, lastTurn: lastTurn, date: timeline.date, onTalk: talk, onSettings: { showSettings = true })
                    } else {
                        PanelView(
                            home: home, panel: panel, lastTurn: lastTurn, listening: wakeEnabled,
                            onTalk: talk, onSettings: { showSettings = true })
                    }
                }
                .onAppear { PowerSaver.shared.night = false }
            }
        }
        // Any touch counts as someone being here.
        .simultaneousGesture(TapGesture().onEnded { PowerSaver.shared.activity() })
        // The first touch on a dimmed panel only wakes it, so a tile under the finger is not toggled in the dark.
        .overlay {
            if PowerSaver.shared.idle && !PowerSaver.shared.night {
                Color.black.opacity(0.001).ignoresSafeArea().onTapGesture { PowerSaver.shared.activity() }
            }
        }
        .overlay { if let done { DoneAlertView(name: done) { self.done = nil } } }
        // Closing the dialog ends the conversation: then "Sara" opens it again.
        .fullScreenCover(isPresented: $conversation.open, onDismiss: { conversation.close() }) {
            TalkView(conversation: conversation)
        }
        .sheet(isPresented: $showSettings, onDismiss: { home.start(); conversation.connect(); buildPanelIfEmpty() }) {
            SettingsView().presentationSizing(.page)
        }
        .preferredColorScheme(.dark)
        .onChange(of: haURL) {
            home.start()
            if PowerSaver.isWallPanel { BatteryReporter.report() }
        }
        .onChange(of: panelData) { panel = Panel.decoded(panelData) }
        .onChange(of: panel, initial: true) { WidgetSync.share(panel: panel) }
        .onChange(of: home.saraAsleep) { conversation.connect() }
        // Entities come and go when a device is added: look for new devices then, and on every start.
        .onChange(of: home.entityIDs, initial: true) {
            Panel.addLists(from: home.entityIDs)
            Task { await NewDevices.shared.check() }
        }
        .onAppear {
            Keychain.moveLocalSecretsToICloud()
            CloudSettings.start()
            UIApplication.shared.isIdleTimerDisabled = PowerSaver.isWallPanel
            home.start()
            Alarms.shared.start()
            PowerSaver.shared.start()
            if PowerSaver.isWallPanel { BatteryReporter.start() }
            Weather.shared.start(home: home)
            sara.extractLeftovers(in: context)
            Task { await Lists.moveToHomeAssistant(context) }
            // A timer or alarm rang while Sara is on screen: say it and show the card.
            Alarms.shared.onFire = { label in
                done = label
                output.announce(String(localized: "Timer: \(label)"), evenAsleep: true)
            }
            // A scheduled command is due: Sara does it silently, after whatever she is doing, and the panel shows it.
            Alarms.shared.onCommand = { command in
                Task {
                    while sara.busy { try? await Task.sleep(for: .seconds(1)) }
                    // Closed while waiting: missed, like any command that comes due with the app closed.
                    guard UIApplication.shared.applicationState == .active else { return }
                    conversation.input.schedule(command)
                }
            }
            NewDevices.shared.onFound = { device in
                output.announce(String(localized: "A new device appeared: \(device.name). You can add it to the panel."))
            }
            // Sara changed how she listens or speaks: restart listening once she has finished answering
            // and the follow-up is over, so its timeout is kept.
            AppSettings.onVoiceChange = {
                Task {
                    while !conversation.quiet { try? await Task.sleep(for: .seconds(1)) }
                    conversation.connect()
                }
            }
            conversation.onWake = { wakePanel() }
            conversation.start(in: context)
            if haURL.isEmpty { showSettings = true }
            buildPanelIfEmpty()
        }
        // The conversation ran out: back to the panel.
        .onChange(of: sara.timedOutAt) { conversation.open = false }
        // An open dialog means Sara hears you without the wake word: when she stops listening, back to the panel.
        // The delay lets a finished phrase turn into work before the check.
        .onChange(of: conversation.input.listening) {
            // Sara hears you without the wake word only with the dialog open, so it is clear she is listening.
            if conversation.input.listening { conversation.open = true }
            guard !conversation.input.listening, wakeEnabled else { return }
            Task {
                try? await Task.sleep(for: .seconds(1))
                if conversation.quiet { conversation.open = false }
            }
        }
        .onChange(of: done) { if done != nil { wakePanel() } }
        .onChange(of: scenePhase) {
            Log.write("[app] \(scenePhase)")
            if scenePhase == .active { PowerSaver.shared.activity() } else { PowerSaver.shared.restoreBrightness() }
        }
        // A device that reports time left but is not in "Running now" started working: Sara says once it can go there.
        .onChange(of: runningOffPanel) { old, new in
            // Not said now: it stays unannounced and gets its turn the next time it runs.
            guard output.canAnnounce else { return }
            var announced = Set(UserDefaults.standard.stringArray(forKey: "announcedRunning") ?? [])
            for item in NewDevices.shared.offPanelRunning where new.subtracting(old).contains(item.entity) && !announced.contains(item.entity) {
                announced.insert(item.entity)
                output.announce(String(localized: "\(home.name(item)) is working, but it is not on the panel. You can add it in the panel settings."))
            }
            UserDefaults.standard.set(Array(announced), forKey: "announcedRunning")
        }
        .onChange(of: running) { old, new in
            // A device that was running and stopped: show "done".
            // While Home Assistant restarts, its sensors are unavailable for a moment: that is not "done".
            if let finished = old.subtracting(new).first,
               let item = panel.blocks.flatMap(\.items).first(where: { $0.entity == finished }),
               let status = home.state(item.active ?? item.entity), !["unavailable", "unknown"].contains(status) {
                done = home.name(item)
                Log.write("[panel] done: \(home.name(item))")
                output.announce(String(localized: "\(home.name(item)) is done"))
            }
        }
    }

    private var runningOffPanel: Set<String> {
        let shown = Set(panel.blocks.filter { $0.kind == .running }.flatMap(\.items).map(\.entity))
        return Set(NewDevices.shared.offPanelRunning.filter { !shown.contains($0.entity) && home.isRunning($0) }.map(\.entity))
    }

    private var running: Set<String> {
        Set(panel.blocks.filter { $0.kind == .running }.flatMap(\.items).filter(home.isRunning).map(\.entity))
    }

    private func wakePanel() {
        awakeUntil = .now + 120
        PowerSaver.shared.activity()
    }

    /// First run: build the panel from Home Assistant areas, so a new user sees their home right away.
    private func buildPanelIfEmpty() {
        let yandexToken = Keychain.get("yandexToken")
        let url = haURL
        guard panel.blocks.isEmpty, !url.isEmpty || !yandexToken.isEmpty else { return }
        Task {
            // Home Assistant first; a home with only Yandex gets its rooms from there.
            var built = url.isEmpty ? nil : try? await Panel.build(from: HomeAssistantSocket(baseURL: url, token: Keychain.get("haToken")))
            if built?.blocks.isEmpty ?? true, !yandexToken.isEmpty, let info = try? await YandexHome(token: yandexToken).info() {
                built = Panel.build(fromYandex: info)
            }
            guard let built, !built.blocks.isEmpty, url == haURL, panel.blocks.isEmpty else { return }
            built.save()
        }
    }

    private func talk() {
        conversation.open = true
        conversation.input.start()
    }
}
