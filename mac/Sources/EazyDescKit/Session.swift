import Foundation
import EazyDescCore

/// What is being described and asked, shared by the two windows.
@MainActor
public final class Session {
    public typealias Send = (Conversation, @escaping @Sendable (String) -> Void) async throws -> Reply

    public struct FollowUp: Equatable {
        public var question: String
        public var answer: String
    }

    private(set) var description = ""
    private(set) var followUps: [FollowUp] = []
    private(set) var status = ""
    /// The question that did not get an answer, to put back in the box.
    private(set) var unanswered: String?

    /// Called after anything above changes.
    var onChange: () -> Void = {}

    private let send: Send
    /// The Mac's version of a web page's live region: the screen reader says it without moving.
    private let announce: (String) -> Void
    private var conversation: Conversation?
    private var task: Task<Void, Never>?
    /// Goes up with every request, so a replaced one cannot write into the windows.
    private var round = 0
    private var isBusy = false

    public init(send: @escaping Send, announce: @escaping (String) -> Void) {
        self.send = send
        self.announce = announce
    }

    var hasDescription: Bool { !description.isEmpty }
    var canTryAgain: Bool { !isBusy && conversation?.messages.count == 1 && conversation?.isWaiting == true }

    /// Starts over with a new item.
    func describe(_ item: FocusedItem) {
        stop(quietly: true)
        conversation = Conversation(picture: item.picture.data, mediaType: item.picture.mediaType,
                                    spokenText: item.spokenText)
        description = ""
        followUps = []
        unanswered = nil
        request(waiting: "Processing the picture.", question: nil)
    }

    /// Says why there is nothing to describe.
    func fail(_ message: String) {
        stop(quietly: true)
        conversation = nil
        description = ""
        followUps = []
        unanswered = nil
        report("Failed. \(message)")
    }

    /// Returns true if the question was sent.
    @discardableResult
    func ask(_ text: String) -> Bool {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isBusy { report("Still processing. Please wait."); return false }
        guard hasDescription, conversation != nil else { report("There is no description to ask about yet."); return false }
        guard !question.isEmpty else { report("Type a question first."); return false }
        conversation?.ask(question)
        followUps.append(FollowUp(question: question, answer: ""))
        unanswered = nil
        request(waiting: "Processing your question.", question: question)
        return true
    }

    func tryAgain() {
        if isBusy { return report("Still processing. Please wait.") }
        guard canTryAgain else { return report("There is nothing to try again.") }
        request(waiting: "Trying again.", question: nil)
    }

    /// Gives up on the answer being waited for.
    func stop(quietly: Bool = false) {
        guard isBusy else { return }
        round += 1
        task?.cancel()
        task = nil
        isBusy = false
        takeBackQuestion()
        if !quietly { report("Stopped.") }
    }

    func report(_ message: String) {
        status = message
        onChange()
        announce(message)
    }

    /// For tests: waits until the request in progress is over.
    func settle() async { await task?.value }

    private func request(waiting: String, question: String?) {
        guard let sent = conversation else { return }
        round += 1
        let this = round
        isBusy = true
        report(waiting)

        task = Task { [weak self, send] in
            let words = AsyncStream<String>.makeStream()
            let writer = Task { @MainActor [weak self] in
                for await piece in words.stream {
                    guard let self, self.round == this else { continue }
                    self.append(piece, toFollowUp: question != nil)
                }
            }
            let outcome: Result<Reply, Error>
            do {
                outcome = .success(try await send(sent) { words.continuation.yield($0) })
            } catch {
                outcome = .failure(error)
            }
            words.continuation.finish()
            await writer.value
            guard let self, self.round == this else { return }
            self.isBusy = false
            switch outcome {
            case .success(let reply): self.finish(reply, wasFollowUp: question != nil)
            case .failure(let error): self.recover(from: error)
            }
        }
    }

    private func append(_ piece: String, toFollowUp: Bool) {
        if toFollowUp, !followUps.isEmpty {
            followUps[followUps.count - 1].answer += piece
        } else {
            description += piece
        }
        onChange()
    }

    private func finish(_ reply: Reply, wasFollowUp: Bool) {
        conversation?.record(reply)
        if wasFollowUp, !followUps.isEmpty {
            followUps[followUps.count - 1].answer = reply.text
        } else {
            description = reply.text
        }
        let unclear = ["Couldn't make this out", "Couldn’t make this out"].contains { reply.text.hasPrefix($0) }
        status = unclear ? "Couldn't recognize the picture." : (wasFollowUp ? "Answer ready." : "Description ready.")
        onChange()
        announce(reply.text)
    }

    private func recover(from error: Error) {
        takeBackQuestion()
        report("Failed. \(error.localizedDescription)")
    }

    /// Removes a question that got no answer, or half a description. The picture stays.
    private func takeBackQuestion() {
        if conversation?.messages.count == 1 {
            if conversation?.isWaiting == true { description = "" }
        } else if conversation?.isWaiting == true {
            unanswered = followUps.popLast()?.question
            conversation?.dropUnansweredQuestion()
        }
        onChange()
    }
}
