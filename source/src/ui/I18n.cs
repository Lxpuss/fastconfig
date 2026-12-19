// FastConfig language layer (docs\I18N-PLAN.md). One dictionary shared by PowerShell (src\core\I18n.ps1: Tx, Txn,
// Format-*) and the C# controls (L.T / L.F / L.N). English is the key and the fallback: lang\<lang>\*.json holds flat
// { "English text": "translation" } objects; a missing entry shows the English text, never a key.
//   Context:  L.T("Off", "mode") looks up "Off#mode" (one English word, two meanings in French).
//   Plural:   L.N(n, "{0} app", "{0} apps") looks up "{0} app|{0} apps" -> "{0} appli|{0} applis".
// First file in the native list (src\native\Loader.ps1): every other C# file may call it. ASCII only on purpose:
// French characters live in the json files.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

public static class L {
    static Dictionary<string, string> table = new Dictionary<string, string>(StringComparer.Ordinal);
    static string lang = "en";
    static CultureInfo culture = CultureInfo.InvariantCulture;
    static readonly object gate = new object();
    static readonly List<string> missing = new List<string>();
    static readonly HashSet<string> missingSet = new HashSet<string>(StringComparer.Ordinal);
    static readonly List<string> errors = new List<string>();

    // On: every lookup that finds nothing is kept (fr screenshot run, I18nTests). Off by default (no cost).
    public static bool Record;
    public static string Lang { get { return lang; } }
    public static CultureInfo Culture { get { return culture; } }
    public static int Count { get { return table.Count; } }
    public static double LoadMs;

    public static string[] MissingKeys() { lock (gate) { return missing.ToArray(); } }
    public static void ClearMissing() { lock (gate) { missing.Clear(); missingSet.Clear(); } }
    public static string[] Errors() { lock (gate) { return errors.ToArray(); } }
    public static bool Has(string key) { return key != null && table.ContainsKey(key); }
    public static Dictionary<string, string> Snapshot() { return new Dictionary<string, string>(table, StringComparer.Ordinal); }

    // Back to English (empty table, invariant culture).
    public static void Reset() {
        table = new Dictionary<string, string>(StringComparer.Ordinal);
        lang = "en"; culture = CultureInfo.InvariantCulture;
        lock (gate) { errors.Clear(); }
        ClearMissing();
    }

    // Reads every lang\<lng>\*.json (file name order). Returns the number of entries. English, a missing folder or no
    // file at all = English. A bad file is skipped (Errors()), the others still load. Never throws.
    public static int Load(string folder, string lng) {
        System.Diagnostics.Stopwatch sw = System.Diagnostics.Stopwatch.StartNew();
        Reset();
        string want = (lng ?? "").Trim().ToLowerInvariant();
        if (want.Length == 0 || want == "en") { LoadMs = sw.Elapsed.TotalMilliseconds; return 0; }
        Dictionary<string, string> t = new Dictionary<string, string>(StringComparer.Ordinal);
        int files = 0;
        try {
            string dir = Path.Combine(folder ?? "", want);
            if (!Directory.Exists(dir)) { AddError("folder missing: " + dir); LoadMs = sw.Elapsed.TotalMilliseconds; return 0; }   /*i18n-ok*/
            string[] list = Directory.GetFiles(dir, "*.json");
            Array.Sort(list, StringComparer.OrdinalIgnoreCase);
            foreach (string f in list) {
                string err;
                Dictionary<string, string> one = ParseFlat(File.ReadAllText(f, Encoding.UTF8), out err);
                if (one == null) { AddError(Path.GetFileName(f) + ": " + err); continue; }
                files++;
                foreach (KeyValuePair<string, string> kv in one) {
                    string old;
                    if (t.TryGetValue(kv.Key, out old)) { if (old != kv.Value) AddError(Path.GetFileName(f) + ": \"" + kv.Key + "\" already has another value"); continue; }   /*i18n-ok*/
                    t[kv.Key] = kv.Value;
                }
            }
        } catch (Exception e) { AddError(e.Message); }
        if (files == 0) { LoadMs = sw.Elapsed.TotalMilliseconds; return 0; }
        table = t; lang = want; culture = MakeCulture(want);
        LoadMs = sw.Elapsed.TotalMilliseconds;
        return t.Count;
    }

