// Self-check for ReplyGate: text before a tool call is never spoken, the answer always is. Run from the repo root:
// swiftc -parse-as-library -o /tmp/replygatecheck Sara/Assistant/ReplyGate.swift Checks/ReplyGateCheck.swift && /tmp/replygatecheck
@main
enum ReplyGateCheck {
    static func main() {
        var gate = ReplyGate()
        gate.start()
        precondition(gate.add("The user wants all lights off. ") == "")
        precondition(gate.add("Call HassTurnOff.") == "")
        precondition(gate.toolCall() == 48)
        precondition(gate.release() == "")
        gate.start()
        precondition(gate.add("Я выключила свет.") == "")
        precondition(gate.release() == "Я выключила свет.")
        precondition(gate.release() == "")
        precondition(gate.note.hasPrefix("The user"))

        // A long answer starts before it is complete, and nothing is lost or repeated.
        gate.start()
        let long = String(repeating: "Слово. ", count: 200)
        var spoken = ""
        for character in long { spoken += gate.add(String(character)) }
        precondition(spoken == long && gate.release() == "")
        // The next response is held back again.
        gate.start()
        precondition(gate.add("Note.") == "")
        print("ReplyGate OK")
    }
}
