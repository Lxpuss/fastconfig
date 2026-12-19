// EXPERIMENTAL: Discord's mute state through Discord's own local connection (RPC over the named pipe discord-ipc-N).
// Needs the player's OWN free Discord developer application (application ID + client secret, redirect http://127.0.0.1) and
// Discord running. Discord's RPC is a private beta: it works for the application's owner / testers. The first connection asks
// for approval inside Discord. Nothing here was verified against a live Discord by the author (see docs\BACKLOG.md).
//   DiscordFrames  the pipe framing (opcode, length, UTF-8 JSON), pure and tested.
//   MiniJson       a tiny strict JSON reader / writer (no extra assembly needed).
//   DiscordRpc     background thread: connect, handshake, AUTHORIZE (user approves) -> token -> AUTHENTICATE ->
//                  GET_VOICE_SETTINGS + SUBSCRIBE VOICE_SETTINGS_UPDATE. State is always one honest word + one sentence.
// Off = no thread, no pipe. Tokens are handed to the module (TokenVersion) which stores them protected for this Windows user.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Pipes;
using System.Net;
using System.Text;
using System.Threading;

public static class DiscordFrames {
    public const int Handshake = 0, Frame = 1, Close = 2, Ping = 3, Pong = 4, MaxPayload = 1 << 20;
    public static byte[] Encode(int op, string json) {
        byte[] p = Encoding.UTF8.GetBytes(json ?? "");
        byte[] b = new byte[8 + p.Length];
        BitConverter.GetBytes(op).CopyTo(b, 0); BitConverter.GetBytes(p.Length).CopyTo(b, 4); Buffer.BlockCopy(p, 0, b, 8, p.Length);
        return b;
    }
    // Reads one frame from buf[0..count). Returns the bytes used, 0 = more bytes needed, -1 = not a valid frame.
    public static int TryDecode(byte[] buf, int count, out int op, out string json) {
        op = -1; json = null;
        if (count < 8) return 0;
        op = BitConverter.ToInt32(buf, 0); int len = BitConverter.ToInt32(buf, 4);
        if (op < 0 || op > 4 || len < 0 || len > MaxPayload) return -1;
        if (count < 8 + len) return 0;
        try { json = new UTF8Encoding(false, true).GetString(buf, 8, len); } catch (Exception) { return -1; }
        return 8 + len;
    }
}

public static class MiniJson {
    public static object Parse(string s) {
        if (s == null || s.Length > DiscordFrames.MaxPayload) throw new FormatException("size");
        int i = 0; object o = Val(s, ref i, 0); Ws(s, ref i);
        if (i != s.Length) throw new FormatException("trailing");
        return o;
    }
    static void Ws(string s, ref int i) { while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) i++; }
    static object Val(string s, ref int i, int depth) {
        if (depth > 24) throw new FormatException("depth");
        Ws(s, ref i); if (i >= s.Length) throw new FormatException("end");
        char c = s[i];
        if (c == '{') {
            var d = new Dictionary<string, object>(); i++; Ws(s, ref i);
            if (i < s.Length && s[i] == '}') { i++; return d; }
            while (true) {
                Ws(s, ref i); if (i >= s.Length || s[i] != '"') throw new FormatException("key");
                string k = Str(s, ref i); Ws(s, ref i);
                if (i >= s.Length || s[i] != ':') throw new FormatException("colon"); i++;
                d[k] = Val(s, ref i, depth + 1); Ws(s, ref i);
                if (i >= s.Length) throw new FormatException("end");
                if (s[i] == ',') { i++; continue; }
                if (s[i] == '}') { i++; return d; }
                throw new FormatException("object");
            }
        }
        if (c == '[') {
            var l = new List<object>(); i++; Ws(s, ref i);
            if (i < s.Length && s[i] == ']') { i++; return l; }
            while (true) {
                l.Add(Val(s, ref i, depth + 1)); Ws(s, ref i);
                if (i >= s.Length) throw new FormatException("end");
                if (s[i] == ',') { i++; continue; }
                if (s[i] == ']') { i++; return l; }
                throw new FormatException("array");
            }
        }
        if (c == '"') return Str(s, ref i);
        if (string.CompareOrdinal(s, i, "true", 0, 4) == 0) { i += 4; return true; }
        if (string.CompareOrdinal(s, i, "false", 0, 5) == 0) { i += 5; return false; }
        if (string.CompareOrdinal(s, i, "null", 0, 4) == 0) { i += 4; return null; }
        int st = i; while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) i++;
        double n; if (i == st || !double.TryParse(s.Substring(st, i - st), NumberStyles.Float, CultureInfo.InvariantCulture, out n)) throw new FormatException("value");
        return n;
    }
    static string Str(string s, ref int i) {
        var sb = new StringBuilder(); i++;
        while (true) {
            if (i >= s.Length) throw new FormatException("string");
            char c = s[i++];
            if (c == '"') return sb.ToString();
            if (c != '\\') { sb.Append(c); continue; }
            if (i >= s.Length) throw new FormatException("string");
            char e = s[i++];
            switch (e) {
                case 'n': sb.Append('\n'); break; case 'r': sb.Append('\r'); break; case 't': sb.Append('\t'); break;
                case 'b': sb.Append('\b'); break; case 'f': sb.Append('\f'); break;
                case '/': case '\\': case '"': sb.Append(e); break;
                case 'u': {
                    int v; if (i + 4 > s.Length || !int.TryParse(s.Substring(i, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out v)) throw new FormatException("escape");
                    sb.Append((char)v); i += 4; break; }
                default: throw new FormatException("escape");
            }
        }
    }
    public static string Quote(string s) {
        var sb = new StringBuilder("\"");
        foreach (char c in s ?? "") {
            if (c == '"' || c == '\\') sb.Append('\\').Append(c);
            else if (c < 32) sb.Append("\\u").Append(((int)c).ToString("x4"));
            else sb.Append(c);
        }
        return sb.Append('"').ToString();
    }
    // Walks "a.b.c" through dictionaries; null when missing.
    public static object Get(object o, string path) {
        foreach (string k in path.Split('.')) {
            var d = o as Dictionary<string, object>; if (d == null || !d.TryGetValue(k, out o)) return null;
        }
        return o;
    }
    public static string Text(object o, string path) { object v = Get(o, path); return v == null ? "" : Convert.ToString(v, CultureInfo.InvariantCulture); }
    public static bool Bool(object o, string path) { object v = Get(o, path); return v is bool && (bool)v; }
}

