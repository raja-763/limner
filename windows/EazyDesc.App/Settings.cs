using System;
using System.IO;

namespace EazyDesc.App;

/// <summary>Where settings are kept.</summary>
internal static class Settings
{
    /// <summary>
    /// The path of a settings file. One saved under the app's first name, Limner, is copied
    /// across the first time.
    /// </summary>
    public static string File(string name, string? root = null)
    {
        root ??= Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        var path = Path.Combine(root, "EazyDesc", name);
        var former = Path.Combine(root, "Limner", name);
        try
        {
            if (!System.IO.File.Exists(path) && System.IO.File.Exists(former))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                System.IO.File.Copy(former, path);
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
        }
        return path;
    }
}
