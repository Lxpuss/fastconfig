// Now playing: the track that plays on this PC, as a small card over the screen.
//   NpInfo      one reading of the Windows media session (title, artist, album, status, position, cover bytes)
//   NpMedia     reads it through GlobalSystemMediaTransportControls (WinRT, by reflection: nothing to reference, nothing
//               to install, no account). One poll runs on a pool thread, the UI never waits. Missing API = Available false.
//               Also sends play / pause, next, previous to the current session.
//   NpStyle     every look option of the card (the page fills it from settings.nowPlaying, src\core\NowPlaying.ps1)
//   NpRenderer  style + info -> picture. Plan() measures (layouts card, minimal, compact, banner, poster), Render() draws.
//               Flat styles only: no blur. Long text scrolls (marquee) when asked.
//   NpWindow    borderless, topmost, click-through (except in Move mode), never activated, per-pixel alpha, hidden from
//               capture in streamer mode (CaptureGuard). Enter / exit animations. Its timer runs only while it animates or
//               scrolls text; otherwise it is redrawn when the poll brings something new.
//   NpPreview   the page preview (same renderer), timer only while visible and something moves.
//   NpLyricsStore  opt-in synced lyrics (lrclib.net, cached, pool thread); NpLyricDoc = parsed LRC lines.
// Nothing here runs by itself: the module's own code creates, feeds and closes these objects (zero cost when Off).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Net;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

public sealed class NpInfo {
    public bool Available;                 // the media API works on this PC
    public bool HasSession;                // some app reports a track
    public string Error = "";
    public string App = "", Title = "", Artist = "", Album = "";
    public string Status = "";             // Playing, Paused, Stopped, Opened, Closed, Changing
    public double PositionSec, DurationSec;
    public long StampTicks;                // UTC ticks the position was valid at
    public byte[] ArtBytes;
    public string ArtKey = "";
    public NpLyricsStore Store;            // where this track's lyrics come from (the reader's store)
    public NpLyricDoc SampleDoc;           // the sample track carries its own made-up lines
    public string LyricKey { get { return (Artist ?? "") + "|" + (Title ?? "") + "|" + (Album ?? "") + "|" + (int)Math.Round(DurationSec); } }
    public NpLyricDoc Doc { get { if (SampleDoc != null) return SampleDoc; return Store == null ? null : Store.Get(LyricKey); } }
    static readonly System.Diagnostics.Stopwatch spl = System.Diagnostics.Stopwatch.StartNew();
    public bool Playing { get { return Status == "Playing"; } }
    public bool HasTrack { get { return (Title ?? "").Length > 0 || (Artist ?? "").Length > 0; } }
    public string Key { get { return (Title ?? "") + "|" + (Artist ?? "") + "|" + (App ?? ""); } }
    public double PositionNow() {
        double p = PositionSec;
        if (Playing && StampTicks > 0) p += Math.Max(0, (DateTime.UtcNow.Ticks - StampTicks) / 1e7);
        if (DurationSec > 0) p = Math.Min(p, DurationSec);
        return Math.Max(0, p);
    }
    public static NpInfo Sample() {
        var i = new NpInfo();
        i.Available = true; i.HasSession = true; i.Title = "Midnight City"; i.Artist = "M83"; i.Album = "Hurry Up, We're Dreaming"; i.App = "Spotify"; /*i18n-ok*/
        i.Status = "Playing"; i.DurationSec = 243; /*i18n-ok*/
        i.PositionSec = 8 + (spl.Elapsed.TotalSeconds % 200); i.StampTicks = DateTime.UtcNow.Ticks;   // moves on, so the preview lives (position, bars, lyrics)
        i.SampleDoc = NpLyricDoc.Sample();
        return i;
    }
}

public sealed class NpMedia : IDisposable {
    static Type tMgr, tExt, tStreamExt; static MethodInfo asTaskGen, asStreamRead; static string initErr; static bool inited;
    static readonly object initGate = new object();
    readonly object gate = new object();
    W mgr;
    public volatile NpInfo Last = new NpInfo();
    public readonly NpLyricsStore Lyrics = new NpLyricsStore();   // lyrics lookup: off until Enabled (the module's opt-in)
    int busy; string artKey = ""; byte[] artBytes; int artTries;
    public static string UnavailableReason { get { Init(); return initErr; } }
    public static bool IsAvailable { get { Init(); return initErr == null; } }

    // A WinRT object and the declared type to reflect on (the runtime type of a WinRT proxy is not reliable).
    sealed class W {
        public object O; public Type T;
        public W(object o, Type t) { O = o; T = t; }
        static PropertyInfo Prop(Type t, string n) {
            PropertyInfo p = t.GetProperty(n);
            if (p != null) return p;
            foreach (Type i in t.GetInterfaces()) { p = i.GetProperty(n); if (p != null) return p; }
            return null;
        }
        static MethodInfo Meth(Type t, string n) {
            MethodInfo m = t.GetMethod(n, Type.EmptyTypes);
            if (m != null) return m;
            foreach (Type i in t.GetInterfaces()) { m = i.GetMethod(n, Type.EmptyTypes); if (m != null) return m; }
            return null;
        }
        public W Get(string n) {
            PropertyInfo p = Prop(T, n); if (p == null) throw new MissingMemberException(T.Name + "." + n);
            return new W(p.GetValue(O, null), p.PropertyType);
        }
        public W Call(string n) {
            MethodInfo m = Meth(T, n); if (m == null) throw new MissingMemberException(T.Name + "." + n);
            return new W(m.Invoke(O, null), m.ReturnType);
        }
        // calls a method that returns IAsyncOperation<X>, waits (the caller is a pool thread) and returns X
        public W Await(string n, int ms) {
            MethodInfo m = Meth(T, n); if (m == null) throw new MissingMemberException(T.Name + "." + n);
            object op = m.Invoke(O, null);
            Type x = m.ReturnType.GetGenericArguments()[0];
            object task = asTaskGen.MakeGenericMethod(x).Invoke(null, new object[] { op });
            if (!((Task)task).Wait(ms)) throw new TimeoutException(n);
            return new W(task.GetType().GetProperty("Result").GetValue(task, null), x);
        }
        public string Str(string n) { object v = Get(n).O; return v == null ? "" : v.ToString(); }
    }

    static void Init() {
        lock (initGate) {
            if (inited) return;
            inited = true;
            try {
                tMgr = Type.GetType("Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType=WindowsRuntime");
                if (tMgr == null) { initErr = global::L.T("Windows media controls are not available on this PC."); return; }
                Assembly rt = Assembly.Load("System.Runtime.WindowsRuntime, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089"); /*i18n-ok*/
                tExt = rt.GetType("System.WindowsRuntimeSystemExtensions"); tStreamExt = rt.GetType("System.IO.WindowsRuntimeStreamExtensions");
                foreach (MethodInfo m in tExt.GetMethods()) {
                    if (m.Name == "AsTask" && m.IsGenericMethodDefinition) { ParameterInfo[] p = m.GetParameters(); if (p.Length == 1 && p[0].ParameterType.Name == "IAsyncOperation`1") asTaskGen = m; }
                }
                foreach (MethodInfo m in tStreamExt.GetMethods()) {
                    if (m.Name == "AsStreamForRead" && m.GetParameters().Length == 1) asStreamRead = m;
                }
                if (asTaskGen == null || asStreamRead == null) initErr = global::L.T("Windows media controls cannot be reached from here.");
            } catch (Exception e) { initErr = global::L.F("Windows media controls are not available ({0}).", Unwrap(e).Message); }
        }
    }
    static Exception Unwrap(Exception e) { while (e is TargetInvocationException && e.InnerException != null) e = e.InnerException; return e; }

    W Manager() {
        if (mgr == null) {
            MethodInfo ra = tMgr.GetMethod("RequestAsync", Type.EmptyTypes);
            object op = ra.Invoke(null, null);
            Type x = ra.ReturnType.GetGenericArguments()[0];
            object task = asTaskGen.MakeGenericMethod(x).Invoke(null, new object[] { op });
            if (!((Task)task).Wait(5000)) throw new TimeoutException("RequestAsync");
            mgr = new W(task.GetType().GetProperty("Result").GetValue(task, null), x);
        }
        return mgr;
    }
    // The session to show: one that plays, else the system's current one, else the first.
    W PickSession() {
        W m = Manager();
        W list = m.Call("GetSessions");
        Type et = list.T.IsGenericType ? list.T.GetGenericArguments()[0] : null;
        W first = null, playing = null;
        System.Collections.IEnumerable en = list.O as System.Collections.IEnumerable;
        if (en != null && et != null) {
            foreach (object o in en) {
                W s = new W(o, et);
                if (first == null) first = s;
                try { if (s.Call("GetPlaybackInfo").Str("PlaybackStatus") == "Playing") { playing = s; break; } } catch (Exception) { }
            }
        }
        if (playing != null) return playing;
        try { W cur = m.Call("GetCurrentSession"); if (cur.O != null) return cur; } catch (Exception) { }
        return first;
    }

