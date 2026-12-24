import AVFoundation
import CoreML

/// Hears "Sara" in the microphone audio itself, before any speech recognition: a small streaming model
/// (trained with livekit-wakeword, converted to Core ML). It catches a quiet or distant name that
/// recognition writes down as another word, and still ignores similar words.
/// Each step takes 80 ms of 16 kHz audio plus the model's state from the step before.
final class WakeWordDetector: @unchecked Sendable {
    private static let chunk = 1280
    // From the eval of this model: at 0.51 it hears all held-out real "Sara" clips and 81% of the synthetic ones, with no false alarms in an hour of other speech and noise.
    private static let threshold: Float = 0.51
    private static let stateNames = ["audio", "sub0", "sub1", "sub2", "k", "v", "conv", "ctx", "step"]

    /// Called on the main queue.
    var onDetect: (() -> Void)?

    private let model: MLModel
    private let queue = DispatchQueue(label: "sara.wakeword")
    private let format16k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var state: [String: MLMultiArray] = [:]
    private var pending: [Float] = []
    private var lastDetection = Date.distantPast
    /// The best score below the threshold in the current stretch of speech, for the debug log.
    private var nearMiss: Float = 0
    private var nearMissLevel: Float = -100

    init?() {
        guard let url = Bundle.main.url(forResource: "WakeWord", withExtension: "mlmodelc"),
              let model = try? MLModel(contentsOf: url) else { return nil }
        self.model = model
        for (name, input) in model.modelDescription.inputDescriptionsByName where name != "chunk" {
            guard let shape = input.multiArrayConstraint?.shape,
                  let array = try? MLMultiArray(shape: shape, dataType: .float32) else { return nil }
            array.withUnsafeMutableBufferPointer(ofType: Float.self) { p, _ in p.update(repeating: 0) }
            state[name] = array
        }
        // The model is trained with sound before the name: start as if it heard 2 s of silence.
        let silence = [Float](repeating: 0, count: Self.chunk)
        for _ in 0..<25 { _ = step(silence) }
    }

    /// From the microphone tap (the audio thread).
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let mono = Self.firstChannel(buffer) else { return }
        queue.async { [weak self] in self?.process(mono) }
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format16k) }
        guard let converter,
              let out = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / buffer.format.sampleRate) + 16)
        else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        guard let samples = out.floatChannelData?[0] else { return }
        pending.append(contentsOf: UnsafeBufferPointer(start: samples, count: Int(out.frameLength)))
        while pending.count >= Self.chunk {
            let samples = Array(pending.prefix(Self.chunk))
            let score = step(samples)
            pending.removeFirst(Self.chunk)
            // How loud the microphone heard it, in dB below full scale: for the log, to tell distance from accent.
            let level = 10 * log10(max(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count), 1e-10))
            // The score stays up for a second after the name: that tail is the same word, not a near miss.
            let sinceDetection = Date.now.timeIntervalSince(lastDetection)
            if score >= Self.threshold, sinceDetection > 2 {
                lastDetection = .now
                nearMiss = 0
                nearMissLevel = -100
                Log.write("[voice] wake word model: \(score), level \(Int(level)) dB")
                DispatchQueue.main.async { [weak self] in self?.onDetect?() }
            } else if score >= 0.1, sinceDetection > 2 {
                nearMiss = max(nearMiss, score)
                nearMissLevel = max(nearMissLevel, level)
            } else if score < 0.05, nearMiss > 0 {
                Log.write("[voice] wake word almost: \(nearMiss), level \(Int(nearMissLevel)) dB")
                nearMiss = 0
                nearMissLevel = -100
            }
        }
    }

    private func step(_ samples: [Float]) -> Float {
        guard let chunk = try? MLMultiArray(shape: [1, NSNumber(value: Self.chunk)], dataType: .float32) else { return 0 }
        chunk.withUnsafeMutableBufferPointer(ofType: Float.self) { p, _ in _ = p.update(from: samples) }
        var inputs: [String: MLFeatureValue] = ["chunk": MLFeatureValue(multiArray: chunk)]
        for (name, array) in state { inputs[name] = MLFeatureValue(multiArray: array) }
        guard let provider = try? MLDictionaryFeatureProvider(dictionary: inputs),
              let output = try? model.prediction(from: provider) else { return 0 }
        for name in Self.stateNames {
            if let array = output.featureValue(for: name + "_out")?.multiArrayValue { state[name] = array }
        }
        // The step counter only masks the first frames of a stream. Kept small, it never loses float precision.
        if let step = state["step"], step[0].floatValue > 1000 { step[0] = 1000 }
        return output.featureValue(for: "score")?.multiArrayValue?[0].floatValue ?? 0
    }

    /// The tap can give several channels (voice processing on some devices): the first one is the voice.
    private static func firstChannel(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let data = buffer.floatChannelData,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: buffer.format.sampleRate, channels: 1, interleaved: false),
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
              let out = mono.floatChannelData else { return nil }
        mono.frameLength = buffer.frameLength
        out[0].update(from: data[0], count: Int(buffer.frameLength))
        return mono
    }
}
