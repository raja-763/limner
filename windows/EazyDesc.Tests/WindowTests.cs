using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.ExceptionServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using EazyDesc.App;
using EazyDesc.Core;
using Xunit;

namespace EazyDesc.Tests;

internal static class Sta
{
    /// <summary>Windows Forms and the clipboard need a single-threaded apartment.</summary>
    public static void Run(Action action)
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try { action(); }
            catch (Exception error) { failure = error; }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        Assert.True(thread.Join(TimeSpan.FromSeconds(60)), "timed out");
        if (failure != null) ExceptionDispatchInfo.Capture(failure).Throw();
    }
}

public class WindowTests
{
    private static EazyDescWindows Make(Queue<string> answers, List<string> spoken)
    {
        var session = new Session((_, onText, _) =>
        {
            var next = answers.Dequeue();
            onText(next);
            return Task.FromResult(new Reply([new TextPart(next)]));
        }, spoken.Add);
        return new EazyDescWindows(session);
    }

    private static FocusedItem Item() => new(new ItemPicture([1], "image/png"));

    [Fact]
    public void TheKeyboardDoesEverything() => Sta.Run(() =>
    {
        var spoken = new List<string>();
        using var windows = Make(new Queue<string>(["A dog.\nOn grass.", "Brown."]), spoken);
        var copied = "";
        windows.Copy = text => copied = text;
        windows.Describe(Item());
        Assert.Equal("A dog.\r\nOn grass.", windows.DescriptionText.Text);
        Assert.False(windows.FollowUpForm.Visible);

        Assert.True(windows.DescriptionForm.Press(Keys.Control | Keys.R));
        Assert.True(windows.FollowUpForm.Visible);
        windows.Question.Text = "What colour?";
        Assert.True(windows.FollowUpForm.Press(Keys.Enter));
        Assert.Equal("", windows.Question.Text);
        Assert.Equal("You asked: What colour?\r\nBrown.", windows.Answers.Text);

        windows.FollowUpForm.Press(Keys.Control | Keys.Shift | Keys.C);
        Assert.Equal(windows.Answers.Text, copied);
        windows.DescriptionForm.Press(Keys.Control | Keys.Shift | Keys.C);
        Assert.Equal("A dog.\r\nOn grass.", copied);
        windows.FollowUpForm.Press(Keys.Escape);
        Assert.False(windows.FollowUpForm.Visible);
        Assert.True(windows.DescriptionForm.Visible);
        windows.DescriptionForm.Press(Keys.Escape);
        Assert.False(windows.DescriptionForm.Visible);
    });

    [Fact]
    public void ShortcutsStayClearOfScreenReaders() => Sta.Run(() =>
    {
        using var windows = Make(new Queue<string>(), []);
        foreach (var keys in windows.DescriptionForm.Shortcuts.Keys.Concat(windows.FollowUpForm.Shortcuts.Keys))
        {
            // NVDA and JAWS use Insert and Caps Lock; Control with Alt reads tables.
            Assert.False(keys.HasFlag(Keys.Alt), keys.ToString());
            var key = keys & Keys.KeyCode;
            Assert.False(key is Keys.Insert or Keys.CapsLock, keys.ToString());
            Assert.True(keys.HasFlag(Keys.Control) || key is Keys.Escape or Keys.Enter, keys.ToString());
        }
    });

    [Fact]
    public void AFailureCanBeReadInTheWindow() => Sta.Run(() =>
    {
        using var windows = Make(new Queue<string>(), []);
        windows.Fail("Nothing to describe.");
        Assert.Equal("Failed. Nothing to describe.", windows.DescriptionText.Text);
    });

    [Fact]
    public void TextAreasHaveNames() => Sta.Run(() =>
    {
        using var windows = Make(new Queue<string>(), []);
        Assert.Equal("Description", windows.DescriptionText.AccessibleName);
        Assert.Equal("Questions and answers", windows.Answers.AccessibleName);
        Assert.Equal("Follow-up question", windows.Question.AccessibleName);
    });

    [Fact]
    public void LargePicturesAreShrunk() => Sta.Run(() =>
    {
        using var image = new Bitmap(4000, 1000);
        var picture = ItemPicture.From(image);
        using var back = Image.FromStream(new MemoryStream(picture.Data));
        Assert.Equal(1568, back.Width);
    });

    [Fact]
    public void ABlackPictureIsRecognised() => Sta.Run(() =>
    {
        using var picture = new Bitmap(600, 320);
        using var graphics = Graphics.FromImage(picture);
        graphics.Clear(Color.Black);
        Assert.True(ItemReader.IsBlack(picture));
        graphics.FillRectangle(Brushes.White, 200, 100, 120, 40);
        Assert.False(ItemReader.IsBlack(picture));
    });

    [Fact]
    public void ACopiedPictureCanBeUsed() => Sta.Run(() =>
    {
        Clipboard.Clear();
        Assert.Null(ItemReader.FromClipboard());
        using var image = new Bitmap(20, 20);
        Clipboard.SetImage(image);
        Assert.Equal("image/png", ItemReader.FromClipboard()?.Picture.MediaType);
        Clipboard.Clear();
    });

    [Fact]
    public void TheKeyIsStoredEncrypted() => Sta.Run(() =>
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".bin");
        var store = new KeyStore(path);
        Assert.Null(store.Load());
        Assert.True(store.Save("not-a-real-key"));
        Assert.Equal("not-a-real-key", store.Load());
        Assert.DoesNotContain("not-a-real-key", File.ReadAllText(path));
        File.Delete(path);
    });
}
