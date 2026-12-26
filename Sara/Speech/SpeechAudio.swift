import AVFoundation

/// Sara's voice as raw samples, for a speaker that plays them itself: 16-bit mono at `rate`.
@MainActor final class SpeechAudio {
    static let rate = 24_000
    private let synthesizer = AVSpeechSynthesizer()

    func samples(for phrase: String) async -> Data {
        if GoogleVoice.enabled {
            do { return Self.samples(from: [try await GoogleVoice.speech(phrase, language: SpeechLanguage.code)]) } catch {
                Log.write("[echo] Google failed: \(error)")
            }
        }
        let utterance = AVSpeechUtterance(string: phrase)
        utterance.voice = AVSpeechSynthesisVoice(language: SpeechLanguage.code)
        let buffers = await withCheckedContinuation { done in
            let parts = Parts(done)
            synthesizer.write(utterance) { buffer in
                if let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 { parts.add(pcm) } else { parts.end() }
            }
        }
        return Self.samples(from: buffers)
    }

    /// The phrase ends with an empty buffer, which may come twice or never: then it ends when the synthesizer lets go of it.
    private final class Parts: @unchecked Sendable {
        private let lock = NSLock()
        private var done: CheckedContinuation<[AVAudioPCMBuffer], Never>?
        private var buffers: [AVAudioPCMBuffer] = []
        init(_ done: CheckedContinuation<[AVAudioPCMBuffer], Never>) { self.done = done }
        deinit { end() }
        func add(_ buffer: AVAudioPCMBuffer) { lock.withLock { buffers.append(buffer) } }
        func end() {
            let done = lock.withLock { () -> CheckedContinuation<[AVAudioPCMBuffer], Never>? in defer { self.done = nil }; return self.done }
            done?.resume(returning: buffers)
        }
    }

    /// One converter for the whole phrase, so there are no clicks between its buffers.
    private static func samples(from buffers: [AVAudioPCMBuffer]) -> Data {
        guard let from = buffers.first?.format,
              let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: from, to: to) else { return Data() }
        var left = buffers[...], result = Data()
        while let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: 8192) {
            let status = converter.convert(to: out, error: nil) { _, status in
                guard let next = left.popFirst() else { status.pointee = .endOfStream; return nil }
                status.pointee = .haveData
                return next
            }
            if let samples = out.int16ChannelData?[0], out.frameLength > 0 {
                result.append(Data(bytes: samples, count: Int(out.frameLength) * 2))
            }
            if status != .haveData { break }
        }
        return result
    }
}