public sealed class DiscordRpc : IDisposable {
    public string ClientId = "", ClientSecret = "", AccessToken = "", RefreshToken = "";
    public const string Redirect = "http://127.0.0.1";
    volatile string state = "off", detail = ""; volatile bool muted, deaf; long version, tokenVersion;
    Thread th; volatile bool stop; Stream pipe; readonly object gate = new object();
    public event Action Changed;
    public string State { get { return state; } }       // off | setup | no-discord | connecting | approve | authenticating | connected | error
    public string Detail { get { return detail; } }
    public bool Connected { get { return state == "connected"; } }
    public bool Muted { get { return muted || deaf; } }
    public long Version { get { return Interlocked.Read(ref version); } }
    public long TokenVersion { get { return Interlocked.Read(ref tokenVersion); } }
    public bool Running { get { return th != null && th.IsAlive; } }
    public static bool ValidClientId(string s) { if (s == null || s.Length < 15 || s.Length > 25) return false; foreach (char c in s) if (c < '0' || c > '9') return false; return true; }
    public static string StateText(string st, string detail) {
        switch (st) {
            case "off": return global::L.T("Off.");
            case "setup": return string.IsNullOrEmpty(detail) ? global::L.T("Enter your application ID and client secret.") : detail;
            case "no-discord": return global::L.T("Not connected: Discord is not running.");
            case "connecting": return global::L.T("Connecting to Discord...");
            case "approve": return global::L.T("Waiting: approve the request in Discord.");
            case "authenticating": return global::L.T("Signing in to Discord...");
            case "connected": return global::L.T("Connected.");
            default: return string.IsNullOrEmpty(detail) ? global::L.T("Not connected.") : global::L.F("Not connected: {0}", detail);
        }
    }
    public string Text { get { return StateText(state, detail); } }
    void Set(string st, string d) {
        if (state == st && detail == d) return;
        state = st; detail = d ?? ""; if (st != "connected") { muted = false; deaf = false; }
        Interlocked.Increment(ref version); Raise();
    }
    void Raise() { Action h = Changed; if (h != null) { try { h(); } catch (Exception) { } } }

    public void Start() {
        lock (gate) {
            if (Running) return;
            stop = false;
            if (!ValidClientId(ClientId)) { Set("setup", global::L.T("Enter your Discord application ID (numbers only).")); return; }
            Set("connecting", "");
            th = new Thread(Run); th.IsBackground = true; th.Name = "DiscordRpc"; th.Priority = ThreadPriority.BelowNormal; th.Start();
        }
    }
    public void Stop() {
        stop = true;
        Stream p = pipe; try { if (p != null) p.Dispose(); } catch (Exception) { }
        Thread t = th; th = null;
        if (t != null && t.IsAlive && Thread.CurrentThread != t) t.Join(2000);
        Set("off", "");
    }
    public void Dispose() { Stop(); }

