using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Forms;

namespace Limner.App;

/// <summary>A picture ready to send.</summary>
internal sealed record ItemPicture(byte[] Data, string MediaType)
{
    /// <summary>Longer sides than this cost more without describing better.</summary>
    private const int LongestSide = 1568;
    private const int LargestPng = 3_500_000;

    public static ItemPicture From(Image image)
    {
        var scale = Math.Min(1.0, (double)LongestSide / Math.Max(image.Width, image.Height));
        using var smaller = new Bitmap(Math.Max(1, (int)(image.Width * scale)), Math.Max(1, (int)(image.Height * scale)));
        using (var graphics = Graphics.FromImage(smaller))
        {
            graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
            graphics.DrawImage(image, 0, 0, smaller.Width, smaller.Height);
        }
        var png = Encode(smaller, ImageFormat.Png);
        return png.Length <= LargestPng
            ? new ItemPicture(png, "image/png")
            : new ItemPicture(Encode(smaller, ImageFormat.Jpeg), "image/jpeg");
    }

    private static byte[] Encode(Image image, ImageFormat format)
    {
        using var stream = new MemoryStream();
        image.Save(stream, format);
        return stream.ToArray();
    }
}

internal sealed record FocusedItem(ItemPicture Picture, string SpokenText = "");

internal sealed class ItemException(string message) : Exception(message);

/// <summary>Gets the item that has the keyboard focus, or the copied picture.</summary>
internal static class ItemReader
{
    private const int SmallestSide = 8;

    public const string Nothing =
        "Nothing to describe. Move the focus to a message or picture, or copy a picture first.";

    /// <summary>Call on the user interface thread, before showing any window.</summary>
    public static FocusedItem Current() => Focused() ?? FromClipboard() ?? throw new ItemException(Nothing);

    private static FocusedItem? Focused()
    {
        // UI Automation must not be asked from the thread that draws windows.
        var lookup = Task.Run(() =>
        {
            var element = AutomationElement.FocusedElement;
            if (element == null) return ((Rectangle Area, string Name)?)null;
            var info = element.Current;
            // The desktop and taskbar are not messages.
            if (info.ClassName is "Progman" or "WorkerW" or "Shell_TrayWnd") return null;
            var bounds = info.BoundingRectangle;
            if (bounds.IsEmpty || double.IsInfinity(bounds.Width) || double.IsInfinity(bounds.Height)) return null;
            var area = Rectangle.FromLTRB((int)bounds.Left, (int)bounds.Top, (int)bounds.Right, (int)bounds.Bottom);
            return (area, info.Name ?? "");
        });
        try
        {
            if (!lookup.Wait(TimeSpan.FromSeconds(4)) || lookup.Result is not { } found) return null;
            var visible = Rectangle.Intersect(found.Area, SystemInformation.VirtualScreen);
            if (visible.Width < SmallestSide || visible.Height < SmallestSide) return null;
            using var screenshot = new Bitmap(visible.Width, visible.Height);
            using (var graphics = Graphics.FromImage(screenshot))
                graphics.CopyFromScreen(visible.Location, Point.Empty, visible.Size);
            return new FocusedItem(ItemPicture.From(screenshot), found.Name);
        }
        catch (Exception)
        {
            // The element may vanish while it is read; the copied picture is the fallback.
            return null;
        }
    }

    internal static FocusedItem? FromClipboard()
    {
        try
        {
            // A copied picture file comes first: its clipboard picture would only be an icon.
            if (Clipboard.ContainsFileDropList())
            {
                var file = Clipboard.GetFileDropList().Cast<string>().FirstOrDefault();
                if (file == null) return null;
                using var fromFile = Image.FromFile(file);
                return new FocusedItem(ItemPicture.From(fromFile));
            }
            using var image = Clipboard.GetImage();
            return image == null ? null : new FocusedItem(ItemPicture.From(image));
        }
        catch (Exception)
        {
            return null;
        }
    }
}
