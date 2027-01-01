import AVFoundation
import CoreML

/// Recognizes a finished phrase on the device with Sber's GigaAM v4 (MIT, Russian and English), converted to Core ML.
/// On 154 household commands, many with the TV on, it made 2.0% word errors against 9.2% for Apple's recognizer.
/// The model is not in the repository (460 MB): without it in Library/VoiceModels/GigaAM-v4, Apple's text is used.
actor GigaAM {
    static let shared = GigaAM()
    private static let blank = 1024
    private static let maxSymbols = 10
    /// The encoder takes 1280 * k + 160 samples, 1 to 30 s: then no frame is half empty.
    private static let chunk = 1280, shortest = 13, longest = 375

    private var encoder: MLModel?
    private var step: MLModel?
    private var pieces: [String] = []
    private var tried = false

    func load() {
        guard !tried else { return }
        tried = true
        let models = URL.libraryDirectory.appending(path: "VoiceModels/GigaAM-v4")
        guard FileManager.default.fileExists(atPath: models.appending(path: "GigaEncoder.mlmodelc").path) else { return }
        do {
            let start = Date.now
            let fast = MLModelConfiguration(), cpu = MLModelConfiguration()
            fast.computeUnits = .cpuAndNeuralEngine
            cpu.computeUnits = .cpuOnly
            let encoder = try MLModel(contentsOf: models.appending(path: "GigaEncoder.mlmodelc"), configuration: fast)
            step = try MLModel(contentsOf: models.appending(path: "GigaStep.mlmodelc"), configuration: cpu)
            pieces = try String(contentsOf: models.appending(path: "GigaTokens.txt"), encoding: .utf8).components(separatedBy: "\n")
            self.encoder = encoder
            // The first run is slow: not on the first command.
            _ = try transcribe([Float](repeating: 0, count: 16_000))
            Log.write(String(format: "[giga] ready in %.2f s", Date.now.timeIntervalSince(start)))
        } catch {
            encoder = nil
            Log.write("[giga] not loaded: \(error)")
        }
    }

    /// Nil without the model or when it fails.
    func transcribe(_ take: Take) -> String? {
        guard encoder != nil, !take.samples.isEmpty else { return nil }
        do { return try transcribe(Self.resample(take)) } catch {
            Log.write("[giga] failed: \(error)")
            return nil
        }
    }

    private func transcribe(_ samples: [Float]) throws -> String {
        guard let encoder, let step else { return "" }
        let start = Date.now
        let chunks = min(max((samples.count + Self.chunk - 161) / Self.chunk, Self.shortest), Self.longest)
        let count = chunks * Self.chunk + 160
        let audio = MLShapedArray<Float>(scalars: samples.suffix(count) + [Float](repeating: 0, count: max(0, count - samples.count)), shape: [1, count])
        let output = try encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": MLMultiArray(audio)]))
        guard let encoded = output.featureValue(for: "encoded")?.shapedArrayValue(of: Float.self) else { return "" }
        let encodedAt = Date.now

        // Greedy RNN-T: per frame, take tokens until the model says blank.
        let width = encoded.shape[1], frames = encoded.shape[2], values = encoded.scalars
        var h = MLMultiArray(MLShapedArray<Float>(repeating: 0, shape: [1, 1, 320])), c = h
        var last = Self.blank, text = ""
        for t in 0..<frames {
            let frame = MLMultiArray(MLShapedArray<Float>(scalars: (0..<width).map { values[$0 * frames + t] }, shape: [1, width]))
            for _ in 0..<Self.maxSymbols {
                let token = MLMultiArray(MLShapedArray<Int32>(scalars: [Int32(last)], shape: [1, 1]))
                let out = try step.prediction(from: MLDictionaryFeatureProvider(dictionary: ["token": token, "h": h, "c": c, "frame": frame]))
                guard let logits = out.featureValue(for: "logits")?.shapedArrayValue(of: Float.self)?.scalars,
                      let best = logits.indices.max(by: { logits[$0] < logits[$1] }), best != Self.blank else { break }
                last = best
                if pieces.indices.contains(best) { text += pieces[best] }
                if let next = out.featureValue(for: "h_out")?.multiArrayValue { h = next }
                if let next = out.featureValue(for: "c_out")?.multiArrayValue { c = next }
            }
        }
        Log.write(String(format: "[giga] %.1f s of audio, encoder %.2f s, decoder %.2f s", Double(samples.count) / 16_000,
                         encodedAt.timeIntervalSince(start), Date.now.timeIntervalSince(encodedAt)))
        return text.replacing("▁", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func resample(_ take: Take) throws -> [Float] {
        guard take.rate != 16_000 else { return take.samples }
        guard let from = AVAudioFormat(standardFormatWithSampleRate: take.rate, channels: 1), let to = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let converter = AVAudioConverter(from: from, to: to),
              let input = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(take.samples.count)),
              let output = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(take.samples.count) * 16_000 / take.rate) + 1024)
        else { throw CocoaError(.coderInvalidValue) }
        input.frameLength = input.frameCapacity
        take.samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        var given = false, failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            status.pointee = given ? .endOfStream : .haveData
            defer { given = true }
            return given ? nil : input
        }
        if let failure { throw failure }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}