    // One reading, on the calling thread (tests, and the pool thread of Poll).
    public NpInfo ReadNow() {
        var r = new NpInfo();
        Init();
        if (initErr != null) { r.Error = initErr; return r; }
        lock (gate) {
            try {
                W s = PickSession();
                r.Available = true;
                if (s == null || s.O == null) return r;
                r.HasSession = true;
                r.App = s.Str("SourceAppUserModelId");
                r.Status = s.Call("GetPlaybackInfo").Str("PlaybackStatus");
                W mp = s.Await("TryGetMediaPropertiesAsync", 4000);
                r.Title = mp.Str("Title"); r.Artist = mp.Str("Artist"); r.Album = mp.Str("AlbumTitle"); /*i18n-ok*/
                try {
                    W tl = s.Call("GetTimelineProperties");
                    TimeSpan pos = (TimeSpan)tl.Get("Position").O, end = (TimeSpan)tl.Get("EndTime").O, start = (TimeSpan)tl.Get("StartTime").O; /*i18n-ok*/
                    DateTimeOffset upd = (DateTimeOffset)tl.Get("LastUpdatedTime").O;
                    r.DurationSec = Math.Max(0, (end - start).TotalSeconds);
                    r.PositionSec = Math.Max(0, (pos - start).TotalSeconds);
                    r.StampTicks = upd.UtcDateTime.Ticks > 0 && upd.Year > 2000 ? upd.UtcDateTime.Ticks : DateTime.UtcNow.Ticks;
                } catch (Exception) { }
                string key = r.Title + "|" + r.Artist + "|" + r.Album;
                if (key != artKey) { artKey = key; artBytes = null; artTries = 0; }
                if (artBytes == null && artTries < 4) {
                    artTries++;
                    try {
                        W th = mp.Get("Thumbnail"); /*i18n-ok*/
                        if (th.O != null) {
                            W rs = th.Await("OpenReadAsync", 4000);
                            using (Stream st = (Stream)asStreamRead.Invoke(null, new object[] { rs.O })) {
                                var ms = new MemoryStream(); var buf = new byte[16384]; int n;
                                while ((n = st.Read(buf, 0, buf.Length)) > 0) { ms.Write(buf, 0, n); if (ms.Length > 4 * 1024 * 1024) { ms = null; break; } }
                                if (ms != null && ms.Length > 16) artBytes = ms.ToArray();
                            }
                        }
                    } catch (Exception) { }
                }
                r.ArtBytes = artBytes; r.ArtKey = key;

            } catch (Exception e) {
                mgr = null;   // asked for again next time
                r.Error = Unwrap(e).Message;
            }
        }
        return r;
    }
    // Starts one reading on a pool thread (none if the previous one is still running). The result lands in Last.
    public bool Poll() {
        if (Interlocked.CompareExchange(ref busy, 1, 0) != 0) return false;
        ThreadPool.QueueUserWorkItem(delegate { try { NpInfo r = ReadNow(); r.Store = Lyrics; Last = r; Lyrics.Want(r); } catch (Exception) { } finally { busy = 0; } });
        return true;
    }
    public bool Busy { get { return busy != 0; } }
    // what: play (toggle play / pause), next, prev. Fire and forget.
    public void Command(string what) {
        ThreadPool.QueueUserWorkItem(delegate {
            try {
                Init(); if (initErr != null) return;
                lock (gate) {
                    W s = PickSession(); if (s == null || s.O == null) return;
                    string m = what == "next" ? "TrySkipNextAsync" : what == "prev" ? "TrySkipPreviousAsync" : "TryTogglePlayPauseAsync";
                    s.Await(m, 3000);
                }
            } catch (Exception) { mgr = null; }
        });
    }
    public void Dispose() { mgr = null; }
}

// ---------- Synced lyrics ----------
// Opt-in (settings.nowPlaying.lyrics, off by default). Only when the player gives a timeline (a track length). The artist,
// title, album and length of the track are sent to the public LRCLIB service (lrclib.net: free, no account, no key); nothing
// else. Answers are cached on this PC (one small file per track, "nothing found" remembered for 3 days). No lyrics found = nothing shown.
// Every network call runs on a pool thread, never on the UI thread.
public sealed class NpLyricDoc {
    public double[] T = new double[0]; public string[] L = new string[0];
    public int Count { get { return T.Length; } }
    // The line sung at 'sec' (-1 before the first one).
    public int IndexAt(double sec) {
        int lo = 0, hi = T.Length - 1, r = -1;
        while (lo <= hi) { int m = (lo + hi) / 2; if (T[m] <= sec) { r = m; lo = m + 1; } else hi = m - 1; }
        return r;
    }
    public double Last { get { return T.Length == 0 ? 0 : T[T.Length - 1]; } }
    static readonly System.Text.RegularExpressions.Regex lineRx = new System.Text.RegularExpressions.Regex(@"^\s*((?:\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\])+)(.*)$");
    static readonly System.Text.RegularExpressions.Regex stampRx = new System.Text.RegularExpressions.Regex(@"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]");
    // LRC text ("[01:23.45] words", several stamps per line allowed; [ar:..] style tags ignored) -> sorted lines.
    public static NpLyricDoc Parse(string lrc) {
        var d = new NpLyricDoc();
        if (string.IsNullOrEmpty(lrc)) return d;
        var ts = new List<double>(); var ls = new List<string>();
        foreach (string raw in lrc.Split('\n')) {
            if (ts.Count >= 3000) break;
            var m = lineRx.Match(raw.TrimEnd('\r'));
            if (!m.Success) continue;
            string text = m.Groups[2].Value.Trim();
            if (text.Length > 200) text = text.Substring(0, 200);
            foreach (System.Text.RegularExpressions.Match s in stampRx.Matches(m.Groups[1].Value)) {
                double t = int.Parse(s.Groups[1].Value) * 60.0 + int.Parse(s.Groups[2].Value);
                string fr = s.Groups[3].Value; if (fr.Length > 0) t += int.Parse(fr) / Math.Pow(10, fr.Length);
                ts.Add(t); ls.Add(text);
            }
        }
        double[] ta = ts.ToArray(); string[] la = ls.ToArray();
        Array.Sort(ta, la);
        d.T = ta; d.L = la;
        return d;
    }
    // Made-up lines for the page preview (not a real song).
    public static NpLyricDoc Sample() {
        string[] w = { global::L.T("Lyrics show up here"), global::L.T("one line at a time"), global::L.T("in step with the music"), global::L.T("the current line stands out"), global::L.T("the others fade away"), global::L.T("when nothing is found"), global::L.T("this card shows nothing") };
        var d = new NpLyricDoc(); d.T = new double[w.Length * 12]; d.L = new string[w.Length * 12];
        for (int i = 0; i < d.T.Length; i++) { d.T[i] = 4.0 + i * 4.0; d.L[i] = w[i % w.Length]; }
        return d;
    }
}

public sealed class NpLyricsStore {
    public static string CacheDir = "";                     // set by the module (the data folder's "lyrics")
    public static Func<string, string> Fetch;               // tests: replaces the network (url -> JSON text, null = not found)
    public volatile bool Enabled;
    volatile string key = ""; volatile NpLyricDoc cur; volatile string state = "idle"; int gen;
    // state: idle, loading, found, none, error, offline (the internet is off: only lyrics already on this PC)
    public string Reason = "";
    public int Requests;                                    // tests: network lookups made
    public string State { get { return state; } }           // idle, loading, found, none, error
    public NpLyricDoc Get(string k) { return k == key ? cur : null; }
    public static bool Usable(NpInfo i) { return i != null && i.Available && i.HasTrack && i.DurationSec > 0 && (i.Title ?? "").Trim().Length > 0 && (i.Artist ?? "").Trim().Length > 0; }
    // Called with every reading (pool thread). Starts a lookup when the track changed; clears everything when off / no timeline.
    public void Want(NpInfo i) {
        if (!Enabled || !Usable(i)) {
            if (key.Length > 0 || state != "idle") { Interlocked.Increment(ref gen); key = ""; cur = null; state = "idle"; }
            return;
        }
        string k = i.LyricKey; if (k == key && !(state == "offline" && NetGate.Allowed)) return;
        int g = Interlocked.Increment(ref gen);
        key = k; cur = null; state = "loading";
        string artist = i.Artist.Trim(), title = i.Title.Trim(), album = (i.Album ?? "").Trim(); int dur = (int)Math.Round(i.DurationSec);
        ThreadPool.QueueUserWorkItem(delegate { Lookup(g, k, artist, title, album, dur); });
    }
    void Lookup(int g, string k, string artist, string title, string album, int dur) {
        NpLyricDoc doc = null; string st = "none";
        try {
            string file = CachePath(k), txt = null; bool neg = false;
            if (file != null) {
                string lrc = file + ".lrc", none = file + ".none";
                if (File.Exists(lrc)) txt = File.ReadAllText(lrc, System.Text.Encoding.UTF8);
                else if (File.Exists(none) && (DateTime.UtcNow - File.GetLastWriteTimeUtc(none)).TotalDays < 3) neg = true;
            }
            if (txt == null && !neg) {
                if (!NetGate.Try()) { if (g == gen) { cur = null; state = "offline"; } return; }
                Interlocked.Increment(ref Requests);
                txt = Net(artist, title, album, dur);
                if (file != null) Store(file, txt);
            }
            if (!string.IsNullOrEmpty(txt)) { doc = NpLyricDoc.Parse(txt); if (doc.Count == 0) doc = null; }
            st = doc != null ? "found" : "none";
        } catch (Exception e) { st = "error"; Reason = e.Message; }
        if (g != gen) return;                               // the track changed meanwhile
        cur = doc; state = st;
    }
    static string CachePath(string k) {
        if (string.IsNullOrEmpty(CacheDir)) return null;
        using (var sha = System.Security.Cryptography.SHA1.Create()) {
            byte[] h = sha.ComputeHash(System.Text.Encoding.UTF8.GetBytes(k.ToLowerInvariant()));
            var sb = new System.Text.StringBuilder(); foreach (byte b in h) sb.Append(b.ToString("x2"));
            return Path.Combine(CacheDir, sb.ToString());
        }
    }
    static void Store(string file, string txt) {
        try {
            Directory.CreateDirectory(CacheDir);
            string[] all = Directory.GetFiles(CacheDir);
            if (all.Length > 400) { Array.Sort(all, (a, b) => File.GetLastWriteTimeUtc(a).CompareTo(File.GetLastWriteTimeUtc(b))); for (int i = 0; i < 100; i++) { try { File.Delete(all[i]); } catch (Exception) { } } }
            if (string.IsNullOrEmpty(txt)) File.WriteAllText(file + ".none", "", System.Text.Encoding.UTF8);
            else File.WriteAllText(file + ".lrc", txt, new System.Text.UTF8Encoding(false));
        } catch (Exception) { }
    }
    // ---- LRCLIB (https://lrclib.net/docs) ----
    static string Net(string artist, string title, string album, int dur) {
        string q = "artist_name=" + Uri.EscapeDataString(artist) + "&track_name=" + Uri.EscapeDataString(title);
        string body = Http("https://lrclib.net/api/get?" + q + "&album_name=" + Uri.EscapeDataString(album) + "&duration=" + dur);
        string syn = JsonStr(body, "syncedLyrics");
        if (!string.IsNullOrEmpty(syn)) return syn;
        body = Http("https://lrclib.net/api/search?" + q);       // looser: first answer whose timing fits the track
        if (body == null) return null;
        int at = 0;
        while (true) {
            int p = body.IndexOf("\"syncedLyrics\"", at, StringComparison.Ordinal); if (p < 0) break;
            string s = JsonStr(body.Substring(p), "syncedLyrics"); at = p + 14;
            if (string.IsNullOrEmpty(s)) continue;
            NpLyricDoc d = NpLyricDoc.Parse(s);
            if (d.Count > 2 && d.Last <= dur + 20 && d.Last >= dur * 0.5) return s;
        }
        return null;
    }
    static string Http(string url) {
        if (!NetGate.Try()) throw new InvalidOperationException("offline");
        var f = Fetch; if (f != null) return f(url);
        try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; } catch (Exception) { }
        var rq = (HttpWebRequest)WebRequest.Create(url);
        rq.Timeout = 7000; rq.ReadWriteTimeout = 7000; rq.UserAgent = "TryhardSwitch-NowPlaying/1.0"; rq.Accept = "application/json";
        try {
            using (var rs = (HttpWebResponse)rq.GetResponse()) using (var st = rs.GetResponseStream()) {
                var ms = new MemoryStream(); var buf = new byte[16384]; int n;
                while ((n = st.Read(buf, 0, buf.Length)) > 0) { ms.Write(buf, 0, n); if (ms.Length > 2 * 1024 * 1024) return null; }
                return System.Text.Encoding.UTF8.GetString(ms.ToArray());
            }
        } catch (WebException e) {
            var r = e.Response as HttpWebResponse;
            if (r != null && (int)r.StatusCode == 404) return null;
            throw;
        }
    }
    // The string value of "name": "..." in a JSON text (null when absent / null / not a string). Escapes decoded.
    public static string JsonStr(string json, string name) {
        if (string.IsNullOrEmpty(json)) return null;
        int p = json.IndexOf("\"" + name + "\"", StringComparison.Ordinal); if (p < 0) return null;
        p = json.IndexOf(':', p + name.Length + 2); if (p < 0) return null;
        p++; while (p < json.Length && char.IsWhiteSpace(json[p])) p++;
        if (p >= json.Length || json[p] != '"') return null;
        var sb = new System.Text.StringBuilder();
        for (p++; p < json.Length; p++) {
            char c = json[p];
            if (c == '"') return sb.ToString();
            if (c != '\\') { sb.Append(c); continue; }
            if (++p >= json.Length) break;
            switch (json[p]) {
                case 'n': sb.Append('\n'); break; case 'r': sb.Append('\r'); break; case 't': sb.Append('\t'); break;
                case 'b': sb.Append('\b'); break; case 'f': sb.Append('\f'); break;
                case 'u': { int v; if (p + 4 < json.Length && int.TryParse(json.Substring(p + 1, 4), System.Globalization.NumberStyles.HexNumber, null, out v)) { sb.Append((char)v); p += 4; } break; }
                default: sb.Append(json[p]); break;
            }
        }
        return null;
    }
}

