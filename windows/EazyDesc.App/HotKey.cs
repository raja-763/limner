using System;
using System.Windows.Forms;

namespace EazyDesc.App;

/// <summary>A system-wide keyboard shortcut.</summary>
internal sealed class HotKey : NativeWindow, IDisposable
{
    private const int Id = 1;

    public bool IsRegistered { get; }

    public event Action? Pressed;

    public HotKey(KeyShortcut shortcut)
    {
        CreateHandle(new CreateParams());
        var modifiers = Native.MOD_NOREPEAT;
        if (shortcut.Keys.HasFlag(Keys.Control)) modifiers |= Native.MOD_CONTROL;
        if (shortcut.Keys.HasFlag(Keys.Shift)) modifiers |= Native.MOD_SHIFT;
        if (shortcut.Keys.HasFlag(Keys.Alt)) modifiers |= Native.MOD_ALT;
        IsRegistered = Native.RegisterHotKey(Handle, Id, modifiers, (uint)(shortcut.Keys & Keys.KeyCode));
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
