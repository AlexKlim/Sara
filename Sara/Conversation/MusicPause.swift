import Foundation
import SwiftData

/// Pauses music on the chosen speaker while the user talks to Sara, and resumes it afterwards.
@MainActor final class MusicPause {
    private let home: Home
    private var pausedOn: String?
    private var pausing = false
    /// The chat that was told about a pause, so it also hears when the pause is over.
    private var toldChat: UUID?

    init(home: Home) { self.home = home }

    /// Call when a phrase starts. `quiet`: nobody talks and Sara does nothing.
    func begin(in context: ModelContext, quiet: @escaping @MainActor () -> Bool) {
        let speaker = HomeSpeaker.entity
        guard pausedOn == nil, !pausing, !speaker.isEmpty, home.state(speaker) == "playing" else { return }
        pausing = true
        let pausedAt = Date.now
        Task {
            defer { pausing = false }
            guard await home.pause(speaker) else { return }
            pausedOn = speaker
            var quietSince = Date.now
            while true {
                try? await Task.sleep(for: .seconds(1))
                if !quiet() { quietSince = .now }
                if Date.now.timeIntervalSince(quietSince) > 3 { break }
            }
            pausedOn = nil
            // "Sara, stop the music": she handled the player herself, so it stays as she left it.
            let name = home.attribute(speaker, "friendly_name") as? String ?? speaker
            let handled = ((try? context.fetch(Turn.latest)) ?? []).filter { $0.date >= pausedAt }.flatMap(\.actions)
                .filter { !$0.hasPrefix("web_search") }
                .contains { $0.hasPrefix("HassMedia") || $0.contains(speaker) || $0.localizedCaseInsensitiveContains(name) }
            await home.refresh()
            guard !handled, home.state(speaker) == "paused" else { return }
            for _ in 0..<3 {
                if await home.resume(speaker) { return }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// The pause may still be on its way to Home Assistant; the note has to match how it ends.
    func settle() async {
        var waited = 0
        while pausing, pausedOn == nil, waited < 20 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
    }

    /// What Claude has to know about the music in `chat`.
    func note(for chat: UUID) -> String? {
        if let pausedOn {
            return Sara.musicPausedNote.replacingOccurrences(of: "{player}", with: home.attribute(pausedOn, "friendly_name") as? String ?? pausedOn)
        }
        return toldChat == chat ? Sara.musicResumedNote : nil
    }

    func told(_ chat: UUID) { toldChat = pausedOn == nil ? nil : chat }
}
