using System;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows.Forms;
using EazyDesc.Core;

namespace EazyDesc.App;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);

        if (args.Length == 2 && args[0] == "--self-test") return SelfTest(args[1]);

        using var single = new Mutex(true, @"Local\EazyDesc.SingleInstance", out var first);
        if (!first) return 0;
        // Answers must arrive back on this thread, from the first request on.
        SynchronizationContext.SetSynchronizationContext(new WindowsFormsSynchronizationContext());
        Application.Run(new TrayApp());
        return 0;
    }

    /// <summary>Checks that the app can prepare a picture, load the library and register the shortcut.</summary>
    private static int SelfTest(string report)
    {
        string result;
        var passed = false;
        try
        {
            using var image = new Bitmap(32, 32);
            var picture = ItemPicture.From(image);
            _ = new ClaudeClient("unused");
            using var hotKey = new HotKey(KeyShortcut.Standard);
            result = $"picture: {picture.MediaType}, {picture.Data.Length} bytes\n" +
                     $"Control+Shift+1 registered: {(hotKey.IsRegistered ? "yes" : "no")}";
            passed = hotKey.IsRegistered && picture.Data.Length > 0;
        }
        catch (Exception error)
        {
            result = "self-test failed: " + error;
        }
        File.WriteAllText(report, result + "\n" + (passed ? "passed" : "failed") + "\n");
        return passed ? 0 : 1;
    }
}
