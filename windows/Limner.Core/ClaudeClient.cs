using System.Text;
using System.Text.Json;
using Anthropic;
using Anthropic.Exceptions;
using Anthropic.Models.Beta.Messages;

namespace Limner.Core;

/// <summary>Why there is no answer, in words that can be read out.</summary>
public sealed class ClaudeException(string message, Exception? inner = null) : Exception(message, inner)
{
    public const string BadKey = "Claude did not accept the API key. Press Control K to set it again.";
    public const string Busy = "Claude is busy. Wait a moment and try again.";
    public const string Refused = "Claude declined to describe this one.";
    public const string Empty = "Claude sent back no description.";
    public const string CutOff = "The answer stopped before it was finished. Try again.";
}

/// <summary>Sends a conversation to Claude and streams back the answer.</summary>
public sealed class ClaudeClient
{
    public const string OfficialUrl = "https://api.anthropic.com";

    private readonly AnthropicClient _client;

    public ClaudeClient(string key, string url = OfficialUrl)
    {
        // The address is always set here, so the key goes nowhere else.
        _client = new AnthropicClient
        {
            ApiKey = key,
            BaseUrl = url,
            Timeout = TimeSpan.FromSeconds(90),
            MaxRetries = 1,
        };
    }

    internal static MessageCreateParams Parameters(Conversation conversation) => new()
    {
        Model = Conversation.Model,
        MaxTokens = 8000,
        System = Conversation.Instructions,
        // Descriptions should start quickly, so no extended thinking.
        Thinking = new BetaThinkingConfigParam(JsonSerializer.SerializeToElement(new { type = "between_tools" })),
        OutputConfig = new BetaOutputConfig { Effort = Effort.Low },
        Betas = ["server-side-fallback-2026-07-01"],
        Fallbacks = new Default(),
        Messages = conversation.Messages.Select(ConvertMessage).ToList(),
    };

    private static BetaMessageParam ConvertMessage(Message message)
    {
        var content = message.Parts.Select(ConvertPart).ToList();
        if (message.FromUser) return new BetaUserMessageParam { Content = content };
        return new BetaAssistantMessageParam { Content = content };
    }

    private static BetaContentBlockParam ConvertPart(Part part) => part switch
    {
        TextPart text => new BetaTextBlockParam { Text = text.Text },
        PicturePart picture => new BetaImageBlockParam
        {
            Source = new BetaBase64ImageSource
            {
                Data = System.Convert.ToBase64String(picture.Data),
                MediaType = picture.MediaType == "image/jpeg" ? MediaType.ImageJpeg : MediaType.ImagePng,
            },
        },
        RawPart raw => new BetaContentBlockParam(raw.Json),
        _ => throw new InvalidOperationException("Unknown part"),
    };

    public async Task<Reply> SendAsync(Conversation conversation, Action<string> onText,
        CancellationToken cancellation = default)
    {
        var parts = new List<Part>();
        var text = new StringBuilder();
        var finished = false;
        var refused = false;

        void KeepText()
        {
            if (text.Length > 0) parts.Add(new TextPart(text.ToString()));
            text.Clear();
        }

        try
        {
            var events = _client.Beta.Messages.CreateStreaming(Parameters(conversation), cancellation);
            await foreach (var update in events.WithCancellation(cancellation))
            {
                if (update.TryPickContentBlockStart(out var start))
                {
                    KeepText();
                    // Marks where another model took over; it must be sent back where it was.
                    if (start.ContentBlock.TryPickBetaFallback(out _))
                        parts.Add(new RawPart(start.ContentBlock.Json.Clone()));
                }
                else if (update.TryPickContentBlockDelta(out var delta) && delta.Delta.TryPickText(out var piece))
                {
                    text.Append(piece.Text);
                    onText(piece.Text);
                }
                else if (update.TryPickDelta(out var end))
                {
                    if (end.Delta.StopReason?.Raw() == "refusal") refused = true;
                }
                else if (update.TryPickStop(out _))
                {
                    finished = true;
                }
            }
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception error)
        {
            throw Explain(error);
        }

        KeepText();
        if (refused) throw new ClaudeException(ClaudeException.Refused);
        if (!finished) throw new ClaudeException(ClaudeException.CutOff);
        var reply = new Reply(parts);
        if (reply.Text.Length == 0) throw new ClaudeException(ClaudeException.Empty);
        return reply;
    }

    private static ClaudeException Explain(Exception error)
    {
        var status = error is AnthropicApiException api ? (int)api.StatusCode : 0;
        var message = status switch
        {
            401 or 403 => ClaudeException.BadKey,
            429 or 529 => ClaudeException.Busy,
            _ when error.Message.Contains("overloaded_error") => ClaudeException.Busy,
            _ when status > 0 => $"Claude reported a problem: error {status}.",
            _ => $"Could not reach Claude. {error.Message}",
        };
        return new ClaudeException(message, error);
    }
}