    void Run() {
        int wait = 3000;
        while (!stop) {
            try { Session(); wait = 3000; }
            catch (Exception e) { if (!stop) Set("error", Short(e.Message)); wait = Math.Min(30000, wait * 2); }
            for (int w = 0; w < wait && !stop; w += 100) Thread.Sleep(100);
        }
    }
    static string Short(string s) { s = (s ?? "").Replace('\r', ' ').Replace('\n', ' '); return s.Length > 120 ? s.Substring(0, 120) : s; }

    NamedPipeClientStream Open() {
        for (int i = 0; i < 10; i++) {
            NamedPipeClientStream p = null;
            try { p = new NamedPipeClientStream(".", "discord-ipc-" + i, PipeDirection.InOut, PipeOptions.Asynchronous); p.Connect(150); return p; }
            catch (Exception) { try { if (p != null) p.Dispose(); } catch (Exception) { } }
        }
        return null;
    }
    void Send(int op, string json) { byte[] b = DiscordFrames.Encode(op, json); pipe.Write(b, 0, b.Length); pipe.Flush(); }
    // One frame, or null on timeout. Throws when the pipe closed.
    object Read(int timeoutMs, out int op) {
        op = -1; int end = Environment.TickCount + timeoutMs;
        while (!stop) {
            string json; int used = DiscordFrames.TryDecode(rbuf, have, out op, out json);
            if (used < 0) throw new IOException("Unexpected data from Discord");
            if (used > 0) {
                Buffer.BlockCopy(rbuf, used, rbuf, 0, have - used); have -= used;
                if (string.IsNullOrEmpty(json)) return new Dictionary<string, object>();
                return MiniJson.Parse(json);
            }
            if (pend == null) pend = pipe.ReadAsync(rbuf, have, Math.Min(4096, rbuf.Length - have));
            while (!pend.Wait(100)) { if (stop || Environment.TickCount - end >= 0) return null; }   // a pending read is kept for the next call
            int n = pend.Result; pend = null;
            if (n <= 0) throw new IOException("Discord closed the connection");
            have += n;
        }
        return null;
    }
    byte[] rbuf = new byte[DiscordFrames.MaxPayload + 8 + 4096]; int have; System.Threading.Tasks.Task<int> pend;
    int nonce;
    string Cmd(string cmd, string args) { nonce++; Send(DiscordFrames.Frame, "{\"cmd\":" + MiniJson.Quote(cmd) + ",\"args\":" + args + ",\"nonce\":\"" + nonce + "\"}"); return nonce.ToString(); }

