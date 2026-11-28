using System;
using System.Collections.Generic;
using System.IO;
using System.Windows.Forms;
using EazyDesc.App;
using Xunit;

namespace EazyDesc.Tests;

public class PreferencesTests
{
    [Fact]
    public void ShortcutNamesAndRules()
    {
        Assert.Equal("Control+Shift+1", KeyShortcut.Standard.Name);
        Assert.Null(KeyShortcut.Standard.Problem);
        Assert.NotNull(new KeyShortcut(Keys.Control | Keys.D).Problem);
        Assert.NotNull(new KeyShortcut(Keys.Control | Keys.Shift | Keys.Tab).Problem);
        Assert.NotNull(new KeyShortcut(Keys.Control | Keys.Alt | Keys.Shift | Keys.D).Warning);
    }

    [Fact]
    public void SettingsSavedUnderTheFirstNameAreKept()
    {
        var root = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString());
        Directory.CreateDirectory(Path.Combine(root, "Limner"));
        File.WriteAllText(Path.Combine(root, "Limner", "shortcut.txt"), "kept");
        var path = Settings.File("shortcut.txt", root);
        Assert.Equal(Path.Combine(root, "EazyDesc", "shortcut.txt"), path);
        Assert.Equal("kept", File.ReadAllText(path));
        Directory.Delete(root, true);
    }

    [Fact]
    public void TheShortcutIsRemembered()
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".txt");
        Assert.Equal(KeyShortcut.Standard, KeyShortcut.Load(path));
        var chosen = new KeyShortcut(Keys.Control | Keys.Shift | Keys.F9);
        chosen.Save(path);
        Assert.Equal(chosen, KeyShortcut.Load(path));
        File.Delete(path);
    }

    [Fact]
    public void TheKeyboardChangesEveryPreference() => Sta.Run(() =>
    {
        var shortcut = KeyShortcut.Standard;
        var spoken = new List<string>();
        var start = false;
        var keyAsked = 0;
        using var window = new PreferencesWindow(new PreferenceActions
        {
            Shortcut = () => shortcut,
            SetShortcut = chosen =>
            {
                if (chosen.Keys.HasFlag(Keys.Z)) return false;
                shortcut = chosen;
                return true;
            },
            PauseShortcut = _ => { },
            HasKey = () => false,
            SetKey = () => keyAsked++,
            StartsWithWindows = () => start,
            ToggleStartWithWindows = () => start = !start,
            Announce = spoken.Add,
        });
        window.Refresh();
        Assert.True(window.Box.Take(Keys.Control | Keys.Shift | Keys.D));
        Assert.Equal("Control+Shift+D", window.Box.Text);
        Assert.Equal("Shortcut is now Control+Shift+D.", spoken[^1]);
        Assert.True(window.Box.Take(Keys.Control | Keys.Shift | Keys.Z));
        Assert.Equal("Not changed. Another app already uses Control+Shift+Z.", spoken[^1]);
        Assert.False(window.Box.Take(Keys.Control | Keys.K));
        window.Form.Press(Keys.Control | Keys.D);
        Assert.Equal(KeyShortcut.Standard, shortcut);
        window.Form.Press(Keys.Control | Keys.K);
        window.Form.Press(Keys.Control | Keys.L);
        Assert.Equal(1, keyAsked);
        Assert.Contains("Start with Windows: on.", window.Text.Text);
    });
}
