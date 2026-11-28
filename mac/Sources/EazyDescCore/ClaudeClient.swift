import Foundation

/// Sends a conversation to Claude and streams back the answer.
/// There is no official Swift SDK, so this calls the Messages API directly.
public struct ClaudeClient: Sendable {
    public static let officialURL = URL(string: "https://api.anthropic.com/v1/messages")!

    private let key: String
    private let url: URL
    private let session: URLSession

    public init(key: String, url: URL = officialURL, session: URLSession = .shared) {
        self.key = key
        self.url = url
        self.session = session
    }

    public func request(for conversation: Conversation) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try conversation.requestBody()
        return request
    }

    public func send(_ conversation: Conversation,
                     onText: @escaping @Sendable (String) -> Void) async throws -> Reply {
        let request = try request(for: conversation)
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                var body = Data()
                for try await byte in bytes {
                    body.append(byte)
                    if body.count > 20_000 { break }
                }
                throw Self.error(status: status, body: body)
            }
            var reader = ReplyReader()
            for try await line in bytes.lines {
                if let text = try reader.read(line) { onText(text) }
            }
            return try reader.reply()
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw ClaudeError.offline(error.localizedDescription)
        }
    }

    static func error(status: Int, body: Data) -> ClaudeError {
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let message = (json?["error"] as? [String: Any])?["message"] as? String
        switch status {
        case 401, 403: return .badKey
        case 429, 529: return .busy
        default: return .server(message ?? "error \(status)")
        }
    }
}
