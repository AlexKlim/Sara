import AVFoundation
import Speech

/// Hands microphone buffers from the audio thread to the current recognition request and the wake word detector.
/// The microphone tap is installed once, before the engine starts (with voice processing on,
/// a tap added to a running engine gets no audio); recognitions come and go through this.
final class RecognitionFeed: @unchecked Sendable {
    /// Audio kept from before the wake word was detected: "Sara, turn on the light" said in one breath.
    private static let prerollSeconds = 1.5

    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var detector: WakeWordDetector?
    private var recent: [AVAudioPCMBuffer] = []
    /// The sound the current (or last) request has got.
    private var take = Take()

    /// `preroll`: the request first gets the last 1.5 s, so it hears the wake word and what came right after it.
    func set(_ request: SFSpeechAudioBufferRecognitionRequest?, preroll: Bool = false) {
        lock.withLock {
            if let request {
                take = Take()
                if preroll { recent.forEach { request.append($0); record($0) } }
            }
            self.request = request
        }
    }

    /// The sound of the phrase that just ended. Call it before the next request starts.
    func takeAudio() -> Take {
        lock.withLock {
            defer { take = Take() }
            return take
        }
    }

    /// The first channel is the voice.
    private func record(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        take.append(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)), rate: buffer.format.sampleRate)
    }

    func set(detector: WakeWordDetector?) {
        lock.withLock {
            self.detector = detector
            recent = []
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let (request, detector) = lock.withLock { () -> (SFSpeechAudioBufferRecognitionRequest?, WakeWordDetector?) in
            if self.detector != nil, let copy = Self.copy(buffer) {
                recent.append(copy)
                var kept = recent.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
                while kept > Self.prerollSeconds, let first = recent.first {
                    kept -= Double(first.frameLength) / first.format.sampleRate
                    recent.removeFirst()
                }
            }
            if self.request != nil { record(buffer) }
            return (self.request, self.detector)
        }
        request?.append(buffer)
        detector?.append(buffer)
    }

    /// Kept audio is copied: the tap may reuse its buffer.
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        copy.frameLength = buffer.frameLength
        let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (source, target) in zip(from, to) {
            guard let s = source.mData, let t = target.mData else { continue }
            memcpy(t, s, Int(min(source.mDataByteSize, target.mDataByteSize)))
        }
        return copy
    }
}
