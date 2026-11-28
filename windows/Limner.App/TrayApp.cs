using System;
using System.Drawing;
using System.Windows.Forms;
using Limner.Core;
using Microsoft.Win32;

namespace Limner.App;

/// <summary>The system tray app.</summary>
internal sealed class TrayApp : ApplicationContext
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    private readonly KeyStore _keys = new();
    private readonly LimnerWindows _windows;
    private readonly NotifyIcon _icon;
    private readonly HotKey _hotKey;
    private bool _hasDescribed;

    public TrayApp()
    {
        LimnerWindows? windows = null;
        var session = new Session(async (conversation, onText, cancellation) =>
        {
            var client = Client() ?? throw new ClaudeException(
                "No API key yet. Press Control K to add one, then Control T to try again.");
            return await client.SendAsync(conversation, onText, cancellation);
        }, message => windows?.Announce(message));
        _windows = windows = new LimnerWindows(session) { SetKey = () => SetKey() };

        var menu = new ContextMenuStrip();
        menu.Items.Add("&Describe focused item (Control+Shift+1)", null, (_, _) => Describe());
        menu.Items.Add("&Show last description", null, (_, _) => ShowLast());
        menu.Items.Add("Ask a &follow-up", null, (_, _) => _windows.ShowFollowUp());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Set Claude API &key...", null, (_, _) => SetKey());
        var startup = new ToolStripMenuItem("Start with &Windows") { Checked = StartsWithWindows() };
        startup.Click += (_, _) => startup.Checked = SetStartsWithWindows(!startup.Checked);
        menu.Items.Add(startup);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("E&xit", null, (_, _) => ExitThread());

        _icon = new NotifyIcon
        {
            Icon = SystemIcons.Information, Text = "Limner: Control+Shift+1", ContextMenuStrip = menu, Visible = true,
        };
        _icon.DoubleClick += (_, _) => ShowLast();

        _hotKey = new HotKey();
        _hotKey.Pressed += Describe;
        if (!_hotKey.IsRegistered) _windows.Fail("Another app is already using Control Shift 1.");
    }

    private void Describe()
    {
        // Read the item before showing anything, while the screen reader is still on it.
        try
        {
            var item = ItemReader.Current();
            _hasDescribed = true;
            _windows.Describe(item);
        }
        catch (ItemException error)
        {
            _windows.Fail(error.Message);
        }
    }

    private void ShowLast()
    {
        if (_hasDescribed) _windows.ShowDescription();
        else _windows.Fail("Nothing described yet. Move to an item and press Control Shift 1.");
    }

    /// <summary>The client to use, asking for a key the first time. Null if the user gives none.</summary>
    private ClaudeClient? Client()
    {
        // Only a server on this computer may stand in for Claude, for testing. It never sees the real key.
        var address = Environment.GetEnvironmentVariable("LIMNER_API_URL");
        if (Uri.TryCreate(address, UriKind.Absolute, out var url) && url.IsLoopback)
            return new ClaudeClient("test-key", address!);
        var key = _keys.Load() ?? SetKey();
        return key == null ? null : new ClaudeClient(key);
    }

    private string? SetKey()
    {
        var key = KeyForm.Ask();
        if (key == null) return null;
        var saved = _keys.Save(key);
        _windows.Announce(saved ? "API key saved." : "Failed. The key could not be saved.");
        return saved ? key : null;
    }

    private static bool StartsWithWindows()
    {
        using var run = Registry.CurrentUser.OpenSubKey(RunKey);
        return run?.GetValue("Limner") != null;
    }

    private static bool SetStartsWithWindows(bool start)
    {
        using var run = Registry.CurrentUser.CreateSubKey(RunKey);
        if (start) run.SetValue("Limner", $"\"{Application.ExecutablePath}\"");
        else run.DeleteValue("Limner", throwOnMissingValue: false);
        return start;
    }

    protected override void ExitThreadCore()
    {
        _hotKey.Dispose();
        _icon.Visible = false;
        _icon.Dispose();
        _windows.Dispose();
        base.ExitThreadCore();
    }
}
