using System;
using System.Drawing;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Forms;

namespace Limner.App;

/// <summary>Keeps the Claude API key, encrypted so only this Windows account can read it.</summary>
internal sealed class KeyStore(string? path = null)
{
    private readonly string _path = path ?? Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Limner", "key.bin");

    public string? Load()
    {
        try
        {
            var data = ProtectedData.Unprotect(File.ReadAllBytes(_path), null, DataProtectionScope.CurrentUser);
            return Encoding.UTF8.GetString(data);
        }
        catch (Exception error) when (error is IOException or CryptographicException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    public bool Save(string key)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
            File.WriteAllBytes(_path,
                ProtectedData.Protect(Encoding.UTF8.GetBytes(key), null, DataProtectionScope.CurrentUser));
            return true;
        }
        catch (Exception error) when (error is IOException or CryptographicException or UnauthorizedAccessException)
        {
            return false;
        }
    }
}

/// <summary>Asks for the key. Enter saves and Escape cancels.</summary>
internal sealed class KeyForm : Form
{
    private readonly TextBox _key = new() { UseSystemPasswordChar = true, AccessibleName = "Claude API key", Width = 420 };

    public KeyForm()
    {
        Text = "Limner: Claude API key";
        Font = SystemFonts.MessageBoxFont ?? Font;
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        TopMost = true;

        var help = new Label
        {
            Text = "Paste a key from console.anthropic.com, then press Enter. Each description sends the " +
                   "focused item to Anthropic and is billed to that key.",
            AutoSize = true, MaximumSize = new Size(420, 0),
        };
        var save = new Button { Text = "&Save", DialogResult = DialogResult.OK, AutoSize = true };
        var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, AutoSize = true };
        var buttons = new FlowLayoutPanel { AutoSize = true };
        buttons.Controls.AddRange([save, cancel]);
        var layout = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown, AutoSize = true, Padding = new Padding(12),
        };
        layout.Controls.AddRange([help, _key, buttons]);
        Controls.Add(layout);
        AcceptButton = save;
        CancelButton = cancel;
        Shown += (_, _) => { Activate(); _key.Focus(); };
    }

    /// <summary>The key typed, or null if the user cancelled.</summary>
    public static string? Ask()
    {
        using var form = new KeyForm();
        if (form.ShowDialog() != DialogResult.OK) return null;
        var key = form._key.Text.Trim();
        return key.Length == 0 ? null : key;
    }
}
