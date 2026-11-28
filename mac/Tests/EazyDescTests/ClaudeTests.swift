import XCTest
@testable import EazyDescCore

final class ClaudeTests: XCTestCase {
    private func body(_ conversation: Conversation) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: conversation.requestBody()) as? [String: Any])
    }

    private func events(_ text: [String], stop: String = "end_turn", finished: Bool = true) -> [String] {
        var lines = [
            #"data: {"type":"message_start","message":{"id":"msg_1"}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
        ]
        lines += text.map { #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"\#($0)"}}"# }
        lines.append(#"data: {"type":"message_delta","delta":{"stop_reason":"\#(stop)"}}"#)
        if finished { lines.append(#"data: {"type":"message_stop"}"#) }
        return lines
    }

    private func read(_ lines: [String]) throws -> Reply {
        var reader = ReplyReader()
        for line in lines { _ = try reader.read(line) }
        return try reader.reply()
    }

    func testFirstRequestCarriesThePictureAndTheScreenReadersWords() throws {
        let sent = try body(Conversation(picture: Data([1, 2, 3]), mediaType: "image/png", spokenText: " Photo from Sam "))
        XCTAssertEqual(sent["model"] as? String, "claude-sonnet-5-5")
        XCTAssertEqual(sent["stream"] as? Bool, true)
        XCTAssertEqual(sent["fallbacks"] as? String, "default")
        let messages = try XCTUnwrap(sent["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages.first?["content"] as? [[String: Any]])
        XCTAssertEqual((content[0]["source"] as? [String: String])?["data"], "AQID")
        XCTAssertTrue(try XCTUnwrap(content[1]["text"] as? String).hasSuffix("as: Photo from Sam"))
    }

    func testHeaders() throws {
        let request = try ClaudeClient(key: "abc").request(for: Conversation(picture: Data(), mediaType: "image/png"))
        XCTAssertEqual(request.url, ClaudeClient.officialURL)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "abc")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
    }

    func testFollowUpsKeepTheWholeConversation() throws {
        var conversation = Conversation(picture: Data([1]), mediaType: "image/png")
        conversation.record(Reply(parts: [.text("A dog.")]))
        XCTAssertFalse(conversation.isWaiting)
        conversation.ask("What colour?")
        let messages = try XCTUnwrap(try body(conversation)["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["user", "assistant", "user"])
        conversation.dropUnansweredQuestion()
        XCTAssertEqual(conversation.messages.count, 2)
    }

    func testThePictureIsKeptWhenTheFirstRequestFails() {
        var conversation = Conversation(picture: Data([1]), mediaType: "image/png")
        conversation.dropUnansweredQuestion()
        XCTAssertEqual(conversation.messages.count, 1)
        XCTAssertTrue(conversation.isWaiting)
    }

    func testStreamedWordsBecomeOneReply() throws {
        XCTAssertEqual(try read(events(["A dog ", "on grass."])).text, "A dog on grass.")
    }

    func testRefusalCutOffEmptyAndErrorsAreReported() {
        XCTAssertThrowsError(try read(events(["No"], stop: "refusal"))) { XCTAssertEqual($0 as? ClaudeError, .refused) }
        XCTAssertThrowsError(try read(events(["Half"], finished: false))) { XCTAssertEqual($0 as? ClaudeError, .cutOff) }
        XCTAssertThrowsError(try read(events([]))) { XCTAssertEqual($0 as? ClaudeError, .empty) }
        XCTAssertThrowsError(try read([#"data: {"type":"error","error":{"type":"overloaded_error","message":"x"}}"#])) {
            XCTAssertEqual($0 as? ClaudeError, .busy)
        }
    }

    func testAFallbackBlockIsSentBackWhereItWas() throws {
        var lines = events(["Hello"])
        lines.insert(#"data: {"type":"content_block_start","index":1,"content_block":{"type":"fallback","from":{"model":"a"},"to":{"model":"b"}}}"#, at: 3)
        let reply = try read(lines)
        XCTAssertEqual(reply.parts.count, 2)
        var conversation = Conversation(picture: Data(), mediaType: "image/png")
        conversation.record(reply)
        let messages = try XCTUnwrap(try body(conversation)["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages[1]["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["text", "fallback"])
    }

    func testStatusCodes() {
        XCTAssertEqual(ClaudeClient.error(status: 401, body: Data()), .badKey)
        XCTAssertEqual(ClaudeClient.error(status: 529, body: Data()), .busy)
        XCTAssertEqual(ClaudeClient.error(status: 400, body: Data(#"{"error":{"message":"image too large"}}"#.utf8)),
                       .server("image too large"))
    }
}
