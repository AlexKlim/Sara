// Self-check for WyomingMessage: what is encoded reads back, also when it arrives in pieces. Run from the repo root:
// swiftc -parse-as-library -o /tmp/wyomingcheck Sara/Speech/Connectors/WyomingMessage.swift Checks/WyomingMessageCheck.swift && /tmp/wyomingcheck
import Foundation

@main
enum WyomingMessageCheck {
    static func main() throws {
        let audio = Data([0x0A, 0x00, 0x7B, 0x0A])
        let stream = WyomingMessage(type: "audio-chunk", data: ["rate": 16000], payload: audio).encoded
            + WyomingMessage(type: "transcript", data: ["text": "включи \"свет\"\n"]).encoded
            + WyomingMessage(type: "played").encoded
        // One byte at a time: the network may cut a message anywhere.
        var buffer = Data(), read: [WyomingMessage] = []
        for byte in stream {
            buffer.append(byte)
            while let message = try WyomingMessage.next(from: &buffer) { read.append(message) }
        }
        precondition(read.map(\.type) == ["audio-chunk", "transcript", "played"])
        precondition(read[0].payload == audio && read[0].data["rate"] as? Int == 16000)
        precondition(read[1].data["text"] as? String == "включи \"свет\"\n")
        precondition(buffer.isEmpty)
        for bad in ["not json\n", "{\"type\":\"x\",\"payload_length\":-1}\n", "{\"type\":\"x\",\"data_length\":999999999}\n"] {
            var buffer = Data(bad.utf8)
            precondition((try? WyomingMessage.next(from: &buffer)) == nil && !buffer.isEmpty, bad)
        }
        print("WyomingMessage: ok")
    }
}
