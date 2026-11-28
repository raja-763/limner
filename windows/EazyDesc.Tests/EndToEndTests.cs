using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using EazyDesc.App;
using Xunit;

namespace EazyDesc.Tests;

/// <summary>
/// Runs the real EazyDesc.exe against a window in another process (this one), pressing real keys,
/// with a stand-in for Claude. Needs an interactive desktop.
/// </summary>
public class EndToEndTests
{
    private const ushort Shift = 0x10, Control = 0x11, Return = 0x0D, Escape = 0x1B, F24 = 0x87;

    [Theory]
    [InlineData(false)]
    [InlineData(true)] // A black sheet over the screen, as a screen curtain puts there.
    public void DescribesTheFocusedItemThenAnswersAFollowUpByKeyboard(bool curtain)
    {
        using var mock = new MockClaude();
        mock.Answer("A red square.");
        mock.Answer("It is red.");
        using var scene = new Scene(mock.Url);
        scene.Focus();
        if (curtain)
        {
            scene.DrawCurtain();
            scene.Focus();
        }

        Keyboard.Press(Control, Shift, '1');
        var description = scene.WaitForWindow("EazyDesc Description");
        WaitForValue(description, "Description", "A red square.");

        Assert.True(mock.Requests.TryDequeue(out var first));
        var content = first!.Body.GetProperty("messages")[0].GetProperty("content");
        var picture = Convert.FromBase64String(content[0].GetProperty("source").GetProperty("data").GetString()!);
        using (var image = new Bitmap(new MemoryStream(picture)))
        {
            // Only the focused item was sent, and it is the red one.
            Assert.InRange(image.Width, 100, 400);
            var middle = image.GetPixel(image.Width / 2, image.Height / 4);
            Assert.True(middle.R > 200 && middle.G < 60 && middle.B < 60, $"colour {middle}, size {image.Size}");
        }
        Assert.Contains("Red picture", content[1].GetProperty("text").GetString());

        Thread.Sleep(500);
        Keyboard.Press(Control, 'R');
        var followUp = scene.WaitForWindow("EazyDesc Follow-up");
        Thread.Sleep(500);
        foreach (var letter in "WHY") Keyboard.Press(letter);
        Keyboard.Press(Return);
        WaitForValue(followUp, "Questions and answers", "It is red.");
        Assert.True(mock.Requests.TryDequeue(out var second));
        Assert.Equal(3, second!.Body.GetProperty("messages").GetArrayLength());

        Keyboard.Press(Escape);
        scene.WaitForWindow("EazyDesc Description");
        Thread.Sleep(500);
        Keyboard.Press(Escape);
        scene.WaitForWindow("EazyDesc test mail");
    }

    [Fact]
    public void ACoveredWindowIsStillPictured()
    {
        using var scene = new Scene(startEazyDesc: false);
        scene.Focus();
        scene.DrawCurtain();
        scene.Focus();
        var bounds = AutomationElement.FocusedElement.Current.BoundingRectangle;
        var (x, y) = ((int)(bounds.X + bounds.Width / 2), (int)(bounds.Y + bounds.Height / 4));

        // The curtain really hides the item from a picture of the screen.
        using var screen = new Bitmap(1, 1);
        using (var graphics = Graphics.FromImage(screen))
            graphics.CopyFromScreen(x, y, 0, 0, screen.Size);
        Assert.Equal(Color.Black.ToArgb(), screen.GetPixel(0, 0).ToArgb());

        FocusedItem? item = null;
        Sta.Run(() => item = ItemReader.Current());
        Assert.Equal("Red picture", item!.SpokenText);
        using var picture = new Bitmap(new MemoryStream(item.Picture.Data));
        var middle = picture.GetPixel(picture.Width / 2, picture.Height / 4);
        Assert.True(middle.R > 200 && middle.G < 60, $"colour {middle}, size {picture.Size}");
    }

