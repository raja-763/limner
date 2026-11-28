import Foundation

/// A finished answer from Claude.
public struct Reply: Equatable, Sendable {
    public var parts: [Conversation.Part]

    public var text: String {
        parts.compactMap { if case .text(let text) = $0 { return text } else { return nil } }.joined()
    }
}

/// Why there is no answer, in words that can be read out.
public enum ClaudeError: LocalizedError, Equatable {
    case badKey
    case busy
    case offline(String)
    case refused
    case empty
    case cutOff
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .badKey: return "Claude did not accept the API key. Press Command K to set it again."
        case .busy: return "Claude is busy. Wait a moment and try again."
        case .offline(let reason): return "Could not reach Claude. \(reason)"
        case .refused: return "Claude declined to describe this one."
        case .empty: return "Claude sent back no description."
        case .cutOff: return "The answer stopped before it was finished. Try again."
        case .server(let message): return "Claude reported a problem: \(message)"
        }
    }
}

/// Puts a streamed reply together, one line of the event stream at a time.
public struct ReplyReader {
    private var blocks: [Int: [String: Any]] = [:]
    private var texts: [Int: String] = [:]
    private var stopReason: String?
    private var finished = false

    public init() {}

    /// Returns any new words of the answer.
    public mutating func read(_ line: String) throws -> String? {
        guard line.hasPrefix("data:"),
              let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any],
              let type = event["type"] as? String else { return nil }
        let index = event["index"] as? Int ?? 0
        switch type {
        case "content_block_start":
            guard let block = event["content_block"] as? [String: Any] else { return nil }
            blocks[index] = block
            if block["type"] as? String == "text", let text = block["text"] as? String, !text.isEmpty {
                texts[index] = text
                return text
            }
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return nil }
            texts[index, default: ""] += text
            return text
        case "message_delta":
            if let reason = (event["delta"] as? [String: Any])?["stop_reason"] as? String { stopReason = reason }
        case "message_stop":
            finished = true
        case "error":
            let error = event["error"] as? [String: Any]
            if error?["type"] as? String == "overloaded_error" { throw ClaudeError.busy }
            throw ClaudeError.server(error?["message"] as? String ?? "unknown error")
        default:
            break
        }
        return nil
    }

    /// The whole reply, once the stream has ended.
    public func reply() throws -> Reply {
        if stopReason == "refusal" { throw ClaudeError.refused }
        guard finished else { throw ClaudeError.cutOff }
        var parts: [Conversation.Part] = []
        for index in blocks.keys.sorted() {
            switch blocks[index]?["type"] as? String {
            case "text":
                if let text = texts[index], !text.isEmpty { parts.append(.text(text)) }
            case "fallback":
                // Marks where another model took over; it must be sent back where it was.
                parts.append(.raw(try JSONSerialization.data(withJSONObject: blocks[index]!)))
            default:
                break
            }
        }
        let reply = Reply(parts: parts)
        if reply.text.isEmpty { throw ClaudeError.empty }
        return reply
    }
}