public sealed class NpElem {
    public bool On = true; public Color Color = Color.Empty; public int Size; public int Dx, Dy;
    public string Spec = "";                       // '#RRGGBB' or a colour effect 'fx:...' (ColorFx.cs); empty = follows the theme
    public NpElem() { }
    public NpElem(bool on) { On = on; }
}

public sealed class NpStyle {
    public string Layout = "card";                 // card, minimal, compact, banner, poster
    public int Scale = 100;                        // 50..200 %
    public string Font = "Inter"; public bool Bold = true;
    public Color Bg = Color.FromArgb(18, 18, 22), Text = Color.White, Sub = Color.FromArgb(170, 172, 182), Accent = Color.White;
    public int BgAlpha = 92, Radius = 16, Opacity = 100, Pad = 12, Width = 0, TextEdge = 0;
    public string BgStyle = "solid";               // solid, outline, none
    public bool Rim = true;
    public NpElem Lyric = new NpElem(false);       // On = show synced lyrics (opt-in); colour / size / offset of the current line
    public int LyricLines = 3, LyricOffsetMs = 0; public bool LyricFade = true;
    // Line change animation: none | fade | slide (the lines glide up one row) | words (the new line comes in word by word).
    // It runs only for a moment after each change: between changes the card is not redrawn (no timer, no CPU).
    public string LyricAnim = "slide";
    public string LyricFont = "";                  // empty = the card's font
    public string LyricAlign = "auto";             // auto (centred in Poster / Lyrics, else left) | left | center | right
    public string LyricDimSpec = "";               // colour of the other lines: empty = the secondary text colour
    public NpElem Art = new NpElem(), Title = new NpElem(), Artist = new NpElem(), Album = new NpElem(), App = new NpElem(false), Progress = new NpElem(), Time = new NpElem(false), Eq = new NpElem();
    // Colours as one string each: '#RRGGBB' or an effect (rainbow, gradients, cycles: the shared ColorFx of the other overlays).
    public string BgSpec = "", TextSpec = "", SubSpec = "", AccentSpec = "";
    public bool SyncFx = true;                     // colour effects follow the shared overlay clock (same phase as the other overlays)
    public double FxClock = -1;                    // tests / screenshots: a fixed colour clock (seconds)
    public bool CoverColors = true;                // the card is tinted by, and the accent parts follow, the cover's main colour
    public string RimColor = "soft";               // soft | accent
    public string Motion = "none";                 // none | float | breathe | pulse | shimmer
    public int MotionSpeed = 4;                    // 1..10
    public string ArtShape = "rounded";            // square, rounded, circle
    public string ProgStyle = "knob";              // knob (bar + handle), bar, line, dots, blocks
    public int ProgH = 4;
    public string Scroll = "auto";                 // off, auto, always
    public int ScrollSpeed = 40;
    public string Enter = "fade", Exit = "fade";   // none, fade, slide, pop
    public int AnimMs = 300;
    public string Anchor = "br";                   // tl, tr, bl, br, tc, bc, free
    public int OffX = 24, OffY = 24, PermX = 1000, PermY = 1000;
}

public sealed class NpLine {
    public Rectangle Box; public string Text; public Font F; public ColorSlot S; public float W; public bool Marquee, Center, Right, Lyric, Current; public float Alpha = 1f; public int Extra; public double PhaseSec;
    public float Reveal = 1f;                      // words animation: 0..1 of the line shown (1 = whole line)
    public Color C { get { return S.Fixed; } }
}

public sealed class NpPlan {
    public int W, H; public float Sc = 1f;
    public List<NpLine> Lines = new List<NpLine>();
    public Rectangle Art, Bar, TimeBox, Eq; public bool HasArt, HasBar, HasTime, HasEq, EqBadge, Playing, Empty;
    public string TimeL = "", TimeR = "";
    public float Frac; public bool Animated;
    public double WakeSec = -1;                    // > 0: the next lyric line starts in this many seconds (one redraw then)
    public Rectangle LyricClip;                    // the lyric lines are drawn inside this band (slide animation)
    public int Radius, MarqueeGap;
}

public static class NpFonts {
    static readonly Dictionary<string, Font> cache = new Dictionary<string, Font>();
    public static Font Get(string fam, float px, bool bold) {
        px = Math.Max(5f, (float)Math.Round(px * 4) / 4f);
        string key = fam + "|" + px + "|" + bold;
        Font f;
        lock (cache) {
            if (cache.TryGetValue(key, out f)) return f;
            if (cache.Count > 80) { foreach (Font x in cache.Values) x.Dispose(); cache.Clear(); }
            f = Make(fam, px, bold) ?? Make("Inter", px, bold) ?? Make("Segoe UI", px, bold) ?? new Font(FontFamily.GenericSansSerif, px, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
            cache[key] = f;
        }
        return f;
    }
    static Font Make(string fam, float px, bool bold) {
        // Inter = the bundled files (an installed Inter is often the blurry variable font); Bold is the real Inter Bold
        if (fam == "Inter") { try { return Th.Mk("Inter", px, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel); } catch (Exception) { return null; } }
        try {
            var ff = new FontFamily(fam);
            FontStyle want = bold ? FontStyle.Bold : FontStyle.Regular;
            if (!ff.IsStyleAvailable(want)) {
                want = FontStyle.Regular;
                if (!ff.IsStyleAvailable(want)) want = FontStyle.Bold;
                if (!ff.IsStyleAvailable(want)) want = FontStyle.Italic;
                if (!ff.IsStyleAvailable(want)) return null;
            }
            return new Font(ff, px, want, GraphicsUnit.Pixel);
        } catch (Exception) { return null; }
    }
}

public static class NpArt {
    static readonly System.Runtime.CompilerServices.ConditionalWeakTable<Bitmap, object> doms = new System.Runtime.CompilerServices.ConditionalWeakTable<Bitmap, object>();
    // Cover bytes -> a bitmap of our own (the stream is not kept). Null when it is not a picture.
    public static Bitmap Decode(byte[] bytes) {
        if (bytes == null || bytes.Length < 16) return null;
        try {
            using (var ms = new MemoryStream(bytes))
            using (var img = Image.FromStream(ms, false, false)) {
                if (img.Width < 1 || img.Height < 1 || img.Width > 4096 || img.Height > 4096) return null;
                var bm = new Bitmap(img.Width, img.Height, PixelFormat.Format32bppPArgb);
                using (var g = Graphics.FromImage(bm)) g.DrawImage(img, 0, 0, img.Width, img.Height);
                return bm;
            }
        } catch (Exception) { return null; }
    }
    // The cover's main colour: a 24 x 24 sample, saturated mid-light pixels count most. Color.Empty without a cover. Cached per bitmap.
    public static Color Dominant(Bitmap art) {
        if (art == null) return Color.Empty;
        object o;
        if (doms.TryGetValue(art, out o)) return (Color)o;
        Color res = Color.Empty;
        try {
            using (var sm = new Bitmap(24, 24, PixelFormat.Format32bppArgb)) {
                using (var g = Graphics.FromImage(sm)) { g.InterpolationMode = InterpolationMode.HighQualityBilinear; g.DrawImage(art, 0, 0, 24, 24); }
                double r = 0, gg = 0, b = 0, wt = 0;
                for (int y = 0; y < 24; y++) for (int x = 0; x < 24; x++) {
                    Color c = sm.GetPixel(x, y); float s = c.GetSaturation(), l = c.GetBrightness();
                    double w = 0.02 + s * Math.Max(0.0, 1.0 - Math.Abs(l - 0.5) * 2.0);
                    r += c.R * w; gg += c.G * w; b += c.B * w; wt += w;
                }
                if (wt > 0) res = Color.FromArgb(255, (int)Math.Round(r / wt), (int)Math.Round(gg / wt), (int)Math.Round(b / wt));
            }
        } catch (Exception) { }
        try { doms.Add(art, res); } catch (Exception) { }
        return res;
    }
    // A colour made usable as an accent / tint: lively, and light enough on a dark card (dark enough on a light one).
    public static Color Tune(Color c, bool lightBg) {
        float h = c.GetHue(), s = Math.Max(0.5f, Math.Min(0.95f, c.GetSaturation())), l = c.GetBrightness();
        l = lightBg ? Math.Max(0.28f, Math.Min(0.46f, l)) : Math.Max(0.56f, Math.Min(0.74f, l));
        float k = (1f - Math.Abs(2f * l - 1f)) * s, x = k * (1f - Math.Abs((h / 60f) % 2f - 1f)), m = l - k / 2f, r, g, b;
        if (h < 60) { r = k; g = x; b = 0; } else if (h < 120) { r = x; g = k; b = 0; } else if (h < 180) { r = 0; g = k; b = x; }
        else if (h < 240) { r = 0; g = x; b = k; } else if (h < 300) { r = x; g = 0; b = k; } else { r = k; g = 0; b = x; }
        return Color.FromArgb(255, (int)Math.Round((r + m) * 255), (int)Math.Round((g + m) * 255), (int)Math.Round((b + m) * 255));
    }
}

public static class NpRenderer {
    static Graphics probe;
    static StringFormat fmtTrim, fmtFree;
    static Graphics Probe { get { if (probe == null) { probe = Graphics.FromImage(new Bitmap(1, 1)); probe.TextRenderingHint = TextRenderingHint.AntiAlias; } return probe; } }
    static StringFormat Trim { get { if (fmtTrim == null) { fmtTrim = new StringFormat(StringFormat.GenericTypographic); fmtTrim.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces; fmtTrim.Trimming = StringTrimming.EllipsisCharacter; } return fmtTrim; } }
    static StringFormat Free { get { if (fmtFree == null) { fmtFree = new StringFormat(StringFormat.GenericTypographic); fmtFree.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces; fmtFree.Trimming = StringTrimming.None; } return fmtFree; } }