    void Session() {
        if (!ValidClientId(ClientId)) { Set("setup", global::L.T("Enter your Discord application ID (numbers only).")); Thread.Sleep(1000); return; }
        NamedPipeClientStream p = Open();
        if (p == null) { Set("no-discord", ""); return; }
        pipe = p;
        try {
            Set("connecting", "");
            Send(DiscordFrames.Handshake, "{\"v\":1,\"client_id\":" + MiniJson.Quote(ClientId) + "}");
            int op; object m = Read(5000, out op);
            if (m == null || MiniJson.Text(m, "evt") != "READY") throw new IOException("Discord did not answer the handshake");
            Set("authenticating", "");
            bool ok = false;
            if (AccessToken.Length > 0) ok = Authenticate(AccessToken);
            if (!ok) {
                AccessToken = "";
                if (RefreshToken.Length > 0 && ClientSecret.Length > 0) { try { Exchange("refresh_token", RefreshToken); ok = Authenticate(AccessToken); } catch (Exception) { ok = false; } }
            }
            if (!ok) {
                if (ClientSecret.Length == 0) { Set("setup", global::L.T("Enter your application's client secret.")); Thread.Sleep(2000); return; }
                string code = Authorize();
                if (code == null) return;
                Set("authenticating", "");
                Exchange("authorization_code", code);
                if (!Authenticate(AccessToken)) throw new IOException("Discord refused the sign-in");
            }
            Set("connected", "");
            Cmd("GET_VOICE_SETTINGS", "{}");
        } catch (Exception) { try { p.Dispose(); } catch (Exception) { } pipe = null; throw; }
        try {   // SUBSCRIBE carries the event name at the top level
            nonce++; Send(DiscordFrames.Frame, "{\"cmd\":\"SUBSCRIBE\",\"evt\":\"VOICE_SETTINGS_UPDATE\",\"args\":{},\"nonce\":\"" + nonce + "\"}");
            while (!stop) {
                int op; object m = Read(30000, out op);
                if (m == null) { if (stop) break; Send(DiscordFrames.Ping, "{}"); continue; }
                if (op == DiscordFrames.Close) throw new IOException("Discord closed the connection");
                if (op == DiscordFrames.Ping) { Send(DiscordFrames.Pong, "{}"); continue; }
                Handle(m);
            }
        } finally { try { p.Dispose(); } catch (Exception) { } pipe = null; }
    }
    bool Authenticate(string token) {
        string n = Cmd("AUTHENTICATE", "{\"access_token\":" + MiniJson.Quote(token) + "}");
        for (int i = 0; i < 6 && !stop; i++) {
            int op; object m = Read(5000, out op); if (m == null) return false;
            if (MiniJson.Text(m, "nonce") != n) continue;
            return MiniJson.Text(m, "evt") != "ERROR" && MiniJson.Get(m, "data.user") != null;
        }
        return false;
    }
    string Authorize() {
        Set("approve", "");
        string n = Cmd("AUTHORIZE", "{\"client_id\":" + MiniJson.Quote(ClientId) + ",\"scopes\":[\"rpc\",\"rpc.voice.read\"]}");
        int end = Environment.TickCount + 120000;
        while (!stop && Environment.TickCount - end < 0) {
            int op; object m = Read(2000, out op); if (m == null) continue;
            if (MiniJson.Text(m, "nonce") != n) continue;
            if (MiniJson.Text(m, "evt") == "ERROR") { Set("error", Short(MiniJson.Text(m, "data.message"))); Thread.Sleep(5000); return null; }
            string c = MiniJson.Text(m, "data.code"); if (c.Length > 0) return c;
        }
        if (!stop) Set("error", global::L.T("No answer in Discord (request not approved)."));
        return null;
    }
    void Exchange(string grant, string value) {
        if (!NetGate.Try()) throw new IOException(global::L.T("Offline: the Discord link needs the internet."));
        try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; } catch (Exception) { }
        var rq = (HttpWebRequest)WebRequest.Create("https://discord.com/api/oauth2/token");
        rq.Method = "POST"; rq.ContentType = "application/x-www-form-urlencoded"; rq.Timeout = 10000; rq.ReadWriteTimeout = 10000; rq.UserAgent = "FastConfig";
        string body = "client_id=" + Uri.EscapeDataString(ClientId) + "&client_secret=" + Uri.EscapeDataString(ClientSecret) + "&grant_type=" + grant + "&" + (grant == "refresh_token" ? "refresh_token=" : "code=") + Uri.EscapeDataString(value) + "&redirect_uri=" + Uri.EscapeDataString(Redirect);
        byte[] b = Encoding.UTF8.GetBytes(body);
        using (Stream s = rq.GetRequestStream()) s.Write(b, 0, b.Length);
        string txt;
        try { using (var rs = (HttpWebResponse)rq.GetResponse()) using (var r = new StreamReader(rs.GetResponseStream(), Encoding.UTF8)) txt = r.ReadToEnd(); }
        catch (WebException e) { throw new IOException("Discord token request failed (" + (e.Response == null ? e.Status.ToString() : ((int)((HttpWebResponse)e.Response).StatusCode).ToString()) + ")"); }
        ApplyToken(txt);
    }
    // Token answer -> fields (public for tests).
    public void ApplyToken(string json) {
        object o = MiniJson.Parse(json);
        string a = MiniJson.Text(o, "access_token"), r = MiniJson.Text(o, "refresh_token");
        if (a.Length == 0 || a.Length > 400 || r.Length > 400) throw new IOException("Discord sent no access token");
        AccessToken = a; if (r.Length > 0) RefreshToken = r;
        Interlocked.Increment(ref tokenVersion);
    }
    // One message from Discord (public for tests): voice settings answer / update.
    public void Handle(object m) {
        string cmd = MiniJson.Text(m, "cmd"), evt = MiniJson.Text(m, "evt");
        if ((cmd == "GET_VOICE_SETTINGS" && evt != "ERROR") || evt == "VOICE_SETTINGS_UPDATE") {
            object d = MiniJson.Get(m, "data"); if (d == null) return;
            bool mu = MiniJson.Bool(d, "mute"), de = MiniJson.Bool(d, "deaf");
            if (mu != muted || de != deaf) { muted = mu; deaf = de; Interlocked.Increment(ref version); Raise(); }
        }
    }
    public void TestSetState(string st, string d, bool mute) { state = st; detail = d; muted = mute; Interlocked.Increment(ref version); Raise(); }
}
