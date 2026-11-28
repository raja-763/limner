using System;
using System.Collections.Generic;
using System.IO;
using System.Windows.Forms;

namespace Limner.App;

/// <summary>The system-wide shortcut that describes an item. The user can choose it.</summary>
internal readonly record struct KeyShortcut(Keys Keys)
{
    public static KeyShortcut Standard => new(Keys.Control | Keys.Shift | Keys.D1);

    private Keys Key => Keys & Keys.KeyCode;

    private string? KeyName => Key switch
    {
        >= Keys.A and <= Keys.Z => Key.ToString(),
        >= Keys.D0 and <= Keys.D9 => ((int)(Key - Keys.D0)).ToString(),
        >= Keys.F1 and <= Keys.F12 => Key.ToString(),
        _ => null,
    };

    public string Name
    {
        get
        {
            var parts = new List<string>();
            if (Keys.HasFlag(Keys.Control)) parts.Add("Control");
            if (Keys.HasFlag(Keys.Alt)) parts.Add("Alt");
            if (Keys.HasFlag(Keys.Shift)) parts.Add("Shift");
            parts.Add(KeyName ?? Key.ToString());
            return string.Join("+", parts);
        }
    }

    /// <summary>Why this cannot be the shortcut, or null if it can.</summary>
    public string? Problem =>
        KeyName == null ? "Use a letter, a number or a function key."
        : !Keys.HasFlag(Keys.Control) || !Keys.HasFlag(Keys.Shift)
            ? "Include Control and Shift, so screen readers and other apps keep their own shortcuts."
        : null;

    /// <summary>Allowed, but worth knowing.</summary>
    public string? Warning => Keys.HasFlag(Keys.Alt)
        ? "NVDA and JAWS use Control with Alt for some commands, so check that it does not clash." : null;

    private static string DefaultPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Limner", "shortcut.txt");

    public static KeyShortcut Load(string? path = null)
    {
        try
        {
            if (int.TryParse(File.ReadAllText(path ?? DefaultPath), out var value))
            {
                var saved = new KeyShortcut((Keys)value);
                if (saved.Problem == null) return saved;
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
        }
        return Standard;
    }

    public void Save(string? path = null)
    {
        try
        {
            var file = path ?? DefaultPath;
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            File.WriteAllText(file, ((int)Keys).ToString());
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
        }
    }
}