    static void AddError(string s) { lock (gate) { errors.Add(s); } }

    static CultureInfo MakeCulture(string lng) {
        try {
            CultureInfo c = (CultureInfo)CultureInfo.GetCultureInfo(lng == "fr" ? "fr-FR" : lng).Clone();
            if (lng == "fr") {
                c.NumberFormat.NumberGroupSeparator = "\u202F";
                c.NumberFormat.PercentGroupSeparator = "\u202F";
            }
            return c;
        } catch (Exception) { return CultureInfo.InvariantCulture; }
    }

    static void Miss(string key) {
        if (!Record || lang == "en") return;
        lock (gate) { if (missingSet.Add(key)) missing.Add(key); }
    }

    // ---------- lookups ----------
    public static string T(string en) {
        if (string.IsNullOrEmpty(en) || lang == "en") return en;
        string v;
        if (table.TryGetValue(en, out v) && v.Length > 0) return v;
        Miss(en);
        return en;
    }
    // "en#ctx" first, then the plain "en" entry (a context entry is only needed where the meaning differs).
    public static string T(string en, string ctx) {
        if (string.IsNullOrEmpty(ctx)) return T(en);
        if (string.IsNullOrEmpty(en) || lang == "en") return en;
        string v, k = en + "#" + ctx;
        if (table.TryGetValue(k, out v) && v.Length > 0) return v;
        if (table.TryGetValue(en, out v) && v.Length > 0) return v;
        Miss(k);
        return en;
    }
    // string.Format with the UI culture on the translated text; a broken translation falls back to the English one.
    public static string F(string en, params object[] a) {
        string s = T(en);
        try { return string.Format(culture, s, a ?? new object[0]); }
        catch (FormatException) {
            try { return string.Format(CultureInfo.InvariantCulture, en, a ?? new object[0]); } catch (FormatException) { return en; }
        }
    }
    // The plural form for n, translated, not formatted. en: n == 1 -> one; fr: n == 0 or 1 -> one.
    public static string Pick(long n, string one, string other) {
        if (lang != "en") {
            string v, k = one + "|" + other;
            if (table.TryGetValue(k, out v) && v.Length > 0) {
                int bar = v.IndexOf('|');
                if (bar > 0 && bar < v.Length - 1) return (IsOne(n) ? v.Substring(0, bar) : v.Substring(bar + 1));
            }
            Miss(k);
        }
        return n == 1 ? one : other;
    }
    static bool IsOne(long n) { return lang == "fr" ? (n == 0 || n == 1) : n == 1; }
    // Pick + format: {0} is n.
    public static string N(long n, string one, string other) {
        string s = Pick(n, one, other);
        try { return string.Format(culture, s, n); }
        catch (FormatException) { return string.Format(CultureInfo.InvariantCulture, n == 1 ? one : other, n); }
    }

