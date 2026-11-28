using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Forms;

namespace EazyDesc.App;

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

    public const string Blank = "The picture of that item came out black, so it was not sent.";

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
            if (element == null) return ((Rectangle Area, string Name, IntPtr Window)?)null;
            var info = element.Current;
            // The desktop and taskbar are not messages.
            if (info.ClassName is "Progman" or "WorkerW" or "Shell_TrayWnd") return null;
            var bounds = info.BoundingRectangle;
            if (bounds.IsEmpty || double.IsInfinity(bounds.Width) || double.IsInfinity(bounds.Height)) return null;
            var area = Rectangle.FromLTRB((int)bounds.Left, (int)bounds.Top, (int)bounds.Right, (int)bounds.Bottom);
            return (area, info.Name ?? "", WindowHolding(element));
        });
        try
        {
            if (!lookup.Wait(TimeSpan.FromSeconds(4)) || lookup.Result is not { } found) return null;
            var visible = Rectangle.Intersect(found.Area, SystemInformation.VirtualScreen);
            if (visible.Width < SmallestSide || visible.Height < SmallestSide) return null;
            // The window's own picture comes first: a screen curtain is not in it.
            var window = found.Window != IntPtr.Zero ? found.Window : Native.GetForegroundWindow();
            using var picture = FromWindow(window, visible) ?? FromScreen(visible);
            if (IsBlack(picture)) throw new ItemException(Blank);
            return new FocusedItem(ItemPicture.From(picture), found.Name);
        }
        catch (ItemException)
        {
            throw;
        }
        catch (Exception)
        {
            // The element may vanish while it is read; the copied picture is the fallback.
            return null;
        }
    }

    /// <summary>The top-level window the element belongs to, whatever is lying over it.</summary>
    private static IntPtr WindowHolding(AutomationElement element)
    {
        for (var current = element; current != null; current = TreeWalker.RawViewWalker.GetParent(current))
        {
            var handle = (IntPtr)current.Current.NativeWindowHandle;
            if (handle != IntPtr.Zero) return Native.GetAncestor(handle, Native.GA_ROOT);
        }
        return IntPtr.Zero;
    }

    /// <summary>
    /// Asks the window to draw itself and cuts out the item. Null if the item is not in that
    /// window or the window will not draw.
    /// </summary>
    private static Bitmap? FromWindow(IntPtr window, Rectangle item)
    {
        if (window == IntPtr.Zero || !Native.GetWindowRect(window, out var edges)) return null;
        var frame = Rectangle.FromLTRB(edges.Left, edges.Top, edges.Right, edges.Bottom);
        if (!frame.Contains(item.Location + new Size(item.Width / 2, item.Height / 2))) return null;
        var part = Rectangle.Intersect(item, frame);
        if (part.Width < SmallestSide || part.Height < SmallestSide) return null;
        part.Offset(-frame.X, -frame.Y);
        // Some windows only draw one way.
        foreach (var way in new[] { Native.PW_RENDERFULLCONTENT, 0u })
        {
            using var whole = new Bitmap(frame.Width, frame.Height);
            using (var graphics = Graphics.FromImage(whole))
            {
                var context = graphics.GetHdc();
                try
                {
                    if (!Native.PrintWindow(window, context, way)) continue;
                }
                finally
                {
                    graphics.ReleaseHdc(context);
                }
            }
            var cut = whole.Clone(part, whole.PixelFormat);
            if (!IsBlack(cut)) return cut;
            cut.Dispose();
        }
        return null;
    }

    private static Bitmap FromScreen(Rectangle item)
    {
        var screenshot = new Bitmap(item.Width, item.Height);
        using var graphics = Graphics.FromImage(screenshot);
        graphics.CopyFromScreen(item.Location, Point.Empty, item.Size);
        return screenshot;
    }

    internal static bool IsBlack(Bitmap picture)
    {
        // Shrunk to a small grid, anything visible still leaves a lighter square.
        using var small = new Bitmap(64, 64);
        using (var graphics = Graphics.FromImage(small))
        {
            graphics.InterpolationMode = InterpolationMode.HighQualityBilinear;
            graphics.DrawImage(picture, 0, 0, small.Width, small.Height);
        }
        for (var x = 0; x < small.Width; x++)
        for (var y = 0; y < small.Height; y++)
        {
            var colour = small.GetPixel(x, y);
            if (colour.A > 0 && Math.Max(colour.R, Math.Max(colour.G, colour.B)) >= 3) return false;
        }
        return true;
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