    public static string FmtTime(double s) {
        int t = (int)Math.Max(0, Math.Min(359999, Math.Round(s))); int h = t / 3600, m = (t % 3600) / 60, sec = t % 60;
        return h > 0 ? h + ":" + m.ToString("00") + ":" + sec.ToString("00") : m + ":" + sec.ToString("00");
    }
    static float Measure(string text, Font f) { lock (typeof(NpRenderer)) return Probe.MeasureString(text, f, 100000, Free).Width; }

    // ----- colours: one ColorSlot per part ('#RRGGBB' or an effect), the element's own colour wins -----
    static ColorSlot Slot(string spec, Color def) { return ColorSlot.Parse(string.IsNullOrEmpty(spec) ? null : spec, def); }
    static ColorSlot ElemSlot(NpElem e, ColorSlot dflt) {
        if (e != null) {
            if (!string.IsNullOrEmpty(e.Spec)) return Slot(e.Spec, dflt.Fixed);
            if (!e.Color.IsEmpty) return Slot(null, e.Color);
        }
        return dflt;
    }
    static bool LightBg(NpStyle s) { return s.Text.GetBrightness() < 0.45f; }
    // The accent parts (progress, bars, outline, rim): an effect the user picked wins, else the cover's colour, else the theme accent.
    static ColorSlot AccentSlot(NpStyle s, Color dom) {
        ColorSlot a = Slot(s.AccentSpec, s.Accent);
        if (a.Fx != null) return a;
        if (s.CoverColors && !dom.IsEmpty) return Slot(null, NpArt.Tune(dom, LightBg(s)));
        return a;
    }

    static int DefW(string l) { switch (l) { case "lyrics": return 560; case "compact": return 280; case "banner": return 480; case "poster": return 250; case "minimal": return 330; default: return 360; } }
    static int DefArt(string l) { switch (l) { case "compact": return 44; case "banner": return 96; case "minimal": return 56; default: return 80; } }
    static float[] DefSizes(string l) {   // title, artist, album, app
        switch (l) {
            case "compact": return new float[] { 14, 12, 11, 10 };
            case "banner": return new float[] { 20, 15, 12, 10 };
            case "poster": return new float[] { 18, 14, 12, 10 };
            case "minimal": return new float[] { 18, 14, 12, 10 };
            default: return new float[] { 17, 13, 12, 10 };
        }
    }
    static int Px(float v, float sc) { return (int)Math.Round(v * sc); }

