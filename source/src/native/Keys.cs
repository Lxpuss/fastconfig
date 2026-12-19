// Tryhard Switch - envoi de touches (SendInput) pour les macros.
// Rien n'est envoye automatiquement : seulement quand une macro "Envoyer des touches" est declenchee par son raccourci.
using System;
using System.Runtime.InteropServices;
using System.Threading;

public static class KeySender
{
    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)]
    struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public InputUnion u; }

    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint mapType);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);

    const uint KEYEVENTF_EXTENDEDKEY = 0x1;
    const uint KEYEVENTF_KEYUP = 0x2;

    static bool IsExtended(int vk)
    {
        return (vk >= 0x21 && vk <= 0x28) || vk == 0x2D || vk == 0x2E;
    }

    static INPUT Make(int vk, bool up)
    {
        INPUT i = new INPUT();
        i.type = 1; // INPUT_KEYBOARD
        i.u.ki.wVk = (ushort)vk;
        i.u.ki.wScan = (ushort)MapVirtualKey((uint)vk, 0);
        uint f = 0;
        if (IsExtended(vk)) f |= KEYEVENTF_EXTENDEDKEY;
        if (up) f |= KEYEVENTF_KEYUP;
        i.u.ki.dwFlags = f;
        return i;
    }

    // Appuie sur toutes les touches ensemble (dans l'ordre), puis les relache dans l'ordre inverse.
    // Retourne le nombre d'evenements envoyes (2 par touche si tout va bien).
    public static int Press(int[] vks)
    {
        if (vks == null || vks.Length == 0) return 0;
        INPUT[] ev = new INPUT[vks.Length * 2];
        for (int k = 0; k < vks.Length; k++)
        {
            ev[k] = Make(vks[k], false);
            ev[ev.Length - 1 - k] = Make(vks[k], true);
        }
        return (int)SendInput((uint)ev.Length, ev, Marshal.SizeOf(typeof(INPUT)));
    }

    // Attend que Ctrl / Alt / Maj / Win soient relaches (le declencheur de la macro les maintient encore).
    public static bool WaitModifiersReleased(int timeoutMs)
    {
        int waited = 0;
        while (waited <= timeoutMs)
        {
            bool down = false;
            int[] mods = new int[] { 0x10, 0x11, 0x12, 0x5B, 0x5C };
            for (int i = 0; i < mods.Length; i++) { if ((GetAsyncKeyState(mods[i]) & 0x8000) != 0) down = true; }
            if (!down) return true;
            Thread.Sleep(15); waited += 15;
        }
        return false;
    }
}
