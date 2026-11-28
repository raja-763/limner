namespace EazyDesc.Core;

public delegate Task<Reply> Send(Conversation conversation, Action<string> onText, CancellationToken cancellation);

public sealed record FollowUp(string Question, string Answer);

/// <summary>
/// What is being described and asked, shared by the two windows. Use it from one thread;
/// answers come back on that thread.
/// </summary>
public sealed class Session(Send send, Action<string> announce)
{
    private readonly List<FollowUp> _followUps = [];
    private Conversation? _conversation;
    private CancellationTokenSource? _request;

    public string Description { get; private set; } = "";
    public IReadOnlyList<FollowUp> FollowUps => _followUps;
    public string Status { get; private set; } = "";

    /// <summary>The question that did not get an answer, to put back in the box.</summary>
    public string? Unanswered { get; private set; }

    /// <summary>Raised after anything above changes.</summary>
    public event Action? Changed;

    /// <summary>The request in progress, for tests to wait on.</summary>
    public Task Pending { get; private set; } = Task.CompletedTask;

    public bool IsBusy => _request != null;
    public bool HasDescription => Description.Length > 0;
    public bool CanTryAgain => !IsBusy && _conversation is { Messages.Count: 1, IsWaiting: true };

    /// <summary>Starts over with a new item.</summary>
    public void Describe(byte[] picture, string mediaType, string spokenText = "")
    {
        Clear();
        _conversation = new Conversation(picture, mediaType, spokenText);
        Start("Processing the picture.", followUp: false);
    }

    /// <summary>Says why there is nothing to describe.</summary>
    public void Fail(string message)
    {
        Clear();
        Report($"Failed. {message}");
    }

    private void Clear()
    {
        Stop(quietly: true);
        _conversation = null;
        Description = "";
        _followUps.Clear();
        Unanswered = null;
    }

    /// <summary>Returns true if the question was sent.</summary>
    public bool Ask(string text)
    {
        var question = text.Trim();
        if (IsBusy) { Report("Still processing. Please wait."); return false; }
        if (!HasDescription || _conversation == null) { Report("There is no description to ask about yet."); return false; }
        if (question.Length == 0) { Report("Type a question first."); return false; }
        _conversation.Ask(question);
        _followUps.Add(new FollowUp(question, ""));
        Unanswered = null;
        Start("Processing your question.", followUp: true);
        return true;
    }

    public void TryAgain()
    {
        if (IsBusy) Report("Still processing. Please wait.");
        else if (!CanTryAgain) Report("There is nothing to try again.");
        else Start("Trying again.", followUp: false);
    }

    /// <summary>Gives up on the answer being waited for.</summary>
    public void Stop(bool quietly = false)
    {
        if (_request == null) return;
        var request = _request;
        _request = null;
        request.Cancel();
        TakeBackQuestion();
        if (!quietly) Report("Stopped.");
    }

    public void Report(string message)
    {
        Status = message;
        Changed?.Invoke();
        announce(message);
    }

    private void Start(string waiting, bool followUp)
    {
        var request = new CancellationTokenSource();
        _request = request;
        Report(waiting);
        Pending = RunAsync(_conversation!, request, followUp);
    }

    private async Task RunAsync(Conversation conversation, CancellationTokenSource request, bool followUp)
    {
        // A replaced request must not write into the windows.
        bool Current() => ReferenceEquals(_request, request);
        try
        {
            var reply = await send(conversation, piece => { if (Current()) Append(piece, followUp); }, request.Token);
            if (!Current()) return;
            _request = null;
            Finish(reply, followUp);
        }
        catch (Exception error)
        {
            if (!Current()) return;
            _request = null;
            TakeBackQuestion();
            Report($"Failed. {error.Message}");
        }
        finally
        {
            request.Dispose();
        }
    }

    private void Append(string piece, bool followUp)
    {
        if (followUp && _followUps.Count > 0)
            _followUps[^1] = _followUps[^1] with { Answer = _followUps[^1].Answer + piece };
        else
            Description += piece;
        Changed?.Invoke();
    }

    private void Finish(Reply reply, bool followUp)
    {
        _conversation?.Record(reply);
        if (followUp && _followUps.Count > 0) _followUps[^1] = _followUps[^1] with { Answer = reply.Text };
        else Description = reply.Text;
        var unclear = reply.Text.StartsWith("Couldn't make this out", StringComparison.Ordinal)
                      || reply.Text.StartsWith("Couldn’t make this out", StringComparison.Ordinal);
        Status = unclear ? "Couldn't recognize the picture." : followUp ? "Answer ready." : "Description ready.";
        Changed?.Invoke();
        announce(reply.Text);
    }

    /// <summary>Removes a question that got no answer, or half a description. The picture stays.</summary>
    private void TakeBackQuestion()
    {
        if (_conversation is { IsWaiting: true })
        {
            if (_conversation.Messages.Count == 1)
            {
                Description = "";
            }
            else
            {
                if (_followUps.Count > 0)
                {
                    Unanswered = _followUps[^1].Question;
                    _followUps.RemoveAt(_followUps.Count - 1);
                }
                _conversation.DropUnansweredQuestion();
            }
        }
        Changed?.Invoke();
    }
}
