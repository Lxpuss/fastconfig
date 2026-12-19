// Tryhard Switch - raccourci clavier global (fonctionne meme quand la fenetre est cachee).
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class Hotkey : NativeWindow, IDisposable
{
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, int mods, int vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);

    const int WM_HOTKEY = 0x0312;
    const int Id = 0x7C01;
    public event EventHandler Pressed;
    public object Tag;
    public bool Repeat;      // true: a held key fires again (quick menu arrows)
    bool registered;

    public Hotkey() { CreateHandle(new CreateParams()); }

    // mods : 1 = Alt, 2 = Ctrl, 4 = Maj, 8 = Win (0x4000 = pas de repetition)
    public bool Register(int mods, int vk)
    {
        Unregister();
        registered = RegisterHotKey(Handle, Id, mods | (Repeat ? 0 : 0x4000), vk);
        return registered;
    }
    public void Unregister()
    {
        if (registered) { UnregisterHotKey(Handle, Id); registered = false; }
    }
    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_HOTKEY && Pressed != null) Pressed(this, EventArgs.Empty);
        base.WndProc(ref m);
    }
    public void Dispose() { Unregister(); if (Handle != IntPtr.Zero) DestroyHandle(); }
}
