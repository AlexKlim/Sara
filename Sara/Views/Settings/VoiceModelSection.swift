import SwiftUI

/// Downloads the model that recognizes finished phrases better than the device does.
struct VoiceModelSection: View {
    private var model: VoiceModel { .shared }
    private static let size = VoiceModel.bytes.formatted(.byteCount(style: .file))

    var body: some View {
        Section {
            switch model.status {
            case .absent: download
            case .downloading(let done):
                ProgressView(value: done) { Text("Downloading: \(Int(done * 100))%") }
                Button("Cancel") { model.cancel() }
            case .unpacking:
                HStack {
                    Text("Preparing the model...")
                    Spacer()
                    ProgressView()
                }
            case .ready:
                LabeledContent("Model") { Text(verbatim: "GigaAM v4") }
                Button("Delete the model", role: .destructive) { model.delete() }
            case .failed(let reason):
                Text(verbatim: reason).foregroundStyle(.secondary)
                download
            }
        } header: {
            Text("More accurate recognition")
        } footer: {
            Text("GigaAM v4 by Sber, for Russian and English. It runs on this device and hears every finished phrase again, so Sara makes fewer mistakes, also with the TV on. Keep Sara open while it downloads.")
        }
    }

    private var download: some View {
        Button("Download the model (\(Self.size))") { model.download() }
    }
}
