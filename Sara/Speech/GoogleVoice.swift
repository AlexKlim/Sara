import AVFoundation

/// Google Cloud Text-to-Speech, for languages where the device's voices sound poor.
enum GoogleVoice {
    static var enabled: Bool {
        UserDefaults.standard.string(forKey: "voiceEngine") == "google" && !Keychain.get("googleTTSKey").isEmpty
    }

    static func speech(_ text: String, language: String) async throws -> AVAudioPCMBuffer {
        var request = URLRequest(url: URL(string: "https://texttospeech.googleapis.com/v1/text:synthesize")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Keychain.get("googleTTSKey"), forHTTPHeaderField: "X-Goog-Api-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "input": ["text": text],
            "voice": ["languageCode": language, "name": "\(language)-Chirp3-HD-Aoede"],
            "audioConfig": ["audioEncoding": "LINEAR16", "sampleRateHertz": 24000],
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let audio = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["audioContent"] as? String,
              let wav = Data(base64Encoded: audio)
        else { throw SaraError("Google: \(String(decoding: data.prefix(300), as: UTF8.self))") }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        try wav.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw SaraError("Google: no audio")
        }
        try file.read(into: buffer)
        return buffer
    }
}
