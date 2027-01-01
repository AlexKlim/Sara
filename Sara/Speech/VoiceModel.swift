import AppleArchive
import CryptoKit
import Foundation
import System

/// The download of GigaAM's model: too big for the repository, so it is a file of a GitHub release.
@MainActor @Observable final class VoiceModel {
    static let shared = VoiceModel()

    enum Status: Equatable { case absent, downloading(Double), unpacking, ready, failed(String) }
    private(set) var status: Status

    nonisolated static let folder = URL.libraryDirectory.appending(path: "VoiceModels/GigaAM-v4")
    nonisolated static let bytes: Int64 = 448_311_310
    private nonisolated static let archive = URL(string: "https://github.com/AlexKlim/Sara/releases/download/model-gigaam-v4/GigaAM-v4.aar")!
    private nonisolated static let sha256 = "79233a1bc6f4c5396a4f43a0090cacd22e1fbeb786d9aebbc6ac48f2097c4071"

    private var work: Task<Void, Never>?

    private init() {
        status = Self.isInstalled ? .ready : .absent
    }

    nonisolated static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "GigaEncoder.mlmodelc").path)
    }

    func download() {
        guard work == nil else { return }
        status = .downloading(0)
        work = Task {
            do {
                let file = try await fetch()
                defer { try? FileManager.default.removeItem(at: file) }
                status = .unpacking
                try await Self.install(file)
                await GigaAM.shared.reload()
                status = .ready
                Log.write("[giga] model downloaded")
            } catch {
                status = Task.isCancelled ? .absent : .failed(error.localizedDescription)
                Log.write("[giga] download failed: \(error.localizedDescription)")
            }
            work = nil
        }
    }

    func cancel() { work?.cancel() }

    func delete() {
        guard work == nil else { return }
        try? FileManager.default.removeItem(at: Self.folder)
        status = Self.isInstalled ? .ready : .absent
        Task { await GigaAM.shared.reload() }
    }

    private func fetch() async throws -> URL {
        // The archive and the unpacked model are on the disk together for a moment.
        let space = try URL.libraryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        if let space, space < Self.bytes * 5 / 2 { throw CocoaError(.fileWriteOutOfSpace) }
        let watcher = TaskWatcher()
        let progress = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.3))
                if case .downloading = status { status = .downloading(min(1, Double(watcher.received) / Double(Self.bytes))) }
            }
        }
        defer { progress.cancel() }
        let (file, response) = try await URLSession.shared.download(from: Self.archive, delegate: watcher)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw URLError(.badServerResponse)
        }
        return file
    }

    /// Checks the archive and puts the model in place only when all of it is unpacked.
    @concurrent private nonisolated static func install(_ file: URL) async throws {
        let handle = try FileHandle(forReadingFrom: file)
        var hash = SHA256()
        while let data = try handle.read(upToCount: 4 << 20), !data.isEmpty { hash.update(data: data) }
        try handle.close()
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha256 else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()

        let files = FileManager.default
        var unpacked = folder.deletingLastPathComponent().appending(path: "GigaAM-v4.new")
        try? files.removeItem(at: unpacked)
        try files.createDirectory(at: unpacked, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder.deletingLastPathComponent().appending(path: "GigaAM-v4.new")) }
        try unpack(file, to: unpacked)
        // It can be downloaded again: not in the backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try unpacked.setResourceValues(values)
        try? files.removeItem(at: folder)
        try files.moveItem(at: unpacked, to: folder)
    }

    private nonisolated static func unpack(_ file: URL, to folder: URL) throws {
        guard let source = ArchiveByteStream.fileStream(path: FilePath(file.path), mode: .readOnly, options: [], permissions: FilePermissions(rawValue: 0o644)),
              let plain = ArchiveByteStream.decompressionStream(readingFrom: source),
              let entries = ArchiveStream.decodeStream(readingFrom: plain),
              let target = ArchiveStream.extractStream(extractingTo: FilePath(folder.path), flags: [.ignoreOperationNotPermitted])
        else { throw CocoaError(.fileReadCorruptFile) }
        defer {
            try? target.close()
            try? entries.close()
            try? plain.close()
            try? source.close()
        }
        _ = try ArchiveStream.process(readingFrom: entries, writingTo: target)
    }

    /// The async download reports no progress by itself: its task does.
    private final class TaskWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionTask?
        var received: Int64 { lock.withLock { task?.countOfBytesReceived ?? 0 } }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { lock.withLock { self.task = task } }
    }
}
