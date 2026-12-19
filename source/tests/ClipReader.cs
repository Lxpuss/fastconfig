// Test helper only (tests\ClipTests.ps1): decodes an MP4 with Windows' own reader, so a test checks what is really in the
// file (picture colours, sound level and pitch), and a test window that does not take the keyboard focus.
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class ClipQuietForm : Form
{
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, int flags);
    protected override bool ShowWithoutActivation { get { return true; } }
    // behind every other window (Windows captures a covered window as well): the person at the PC is not disturbed
    protected override void OnShown(EventArgs e) { base.OnShown(e); SetWindowPos(Handle, new IntPtr(1), 0, 0, 0, 0, 0x13); }
    protected override CreateParams CreateParams
    {
        get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80; return p; }   // NOACTIVATE | TOOLWINDOW
    }
}

public class ClipFileInfo
{
    public double Seconds;
    public int Width, Height, VideoFrames;
    public double Red, Green, Blue;      // share of the pixels of one decoded frame that are clearly that colour
    public bool HasSound;
    public double SoundSeconds, Rms, Hertz;
}

public static class ClipReader
{
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetType(IntPtr self, int stream, IntPtr reserved, IntPtr type);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CurrentType(IntPtr self, int stream, out IntPtr type);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Read(IntPtr self, int stream, int control, out int actual, out int flags, out long time, out IntPtr sample);

    const int FirstVideo = unchecked((int)0xFFFFFFFC), FirstAudio = unchecked((int)0xFFFFFFFD);

    public static ClipFileInfo ReadFile(string path)
    {
        Cap.Enter();
        ClipFileInfo info = new ClipFileInfo();
        IntPtr attrs, reader, type;
        Cap.Ok(Cap.MFCreateAttributes(out attrs, 1), "attributes");
        Mf.Set(attrs, new Guid("fb394f3d-ccf1-42ee-bbb3-f9b845d5681d"), 1);   // video processing: RGB32 out
        Cap.Ok(Cap.MFCreateSourceReaderFromURL(path, attrs, out reader), "open " + path);
        try
        {
            Cap.Ok(Cap.MFCreateMediaType(out type), "type");
            Mf.SetGuid(type, Mf.MajorType, Mf.Video); Mf.SetGuid(type, Mf.SubType, Mf.Rgb32);
            Cap.Ok(Cap.F<SetType>(reader, 7)(reader, FirstVideo, IntPtr.Zero, type), "RGB output");
            Cap.Release(ref type);
            Cap.Ok(Cap.F<CurrentType>(reader, 6)(reader, FirstVideo, out type), "current type");
            long size = Mf.U64(type, Mf.FrameSize);
            info.Width = (int)(size >> 32); info.Height = (int)size;
            Cap.Release(ref type);
            long end = 0;
            while (true)
            {
                int actual, flags; long time; IntPtr sample;
                Cap.Ok(Cap.F<Read>(reader, 9)(reader, FirstVideo, 0, out actual, out flags, out time, out sample), "read video");
                if (sample != IntPtr.Zero)
                {
                    info.VideoFrames++;
                    end = time;
                    if (info.VideoFrames == 30) Colours(Mf.Bytes(sample), info);
                    Cap.Release(ref sample);
                }
                if ((flags & 2) != 0) break;   // end of stream
            }
            info.Seconds = end / 1e7;
            Cap.Ok(Cap.MFCreateMediaType(out type), "type");
            Mf.SetGuid(type, Mf.MajorType, Mf.Audio); Mf.SetGuid(type, Mf.SubType, Mf.Pcm);
            int hr = Cap.F<SetType>(reader, 7)(reader, FirstAudio, IntPtr.Zero, type);
            Cap.Release(ref type);
            if (hr >= 0)
            {
                info.HasSound = true;
                double sum = 0; long n = 0, crossings = 0; bool up = false;
                while (true)
                {
                    int actual, flags; long time; IntPtr sample;
                    Cap.Ok(Cap.F<Read>(reader, 9)(reader, FirstAudio, 0, out actual, out flags, out time, out sample), "read sound");
                    if (sample != IntPtr.Zero)
                    {
                        byte[] b = Mf.Bytes(sample);
                        for (int i = 0; i + 3 < b.Length; i += 4)
                        {
                            short v = (short)(b[i] | (b[i + 1] << 8));   // left channel
                            sum += (double)v * v; n++;
                            if (!up && v > 100) { up = true; crossings++; } else if (up && v < -100) up = false;
                        }
                        Cap.Release(ref sample);
                    }
                    if ((flags & 2) != 0) break;
                }
                info.SoundSeconds = n / 48000.0;
                info.Rms = n > 0 ? Math.Sqrt(sum / n) : 0;
                info.Hertz = n > 0 ? crossings / info.SoundSeconds : 0;
            }
        }
        finally { Cap.Release(ref reader); Cap.Release(ref attrs); }
        return info;
    }

    static void Colours(byte[] p, ClipFileInfo info)
    {
        long r = 0, g = 0, b = 0, n = p.Length / 4;
        for (int i = 0; i + 3 < p.Length; i += 4)
        {
            int blue = p[i], green = p[i + 1], red = p[i + 2];
            if (red > 150 && green < 90 && blue < 90) r++;
            else if (green > 180 && red < 90 && blue < 90) g++;
            else if (blue > 150 && red < 90 && green < 90) b++;
        }
        info.Red = r / (double)n; info.Green = g / (double)n; info.Blue = b / (double)n;
    }
}
