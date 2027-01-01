// Self-check for NightMode: the hours over midnight and within a day. Run from the repo root:
// swiftc -parse-as-library -o /tmp/nightmodecheck Sara/Models/NightMode.swift Checks/NightModeCheck.swift && /tmp/nightmodecheck
@main
enum NightModeCheck {
    static func main() {
        func hours(_ start: Int, _ end: Int) -> [Int] { (0..<24).filter { NightMode(enabled: true, start: start, end: end).contains(hour: $0) } }
        precondition(hours(1, 10) == Array(1..<10))
        precondition(hours(23, 7) == Array(0..<7) + [23])
        precondition(hours(5, 5).isEmpty)
        precondition(!NightMode(enabled: false, start: 0, end: 23).contains(hour: 3))
        print("NightMode OK")
    }
}
