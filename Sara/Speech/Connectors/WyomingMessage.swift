import Foundation

/// One message of the Wyoming protocol: a JSON header line, then optional JSON data, then optional audio.
struct WyomingMessage {
    let type: String
    var data: [String: Any] = [:]
    var payload = Data()

    /// Longer than anything a speaker sends: whoever is on the other end does not speak this protocol.
    private static let maxHeader = 64 * 1024
    private static let maxBody = 4 * 1024 * 1024

    var encoded: Data {
        var header: [String: Any] = ["type": type, "version": "1.5.4"]
        let body = data.isEmpty ? Data() : (try? JSONSerialization.data(withJSONObject: data)) ?? Data()
        if !body.isEmpty { header["data_length"] = body.count }
        if !payload.isEmpty { header["payload_length"] = payload.count }
        let line = (try? JSONSerialization.data(withJSONObject: header)) ?? Data()
        return line + Data([0x0A]) + body + payload
    }

    /// Takes the first whole message off the front of `buffer`. nil: more bytes are needed.
    static func next(from buffer: inout Data) throws -> WyomingMessage? {
        guard let newline = buffer.firstIndex(of: 0x0A) else {
            if buffer.count > maxHeader { throw CocoaError(.coderReadCorrupt) }
            return nil
        }
        guard let header = try JSONSerialization.jsonObject(with: Data(buffer[buffer.startIndex..<newline])) as? [String: Any],
              let type = header["type"] as? String else { throw CocoaError(.coderReadCorrupt) }
        let dataLength = header["data_length"] as? Int ?? 0
        let payloadLength = header["payload_length"] as? Int ?? 0
        guard (0...maxBody).contains(dataLength), (0...maxBody).contains(payloadLength) else { throw CocoaError(.coderReadCorrupt) }
        let body = newline + 1
        guard buffer.endIndex - body >= dataLength + payloadLength else { return nil }
        var data = header["data"] as? [String: Any] ?? [:]
        if dataLength > 0, let more = try JSONSerialization.jsonObject(with: Data(buffer[body..<body + dataLength])) as? [String: Any] {
            data.merge(more) { $1 }
        }
        let payload = Data(buffer[body + dataLength..<body + dataLength + payloadLength])
        buffer = Data(buffer[(body + dataLength + payloadLength)...])
        return WyomingMessage(type: type, data: data, payload: payload)
    }
}