    public static NpPlan Plan(NpStyle s, NpInfo info) {
        var p = new NpPlan();
        float sc = Math.Max(0.5f, Math.Min(2f, s.Scale / 100f)); p.Sc = sc;
        string lay = s.Layout ?? "card"; bool vert = lay == "poster";
        int pad = Px(Math.Max(0, s.Pad), sc);
        int W = Px(s.Width > 0 ? s.Width : DefW(lay), sc);
        p.W = W; p.Radius = Px(s.Radius, sc); p.MarqueeGap = Px(40, sc); p.Playing = info.Playing;
        float[] ds = DefSizes(lay);
        NpElem[] els = { s.Title, s.Artist, s.Album, s.App };
        string[] txt = { Cap(info.Title), Cap(info.Artist), Cap(info.Album), AppName(info.App) };
        bool[] on = { els[0].On, els[1].On, els[2].On, els[3].On };
        NpLyricDoc doc = s.Lyric.On ? info.Doc : null;
        bool lyr = doc != null && doc.Count > 0, lyrOnly = lay == "lyrics";
        if (lyr && !lyrOnly) {   // with lyrics the header is one line: "title - artist"
            if (on[0] && on[1] && txt[0].Length > 0 && txt[1].Length > 0) txt[0] = txt[0] + " - " + txt[1];
            else if (!on[0] && on[1]) { on[0] = true; txt[0] = txt[1]; }
            on[1] = false; on[2] = false;
        }
        ColorSlot sText = Slot(s.TextSpec, s.Text), sSub = Slot(s.SubSpec, s.Sub);
        ColorSlot[] cols = { ElemSlot(s.Title, sText), ElemSlot(s.Artist, sSub), ElemSlot(s.Album, sSub), ElemSlot(s.App, sSub) };
        bool[] bold = { s.Bold, false, false, false };
        var lines = new List<NpLine>(); var lh = new List<int>(); bool fxAnim = false;
        for (int i = 0; i < 4; i++) {
            if (!on[i] || txt[i].Length == 0) continue;
            float px = (els[i].Size > 0 ? els[i].Size : ds[i]) * sc;
            Font f = NpFonts.Get(s.Font, px, bold[i]);
            var l = new NpLine(); l.Text = txt[i]; l.F = f; l.S = cols[i]; l.W = Measure(txt[i], f); l.Center = vert;
            if (l.S.Animated) fxAnim = true;
            lines.Add(l); lh.Add((int)Math.Ceiling(px * 1.28f));
            l.Box = new Rectangle(0, 0, 0, lh[lh.Count - 1]);
        }
        int hdr = lines.Count;
        float lyrU = 1f; int lyrN = 0; string anim = s.LyricAnim ?? "slide";
        if (lyr) {
            int n = Math.Max(1, Math.Min(5, s.LyricLines)); double posL = info.PositionNow() + s.LyricOffsetMs / 1000.0; int idx = doc.IndexAt(posL), before = (n - 1) / 2;
            float lpx = (s.Lyric.Size > 0 ? s.Lyric.Size : (lyrOnly ? 22 : 13)) * sc;
            string lfam = string.IsNullOrEmpty(s.LyricFont) ? s.Font : s.LyricFont;
            ColorSlot curS = ElemSlot(s.Lyric, sText), dimS = string.IsNullOrEmpty(s.LyricDimSpec) ? sSub : Slot(s.LyricDimSpec, sSub.Fixed);
            string al = s.LyricAlign ?? "auto";
            // line change animation: how far it is (0..1), from the song's own clock (no state: a seek simply replays it)
            if (anim != "none" && info.Playing && idx >= 0) {
                double since = posL - doc.T[idx], adur = LyricAnimSec(anim, doc.L[idx]);
                if (since >= 0 && since < adur) { lyrU = (float)(since / adur); p.Animated = true; }
            }
            float e = (float)Ease(lyrU);
            for (int q = 0; q < n; q++) {
                int li = idx - before + q, d = Math.Abs(li - idx); bool cur = li == idx;
                string lt = li >= 0 && li < doc.Count ? Cap(doc.L[li]) : "";
                Font f = NpFonts.Get(lfam, cur ? lpx : lpx * 0.88f, cur && s.Bold);
                var l = new NpLine(); l.Text = lt; l.F = f; l.S = cur ? curS : dimS; l.W = lt.Length == 0 ? 0f : Measure(lt, f);
                l.Center = al == "center" || (al == "auto" && (vert || lyrOnly)); l.Right = al == "right"; l.Lyric = true; l.Current = cur;
                l.Alpha = DimAlpha(s, d);
                if (lyrU < 1f) {
                    if (anim == "fade" && cur) l.Alpha = e;
                    else if (anim == "slide") { if (cur) l.Alpha = DimAlpha(s, 1) + (1f - DimAlpha(s, 1)) * e; else if (q == n - 1 && n > 1) l.Alpha *= e; else if (n == 1) l.Alpha = e; }
                    else if (anim == "words" && cur) l.Reveal = lyrU;
                }
                l.PhaseSec = cur && idx >= 0 ? Math.Max(0, posL - doc.T[idx]) : 0;
                l.Extra = (q == 0 && hdr > 0) ? Px(7, sc) : 0;
                if (l.S.Animated) fxAnim = true;
                lines.Add(l); lh.Add((int)Math.Ceiling(lpx * 1.34f));
                l.Box = new Rectangle(0, 0, 0, lh[lh.Count - 1]);
            }
            lyrN = n;
            // between changes nothing moves: one wake-up when the next line starts
            if (info.Playing) {
                int nx = idx + 1;
                if (nx < doc.Count) { double w = doc.T[nx] - posL; if (w > 0) p.WakeSec = w; }
            }
        }
        int gap = Px(3, sc), blockH = 0;
        for (int i = 0; i < lines.Count; i++) blockH += lh[i] + (i > 0 ? gap : 0) + lines[i].Extra;
        bool artOn = s.Art.On;
        int artSz = 0;
        if (artOn) {
            if (vert) artSz = Math.Min(W - 2 * pad, Px(s.Art.Size > 0 ? s.Art.Size : (W / sc - 2 * s.Pad), sc));
            else artSz = Px(s.Art.Size > 0 ? s.Art.Size : DefArt(lay), sc);
            artSz = Math.Max(8, artSz);
        }
        // playing bars: a badge on the cover, or a column at the left when there is no cover
        int eqH = 0, eqW = 0, eqPad = Px(5, sc);
        bool eqBadge = false, eqSide = false;
        if (s.Eq.On) {
            eqH = Px(s.Eq.Size > 0 ? s.Eq.Size : 14, sc); eqW = (int)Math.Round(eqH * 1.15f);
            if (artOn && artSz >= Px(44, sc)) eqBadge = true; else if (!artOn && !vert) eqSide = true;
        }
        int y, textX, textW;
        if (!vert) {
            textX = pad + (artOn ? artSz + Px(14, sc) : 0) + (eqSide ? eqW + Px(10, sc) : 0); textW = Math.Max(Px(40, sc), W - pad - textX);
            int rowH = Math.Max(Math.Max(artSz, blockH), eqSide ? eqH : 0);
            if (artOn) { p.HasArt = true; p.Art = new Rectangle(pad, pad + (rowH - artSz) / 2, artSz, artSz); }
            if (eqSide) { p.HasEq = true; p.Eq = new Rectangle(pad, pad + (rowH - eqH) / 2, eqW, eqH); }
            int ty = pad + (rowH - blockH) / 2;
            for (int i = 0; i < lines.Count; i++) { ty += lines[i].Extra; lines[i].Box = new Rectangle(textX, ty, textW, lh[i]); ty += lh[i] + gap; }
            y = pad + rowH;
        } else {
            textX = pad; textW = W - 2 * pad; y = pad;
            if (artOn) { p.HasArt = true; p.Art = new Rectangle((W - artSz) / 2, pad, artSz, artSz); y = pad + artSz + Px(12, sc); }
            for (int i = 0; i < lines.Count; i++) { y += lines[i].Extra; lines[i].Box = new Rectangle(textX, y, textW, lh[i]); y += lh[i] + gap; }
            if (lines.Count > 0) y -= gap;
        }
        if (eqBadge && p.HasArt) {
            int m = Px(6, sc), pw = eqW + 2 * eqPad, ph = eqH + 2 * eqPad;
            p.HasEq = true; p.EqBadge = true; p.Eq = new Rectangle(p.Art.X + m, p.Art.Bottom - m - ph, pw, ph);
        }
        bool hasAbove = p.HasArt || lines.Count > 0;
        double dur = info.DurationSec, pos = info.PositionNow();
        p.Frac = dur > 0 ? (float)Math.Max(0, Math.Min(1, pos / dur)) : 0f;
        if (s.Progress.On) {
            if (hasAbove) y += Px(vert ? 12 : 10, sc);
            int th = Math.Max(2, Px(s.ProgH, sc)), bh;
            switch (s.ProgStyle) {
                case "line": bh = Math.Max(1, Px(2, sc)); break;
                case "dots": bh = Px(8, sc); break;
                case "blocks": bh = Px(Math.Max(3, s.ProgH), sc); break;
                case "knob": bh = Math.Max(th, Px(Math.Max(10, s.ProgH * 2.6f), sc)); break;
                default: bh = th; break;
            }
            p.HasBar = true; p.Bar = new Rectangle(pad, y, W - 2 * pad, Math.Max(1, bh)); y += p.Bar.Height; hasAbove = true;
            if (s.Progress.Spec.Length > 0 && Slot(s.Progress.Spec, Color.White).Animated) fxAnim = true;
        }
        if (s.Time.On) {
            float tpx = (s.Time.Size > 0 ? s.Time.Size : 10) * sc;
            int th = (int)Math.Ceiling(tpx * 1.28f);
            if (hasAbove) y += Px(p.HasBar ? (s.ProgStyle == "knob" ? 0 : 3) : 8, sc);
            p.HasTime = true; p.TimeBox = new Rectangle(pad, y, W - 2 * pad, th); y += th; hasAbove = true;
            p.TimeL = FmtTime(pos); p.TimeR = dur > 0 ? FmtTime(dur) : "";
        }
        p.H = Math.Max(1, y + pad);
        if (lyrOnly && !lyr && !p.HasArt && !p.HasBar && !p.HasTime && lines.Count == 0) { p.W = 1; p.H = 1; p.Empty = true; }   // lyrics-only layout, nothing to sing: nothing shown
        // per element offsets
        Offset(ref p.Art, s.Art, sc); if (p.HasBar) Offset(ref p.Bar, s.Progress, sc); if (p.HasTime) Offset(ref p.TimeBox, s.Time, sc); if (p.HasEq) Offset(ref p.Eq, s.Eq, sc);
        int k = 0;
        for (int i = 0; i < 4; i++) {
            if (!on[i] || txt[i].Length == 0) continue;
            NpLine l = lines[k++]; Rectangle b = l.Box; Offset(ref b, els[i], sc); l.Box = b;
            bool over = l.W > b.Width;
            l.Marquee = s.Scroll == "always" || (s.Scroll == "auto" && over);
            if (l.Marquee) p.Animated = true;
        }
        int first = k;
        for (; k < lines.Count; k++) {   // lyric lines: the element's offset; only the current line scrolls
            NpLine l = lines[k]; Rectangle b = l.Box; Offset(ref b, s.Lyric, sc); l.Box = b;
            l.Marquee = l.Current && l.W > b.Width && s.Scroll != "off";
            if (l.Marquee) p.Animated = true;
        }
        if (lyrN > 0) {
            Rectangle top = lines[first].Box, bot = lines[lines.Count - 1].Box;
            int m = Px(3, sc) + s.TextEdge;
            p.LyricClip = Rectangle.FromLTRB(Math.Min(top.Left, bot.Left) - m, top.Top - m, Math.Max(top.Right, bot.Right) + m, bot.Bottom + m);
            if (anim == "slide" && lyrU < 1f) {   // the lines glide up from one row lower (a single line rises a little)
                int step = lyrN > 1 ? lines[first].Box.Height + gap : lines[first].Box.Height / 2;
                int dy = (int)Math.Round((1.0 - Ease(lyrU)) * step);
                for (int q = first; q < lines.Count; q++) { Rectangle b = lines[q].Box; b.Y += dy; lines[q].Box = b; }
            }
        }
        p.Lines = lines;
        // what moves: scrolling text, colour effects, the playing bars while it plays, an idle motion
        if (fxAnim || sText.Animated && s.Title.On || sSub.Animated && (s.Artist.On || s.Album.On || s.Time.On)) p.Animated = true;
        if (s.Time.On && ElemSlot(s.Time, sSub).Animated) p.Animated = true;
        if (Slot(s.AccentSpec, s.Accent).Animated && (p.HasBar || p.HasEq || s.BgStyle == "outline" || s.RimColor == "accent")) p.Animated = true;
        if (p.HasEq && info.Playing) p.Animated = true;
        if (s.Motion != null && s.Motion != "none") p.Animated = true;
        return p;
    }
    // Line change animation length: short for fade / slide; word by word lasts a little longer with more words.
    public static double LyricAnimSec(string anim, string line) {
        if (anim == "words") {
            int w = 1; foreach (char c in (line ?? "").Trim()) if (c == ' ') w++;
            return Math.Min(1.4, 0.25 + 0.09 * w);
        }
        return 0.32;
    }
    static float DimAlpha(NpStyle s, int d) { return d == 0 ? 1f : (s.LyricFade ? (d == 1 ? 0.55f : 0.32f) : 0.75f); }
    static double Ease(double p) { p = Math.Max(0, Math.Min(1, p)); return 1 - (1 - p) * (1 - p) * (1 - p); }
    static void Offset(ref Rectangle r, NpElem e, float sc) { r.X += (int)Math.Round(e.Dx * sc); r.Y += (int)Math.Round(e.Dy * sc); }
    static string Cap(string v) { v = (v ?? "").Replace("\r", " ").Replace("\n", " ").Replace("\t", " "); return v.Length > 300 ? v.Substring(0, 300) : v; }
    static string AppName(string id) {
        if (string.IsNullOrEmpty(id)) return "";
        string n = id; int b = n.LastIndexOf('!'); if (b >= 0 && b < n.Length - 1) n = n.Substring(b + 1);
        if (n.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) n = n.Substring(0, n.Length - 4);
        int d = n.LastIndexOf('.'); if (d >= 0 && d < n.Length - 1 && n.IndexOf('_') < 0) n = n.Substring(d + 1);
        if (n.Length > 0) n = char.ToUpper(n[0]) + n.Substring(1);
        return n;
    }

    public static Bitmap Render(NpStyle s, NpInfo info, Bitmap art, double tSec) { return Paint(Plan(s, info), s, art, tSec, false); }

    // The clock the colour effects use: the shared overlay clock (same phase as the other overlays) or the card's own time.
    public static double FxTime(NpStyle s, double tSec) { return s.FxClock >= 0 ? s.FxClock : (s.SyncFx ? ColorMode.Clock : tSec); }

