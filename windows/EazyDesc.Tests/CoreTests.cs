using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;
using EazyDesc.Core;
using Xunit;

namespace EazyDesc.Tests;

public class ClaudeClientTests
{
    private static Conversation Picture() => new([1, 2, 3], "image/png", " Photo from Sam ");

    [Fact]
    public async Task SendsThePictureAndStreamsTheAnswer()
    {
        using var mock = new MockClaude();
        mock.Answer("A dog on grass.");
        var words = new List<string>();
        var reply = await new ClaudeClient("test-key", mock.Url).SendAsync(Picture(), words.Add);

        Assert.Equal("A dog on grass.", reply.Text);
        Assert.Equal("A dog on grass.", string.Concat(words));
        Assert.True(mock.Requests.TryDequeue(out var sent));
        Assert.Equal("/v1/messages", sent!.Path);
        Assert.Equal("test-key", sent.Key);
        Assert.Contains("server-side-fallback-2026-07-01", sent.Beta);
        Assert.NotNull(sent.Version);
        var body = sent.Body;
        Assert.Equal("claude-sonnet-5-5", body.GetProperty("model").GetString());
        Assert.True(body.GetProperty("stream").GetBoolean());
        Assert.Equal("default", body.GetProperty("fallbacks").GetString());
        Assert.Equal("between_tools", body.GetProperty("thinking").GetProperty("type").GetString());
        Assert.Equal("low", body.GetProperty("output_config").GetProperty("effort").GetString());
        var content = body.GetProperty("messages")[0].GetProperty("content");
        Assert.Equal("AQID", content[0].GetProperty("source").GetProperty("data").GetString());
        Assert.Equal("image/png", content[0].GetProperty("source").GetProperty("media_type").GetString());
        Assert.EndsWith("as: Photo from Sam", content[1].GetProperty("text").GetString());
    }

    [Fact]
    public async Task FollowUpsSendTheWholeConversation()
    {
        using var mock = new MockClaude();
        mock.Answer("A dog.");
        mock.Answer("Brown.");
        var client = new ClaudeClient("test-key", mock.Url);
        var conversation = Picture();
        conversation.Record(await client.SendAsync(conversation, _ => { }));
        conversation.Ask("What colour?");
        Assert.Equal("Brown.", (await client.SendAsync(conversation, _ => { })).Text);

        var messages = mock.Requests.Last().Body.GetProperty("messages").EnumerateArray().ToList();
        Assert.Equal(new[] { "user", "assistant", "user" }, messages.Select(m => m.GetProperty("role").GetString()));
        Assert.Equal("A dog.", messages[1].GetProperty("content")[0].GetProperty("text").GetString());
    }

    [Theory]
    [InlineData(401, "authentication_error", ClaudeException.BadKey)]
    [InlineData(529, "overloaded_error", ClaudeException.Busy)]
    [InlineData(429, "rate_limit_error", ClaudeException.Busy)]
    public async Task ProblemsAreExplained(int status, string type, string expected)
    {
        using var mock = new MockClaude();
        mock.Refuse(status, type);
        mock.Refuse(status, type); // The library tries once more by itself.
        var error = await Assert.ThrowsAsync<ClaudeException>(
            () => new ClaudeClient("test-key", mock.Url).SendAsync(Picture(), _ => { }));
        Assert.Equal(expected, error.Message);
    }

    [Fact]
    public async Task ARefusalIsReported()
    {
        using var mock = new MockClaude();
        mock.Answer("No.", "refusal");
        var error = await Assert.ThrowsAsync<ClaudeException>(
            () => new ClaudeClient("test-key", mock.Url).SendAsync(Picture(), _ => { }));
        Assert.Equal(ClaudeException.Refused, error.Message);
    }
}

public class SessionTests
{
    private static (Session Session, List<string> Spoken, Queue<string?> Answers) Make()
    {
        var spoken = new List<string>();
        var answers = new Queue<string?>(); // null means Claude is busy.
        var session = new Session((_, onText, _) =>
        {
            var next = answers.Dequeue() ?? throw new ClaudeException(ClaudeException.Busy);
            onText(next);
            return Task.FromResult(new Reply([new TextPart(next)]));
        }, spoken.Add);
        return (session, spoken, answers);
    }

    [Fact]
    public void SaysProcessingThenTheAnswer()
    {
        var (session, spoken, answers) = Make();
        answers.Enqueue("A dog.");
        answers.Enqueue("Brown.");
        session.Describe([1], "image/png");
        Assert.True(session.Ask("What colour?"));
        Assert.Equal(new[] { "Processing the picture.", "A dog.", "Processing your question.", "Brown." }, spoken);
        Assert.Equal("A dog.", session.Description);
        Assert.Equal(new[] { new FollowUp("What colour?", "Brown.") }, session.FollowUps);
    }

    [Fact]
    public void FailuresAreSaidAndCanBeTriedAgain()
    {
        var (session, spoken, answers) = Make();
        answers.Enqueue(null);
        answers.Enqueue("A cat.");
        answers.Enqueue(null);
        session.Describe([1], "image/png");
        Assert.Equal("Failed. " + ClaudeException.Busy, spoken[^1]);
        Assert.False(session.Ask("What?"));
        session.TryAgain();
        Assert.Equal("A cat.", session.Description);
        session.Ask("How many?");
        Assert.Empty(session.FollowUps);
        Assert.Equal("How many?", session.Unanswered);
    }

    [Fact]
    public void SaysWhenThePictureCannotBeRecognised()
    {
        var (session, _, answers) = Make();
        answers.Enqueue("Couldn't make this out: it is blank.");
        session.Describe([1], "image/png");
        Assert.Equal("Couldn't recognize the picture.", session.Status);
    }
}
