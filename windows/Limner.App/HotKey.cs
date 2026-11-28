using System;
using System.Windows.Forms;

namespace Limner.App;

/// <summary>The system-wide Control+Shift+1 shortcut.</summary>
internal sealed class HotKey : NativeWindow, IDisposable
{
    private const int Id = 1;

    public bool IsRegistered { get; }

    public event Action? Pressed;

    public HotKey()
    {
        CreateHandle(new CreateParams());
        IsRegistered = Native.RegisterHotKey(Handle, Id,
            Native.MOD_CONTROL | Native.MOD_SHIFT | Native.MOD_NOREPEAT, '1');
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == Native.WM_HOTKEY && message.WParam == (IntPtr)Id) Pressed?.Invoke();
        base.WndProc(ref message);
    }

    public void Dispose()
    {
        if (Handle == IntPtr.Zero) return;
        if (IsRegistered) Native.UnregisterHotKey(Handle, Id);
        DestroyHandle();
    }
}