    public static Bitmap Paint(NpPlan p, NpStyle s, Bitmap art, double tSec, bool edit) {
        var bmp = new Bitmap(Math.Max(1, p.W), Math.Max(1, p.H), PixelFormat.Format32bppPArgb);
        if (p.Empty) return bmp;
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.Half; g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.AntiAlias;
            float sc = p.Sc; double clk = FxTime(s, tSec);
            Color dom = s.CoverColors ? NpArt.Dominant(art) : Color.Empty; bool lightBg = LightBg(s);
            ColorSlot acc = AccentSlot(s, dom);
            var panel = new RectangleF(0.5f, 0.5f, p.W - 1f, p.H - 1f);
            float rad = Math.Max(0, Math.Min(p.Radius, Math.Min(panel.Width, panel.Height) / 2f));
            if (s.BgStyle == "solid") {
                int a = Math.Max(0, Math.Min(255, s.BgAlpha * 255 / 100));
                Color c1 = ColorFx.Lerp(s.Bg, lightBg ? Color.Black : Color.White, 0.05), c2 = s.Bg;
                if (!dom.IsEmpty) { Color tint = NpArt.Tune(dom, lightBg); c1 = ColorFx.Lerp(s.Bg, tint, lightBg ? 0.24 : 0.34); c2 = ColorFx.Lerp(s.Bg, tint, 0.05); }
                using (var path = Th.Round(panel, rad))
                using (var lg = new LinearGradientBrush(panel, Color.FromArgb(a, c1), Color.FromArgb(a, c2), 32f)) {
                    g.FillPath(lg, path);
                    if (s.Rim) {
                        if (s.RimColor == "accent") using (Brush rb = FxPaint.SlotBrush(acc, panel, panel, clk, 0.9f)) using (var pen = new Pen(rb, Math.Max(1f, 1.5f * sc))) g.DrawPath(pen, path);
                        else using (var pen = new Pen(lightBg ? Color.FromArgb(30, 0, 0, 0) : Color.FromArgb(34, 255, 255, 255), 1f)) g.DrawPath(pen, path);
                    }
                }
            } else if (s.BgStyle == "outline") {
                float w = Math.Max(1f, 2f * sc);
                var r2 = new RectangleF(w / 2f, w / 2f, p.W - w, p.H - w);
                using (var path = Th.Round(r2, Math.Max(0, Math.Min(rad, Math.Min(r2.Width, r2.Height) / 2f))))
                using (Brush ob = FxPaint.SlotBrush(acc, r2, r2, clk, 1f))
                using (var pen = new Pen(ob, w)) g.DrawPath(pen, path);
            }
            if (p.HasArt) DrawArt(g, p.Art, art, s, acc, sc);
            if (p.HasEq) DrawEq(g, p, ElemSlot(s.Eq, acc), clk, tSec);
            foreach (NpLine l in p.Lines) DrawLine(g, l, s, p, tSec, clk);
            if (p.HasBar) DrawBar(g, p, s, ElemSlot(s.Progress, acc), clk);
            if (p.HasTime) {
                Font f = NpFonts.Get(s.Font, (s.Time.Size > 0 ? s.Time.Size : 10) * sc, false);
                ColorSlot ts = ElemSlot(s.Time, Slot(s.SubSpec, s.Sub));
                RectangleF tb = p.TimeBox;
                using (Brush br = ts.Animated ? FxPaint.SlotBrush(ts, tb, tb, clk, 1f) : new SolidBrush(ts.Fixed)) {
                    var fl = new StringFormat(Trim); fl.Alignment = StringAlignment.Near;
                    var fr = new StringFormat(Trim); fr.Alignment = StringAlignment.Far;
                    g.DrawString(p.TimeL, f, br, p.TimeBox, fl);
                    if (p.TimeR.Length > 0) g.DrawString(p.TimeR, f, br, p.TimeBox, fr);
                }
            }
            if (!edit && s.Motion == "shimmer") DrawShimmer(g, panel, rad, s, tSec);
            if (edit) using (var pen = new Pen(Color.FromArgb(230, 255, 255, 255), 1.5f)) { pen.DashPattern = new float[] { 4f, 3f }; g.DrawRectangle(pen, 1, 1, p.W - 3, p.H - 3); }
        }
        return bmp;
    }

    // A soft light band sweeping across the card now and then (flat, no blur).
    static void DrawShimmer(Graphics g, RectangleF panel, float rad, NpStyle s, double t) {
        double sp = 0.5 + Math.Max(1, Math.Min(10, s.MotionSpeed)) * 0.25, period = 5.5 / sp, u = (t % period) / period;
        if (u > 0.4) return;
        double q = u / 0.4; q = q * q * (3 - 2 * q);
        float bw = panel.Width * 0.30f, x0 = (float)(panel.X - bw + (panel.Width + bw * 2) * q), skew = panel.Height * 0.35f;
        using (var path = Th.Round(panel, rad)) {
            var old = g.Save(); g.SetClip(path, CombineMode.Intersect);
            var pts = new PointF[] { new PointF(x0 + skew, panel.Y), new PointF(x0 + bw + skew, panel.Y), new PointF(x0 + bw, panel.Bottom), new PointF(x0, panel.Bottom) };
            using (var lg = new LinearGradientBrush(new PointF(x0, 0), new PointF(x0 + bw + skew, 0), Color.Transparent, Color.Transparent)) {
                var cb = new ColorBlend(3); cb.Colors = new Color[] { Color.FromArgb(0, 255, 255, 255), Color.FromArgb(54, 255, 255, 255), Color.FromArgb(0, 255, 255, 255) }; cb.Positions = new float[] { 0f, 0.5f, 1f };
                lg.InterpolationColors = cb; g.FillPolygon(lg, pts);
            }
            g.Restore(old);
        }
    }

    static void DrawArt(Graphics g, Rectangle r, Bitmap art, NpStyle s, ColorSlot acc, float sc) {
        using (var path = new GraphicsPath()) {
            if (s.ArtShape == "circle") path.AddEllipse(r);
            else if (s.ArtShape == "square") path.AddRectangle(r);
            else using (var rp = Th.Round(new RectangleF(r.X, r.Y, r.Width, r.Height), r.Width * 0.18f)) path.AddPath(rp, false);
            // soft drop shadow (flat layers, no blur)
            if (r.Width >= 28) for (int i = 5; i >= 1; i--) {
                var sr = new RectangleF(r.X - i * 0.7f * sc, r.Y - i * 0.7f * sc + 2f * sc, r.Width + i * 1.4f * sc, r.Height + i * 1.4f * sc);
                using (var sp = new GraphicsPath()) {
                    if (s.ArtShape == "circle") sp.AddEllipse(sr);
                    else if (s.ArtShape == "square") sp.AddRectangle(sr);
                    else using (var rp = Th.Round(sr, sr.Width * 0.18f)) sp.AddPath(rp, false);
                    using (var b = new SolidBrush(Color.FromArgb(13, 0, 0, 0))) g.FillPath(b, sp);
                }
            }
            var old = g.Save();
            g.SetClip(path, CombineMode.Intersect);
            if (art != null) {
                int side = Math.Min(art.Width, art.Height);
                var src = new Rectangle((art.Width - side) / 2, (art.Height - side) / 2, side, side);
                g.DrawImage(art, r, src, GraphicsUnit.Pixel);
            } else {
                Color top = ColorFx.Lerp(s.Bg, acc.Fixed, 0.55), bot = ColorFx.Lerp(s.Bg, acc.Fixed, 0.12);
                using (var lg = new LinearGradientBrush(r, Color.FromArgb(255, top), Color.FromArgb(255, bot), 55f)) g.FillRectangle(lg, r);
                // a plain music note
                float u = r.Width / 24f; float cx = r.X + r.Width * 0.5f, cy = r.Y + r.Height * 0.5f;
                using (var br = new SolidBrush(Color.FromArgb(200, 255, 255, 255)))
                using (var pen = new Pen(Color.FromArgb(200, 255, 255, 255), Math.Max(1f, 1.6f * u))) {
                    g.FillEllipse(br, cx - 5.5f * u, cy + 2f * u, 5f * u, 4f * u);
                    g.FillEllipse(br, cx + 2f * u, cy + 0.5f * u, 5f * u, 4f * u);
                    g.DrawLine(pen, cx - 1f * u, cy + 4f * u, cx - 1f * u, cy - 6f * u);
                    g.DrawLine(pen, cx + 6.5f * u, cy + 2.5f * u, cx + 6.5f * u, cy - 7.5f * u);
                    g.DrawLine(pen, cx - 1f * u, cy - 6f * u, cx + 6.5f * u, cy - 7.5f * u);
                }
            }
            g.Restore(old);
            using (var pen = new Pen(Color.FromArgb(36, 255, 255, 255), 1f)) g.DrawPath(pen, path);
        }
    }

    // Four bars that dance while it plays (and rest low when it does not).
    static void DrawEq(Graphics g, NpPlan p, ColorSlot slot, double clk, double t) {
        Rectangle r = p.Eq, inner = r;
        if (p.EqBadge) {
            using (var path = Th.Round(new RectangleF(r.X, r.Y, r.Width, r.Height), r.Height / 2f)) using (var b = new SolidBrush(Color.FromArgb(150, 0, 0, 0))) g.FillPath(b, path);
            int bp = (int)Math.Round(5 * p.Sc); inner = Rectangle.Inflate(r, -bp, -bp);
        }
        if (inner.Width < 4 || inner.Height < 3) return;
        int n = 4; float gap = Math.Max(1f, inner.Width * 0.14f), bw = (inner.Width - gap * (n - 1)) / n;
        for (int i = 0; i < n; i++) {
            double h = p.Playing ? 0.30 + 0.70 * (0.5 + 0.5 * Math.Sin(t * (5.2 + i * 1.7) + i * 1.9)) * (0.65 + 0.35 * Math.Sin(t * 2.3 + i * 0.8)) : 0.22;
            h = Math.Max(0.18, Math.Min(1.0, h));
            float bh = Math.Max(2f, (float)(inner.Height * h));
            var bar = new RectangleF(inner.X + i * (bw + gap), inner.Bottom - bh, bw, bh);
            using (Brush br = FxPaint.SlotBrush(slot, inner, bar, clk, 1f)) using (var bp = Th.Round(bar, Math.Min(bw / 2f, bh / 2f))) g.FillPath(br, bp);
        }
    }

