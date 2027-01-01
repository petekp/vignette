import Foundation

// MARK: Files

extension ScreenshotRequests {
    func shot(at destination: URL) -> Screenshot {
        Screenshot(key: ScreenshotKey(naming: destination, in: callbacks.watchFolder()))
    }

    func payloadImageURL(_ reply: Reply) -> URL {
        ReplyProtocol.requestDirectory(root: root, requestID: reply.requestID)
            .appendingPathComponent("payloads").appendingPathComponent(reply.id + ".png")
    }

    nonisolated func encode<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    func decode<T: Decodable>(_ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(T.self, from: data)
    }
}
