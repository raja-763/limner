using System;
using System.Drawing;
using System.Windows.Forms;

namespace EazyDesc.App;

/// <summary>What the preferences window shows and changes.</summary>
internal sealed record PreferenceActions
{
    public required Func<KeyShortcut> Shortcut { get; init; }
    /// <summary>Returns false if another app already uses the shortcut.</summary>
    public required Func<KeyShortcut, bool> SetShortcut { get; init; }
    /// <summary>Stops the shortcut while a new one is being typed.</summary>
    public required Action<bool> PauseShortcut { get; init; }
    public required Func<bool> HasKey { get; init; }
    public required Action SetKey { get; init; }
    public required Func<bool> StartsWithWindows { get; init; }
    public required Action ToggleStartWithWindows { get; init; }
    public required Action<string> Announce { get; init; }
}

/// <summary>Reads the keys typed while it has the focus. Tab and Escape still work.</summary>
internal sealed class ShortcutBox : TextBox
{
    public event Action<KeyShortcut>? Typed;

    public ShortcutBox()
    {
        ReadOnly = true;
        BackColor = SystemColors.Window;
        AccessibleName = "Shortcut. Type new keys to change it";
    }

    public bool Take(Keys keys)
    {
        var key = keys & Keys.KeyCode;
        if (key is Keys.ControlKey or Keys.ShiftKey or Keys.Menu) return false;
        // Control alone with a key stays with the window; two modifiers mean a new shortcut.
        var count = (keys.HasFlag(Keys.Control) ? 1 : 0) + (keys.HasFlag(Keys.Shift) ? 1 : 0)
                    + (keys.HasFlag(Keys.Alt) ? 1 : 0);
        if (count < 2) return false;
        Typed?.Invoke(new KeyShortcut(keys));
        return true;
    }

    protected override bool ProcessCmdKey(ref Message message, Keys keys) =>
        Take(keys) || base.ProcessCmdKey(ref message, keys);
}

internal sealed class PreferencesWindow : IDisposable
{
    private readonly PreferenceActions _actions;
    private string _message = "";

    public KeyboardForm Form { get; }
    public ShortcutBox Box { get; } = new();
    public TextBox Text { get; } = new()
    {
        Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, AccessibleName = "Preferences",
        BackColor = SystemColors.Window,
    };

    public PreferencesWindow(PreferenceActions actions)
    {
        _actions = actions;
        Form = new KeyboardForm("EazyDesc Preferences",
            "Tab moves between the settings text and the shortcut box. Escape closes.", Text, Box);
        Box.Typed += Choose;
        Form.Shortcuts[Keys.Control | Keys.D] = () => Choose(KeyShortcut.Standard);
        Form.Shortcuts[Keys.Control | Keys.K] = () => { _actions.SetKey(); Refresh(); };
        Form.Shortcuts[Keys.Control | Keys.L] = ToggleStart;
        Form.Shortcuts[Keys.Control | Keys.W] = Form.Close;
        Form.Shortcuts[Keys.Escape] = Form.Close;
        Form.Activated += (_, _) => { _actions.PauseShortcut(true); Refresh(); };
        Form.Deactivate += (_, _) => _actions.PauseShortcut(false);
        Form.Dismissed += () => _actions.PauseShortcut(false);
    }

    public void Show()
    {
        _message = "";
        Refresh();
        Form.Show();
        Form.Activate();
        Native.SetForegroundWindow(Form.Handle);
        Text.Focus();
        Text.Select(0, 0);
    }

    public void Choose(KeyShortcut shortcut)
    {
        if (shortcut.Problem is { } problem) Say($"Not changed. {problem}");
        else if (_actions.SetShortcut(shortcut)) Say($"Shortcut is now {shortcut.Name}. {shortcut.Warning}".Trim());
        else Say($"Not changed. Another app already uses {shortcut.Name}.");
    }

    private void ToggleStart()
    {
        _actions.ToggleStartWithWindows();
        Say($"Start with Windows is {(_actions.StartsWithWindows() ? "on" : "off")}.");
    }

    private void Say(string words)
    {
        _message = words;
        Refresh();
        _actions.Announce(words);
    }

    public void Refresh()
    {
        var shortcut = _actions.Shortcut();
        Box.Text = shortcut.Name;
        Form.Status.Text = _message;
        var text = string.Join("\r\n",
            $"Shortcut to describe an item: {shortcut.Name}.",
            "To change it, press Tab to reach the shortcut box and type the new keys.",
            $"Control D goes back to {KeyShortcut.Standard.Name}.",
            "",
            $"Control K. Claude API key: {(_actions.HasKey() ? "saved" : "not set")}.",
            $"Control L. Start with Windows: {(_actions.StartsWithWindows() ? "on" : "off")}.",
            "",
            "Permissions: Windows needs none for EazyDesc.",
            "Apps that run as administrator may not let EazyDesc read their items.");
        if (Text.Text != text) Text.Text = text;
    }

    public void Dispose() => Form.Dispose();
}
