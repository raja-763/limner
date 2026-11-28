using System;
using System.Drawing;
using System.Windows.Forms;
using EazyDesc.Core;
using Microsoft.Win32;

namespace EazyDesc.App;

/// <summary>The system tray app.</summary>
internal sealed class TrayApp : ApplicationContext
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    private readonly KeyStore _keys = new();
    private readonly EazyDescWindows _windows;
    private readonly NotifyIcon _icon;
    private readonly ToolStripItem _describeItem;
    private readonly PreferencesWindow _preferences;
    private KeyShortcut _shortcut = KeyShortcut.Load();
    private HotKey? _hotKey;
    private bool _hasDescribed;

    public TrayApp()
    {
        EazyDescWindows? windows = null;
        var session = new Session(async (conversation, onText, cancellation) =>
        {
            var client = Client() ?? throw new ClaudeException(
                "No API key yet. Press Control K to add one, then Control T to try again.");
            return await client.SendAsync(conversation, onText, cancellation);
        }, message => windows?.Announce(message));
        _windows = windows = new EazyDescWindows(session)
        {
            SetKey = () => SetKey(),
            OpenPreferences = () => _preferences!.Show(),
        };
        _preferences = new PreferencesWindow(new PreferenceActions
        {
            Shortcut = () => _shortcut,
            SetShortcut = Change,
            PauseShortcut = Pause,
            HasKey = () => _keys.Load() != null,
            SetKey = () => SetKey(),
            StartsWithWindows = StartsWithWindows,
            ToggleStartWithWindows = () => SetStartsWithWindows(!StartsWithWindows()),
            Announce = message => _windows.Announce(message, _preferences!.Form),
        });

        var menu = new ContextMenuStrip();
        _describeItem = menu.Items.Add("&Describe focused item", null, (_, _) => Describe());
        menu.Items.Add("&Show last description", null, (_, _) => ShowLast());
        menu.Items.Add("Ask a &follow-up", null, (_, _) => _windows.ShowFollowUp());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Set Claude API &key...", null, (_, _) => SetKey());
        menu.Items.Add("&Preferences...", null, (_, _) => _preferences.Show());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("E&xit", null, (_, _) => ExitThread());

        _icon = new NotifyIcon
        {
            Icon = SystemIcons.Information, Text = "EazyDesc", ContextMenuStrip = menu, Visible = true,
        };
        _icon.DoubleClick += (_, _) => ShowLast();

        if (!Register())
            _windows.Fail($"Another app is already using {_shortcut.Name}. Press Control Comma to choose another.");
    }

    private bool Register()
    {
        _hotKey?.Dispose();
        _hotKey = new HotKey(_shortcut);
        _hotKey.Pressed += Describe;
        _describeItem.Text = $"&Describe focused item ({_shortcut.Name})";
        _icon.Text = $"EazyDesc: {_shortcut.Name}";
        return _hotKey.IsRegistered;
    }

    private void Pause(bool paused)
    {
        if (paused)
        {
            _hotKey?.Dispose();
            _hotKey = null;
        }
        else if (_hotKey == null)
        {
            Register();
        }
    }

    /// <summary>Takes a new shortcut if no other app has it.</summary>
    private bool Change(KeyShortcut shortcut)
    {
        Pause(true);
        using (var trial = new HotKey(shortcut))
        {
            if (!trial.IsRegistered) return false;
        }
        _shortcut = shortcut;
        shortcut.Save();
        return true;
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
        else _windows.Fail($"Nothing described yet. Move to an item and press {_shortcut.Name}.");
    }

    /// <summary>The client to use, asking for a key the first time. Null if the user gives none.</summary>
    private ClaudeClient? Client()
    {
        // Only a server on this computer may stand in for Claude, for testing. It never sees the real key.
        var address = Environment.GetEnvironmentVariable("EAZYDESC_API_URL");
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
        return run?.GetValue("EazyDesc") != null;
    }

    private static bool SetStartsWithWindows(bool start)
    {
        using var run = Registry.CurrentUser.CreateSubKey(RunKey);
        if (start) run.SetValue("EazyDesc", $"\"{Application.ExecutablePath}\"");
        else run.DeleteValue("EazyDesc", throwOnMissingValue: false);
        return start;
    }

    protected override void ExitThreadCore()
    {
        _hotKey?.Dispose();
        _preferences.Dispose();
        _icon.Visible = false;
        _icon.Dispose();
        _windows.Dispose();
        base.ExitThreadCore();
    }
}
