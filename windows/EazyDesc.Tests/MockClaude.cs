using System;
using System.Collections.Concurrent;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;

namespace EazyDesc.Tests;

/// <summary>Stands in for the Claude API on this computer and records what it was sent.</summary>
internal sealed class MockClaude : IDisposable
{
    public sealed record Request(string Path, string? Key, string? Beta, string? Version, JsonElement Body);

    private readonly HttpListener _listener = new();
    private readonly ConcurrentQueue<(int Status, string Body)> _answers = new();

    public ConcurrentQueue<Request> Requests { get; } = new();
    public string Url { get; }

    public MockClaude()
    {
        var probe = new TcpListener(IPAddress.Loopback, 0);
        probe.Start();
        var port = ((IPEndPoint)probe.LocalEndpoint).Port;
        probe.Stop();
        Url = $"http://localhost:{port}";
        _listener.Prefixes.Add(Url + "/");
        _listener.Start();
        _ = ServeAsync();
    }

    public void Answer(string text, string stop = "end_turn") => _answers.Enqueue((200, Stream(text, stop)));

    public void Refuse(int status, string type) => _answers.Enqueue(
        (status, JsonSerializer.Serialize(new { type = "error", error = new { type, message = "mock" } })));

    private static string Stream(string text, string stop)
    {
        var usage = new { input_tokens = 1, output_tokens = 1 };
        object[] events =
        [
            new
            {
                type = "message_start",
                message = new
                {
                    id = "msg_1", type = "message", role = "assistant", model = "claude-sonnet-5-5",
                    content = Array.Empty<object>(), stop_reason = (string?)null, stop_sequence = (string?)null, usage,
                },
            },
            new { type = "content_block_start", index = 0, content_block = new { type = "text", text = "" } },
            new { type = "content_block_delta", index = 0, delta = new { type = "text_delta", text } },
            new { type = "content_block_stop", index = 0 },
            new { type = "message_delta", delta = new { stop_reason = stop, stop_sequence = (string?)null }, usage },
            new { type = "message_stop" },
        ];
        return string.Concat(events.Select(item =>
        {
            var json = JsonSerializer.Serialize(item);
            var name = JsonDocument.Parse(json).RootElement.GetProperty("type").GetString();
            return $"event: {name}\ndata: {json}\n\n";
        }));
    }

    private async Task ServeAsync()
    {
        while (_listener.IsListening)
        {
            HttpListenerContext context;
            try { context = await _listener.GetContextAsync(); }
            catch (Exception) { return; }

            using var reader = new StreamReader(context.Request.InputStream, Encoding.UTF8);
            var body = JsonDocument.Parse(await reader.ReadToEndAsync()).RootElement.Clone();
            var headers = context.Request.Headers;
            Requests.Enqueue(new Request(context.Request.Url!.AbsolutePath, // The official library may send the key either way.
                headers["x-api-key"] ?? headers["Authorization"]?.Replace("Bearer ", ""),
                headers["anthropic-beta"], headers["anthropic-version"], body));

            if (!_answers.TryDequeue(out var answer)) answer = (500, "{}");
            context.Response.StatusCode = answer.Status;
            context.Response.ContentType = answer.Status == 200 ? "text/event-stream" : "application/json";
            var bytes = Encoding.UTF8.GetBytes(answer.Body);
            await context.Response.OutputStream.WriteAsync(bytes);
            context.Response.Close();
        }
    }

    public void Dispose() => _listener.Close();
}
