import AVFoundation
import Network
import Speech

/// An old Amazon Echo as Sara's ears and mouth in another room. It runs echo-dot-assist in its Wyoming mode:
/// Sara connects to it, recognizes the audio it sends on this device, and sends her voice back.
/// The Echo hears the wake word itself, or (`-w remote` on the Echo) streams all the time and Sara listens for her name.
@MainActor @Observable final class EchoSatellite {
    static let shared = EchoSatellite()

    enum Status: Equatable { case off, connecting, connected, failed(String) }
    private(set) var status = Status.off

    /// A phrase said to the Echo with its sound, the number of the request to answer, and whether it came without the name.
    @ObservationIgnored var onCommand: ((String, Take, Int, Bool) -> Void)?
    /// The Echo heard the name and takes down a phrase.
    @ObservationIgnored var onWake: (() -> Void)?
    /// This device already takes down the same phrase: the Echo stays quiet.
    @ObservationIgnored var isTaken: (() -> Bool)?
    /// The Echo takes down a phrase now.
    var listening: Bool { phase == .listening }

    private enum Phase { case idle, waitingForName, listening, answering }
    private static let port: NWEndpoint.Port = 16700

    private var phase = Phase.idle
    private var address = ""
    private var link: Task<Void, Never>?
    private var connection: NWConnection?

    private let feed = RecognitionFeed()
    private var detector: WakeWordDetector?
    private var recognition: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    /// What the Echo has heard of the current phrase.
    private(set) var text = ""
    /// Until then the Echo listens without the name. Nil: the phrase started with the name.
    private var followUpUntil: Date?
    private var keepOpen: Task<Void, Never>?
    /// How much sound the current phrase had and how loud it was, for the log: tells a bad microphone from bad recognition.
    private var soundCount = 0
    /// The phrase started with the name.
    private var named = false
    private var soundEnergy = 0.0
    private var silence: Task<Void, Never>?

    /// Grows with every request: late words of an older one are dropped.
    private var request = 0
    private let speech = SpeechAudio()
    private var speechQueue: Task<Void, Never>?
    /// The Echo reads an answer.
    private(set) var speaking = false
    /// Between audio-start and audio-stop. The stop also closes the microphone, so it comes at the end of the conversation.
    private var playing = false
    /// When the sound sent so far will have been played.
    @ObservationIgnored private var playedAt = Date.distantPast
    /// When the last sound came: tells whether the microphone is still open.
    @ObservationIgnored private var heardAt = Date.distantPast

    // MARK: Connection

