import Speech
import SwiftData
import SwiftUI

/// Settings like the iPadOS Settings app: pages in a sidebar, the page on the right. On iPhone, a plain list.
struct SettingsView: View {
    @AppStorage("haURL") private var haURL = ""
    @AppStorage("model") private var model = Claude.defaultModel
    @AppStorage("window") private var window = 150.0
    @AppStorage("houseNotes") private var notes = ""
    @AppStorage("homeLocation") private var homeLocation = ""
    @AppStorage("deviceRoom") private var deviceRoom = ""
    @State private var rooms: [String] = []
    @AppStorage("speakerEntity") private var speakerEntity = ""
    @AppStorage("echoAddress") private var echoAddress = ""
    @AppStorage("voiceOutput") private var voiceOutput = ""
    @AppStorage("wakeEnabled") private var wakeEnabled = true
    @AppStorage("wakeWord") private var wakeWord = ""
    @AppStorage("wakeChime") private var wakeChime = false
    @AppStorage("followUpSeconds") private var followUpSeconds = 20.0
    @AppStorage("language") private var language = ""
    @AppStorage("voiceEngine") private var voiceEngine = ""
    @AppStorage("nightEnabled") private var nightEnabled = PowerSaver.isWallPanel
    @AppStorage("nightStart") private var nightStart = 23
    @AppStorage("nightEnd") private var nightEnd = 10
    @State private var apiKey = Keychain.get("anthropicKey")
    @State private var haToken = Keychain.get("haToken")
    @State private var yandexToken = Keychain.get("yandexToken")
    @State private var googleKey = Keychain.get("googleTTSKey")
    @State private var yandexStatus: String?
    @State private var section: SettingsSection? = .assistant
    @State private var home = Home()
    @State private var connection: String?
    @State private var sharing = false
    @State private var scanning = false
    @Query(sort: \Fact.name) private var facts: [Fact]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $section) { item in
                Label { Text(item.title) } icon: { Image(systemName: item.icon) }
            }
            .navigationTitle("Settings")
            .toolbar {
                Button("Done") {
                    haURL = haURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                    dismiss()
                }
            }
        } detail: {
            NavigationStack {
                page(section ?? .assistant)
                    .navigationTitle(Text((section ?? .assistant).title))
            }
        }
        .tint(Theme.teal)
        .preferredColorScheme(.dark)
        // Secrets go to the Keychain as they are typed, so "Check connection" uses what is on screen.
        .onChange(of: apiKey) { Keychain.set("anthropicKey", apiKey.trimmingCharacters(in: .whitespacesAndNewlines)) }
        .onChange(of: haToken) { Keychain.set("haToken", haToken.trimmingCharacters(in: .whitespacesAndNewlines)) }
        .onChange(of: yandexToken) { Keychain.set("yandexToken", yandexToken.trimmingCharacters(in: .whitespacesAndNewlines)) }
        .onChange(of: googleKey) { Keychain.set("googleTTSKey", googleKey.trimmingCharacters(in: .whitespacesAndNewlines)) }
        // Not a tap gesture: it would swallow the sidebar's row selection.
        .onChange(of: section) { PowerSaver.shared.activity() }
        .onChange(of: haURL) { CloudSettings.push("haURL") }
        .onChange(of: model) { CloudSettings.push("model") }
        .onChange(of: notes) { CloudSettings.push("houseNotes") }
    }

    @ViewBuilder private func page(_ section: SettingsSection) -> some View {
        switch section {
        case .assistant: assistant
        case .home: homeAssistant
        case .yandex: yandexHome
        case .voice: voice
        case .panel: PanelEditorView()
        case .night: night
        case .memory: memory
        }
    }

    private var assistant: some View {
        Form {
            Section {
                SecureField("API key", text: $apiKey)
                TextField("Model", text: $model)
            } header: {
                Text(verbatim: "Claude")
            }
            Section {
                Picker("This device is in", selection: $deviceRoom) {
                    Text("Not set").tag("")
                    ForEach(Set(rooms + [deviceRoom]).filter { !$0.isEmpty }.sorted(), id: \.self) { Text(verbatim: $0).tag($0) }
                }
            } footer: {
                Text("When you don't name a room, Sara means this one. Set it on each panel.")
            }
            .task { await loadRooms() }
            Section {
                NavigationLink {
                    HomeLocationView()
                } label: {
                    LabeledContent("Home location", value: HomeLocation(stored: homeLocation)?.address
                        ?? String(localized: haURL.isEmpty ? "Not set" : "From Home Assistant"))
                }
            } footer: {
                Text("For the weather. When it's empty, Sara takes the home zone of Home Assistant.")
            }
            Section {
                TextEditor(text: $notes).frame(minHeight: 160)
            } header: {
                Text("House notes")
            } footer: {
                Text("Sara reads them before every conversation: what things are called, what not to touch.")
            }
            Section {
                Button("Share connection") { sharing = true }
                    .sheet(isPresented: $sharing) { ShareConnectionView() }
                Button("Scan connection") { scanning = true }
                    .sheet(isPresented: $scanning) { ScanConnectionView { dismiss() } }
            } footer: {
                Text("Your devices with the same Apple ID get the keys and the address through iCloud by themselves. For someone with their own Apple ID: show the code here, and on their device tap Scan connection.")
            }
            Section("Current conversation") {
                Stepper("Continues for \(Int(window)) s after a reply", value: $window, in: 30...600, step: 30)
            }
            Section {
                LabeledContent("Heat", value: String(localized: "\(PowerSaver.name(PowerSaver.shared.thermal)), highest since launch: \(PowerSaver.name(PowerSaver.shared.hottest))"))
            } footer: {
                Text("How hot this iPad gets. If it is often hot, always-on listening may be too much for it.")
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private var homeAssistant: some View {
        Form {
            Section {
                TextField("Address", text: $haURL)
                    .keyboardType(.URL)
                SecureField("Long-lived token", text: $haToken)
            } footer: {
                Text("For example http://192.168.1.10:8123 or http://homeassistant.local:8123")
            }
            Section {
                Button("Check connection") { checkConnection() }
                if let connection { Text(verbatim: connection).foregroundStyle(.secondary) }
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private var yandexHome: some View {
        Form {
            Section {
                if let url = Self.yandexTokenURL {
                    Link("Get a token", destination: url)
                }
                SecureField("Yandex token", text: $yandexToken)
            } footer: {
                if Self.yandexTokenURL == nil {
                    Text("Register an app at oauth.yandex.ru with the iot:view and iot:control rights and put its id in Config/Local.xcconfig as YANDEX_CLIENT_ID. Or paste a token you already have.")
                } else {
                    Text("For a home with Alice. Sign in to Yandex, copy the token it shows and paste it here. Sara sees and controls your devices and scenarios.")
                }
            }
            Section {
                Button("Check connection") { checkYandex() }
                if let yandexStatus { Text(verbatim: yandexStatus).foregroundStyle(.secondary) }
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    /// Yandex sign-in that ends on a page showing the token (implicit flow, verification_code redirect).
    private static var yandexTokenURL: URL? {
        guard !YandexHome.clientID.isEmpty else { return nil }
        return URL(string: "https://oauth.yandex.ru/authorize?response_type=token&client_id=\(YandexHome.clientID)")
    }

    private func checkYandex() {
        yandexStatus = String(localized: "Checking...")
        Task {
            do {
                let info = try await YandexHome(token: Keychain.get("yandexToken")).info()
                yandexStatus = String(localized: "Connected: \((info["devices"] as? [Any])?.count ?? 0) devices")
            } catch {
                yandexStatus = error.localizedDescription
            }
        }
    }

    private var voice: some View {
        Form {
            Section {
                Toggle("Listen for the wake word", isOn: $wakeEnabled)
                TextField("Wake word", text: $wakeWord, prompt: Text("Sara"))
                Toggle("Chime when Sara hears her name", isOn: $wakeChime)
                Stepper("After a reply, listens without it for \(Int(followUpSeconds)) s", value: $followUpSeconds, in: 0...60, step: 5)
            } header: {
                Text("Wake word")
            } footer: {
                Text("The microphone listens all the time, speech is recognized on this device. Say the word and the command together, e.g. \"Sara, turn on the light\".")
            }
            Section {
                Picker("Language", selection: $language) {
                    Text("Same as the device").tag("")
                    ForEach(Self.languages, id: \.self) { Text(verbatim: Locale.current.localizedString(forIdentifier: $0) ?? $0).tag($0) }
                }
                Picker("Voice", selection: $voiceEngine) {
                    Text("This device").tag("")
                    Text(verbatim: "Google").tag("google")
                }
                if voiceEngine == "google" {
                    SecureField("Google Cloud API key", text: $googleKey)
                }
            } footer: {
                Text("Sara listens and answers in this language, whatever the language of the app. Google voices sound more natural where this device's voices are poor. They need a Google Cloud API key with Text-to-Speech, the first million characters a month are free. Without the internet, Sara speaks with this device.")
            }
            VoiceModelSection()
            Section {
                Picker("Sara's voice comes from", selection: Binding(
                    get: { VoiceOutput.chosen(voiceOutput, speaker: speakerEntity, echo: echoAddress) },
                    set: { voiceOutput = $0.rawValue })) {
                    Text("This device").tag(VoiceOutput.device)
                    if !speakerEntity.isEmpty {
                        Text(verbatim: home.attribute(speakerEntity, "friendly_name") as? String ?? speakerEntity).tag(VoiceOutput.speaker)
                    }
                    if !echoAddress.trimmingCharacters(in: .whitespaces).isEmpty { Text(verbatim: "Alexa (Echo)").tag(VoiceOutput.echo) }
                }
            } footer: {
                Text("Where Sara's replies are heard.")
            }
            Section {
                EntityRow(title: "Speaker", home: home, domains: ["media_player"],
                          allows: { !Home.platformsWithoutSpeech.contains(home.platforms[$0] ?? "") },
                          selection: Binding(get: { speakerEntity.isEmpty ? nil : speakerEntity }, set: { speakerEntity = $0 ?? "" }))
            } footer: {
                Text("A Yandex Station reads replies itself. Other speakers need a text-to-speech engine in Home Assistant and its local network address. If the speaker fails, Sara speaks with this device.")
            }
            Section {
                TextField("Echo address", text: $echoAddress, prompt: Text(verbatim: "192.168.1.20"))
                    .keyboardType(.numbersAndPunctuation)
                    .onSubmit { EchoSatellite.shared.use(echoAddress) }
                if let echoStatus { Text(verbatim: echoStatus).foregroundStyle(.secondary) }
            } footer: {
                Text("An old Amazon Echo with echo-dot-assist in Wyoming mode: it listens for Sara's name instead of this device. For a conversation without repeating the name when the Echo itself speaks, it needs the -D option. Set it on one device only, the one that is always on.")
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task {
            await home.refresh()
            await home.loadPlatforms()
        }
    }

    private var echoStatus: String? {
        switch EchoSatellite.shared.status {
        case .off: nil
        case .connecting: String(localized: "Connecting...")
        case .connected: String(localized: "Connected")
        case .failed(let reason): reason
        }
    }

    private static let languages = SFSpeechRecognizer.supportedLocales().map { $0.identifier(.bcp47) }
        .sorted { (Locale.current.localizedString(forIdentifier: $0) ?? $0) < (Locale.current.localizedString(forIdentifier: $1) ?? $1) }

    private var night: some View {
        Form {
            Section {
                Toggle("Night mode", isOn: $nightEnabled)
                Stepper("Starts at \(NightView.hour(nightStart))", value: $nightStart, in: 0...23).disabled(!nightEnabled)
                Stepper("Ends at \(NightView.hour(nightEnd))", value: $nightEnd, in: 0...23).disabled(!nightEnabled)
            } footer: {
                Text("A dim clock instead of the panel, and Sara answers in text only.")
            }
        }
    }

    private var memory: some View {
        Form {
            Section {
                if facts.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                ForEach(facts) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fact.content)
                        Text(verbatim: "\(fact.name) · \(fact.type)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { $0.map { facts[$0] }.forEach(context.delete) }
            } footer: {
                Text("What Sara remembers about the home and you. Swipe left to delete.")
            }
        }
    }

    /// Room names from Home Assistant areas, for the "This device is in" picker.
    private func loadRooms() async {
        let socket = HomeAssistantSocket(baseURL: haURL, token: Keychain.get("haToken"))
        guard let areas: [HAArea] = try? await socket.call("config/area_registry/list") else { return }
        rooms = areas.map(\.name)
    }

    /// Asks Home Assistant's MCP Server for Sara's tools: proves the address, the token and the integration at once.
    private func checkConnection() {
        connection = String(localized: "Checking...")
        let base = haURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        Task {
            guard let url = URL(string: base + "/api/mcp"), url.host != nil else {
                connection = String(localized: "Set the Home Assistant address in Settings")
                return
            }
            do {
                let tools = try await MCPClient(url: url, token: Keychain.get("haToken")).claudeTools()
                connection = String(localized: "Connected: \(tools.count) tools")
            } catch {
                connection = error.localizedDescription
            }
        }
    }
}
