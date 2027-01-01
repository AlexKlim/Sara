import Foundation

/// The hours when Sara makes no sound and the panel shows a dim clock.
struct NightMode: Equatable {
    var enabled: Bool
    var start: Int
    var end: Int

    func contains(hour: Int) -> Bool {
        guard enabled else { return false }
        return start > end ? hour >= start || hour < end : hour >= start && hour < end
    }

    func contains(_ date: Date) -> Bool { contains(hour: Calendar.current.component(.hour, from: date)) }
}