    /// Connects and stays connected. An empty address disconnects.
    func use(_ address: String) {
        let address = address.trimmingCharacters(in: .whitespaces)
        guard address != self.address else { return }
        self.address = address
        link?.cancel()
        connection?.cancel()
        reset()
        status = .off
        guard !address.isEmpty else { return }
        // Asked now, on this screen: the person at the Echo can't see the question.
        SFSpeechRecognizer.requestAuthorization { if $0 != .authorized { Log.write("[echo] speech recognition is not allowed") } }
        link = Task { [weak self] in
            while !Task.isCancelled {
                await self?.session(with: address)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func session(with address: String) async {
        if case .failed = status {} else { status = .connecting }
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 5
        tcp.noDelay = true
        // The Echo lost power or Wi-Fi: without this the link looks alive for hours.
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        let connection = NWConnection(host: NWEndpoint.Host(address), port: Self.port, using: NWParameters(tls: nil, tcp: tcp))
        self.connection = connection
        connection.start(queue: .main)
        defer { connection.cancel() }
        do {
            try await Self.send(WyomingMessage(type: "run-satellite"), over: connection)
            // The Echo says nothing until its name is heard: the pong shows that the link works.
            try await Self.send(WyomingMessage(type: "ping"), over: connection)
            var buffer = Data()
            while !Task.isCancelled {
                buffer.append(try await Self.receive(from: connection))
                guard connection === self.connection else { return }
                if status != .connected {
                    status = .connected
                    Log.write("[echo] connected")
                }
                while let message = try WyomingMessage.next(from: &buffer) { handle(message) }
            }
        } catch {
            guard !Task.isCancelled, connection === self.connection else { return }
            if status == .connected || status == .connecting { Log.write("[echo] link lost: \(error)") }
            status = .failed(error.localizedDescription)
            reset()
        }
    }

    private static func send(_ message: WyomingMessage, over connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: message.encoded, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    private static func receive(from connection: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, error in
                if let data, !data.isEmpty { done.resume(returning: data) } else { done.resume(throwing: error ?? NWError.posix(.ECONNRESET)) }
            }
        }
    }

    private func send(_ type: String, _ data: [String: Any] = [:], payload: Data = Data()) {
        connection?.send(content: WyomingMessage(type: type, data: data, payload: payload).encoded, completion: .idempotent)
    }

    private func reset() {
        request += 1
        playing = false
        speaking = false
        speechQueue = nil
        endRecognition()
        close()
    }

    /// No request is open on the Echo.
    private func close() {
        keepOpen?.cancel()
        feed.set(detector: nil)
        followUpUntil = nil
        phase = .idle
    }

    // MARK: Listening

    private func handle(_ message: WyomingMessage) {
        switch message.type {
        case "run-pipeline":
            // Also in the middle of an answer: the wake word cuts it.
            request += 1
            // A new request has closed the earlier playback: a stop now would end the new one.
            playing = false
            speaking = false
            endRecognition()
            if message.data["start_stage"] as? String == "wake" { waitForName() } else { listen() }
        case "audio-chunk":
            heardAt = .now
            guard phase != .idle,
                  let buffer = Self.buffer(message.payload, rate: message.data["rate"] as? Double ?? 16_000) else { return }
            if phase == .listening, let samples = buffer.floatChannelData?[0] {
                for i in 0..<Int(buffer.frameLength) { soundEnergy += Double(samples[i] * samples[i]) }
                soundCount += Int(buffer.frameLength)
            }
            feed.append(buffer)
        case "ping": send("pong", message.data)
        default: break
        }
    }

    private func waitForName() {
        listenForName()
        phase = .waitingForName
    }

    private func listenForName() {
        if detector == nil {
            detector = WakeWordDetector()
            detector?.onDetect = { [weak self] in MainActor.assumeIsolated { self?.nameHeard() } }
        }
        feed.set(detector: detector)
    }

    private func nameHeard() {
        // Also while Sara works or the speaker reads her answer: the Echo's own wake word is off until the request ends.
        guard phase == .waitingForName || phase == .answering, isTaken?() != true else { return }
        send("detection", ["name": "sara"])
        request += 1
        listen(preroll: true)
    }

    /// `until`: a follow-up, heard without the name until then.
    private func listen(preroll: Bool = false, until: Date? = nil) {
        phase = .listening
        speaking = false
        followUpUntil = until
        holdOpen()
        text = ""
        named = false
        soundCount = 0
        soundEnergy = 0
        guard isTaken?() != true else { finish(); return }
        let language = SpeechLanguage.chosen
        guard let recognizer = language.isEmpty ? SFSpeechRecognizer() : SFSpeechRecognizer(locale: Locale(identifier: language)),
              recognizer.isAvailable else {
            Log.write("[echo] recognizer not available")
            finish()
            return
        }
        Log.write("[echo] listening")
        if until == nil { onWake?() }
        let recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { recognitionRequest.requiresOnDeviceRecognition = true }
        recognitionRequest.contextualStrings = [String(localized: "Sara")]
        self.recognitionRequest = recognitionRequest
        feed.set(recognitionRequest, preroll: preroll)
        let current = request
        recognition = recognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            let phrase = result?.bestTranscription.formattedString
            let done = error != nil || result?.isFinal == true
            if let error { Log.write("[echo] recognition ended: \(error.localizedDescription) (\((error as NSError).code))") }
            Task { @MainActor in self?.heard(phrase, done: done, request: current) }
        }
        waitForSilence(until?.timeIntervalSinceNow ?? 6)
    }

    private func heard(_ phrase: String?, done: Bool, request current: Int) {
        guard current == request, phase == .listening else { return }
        if let phrase, !phrase.isEmpty {
            text = Self.command(in: phrase)
            named = text.count < phrase.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).count
            // The command ends after a pause. Right after the bare name, wait longer.
            waitForSilence(text.isEmpty ? 6 : 1.5)
        }
        guard done else { return }
        // Recognition ended by itself during a follow-up: listen on for what is left of it.
        if text.isEmpty, let until = followUpUntil, until.timeIntervalSinceNow > 1 {
            endRecognition()
            request += 1
            let current = request
            silence = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled, let self, current == self.request, self.phase == .listening else { return }
                self.listen(until: until)
            }
        } else { finish() }
    }

    /// The phrase without the name in front of it.
    private static func command(in phrase: String) -> String {
        var rest = phrase[...]
        if let name = phrase.range(of: String(localized: "Sara"), options: [.caseInsensitive, .anchored]) { rest = phrase[name.upperBound...] }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private func waitForSilence(_ seconds: Double) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    /// The phrase is over: hands it over, or ends the request when nothing was said.
    func finish() {
        guard phase == .listening else { return }
        let take = feed.takeAudio()
        endRecognition()
        let level = soundCount > 0 ? 10 * log10(max(soundEnergy / Double(soundCount), 1e-10)) : -100
        Log.write("[echo] phrase: \(text.count) characters, \(soundCount) samples, \(Int(level)) dB")
        guard !text.isEmpty else { nothingToSay(); return }
        phase = .answering
        // Unlike a transcript, this leaves the microphone open.
        send("voice-stopped")
        listenForName()
        holdOpen()
        onCommand?(text, take, request, followUpUntil != nil && !named)
    }

    /// The Echo gives up after 30 s in one state: switch it back and forth before that.
    private func holdOpen() {
        keepOpen?.cancel()
        keepOpen = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self, self.phase == .listening || self.phase == .answering else { return }
                // Speaking has no time limit.
                if self.speaking { continue }
                for type in self.phase == .listening ? ["voice-stopped", "detection"] : ["detection", "voice-stopped"] { self.send(type) }
            }
        }
    }

    /// `request` is answered: listen on without the name for `seconds`, or, when the phrase was not for Sara
    /// (nil), for what was left of the window before it.
    func followUp(_ current: Int, for seconds: Double?) {
        guard current == request, phase == .answering else { return }
        let until = seconds.map { Date.now + $0 } ?? followUpUntil ?? .distantPast
        // No sound: the Echo closed its microphone when it spoke (it runs without -D).
        guard until.timeIntervalSinceNow > 0.5, heardAt.timeIntervalSinceNow > -2 else { nothingToSay(); return }
        request += 1
        send("detection")
        listen(until: until)
    }

    /// The conversation is over, unless a newer request already took over from `request`.
    func end(_ current: Int) {
        guard current == request, phase == .answering else { return }
        nothingToSay()
    }

    /// The dialog was closed: stop listening.
    func stopListening() {
        guard phase == .listening else { return }
        request += 1
        endRecognition()
        nothingToSay()
    }

    private func endRecognition() {
        silence?.cancel()
        feed.set(nil)
        recognitionRequest?.endAudio()
        recognition?.cancel()
        recognitionRequest = nil
        recognition = nil
    }

    /// Ends the request on the Echo without a sound.
    private func nothingToSay() {
        close()
        if playing { stopPlaying() } else { send("error", ["code": "stt-no-text-recognized", "text": ""]) }
    }

    // MARK: Answering

    /// Says a phrase of the answer to `request`, after the ones before it.
    func say(_ phrase: String, request current: Int) {
        let phrase = Voice.speakable(phrase)
        guard current == request, phase == .answering, !phrase.isEmpty else { return }
        let previous = speechQueue
        // One at a time: the synthesizer drops a phrase when the next one starts.
        speechQueue = Task { [weak self] in
            await previous?.value
            guard let self, current == self.request else { return }
            let samples = await self.speech.samples(for: phrase)
            await self.play(samples, request: current, in: .answering)
        }
    }

    /// Says a phrase nobody asked the Echo for, such as "the washing machine is done".
    /// False when it can't speak now: it is not connected, or it is busy with a request.
    func announce(_ phrase: String) -> Bool {
        guard status == .connected, phase == .idle else { return false }
        let current = request, previous = speechQueue
        speechQueue = Task { [weak self] in
            await previous?.value
            guard let self, current == self.request else { return }
            let samples = await self.speech.samples(for: phrase)
            await self.play(samples, request: current, in: .idle)
            if current == self.request { self.stopPlaying() }
        }
        return true
    }

    /// Waits until the Echo has read the whole answer to `request`, or was interrupted.
    func finishSpeaking(request current: Int) async {
        await speechQueue?.value
        // The Echo plays with a small delay; its last word must not count as the user's next phrase.
        while current == request, playedAt.timeIntervalSinceNow > -0.5 { try? await Task.sleep(for: .seconds(0.1)) }
        if current == request { speaking = false }
    }

    /// Sends the samples about as fast as the Echo plays them, so an interrupted answer stops at once:
    /// the Echo has no message that drops what it already got.
    private func play(_ samples: Data, request current: Int, in expected: Phase) async {
        let format: [String: Any] = ["rate": SpeechAudio.rate, "width": 2, "channels": 1]
        for start in stride(from: 0, to: samples.count, by: 4096) {
            while playedAt.timeIntervalSinceNow > 0.5 { try? await Task.sleep(for: .seconds(0.05)) }
            guard current == request, phase == expected else { return }
            if !speaking {
                speaking = true
                playing = true
                send("audio-start", format)
            }
            let chunk = samples[start..<min(start + 4096, samples.count)]
            send("audio-chunk", format, payload: chunk)
            playedAt = max(playedAt, .now) + Double(chunk.count) / Double(SpeechAudio.rate * 2)
        }
    }

    /// Drops an announcement. An answer is cut by the Echo itself, when it hears the name.
    func stopSpeaking() {
        guard phase == .idle, playing else { return }
        request += 1
        stopPlaying()
    }

    private func stopPlaying() {
        guard playing else { return }
        playing = false
        speaking = false
        send("audio-stop")
    }

    /// 16-bit mono samples as the audio buffer that recognition and the detector take.
    private static func buffer(_ samples: Data, rate: Double) -> AVAudioPCMBuffer? {
        let count = samples.count / 2
        guard count > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        samples.withUnsafeBytes { raw in
            for i in 0..<count { out[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32_768 }
        }
        return buffer
    }
}