    static void DrawLine(Graphics g, NpLine l, NpStyle s, NpPlan p, double t, double clk) {
        var old = g.Save();
        g.SetClip(l.Box, CombineMode.Intersect);
        if (l.Lyric && !p.LyricClip.IsEmpty) g.SetClip(p.LyricClip, CombineMode.Intersect);
        float x = l.Box.X, y = l.Box.Y;
        if (l.Marquee) {
            float speed = Math.Max(10, s.ScrollSpeed) * p.Sc, cycle = l.W + p.MarqueeGap, pause = 1.6f, run = cycle / speed, period = pause + run;
            float ph = (float)((l.Lyric ? l.PhaseSec : t) % period), off = ph < pause ? 0f : (ph - pause) * speed;
            for (int k = 0; k < 2; k++) DrawText(g, l, x - off + k * cycle, y, s, clk, new RectangleF(l.Box.X, l.Box.Y, l.Box.Width, l.Box.Height));
        } else if (l.W <= l.Box.Width) {
            float dx = l.Center ? (l.Box.Width - l.W) / 2f : (l.Right ? l.Box.Width - l.W : 0f);
            DrawText(g, l, x + dx, y, s, clk, new RectangleF(x + dx, y, Math.Max(1f, l.W), l.Box.Height));
        } else {
            DrawTextRect(g, l, s, clk);
        }
        g.Restore(old);
    }
    static Brush TextBr(NpLine l, RectangleF frame, double clk) {
        if (l.S.Animated || (l.S.Fx != null && l.S.Spatial)) return FxPaint.SlotBrush(l.S, frame, frame, clk, l.Alpha);
        Color c = l.S.Fixed; return new SolidBrush(l.Alpha >= 0.999f ? c : Color.FromArgb((int)Math.Round(c.A * l.Alpha), c.R, c.G, c.B));
    }
    static void DrawText(Graphics g, NpLine l, float x, float y, NpStyle s, double clk, RectangleF frame) {
        if (l.Reveal < 1f && !l.Marquee) { DrawWords(g, l, x, y, s, clk, frame); return; }
        if (s.TextEdge > 0) {
            Color ec = Color.FromArgb((int)(200 * l.Alpha), 0, 0, 0);
            using (var eb = new SolidBrush(ec)) {
                float e = s.TextEdge;
                foreach (float[] d in new float[][] { new float[] { -e, 0 }, new float[] { e, 0 }, new float[] { 0, -e }, new float[] { 0, e }, new float[] { -e, -e }, new float[] { e, e }, new float[] { -e, e }, new float[] { e, -e } })
                    g.DrawString(l.Text, l.F, eb, x + d[0], y + d[1], Free);
            }
        }
        using (Brush br = TextBr(l, frame, clk)) g.DrawString(l.Text, l.F, br, x, y, Free);
    }
    // Word by word: each word fades in and rises 3 px, one after the other (only while the line comes in).
    static void DrawWords(Graphics g, NpLine l, float x, float y, NpStyle s, double clk, RectangleF frame) {
        string[] w = l.Text.Split(' ');
        float keep = l.Alpha, u = l.Reveal, span = 0.45f, step = w.Length > 1 ? (1f - span) / (w.Length - 1) : 0f;
        var sb = new System.Text.StringBuilder();
        string text = l.Text;
        try {
            for (int i = 0; i < w.Length; i++) {
                float a = Math.Max(0f, Math.Min(1f, (u - i * step) / span));
                float wx = x + (sb.Length > 0 ? Measure(sb.ToString(), l.F) : 0f);
                sb.Append(w[i]).Append(' ');
                if (a <= 0f || w[i].Length == 0) continue;
                l.Alpha = keep * a; l.Text = w[i];
                float rise = (1f - a) * 3f * Math.Max(0.5f, l.F.Size / 16f);
                if (s.TextEdge > 0) {
                    using (var eb = new SolidBrush(Color.FromArgb((int)(200 * l.Alpha), 0, 0, 0))) {
                        float e = s.TextEdge;
                        foreach (float[] d in new float[][] { new float[] { -e, 0 }, new float[] { e, 0 }, new float[] { 0, -e }, new float[] { 0, e }, new float[] { -e, -e }, new float[] { e, e }, new float[] { -e, e }, new float[] { e, -e } })
                            g.DrawString(l.Text, l.F, eb, wx + d[0], y + rise + d[1], Free);
                    }
                }
                using (Brush br = TextBr(l, frame, clk)) g.DrawString(l.Text, l.F, br, wx, y + rise, Free);
            }
        } finally { l.Alpha = keep; l.Text = text; }
    }
    static void DrawTextRect(Graphics g, NpLine l, NpStyle s, double clk) {
        var rf = new RectangleF(l.Box.X, l.Box.Y, l.Box.Width, l.Box.Height + 4);
        if (s.TextEdge > 0) {
            using (var eb = new SolidBrush(Color.FromArgb((int)(200 * l.Alpha), 0, 0, 0))) {
                float e = s.TextEdge;
                foreach (float[] d in new float[][] { new float[] { -e, 0 }, new float[] { e, 0 }, new float[] { 0, -e }, new float[] { 0, e } })
                    g.DrawString(l.Text, l.F, eb, new RectangleF(rf.X + d[0], rf.Y + d[1], rf.Width, rf.Height), Trim);
            }
        }
        using (Brush br = TextBr(l, rf, clk)) g.DrawString(l.Text, l.F, br, rf, Trim);
    }

    static void DrawBar(Graphics g, NpPlan p, NpStyle s, ColorSlot fill, double clk) {
        Rectangle r = p.Bar; float f = p.Frac;
        Color tc = s.Text;
        Color track = Color.FromArgb(60, tc.R, tc.G, tc.B);
        switch (s.ProgStyle) {
            case "line": {
                using (var tb = new SolidBrush(track)) g.FillRectangle(tb, r);
                var fr = new RectangleF(r.X, r.Y, (float)Math.Round(r.Width * f), r.Height);
                if (fr.Width > 0) using (Brush fb = FxPaint.SlotBrush(fill, r, fr, clk, 1f)) g.FillRectangle(fb, fr);
                break;
            }
            case "dots": {
                int n = 16; float d = r.Height; float step = n > 1 ? (r.Width - d) / (n - 1) : 0;
                for (int i = 0; i < n; i++) {
                    bool on = f > 0 && (i + 0.5f) / n <= f + 0.5f / n;
                    var dr = new RectangleF(r.X + i * step, r.Y, d, d);
                    if (on) using (Brush b = FxPaint.SlotBrush(fill, r, dr, clk, 1f)) g.FillEllipse(b, dr);
                    else using (var b = new SolidBrush(track)) g.FillEllipse(b, dr);
                }
                break;
            }
            case "blocks": {
                int n = 20; float gap = Math.Max(1f, 2f * p.Sc); float w = (r.Width - gap * (n - 1)) / n;
                for (int i = 0; i < n; i++) {
                    bool on = f > 0 && (i + 1) / (float)n <= f + 0.5f / n;
                    var br2 = new RectangleF(r.X + i * (w + gap), r.Y, w, r.Height);
                    if (on) using (Brush b = FxPaint.SlotBrush(fill, r, br2, clk, 1f)) g.FillRectangle(b, br2);
                    else using (var b = new SolidBrush(track)) g.FillRectangle(b, br2);
                }
                break;
            }
            default: {
                bool knob = s.ProgStyle == "knob";
                float h = Math.Max(2f, (float)Math.Round(s.ProgH * p.Sc)); float rad = h / 2f;
                float cy = r.Y + r.Height / 2f, ty = cy - h / 2f;
                float kd = knob ? r.Height : 0f, kr = kd / 2f;
                float tx0 = r.X + (knob ? kr : 0f), tw = r.Width - (knob ? kd : 0f);
                var trackR = new RectangleF(tx0, ty, tw, h);
                using (var tp = Th.Round(trackR, rad)) using (var tb = new SolidBrush(track)) g.FillPath(tb, tp);
                float fw = tw * f;
                if (fw > 0.5f) {
                    var fillR = new RectangleF(tx0, ty, Math.Max(h, fw), h);
                    using (Brush fb = FxPaint.SlotBrush(fill, trackR, fillR, clk, 1f)) using (var fp = Th.Round(fillR, rad)) g.FillPath(fb, fp);
                }
                if (knob) {
                    float kx = tx0 + fw, kdd = Math.Max(8f, kd * 0.86f), rr = kdd / 2f;
                    using (var sb = new SolidBrush(Color.FromArgb(70, 0, 0, 0))) g.FillEllipse(sb, kx - rr - 1f, cy - rr + 0.5f, kdd + 2f, kdd + 2f);
                    using (var kb = new SolidBrush(Color.FromArgb(255, tc.R, tc.G, tc.B))) g.FillEllipse(kb, kx - rr, cy - rr, kdd, kdd);
                }
                break;
            }
        }
    }
}

