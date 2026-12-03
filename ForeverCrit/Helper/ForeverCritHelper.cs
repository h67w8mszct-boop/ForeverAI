// ForeverCrit helper.
//
// Reads the combat log files World of Warcraft: Forever writes
// (Logs\WoWCombatLog-*.txt while combat logging is on) and keeps, per
// character, the biggest normal hit and the biggest crit of every spell and of
// the auto attack. The result goes to
//
//   ..\Records.lua                 read by the addon at login and on /reload
//   ForeverCrit Records.html       a page that refreshes itself
//
// It only reads the log files and writes files in the addon folder. It never
// touches the game process or its window.
//
// Compiled and started by helper.ps1; all paths follow from where this folder is.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public static class ForeverCritHelper
{
	class Rec { public long Amount, Id, Time; public string Target; }
	class Spell { public string Name; public bool Tick; public Rec Hit, Crit; }
	class Chr
	{
		public string Name; public long Since, Asof;
		public SortedDictionary<string, Spell> Spells = new SortedDictionary<string, Spell>(StringComparer.Ordinal);
	}

	const int PollMs = 500;
	const int MaxChunk = 32 * 1024 * 1024;      // bytes of log read per pass
	const long AutoAttack = 6603;
	const int Mine = 0x1, Player = 0x400;       // unit flags: affiliation "mine", type "player"
	static readonly TimeSpan Keep = TimeSpan.FromHours(1);   // a finished log file is deleted once it is this old

	static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);
	static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
	static readonly Regex Stamp = new Regex(@"^(\d+)/(\d+)/(\d+) (\d+):(\d+):(\d+)(?:\.\d+)?([+-][\d.]+)?");

	static string logs, outLua, outHtml, stateFile, errorFile, lastError;
	static Dictionary<string, long> files = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
	static SortedDictionary<string, Chr> chars = new SortedDictionary<string, Chr>(StringComparer.Ordinal);
	static bool dirty = true;   // records not yet written out (true at start: write once)

	static void Note(Exception e)
	{
		try
		{
			string text = e.ToString();
			if (text == lastError) return;   // the same trouble every pass is reported once
			lastError = text;
			File.AppendAllText(errorFile, DateTime.Now.ToString("s") + " " + text + "\r\n");
		}
		catch { }
	}

	static void WriteAtomic(string file, string text)
	{
		string tmp = file + ".tmp";
		File.WriteAllText(tmp, text, Utf8);
		if (File.Exists(file)) File.Replace(tmp, file, null); else File.Move(tmp, file);
	}

	// ------------------------------------------------------------------
	// State: how far every log file is read, and the records found so far.
	// ------------------------------------------------------------------

	static string Flat(string s) { return (s ?? "").Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' '); }

	static void LoadState()
	{
		if (!File.Exists(stateFile)) return;
		foreach (string line in File.ReadAllLines(stateFile, Utf8))
		{
			string[] p = line.Split('\t');
			if (p[0] == "F" && p.Length >= 3) files[p[1]] = long.Parse(p[2], Inv);
			else if (p[0] == "C" && p.Length >= 5)
			{
				Chr c = new Chr();
				c.Name = p[2]; c.Since = long.Parse(p[3], Inv); c.Asof = long.Parse(p[4], Inv);
				chars[p[1]] = c;
			}
			else if (p[0] == "S" && p.Length >= 10 && chars.ContainsKey(p[1]))
			{
				Chr c = chars[p[1]];
				Spell sp;
				if (!c.Spells.TryGetValue(p[2], out sp))
				{
					sp = new Spell(); sp.Name = p[3]; sp.Tick = (p[4] == "1");
					c.Spells[p[2]] = sp;
				}
				Rec r = new Rec();
				r.Amount = long.Parse(p[6], Inv); r.Id = long.Parse(p[7], Inv); r.Time = long.Parse(p[8], Inv); r.Target = p[9];
				if (p[5] == "crit") sp.Crit = r; else sp.Hit = r;
			}
		}
	}

	static void SaveState()
	{
		StringBuilder b = new StringBuilder();
		foreach (KeyValuePair<string, long> f in files) b.Append("F\t").Append(f.Key).Append('\t').Append(f.Value).Append('\n');
		foreach (KeyValuePair<string, Chr> c in chars)
		{
			b.Append("C\t").Append(c.Key).Append('\t').Append(Flat(c.Value.Name)).Append('\t')
				.Append(c.Value.Since).Append('\t').Append(c.Value.Asof).Append('\n');
			foreach (KeyValuePair<string, Spell> s in c.Value.Spells)
			{
				for (int i = 0; i < 2; i++)
				{
					Rec r = (i == 0) ? s.Value.Hit : s.Value.Crit;
					if (r == null) continue;
					b.Append("S\t").Append(c.Key).Append('\t').Append(Flat(s.Key)).Append('\t').Append(Flat(s.Value.Name)).Append('\t')
						.Append(s.Value.Tick ? "1" : "0").Append('\t').Append(i == 0 ? "hit" : "crit").Append('\t')
						.Append(r.Amount).Append('\t').Append(r.Id).Append('\t').Append(r.Time).Append('\t').Append(Flat(r.Target)).Append('\n');
				}
			}
		}
		WriteAtomic(stateFile, b.ToString());
	}

	// ------------------------------------------------------------------
	// Parsing
	// ------------------------------------------------------------------

	// Splits one log line body at its commas; names are quoted and may hold commas.
	static List<string> Fields(string s)
	{
		List<string> list = new List<string>(40);
		StringBuilder cur = new StringBuilder();
		bool quoted = false;
		for (int i = 0; i < s.Length; i++)
		{
			char ch = s[i];
			if (ch == '"') quoted = !quoted;
			else if (ch == ',' && !quoted) { list.Add(cur.ToString()); cur.Length = 0; }
			else cur.Append(ch);
		}
		list.Add(cur.ToString());
		return list;
	}

	static long Num(string s)
	{
		long n;
		if (long.TryParse(s, NumberStyles.Integer, Inv, out n)) return n;
		double d;
		if (double.TryParse(s, NumberStyles.Float, Inv, out d)) return (long)d;
		return 0;
	}

	// "11/20/2026 13:15:31.263-5" -> seconds since 1970 (the suffix is the UTC offset in hours).
	static long Epoch(string stamp)
	{
		Match m = Stamp.Match(stamp);
		if (!m.Success) return 0;
		try
		{
			DateTime t = new DateTime(int.Parse(m.Groups[3].Value), int.Parse(m.Groups[1].Value), int.Parse(m.Groups[2].Value),
				int.Parse(m.Groups[4].Value), int.Parse(m.Groups[5].Value), int.Parse(m.Groups[6].Value), DateTimeKind.Utc);
			double offset = 0;
			if (m.Groups[7].Success) double.TryParse(m.Groups[7].Value, NumberStyles.Float, Inv, out offset);
			return (long)Math.Round((t - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds - offset * 3600);
		}
		catch { return 0; }
	}

	// Feeds one log line into the records. Returns true if a record changed.
	static bool Feed(string line)
	{
		if (line.IndexOf("_DAMAGE,", StringComparison.Ordinal) < 0) return false;
		int cut = line.IndexOf("  ", StringComparison.Ordinal);
		if (cut < 0) return false;
		List<string> f = Fields(line.Substring(cut + 2));
		string ev = f[0];
		if (f.Count < 20) return false;

		// Damage events end in: amount, baseAmount, overkill, school, resisted,
		// blocked, absorbed, critical, glancing, crushing; spell events add one
		// more field behind that. Counting from the end works with and without
		// advanced logging.
		long id; string name; bool tick = false; int tail;
		if (ev == "SWING_DAMAGE")
		{
			id = AutoAttack; name = "Attack"; tail = f.Count - 10;
		}
		else if (ev == "SPELL_DAMAGE" || ev == "RANGE_DAMAGE" || ev == "SPELL_PERIODIC_DAMAGE")
		{
			id = Num(f[9]); name = f[10];
			tick = (ev == "SPELL_PERIODIC_DAMAGE");
			tail = f.Count - 11;
		}
		else return false;

		string hex = f[3].StartsWith("0x", StringComparison.OrdinalIgnoreCase) ? f[3].Substring(2) : f[3];
		int flags;
		if (!int.TryParse(hex, NumberStyles.HexNumber, Inv, out flags)) return false;
		if ((flags & Mine) == 0 || (flags & Player) == 0) return false;   // someone else, or a pet

		long amount = Num(f[tail]);
		if (amount <= 0 || id == 0 || name.Length == 0) return false;
		bool crit = (f[tail + 7] == "1");
		long when = Epoch(line.Substring(0, cut));
		string guid = f[1];

		Chr c;
		if (!chars.TryGetValue(guid, out c))
		{
			c = new Chr(); c.Since = when; c.Asof = when;
			chars[guid] = c;
		}
		c.Name = f[2];
		if (when != 0 && (c.Since == 0 || when < c.Since)) c.Since = when;
		if (when > c.Asof) c.Asof = when;

		string key = name + (tick ? " (tick)" : "");
		Spell sp;
		if (!c.Spells.TryGetValue(key, out sp))
		{
			sp = new Spell(); sp.Name = name; sp.Tick = tick;
			c.Spells[key] = sp;
		}
		Rec old = crit ? sp.Crit : sp.Hit;
		if (old != null && old.Amount >= amount) return false;
		Rec r = new Rec(); r.Amount = amount; r.Id = id; r.Time = when; r.Target = f[6];
		if (crit) sp.Crit = r; else sp.Hit = r;
		return true;
	}

	// ------------------------------------------------------------------
	// Output
	// ------------------------------------------------------------------

	static string LuaString(string s)
	{
		StringBuilder b = new StringBuilder("\"");
		foreach (char ch in s ?? "")
		{
			if (ch == '\\' || ch == '"') b.Append('\\').Append(ch);
			else if (ch < ' ') b.Append(' ');
			else b.Append(ch);
		}
		return b.Append('"').ToString();
	}

	static string LuaRecord(Rec r)
	{
		return "{ amount = " + r.Amount + ", id = " + r.Id + ", time = " + r.Time + ", target = " + LuaString(r.Target) + " }";
	}

	static void WriteLua()
	{
		StringBuilder b = new StringBuilder();
		b.Append("-- Written by the ForeverCrit helper from the combat log. Do not edit; it is overwritten.\n");
		b.Append("ForeverCritLog = {\n");
		foreach (KeyValuePair<string, Chr> c in chars)
		{
			b.Append("\t[").Append(LuaString(c.Key)).Append("] = { since = ").Append(c.Value.Since)
				.Append(", asof = ").Append(c.Value.Asof).Append(", spells = {\n");
			foreach (Spell sp in c.Value.Spells.Values)
			{
				b.Append("\t\t{ name = ").Append(LuaString(sp.Name)).Append(", tick = ").Append(sp.Tick ? "true" : "false");
				if (sp.Hit != null) b.Append(", hit = ").Append(LuaRecord(sp.Hit));
				if (sp.Crit != null) b.Append(", crit = ").Append(LuaRecord(sp.Crit));
				b.Append(" },\n");
			}
			b.Append("\t} },\n");
		}
		b.Append("}\n");
		WriteAtomic(outLua, b.ToString());
	}

	static string Esc(string s)
	{
		return (s ?? "").Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace("\"", "&quot;");
	}

	static long Best(Spell sp)
	{
		return Math.Max(sp.Hit != null ? sp.Hit.Amount : 0, sp.Crit != null ? sp.Crit.Amount : 0);
	}

	static void WriteHtml()
	{
		StringBuilder b = new StringBuilder();
		b.Append("<!doctype html><html><head><meta charset=utf-8><meta http-equiv=refresh content=3>"
			+ "<title>ForeverCrit Records</title><style>"
			+ "body{background:#16181c;color:#e6e6e6;font:15px Segoe UI,sans-serif;margin:24px}"
			+ "h2{color:#ff8040;font-size:18px}table{border-collapse:collapse;min-width:340px}"
			+ "th,td{padding:5px 14px;border-bottom:1px solid #2c3036;text-align:right}"
			+ "th:first-child,td:first-child{text-align:left}th{color:#9aa0a8;font-weight:normal}"
			+ ".c{color:#ffd24a;font-weight:600}p{color:#7c838c;font-size:12px}"
			+ "</style></head><body>");
		if (chars.Count == 0) b.Append("<p>No hits in the combat log yet.</p>");
		foreach (Chr c in chars.Values)
		{
			List<KeyValuePair<string, Spell>> rows = new List<KeyValuePair<string, Spell>>(c.Spells);
			rows.Sort(delegate(KeyValuePair<string, Spell> x, KeyValuePair<string, Spell> y) { return Best(y.Value).CompareTo(Best(x.Value)); });
			b.Append("<h2>").Append(Esc(c.Name)).Append("</h2><table><tr><th>Ability</th><th>Normal</th><th>Crit</th></tr>");
			foreach (KeyValuePair<string, Spell> r in rows)
			{
				b.Append("<tr><td>").Append(Esc(r.Key)).Append("</td><td>")
					.Append(r.Value.Hit != null ? r.Value.Hit.Amount.ToString(Inv) : "-").Append("</td><td class=c>")
					.Append(r.Value.Crit != null ? r.Value.Crit.Amount.ToString(Inv) : "-").Append("</td></tr>");
			}
			DateTime asof = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(c.Asof).ToLocalTime();
			b.Append("</table><p>Log read up to ").Append(Esc(asof.ToString())).Append("</p>");
		}
		b.Append("</body></html>");
		WriteAtomic(outHtml, b.ToString());
	}

	// ------------------------------------------------------------------
	// Reading the logs
	// ------------------------------------------------------------------

	static bool ReadLog(string file)
	{
		string name = Path.GetFileName(file);
		long size = new FileInfo(file).Length;
		long offset;
		files.TryGetValue(name, out offset);
		if (size < offset) offset = 0;          // the file was replaced
		if (size == offset) return false;

		int length = (int)Math.Min(size - offset, MaxChunk);
		byte[] buf = new byte[length];
		int got = 0;
		using (FileStream fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
		{
			fs.Seek(offset, SeekOrigin.Begin);
			while (got < length)
			{
				int n = fs.Read(buf, got, length - got);
				if (n <= 0) break;
				got += n;
			}
		}
		int end = Array.LastIndexOf(buf, (byte)0x0a, got - 1);   // only whole lines
		if (got == 0 || end < 0) return false;
		string text = Utf8.GetString(buf, 0, end + 1);
		foreach (string raw in text.Split('\n'))
		{
			string line = raw.TrimEnd('\r');
			if (line.Length == 0) continue;
			try { if (Feed(line)) dirty = true; } catch (Exception e) { Note(e); }
		}
		files[name] = offset + end + 1;
		return true;
	}

	static void Pass()
	{
		string[] paths;
		try { paths = Directory.GetFiles(logs, "WoWCombatLog*.txt"); }
		catch { return; }   // no Logs folder (yet)

		bool progressed = false;
		foreach (string p in paths)
		{
			try { if (ReadLog(p)) progressed = true; } catch (Exception e) { Note(e); }
		}
		if (dirty)
		{
			try { WriteLua(); WriteHtml(); dirty = false; }
			catch (Exception e) { Note(e); }   // e.g. the game holds the file for a moment; next pass tries again
		}

		// Delete log files that are read to the end, untouched for a while and not
		// the newest one (the game may still be writing to that). Only when
		// nothing is unsaved in memory.
		List<string> names = new List<string>();
		foreach (string p in paths) names.Add(Path.GetFileName(p));
		if (!dirty && !progressed && paths.Length > 1)
		{
			FileInfo newest = null;
			List<FileInfo> info = new List<FileInfo>();
			foreach (string p in paths)
			{
				FileInfo fi = new FileInfo(p);
				if (!fi.Exists) continue;
				info.Add(fi);
				if (newest == null || fi.LastWriteTimeUtc > newest.LastWriteTimeUtc) newest = fi;
			}
			foreach (FileInfo fi in info)
			{
				long read;
				if (fi == newest || !files.TryGetValue(fi.Name, out read) || read != fi.Length) continue;
				if (DateTime.UtcNow - fi.LastWriteTimeUtc <= Keep) continue;
				try { fi.Delete(); names.Remove(fi.Name); } catch (Exception e) { Note(e); }
			}
		}
		// Forget files that are gone.
		foreach (string known in new List<string>(files.Keys))
		{
			if (!names.Exists(delegate(string n) { return string.Equals(n, known, StringComparison.OrdinalIgnoreCase); }))
			{
				files.Remove(known); progressed = true;
			}
		}
		if (progressed)
		{
			try { SaveState(); } catch (Exception e) { Note(e); }
		}
	}

	// helperDir is ...\_forever_\Interface\AddOns\ForeverCrit\Helper
	public static void Run(string helperDir, bool once)
	{
		string addon = Path.GetDirectoryName(helperDir.TrimEnd('\\'));
		string game = Path.GetFullPath(Path.Combine(addon, "..", "..", ".."));
		logs = Path.Combine(game, "Logs");
		outLua = Path.Combine(addon, "Records.lua");
		outHtml = Path.Combine(helperDir, "ForeverCrit Records.html");
		stateFile = Path.Combine(helperDir, "state.txt");
		errorFile = Path.Combine(helperDir, "helper-errors.txt");

		bool first;
		using (Mutex only = new Mutex(true, "Local\\ForeverCritHelper", out first))
		{
			if (!first) return;   // another helper is already running
			try { LoadState(); } catch (Exception e) { Note(e); }
			Pass();
			while (!once)
			{
				Thread.Sleep(PollMs);
				Pass();
			}
		}
	}
}