    // ---------- display formats (parsing and files stay invariant) ----------
    public static string Num(double v, string fmt) { return v.ToString(string.IsNullOrEmpty(fmt) ? "0" : fmt, culture); }
    public static string Pct(double v) { return Pct(v, "0"); }
    public static string Pct(double v, string fmt) {
        string n = v.ToString(string.IsNullOrEmpty(fmt) ? "0" : fmt, culture);
        return lang == "fr" ? n + "\u202F%" : n + "%";
    }
    // Same output as Format-Bytes (src\core\Performance.ps1) in English: 3.2 GB / 5.0 MB / 12 KB / 12 bytes.
    public static string Bytes(long b) {
        bool fr = lang == "fr";
        string sp = fr ? "\u00A0" : " ";
        if (b >= 1073741824L) return (b / 1073741824.0).ToString("0.0", culture) + sp + (fr ? "Go" : "GB");   /*i18n-ok*/
        if (b >= 1048576L) return (b / 1048576.0).ToString("0.0", culture) + sp + (fr ? "Mo" : "MB");   /*i18n-ok*/
        if (b >= 1024L) return (b / 1024.0).ToString("0", culture) + sp + (fr ? "Ko" : "KB");   /*i18n-ok*/
        return b.ToString(culture) + sp + (fr ? "octets" : "bytes");
    }
    public static string Date(DateTime d, string fmt) { return d.ToString(string.IsNullOrEmpty(fmt) ? "d MMM yyyy" : fmt, culture); }

    // ---------- flat JSON reader: { "key": "value", ... } (string keys and values only) ----------
    public static Dictionary<string, string> ParseFlat(string json, out string error) {
        error = null;
        Dictionary<string, string> d = new Dictionary<string, string>(StringComparer.Ordinal);
        if (json == null) { error = "empty"; return null; }
        int i = 0, n = json.Length;
        if (n > 0 && json[0] == '\uFEFF') i = 1;
        Ws(json, ref i);
        if (i >= n || json[i] != '{') { error = "expected { at " + i; return null; }   /*i18n-ok*/
        i++; Ws(json, ref i);
        if (i < n && json[i] == '}') { i++; Ws(json, ref i); if (i != n) { error = "text after } at " + i; return null; } return d; }   /*i18n-ok*/
        while (true) {
            string k = Str(json, ref i, out error); if (k == null) return null;
            Ws(json, ref i);
            if (i >= n || json[i] != ':') { error = "expected : at " + i; return null; }   /*i18n-ok*/
            i++; Ws(json, ref i);
            string v = Str(json, ref i, out error); if (v == null) { if (error == null) error = "value of \"" + k + "\" is not a string"; return null; }   /*i18n-ok*/
            if (d.ContainsKey(k)) { error = "duplicate key \"" + k + "\""; return null; }   /*i18n-ok*/
            d[k] = v;
            Ws(json, ref i);
            if (i < n && json[i] == ',') { i++; Ws(json, ref i); continue; }
            if (i < n && json[i] == '}') { i++; break; }
            error = "expected , or } at " + i; return null;   /*i18n-ok*/
        }
        Ws(json, ref i);
        if (i != n) { error = "text after } at " + i; return null; }   /*i18n-ok*/
        return d;
    }
    static void Ws(string s, ref int i) { while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) i++; }
    static string Str(string s, ref int i, out string error) {
        error = null;
        if (i >= s.Length || s[i] != '"') { error = "expected \" at " + i; return null; }   /*i18n-ok*/
        i++;
        StringBuilder b = new StringBuilder();
        while (i < s.Length) {
            char c = s[i++];
            if (c == '"') return b.ToString();
            if (c != '\\') { b.Append(c); continue; }
            if (i >= s.Length) break;
            char e = s[i++];
            switch (e) {
                case '"': b.Append('"'); break;
                case '\\': b.Append('\\'); break;
                case '/': b.Append('/'); break;
                case 'b': b.Append('\b'); break;
                case 'f': b.Append('\f'); break;
                case 'n': b.Append('\n'); break;
                case 'r': b.Append('\r'); break;
                case 't': b.Append('\t'); break;
                case 'u':
                    int cp;
                    if (i + 4 > s.Length || !int.TryParse(s.Substring(i, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out cp)) { error = "bad \\u escape at " + i; return null; }   /*i18n-ok*/
                    b.Append((char)cp); i += 4; break;
                default: error = "bad escape at " + i; return null;   /*i18n-ok*/
            }
        }
        error = "unterminated string";   /*i18n-ok*/
        return null;
    }
}