    private static void WaitForValue(AutomationElement window, string name, string expected)
    {
        var seen = "";
        for (var attempt = 0; attempt < 100; attempt++)
        {
            var box = window.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.NameProperty, name));
            if (box != null && box.TryGetCurrentPattern(ValuePattern.Pattern, out var value))
                seen = ((ValuePattern)value).Current.Value;
            else if (box != null && box.TryGetCurrentPattern(TextPattern.Pattern, out var text))
                seen = ((TextPattern)text).DocumentRange.GetText(-1);
            if (seen.Contains(expected)) return;
            Thread.Sleep(200);
        }
        var words = window.FindAll(TreeScope.Descendants, Condition.TrueCondition)
            .Cast<AutomationElement>().Select(item => item.Current.Name);
        Assert.Fail($"'{name}' never said '{expected}'. It said '{seen}'. Window: {string.Join(" | ", words)}");
    }

    /// <summary>A window like a mail message, with one focused item that is a red picture.</summary>
    private sealed class Scene : IDisposable
    {
        private readonly Thread _thread;
        private readonly Process? _eazydesc;
        public IntPtr FormHandle => (IntPtr)_form.Invoke(() => _form.Handle);
        public IntPtr CurtainHandle => (IntPtr)_form.Invoke(() => _curtain!.Handle);
        private Form _form = null!;
        private Button _item = null!;
        private Form? _curtain;

        public Scene(string url = "", bool startEazyDesc = true)
        {
            var ready = new ManualResetEventSlim();
            _thread = new Thread(() =>
            {
                _item = new Button
                {
                    AccessibleName = "Red picture", BackColor = Color.Red, FlatStyle = FlatStyle.Flat,
                    Left = 60, Top = 60, Width = 200, Height = 120,
                };
                _form = new Form { Text = "EazyDesc test mail", Width = 500, Height = 320, StartPosition = FormStartPosition.CenterScreen };
                _form.Controls.Add(_item);
                _form.Shown += (_, _) => ready.Set();
                Application.Run(_form);
            });
            _thread.SetApartmentState(ApartmentState.STA);
            _thread.Start();
            Assert.True(ready.Wait(10_000), "test window did not open");

            if (!startEazyDesc) return;
            var start = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "EazyDesc.exe")) { UseShellExecute = false };
            start.Environment["EAZYDESC_API_URL"] = url;
            _eazydesc = Process.Start(start)!;
            Thread.Sleep(4000);
        }

        public void Focus()
        {
            for (var attempt = 0; attempt < 20; attempt++)
            {
                _form.Invoke(() =>
                {
                    // Sending a key lets this process take the foreground. F24 does nothing.
                    Keyboard.Press(F24);
                    Native.SetForegroundWindow(_form.Handle);
                    _form.Activate();
                    _item.Focus();
                });
                Thread.Sleep(200);
                if (Native.GetForegroundWindow() == (IntPtr)_form.Invoke(() => _form.Handle)) return;
            }
            Assert.Fail("The test window could not be brought to the front");
        }

        /// <summary>Covers every screen in black without taking the focus or the mouse.</summary>
        public void DrawCurtain()
        {
            _form.Invoke(() =>
            {
                _curtain = new Curtain { Bounds = SystemInformation.VirtualScreen };
                _curtain.Show();
            });
            Thread.Sleep(500);
        }

        public AutomationElement WaitForWindow(string title)
        {
            var timer = Stopwatch.StartNew();
            var front = "";
            while (timer.Elapsed < TimeSpan.FromSeconds(30))
            {
                var window = Native.GetForegroundWindow();
                if (window != IntPtr.Zero)
                {
                    var element = AutomationElement.FromHandle(window);
                    front = element.Current.Name;
                    if (front == title) return element;
                }
                Thread.Sleep(200);
            }
            Assert.Fail($"No window '{title}' in front; '{front}' was. EazyDesc exited: {_eazydesc?.HasExited}");
            return null!;
        }

        public void Dispose()
        {
            try { _eazydesc?.Kill(); _eazydesc?.WaitForExit(5000); }
            catch (InvalidOperationException) { }
            _form.Invoke(() => _curtain?.Close());
            _form.Invoke(_form.Close);
            _thread.Join(5000);
        }
    }
}

internal sealed class Curtain : Form
{
    public Curtain()
    {
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.Manual;
        BackColor = Color.Black;
        ShowInTaskbar = false;
    }

    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            const int topMost = 0x8, layered = 0x80000, transparent = 0x20, noActivate = 0x08000000, toolWindow = 0x80;
            var settings = base.CreateParams;
            settings.ExStyle |= topMost | layered | transparent | noActivate | toolWindow;
            return settings;
        }
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        // A layered window shows nothing until its opacity is set.
        SetLayeredWindowAttributes(Handle, 0, 255, 0x2);
    }

    [DllImport("user32.dll")]
    private static extern bool SetLayeredWindowAttributes(IntPtr window, uint key, byte alpha, uint flags);
}

/// <summary>Presses real keys.</summary>
internal static class Keyboard
{
    [DllImport("user32.dll")] private static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);

    /// <summary>Presses the keys in order and releases them in reverse order.</summary>
    public static void Press(params int[] keys)
    {
        foreach (var key in keys) keybd_event((byte)key, 0, 0, IntPtr.Zero);
        foreach (var key in keys.Reverse()) keybd_event((byte)key, 0, 2, IntPtr.Zero);
        Thread.Sleep(60);
    }
}