public class NpWindow : OverlayForm {
    public NpStyle Style = new NpStyle();
    public NpInfo Info = new NpInfo();
    public int PermX = 1000, PermY = 1000;
    public event EventHandler PositionCommitted;
    public int Renders;                            // tests
    NpPlan plan; Bitmap art; string artKey = "";
    int phase;                                     // 0 hidden, 1 entering, 2 shown, 3 exiting
    DateTime phaseAt = DateTime.UtcNow, shownAt = DateTime.UtcNow;
    System.Windows.Forms.Timer tm = new System.Windows.Forms.Timer();
    bool edit, drag; Point pos, grab;

    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x80 | 0x8 | 0x08000000; if (!edit) p.ExStyle |= 0x20; return p; }   // layered, toolwindow, topmost, noactivate (+ click-through)
    }
    public NpWindow() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = new Size(10, 10);
        tm.Interval = 33;
        tm.Tick += delegate { Tick(); };
    }
    // (streamer mode: OverlayForm.OnHandleCreated guards the window on the overlay thread)
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; }   // never takes the focus
        base.WndProc(ref m);
    }
    static class Native {
        [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
        [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    }
    public bool EditMode {
        get { return edit; }
        set {
            if (edit == value) return;
            if (OverlayThread.Hop(delegate { EditMode = value; })) return;
            edit = value;
            if (IsHandleCreated) { int ex = Native.GetWindowLong(Handle, -20); ex = value ? (ex & ~0x20) : (ex | 0x20); Native.SetWindowLong(Handle, -20, ex); }
            Cursor = value ? Cursors.SizeAll : Cursors.Default;
            if (!value) drag = false;
            SyncTimer(); if (Visible) { Replan(); Place(); Render(); }
        }
    }
    public bool TimerRunning { get { return tm.Enabled; } }
    public int Phase { get { return phase; } }
    public Point Spot { get { return pos; } }
    public Size CardSize { get { return plan == null ? Size.Empty : new Size(plan.W, plan.H); } }
    double T { get { return (DateTime.UtcNow - shownAt).TotalSeconds; } }

    // New look / new reading. The card is redrawn when it is on screen.
    public void Apply(NpStyle s, NpInfo i) {
        if (OverlayThread.Hop(delegate { Apply(s, i); })) return;
        Style = s ?? Style; Info = i ?? Info;
        if (Info.ArtKey != artKey || (art == null && Info.ArtBytes != null)) {
            if (art != null) { art.Dispose(); art = null; }
            artKey = Info.ArtKey; art = NpArt.Decode(Info.ArtBytes);
        }
        if (Visible) { Replan(); if (!drag) Place(); Render(); }   // never moved back under the hand while it is being dragged
        SyncTimer();
    }
    void Replan() { plan = NpRenderer.Plan(Style, Info); }
    protected override void ScreenChanged() { if (!drag) Place(); }
    public void Place() {
        if (OverlayThread.Hop(delegate { Place(); })) return;
        if (plan == null) Replan();
        Rectangle a = ScreenFit.Primary; Size b = new Size(plan.W, plan.H);
        int ox = Style.OffX, oy = Style.OffY; Point p;
        switch (Style.Anchor) {
            case "tl": p = new Point(a.X + ox, a.Y + oy); break;
            case "tr": p = new Point(a.Right - b.Width - ox, a.Y + oy); break;
            case "bl": p = new Point(a.X + ox, a.Bottom - b.Height - oy); break;
            case "tc": p = new Point(a.X + (a.Width - b.Width) / 2, a.Y + oy); break;
            case "bc": p = new Point(a.X + (a.Width - b.Width) / 2, a.Bottom - b.Height - oy); break;
            case "free": p = ScreenFit.At(a, b, PermX, PermY); break;
            default: p = new Point(a.Right - b.Width - ox, a.Bottom - b.Height - oy); break;
        }
        pos = ScreenFit.Clamp(p, b, a);
    }
    // Shows (entrance) or hides (exit animation, then Hide) the card.
    public void SetShown(bool want) {
        if (OverlayThread.Hop(delegate { SetShown(want); })) return;
        if (want) {
            if (phase == 1 || phase == 2) return;
            if (!Visible) { Replan(); Place(); }
            phaseAt = DateTime.UtcNow;
            if (phase == 0) shownAt = DateTime.UtcNow;
            phase = Style.Enter == "none" || edit ? 2 : 1;
            if (!Visible) Show();
            Render(); SyncTimer();
        } else {
            if (phase == 0 || phase == 3) return;
            if (Style.Exit == "none" || edit || !Visible) { phase = 0; if (Visible) Hide(); SyncTimer(); return; }
            phase = 3; phaseAt = DateTime.UtcNow; SyncTimer(); Render();
        }
    }
    public bool IsShown { get { return phase == 1 || phase == 2; } }
    void Tick() {
        if (IsDisposed) { tm.Stop(); return; }
        double e = (DateTime.UtcNow - phaseAt).TotalMilliseconds, d = Math.Max(60, Style.AnimMs);
        if (phase == 1 && e >= d) phase = 2;
        else if (phase == 3 && e >= d) { phase = 0; Hide(); SyncTimer(); return; }
        Render(); SyncTimer();
    }
    bool Moving { get { return plan != null && plan.Animated; } }
    void SyncTimer() {
        bool want = !IsDisposed && Visible && (phase == 1 || phase == 3 || (phase == 2 && Moving));
        int iv = Th.LowFx ? 66 : 33;   // efficiency mode: ~15 fps
        // nothing moves but a lyric line is due: one tick when it starts (that frame starts its short animation)
        if (!want && !IsDisposed && Visible && phase == 2 && plan != null && plan.WakeSec > 0) { want = true; iv = WakeMs(plan.WakeSec); }
        if (tm.Interval != iv) tm.Interval = iv;
        if (want && !tm.Enabled) tm.Start(); else if (!want && tm.Enabled) tm.Stop();
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTimer(); if (Visible) Render(); }
    public static int WakeMs(double sec) { return (int)Math.Max(15, Math.Min(60000, Math.Ceiling(sec * 1000) + 8)); }
    public int TimerInterval { get { return tm.Interval; } }   // tests
    static double Ease(double p) { p = Math.Max(0, Math.Min(1, p)); return 1 - (1 - p) * (1 - p) * (1 - p); }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (!IsHandleCreated || IsDisposed || !Visible) return;
        if (plan == null) Replan(); else plan = NpRenderer.Plan(Style, Info);
        Renders++; OverlayThread.Frame();
        double tt = T;
        using (Bitmap fr = NpRenderer.Paint(plan, Style, art, tt, edit)) {
            double e = 1; string fx = "none";
            double d = Math.Max(60, Style.AnimMs), el = (DateTime.UtcNow - phaseAt).TotalMilliseconds;
            if (!edit && phase == 1) { e = Ease(el / d); fx = Style.Enter; }
            else if (!edit && phase == 3) { e = 1 - Ease(el / d); fx = Style.Exit; }
            int al = (int)Math.Round(255.0 * Math.Max(20, Math.Min(100, Style.Opacity)) / 100.0);
            Point at = pos; Bitmap src = fr; Bitmap tmp = null;
            if (fx == "fade" || fx == "pop" || fx == "slide") al = (int)Math.Round(al * e);
            // idle motion (not while placing the card)
            double mk = 1.0; string mo = edit ? "none" : (Style.Motion ?? "none");
            if (mo != "none") {
                double hz = 0.12 + Math.Max(1, Math.Min(10, Style.MotionSpeed)) * 0.07, w = Math.Sin(2 * Math.PI * hz * tt);
                if (mo == "float") at = new Point(at.X, at.Y + (int)Math.Round(w * 3.5 * plan.Sc));
                else if (mo == "breathe") al = (int)Math.Round(al * (0.80 + 0.20 * (0.5 + 0.5 * w)));
                else if (mo == "pulse") mk = 0.982 + 0.018 * w;   // never larger than the card's own bitmap
            }
            if (fx == "slide") {
                Rectangle a = ScreenFit.Primary; int dir = (pos.X + plan.W / 2) < a.X + a.Width / 2 ? -1 : 1;
                at = new Point(at.X + (int)Math.Round(dir * 28 * plan.Sc * (1 - e)), at.Y);
            } else if (fx == "pop" || mk != 1.0) {
                double k = (fx == "pop" ? 0.88 + 0.12 * e : 1.0) * mk;
                tmp = new Bitmap(fr.Width, fr.Height, PixelFormat.Format32bppPArgb);
                using (var g = Graphics.FromImage(tmp)) {
                    g.Clear(Color.Transparent); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.Half;
                    float w = (float)(fr.Width * k), h = (float)(fr.Height * k);
                    g.DrawImage(fr, (fr.Width - w) / 2f, (fr.Height - h) / 2f, w, h);
                }
                src = tmp;
            }
            try { LayeredWin.Push(Handle, src, at, edit ? 255 : al); } finally { if (tmp != null) tmp.Dispose(); }
        }
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (edit && e.Button == MouseButtons.Left) { drag = true; grab = new Point(Cursor.Position.X - pos.X, Cursor.Position.Y - pos.Y); Capture = true; }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag && plan != null) { pos = ScreenFit.Clamp(new Point(Cursor.Position.X - grab.X, Cursor.Position.Y - grab.Y), new Size(plan.W, plan.H), ScreenFit.Primary); Render(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (drag && plan != null) {
            drag = false; Capture = false;
            ScreenFit.ToPerm(ScreenFit.Primary, new Size(plan.W, plan.H), pos, out PermX, out PermY);
            OverlayThread.Raise(PositionCommitted, this);   // PowerShell handlers run on the main thread
        }
        base.OnMouseUp(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;   // the timer belongs to the overlay thread
        if (disposing) { tm.Stop(); tm.Dispose(); if (art != null) { art.Dispose(); art = null; } }
        base.Dispose(disposing);
    }
}

// The page preview: the card at real size (smaller only when it does not fit) over a dark game-like picture.
public class NpPreview : Control {
    public NpStyle Style = new NpStyle();
    public NpInfo Info = NpInfo.Sample();
    Bitmap art; string artKey = "";
    System.Windows.Forms.Timer tm = new System.Windows.Forms.Timer(); DateTime t0 = DateTime.UtcNow;
    public NpPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        ShotButton.Attach(this);
        tm.Interval = 33; tm.Tick += delegate { if (!Visible || !IsHandleCreated) { tm.Stop(); return; } Invalidate(); };
    }
    public void Set(NpStyle s, NpInfo i) {
        Style = s ?? Style; Info = i ?? Info;
        if (Info.ArtKey != artKey || (art == null && Info.ArtBytes != null)) {
            if (art != null) { art.Dispose(); art = null; }
            artKey = Info.ArtKey; art = NpArt.Decode(Info.ArtBytes);
        }
        Sync(); Invalidate();
    }
    void Sync() {
        SyncFrom(IsHandleCreated && Visible && !IsDisposed ? NpRenderer.Plan(Style, Info) : null);
    }
    void SyncFrom(NpPlan p) {
        bool want = false; int iv = 33;
        if (p != null && IsHandleCreated && Visible && !IsDisposed) {
            if (p.Animated) want = true; else if (p.WakeSec > 0) { want = true; iv = NpWindow.WakeMs(p.WakeSec); }
        }
        if (tm.Interval != iv) tm.Interval = iv;
        if (want && !tm.Enabled) tm.Start(); else if (!want && tm.Enabled) tm.Stop();
    }
    public bool TimerRunning { get { return tm.Enabled; } }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Sync(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Sync(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        g.Clear(Th.BgOf(this));
        using (var path = Th.Round(new RectangleF(0, 0, Width - 1, Height - 1), 10)) {
            var old = g.Save(); g.SetClip(path);
            ScreenPic.Paint(g, new Rectangle(0, 0, Width, Height), InputPreview.Surface, 0);   // the user's own screen behind
            g.Restore(old);
        }
        NpPlan p = NpRenderer.Plan(Style, Info);
        SyncFrom(p);   // animating: next frame; else one wake-up for the next lyric line
        using (Bitmap fr = NpRenderer.Paint(p, Style, art, (DateTime.UtcNow - t0).TotalSeconds, false)) {
            float k = Math.Min(1f, Math.Min((Width - 24f) / fr.Width, (Height - 24f) / fr.Height));
            float w = fr.Width * k, h = fr.Height * k;
            using (var ia = new ImageAttributes()) {
                var cm = new ColorMatrix(); cm.Matrix33 = Math.Max(0.2f, Math.Min(1f, Style.Opacity / 100f)); ia.SetColorMatrix(cm);
                g.DrawImage(fr, new Rectangle((int)((Width - w) / 2f), (int)((Height - h) / 2f), (int)Math.Round(w), (int)Math.Round(h)), 0, 0, fr.Width, fr.Height, GraphicsUnit.Pixel, ia);
            }
        }
    }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Stop(); tm.Dispose(); if (art != null) { art.Dispose(); art = null; } } base.Dispose(disposing); }
}
