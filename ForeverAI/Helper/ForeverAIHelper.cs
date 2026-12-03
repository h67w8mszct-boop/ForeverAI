// ForeverAI helper: passes questions from the addon to Google Gemini.
//
// Reads  the clipboard, but only text that starts with "ForeverAI2;" (the addon's Ctrl+C);
//        of anything else it looks at the first 11 characters and leaves it alone
// Reads  WTF\Account\*\SavedVariables\ForeverAI.lua   (written by the game on /reload)
// Reads  ForeverAI\Notes.txt, if you made one: your own gear advice, sent with every question
// Writes ForeverAI\Answer.lua and ForeverAI_Answer1..100\Answer.lua
// Talks  only to generativelanguage.googleapis.com and, for item data, foreverdb.net;
//        for new versions of ForeverAI and ForeverCrit also to github.com
//
// Item data: checks foreverdb.net at start and every 6 hours and replaces the files in
// ForeverAI\Data when there are newer ones. The game reads them at its next reload.
//
// New versions of ForeverAI, and of ForeverCrit when that is installed: looked for on GitHub
// at start and every 6 hours, taken only when signed with the author's key, and installed
// while the game is closed. The version before is kept in %APPDATA%\ForeverAI\backup
// (backup-ForeverCrit). AutoUpdate.bat turns this off and on.
//
// When a new version is copied over this one, it restarts itself with it.
//
// It never touches the game process or its window. Compiled by helper.ps1.

using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

public static class ForeverAIHelper
{
	// Asked in this order, the fastest first; the next one joins when a model fails or takes over 4 seconds.
	public static string[] Models = { "gemini-3.5-flash-lite", "gemini-3.8-flash", "gemini-4-hydrogen", "gemini-3.6-flash", "gemini-flash-latest" };
	public static string Url = "https://generativelanguage.googleapis.com/v1beta/models/";

	const int Slots = 100;
	const int Ahead = 25;            // answer addons written per answer: more than the game loads while waiting
	const string Mark = "ForeverAI2;";
	const int MaxAgeSeconds = 600;   // an older question is not worth answering any more
	static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);
	static readonly Regex Out = new Regex("\\[\"out\"\\] = \"([^\"]*)\"");

	static string addons, helper, stateFile, key, lastError;
	static int used;                 // answer addons the game has loaded since its last reload
	static uint clipSeen;

	[DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
	[DllImport("user32.dll")] static extern bool OpenClipboard(IntPtr owner);
	[DllImport("user32.dll")] static extern bool CloseClipboard();
	[DllImport("user32.dll")] static extern bool EmptyClipboard();
	[DllImport("user32.dll")] static extern IntPtr GetClipboardData(uint format);
	[DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr mem);
	[DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr mem);
	[DllImport("kernel32.dll")] static extern UIntPtr GlobalSize(IntPtr mem);

	// The addon's question, when one was just copied. It is taken off the clipboard.
	static string FromClipboard()
	{
		uint now = GetClipboardSequenceNumber();
		if (now == clipSeen || !OpenClipboard(IntPtr.Zero)) return null;   // busy: next pass
		string text = null;
		try
		{
			clipSeen = now;
			IntPtr mem = GetClipboardData(13);   // Unicode text
			IntPtr p = mem == IntPtr.Zero ? IntPtr.Zero : GlobalLock(mem);
			if (p == IntPtr.Zero) return null;
			try
			{
				int max = (int)((ulong)GlobalSize(mem) / 2);
				if (max > Mark.Length && Marshal.PtrToStringUni(p, Mark.Length) == Mark)
				{
					text = Marshal.PtrToStringUni(p, max);
					int end = text.IndexOf('\0');
					if (end >= 0) text = text.Substring(0, end);
				}
			}
			finally { GlobalUnlock(mem); }
			if (text != null) EmptyClipboard();
		}
		finally { CloseClipboard(); }
		if (text != null) clipSeen = GetClipboardSequenceNumber();
		return text;
	}

	static void Note(Exception e)
	{
		string text = e.ToString();
		if (text == lastError) return;   // the same trouble every pass is reported once
		lastError = text;
		try { File.AppendAllText(Path.Combine(helper, "helper-errors.txt"), DateTime.Now.ToString("s") + " " + text + "\r\n"); } catch { }
	}

	static void Write(string file, string text)
	{
		for (int i = 0; ; i++)
		{
			try
			{
				string tmp = file + ".tmp";
				File.WriteAllText(tmp, text, Utf8);
				if (File.Exists(file)) File.Replace(tmp, file, null); else File.Move(tmp, file);
				return;
			}
			catch (Exception e)   // the game may be reading it right now
			{
				if (i >= 10) { Note(e); return; }
				Thread.Sleep(100);
			}
		}
	}

	static string Slot(int i) { return Path.Combine(addons, "ForeverAI_Answer" + i); }

	static void MakeSlots()
	{
		for (int i = 1; i <= Slots; i++)
		{
			Directory.CreateDirectory(Slot(i));
			string toc = Path.Combine(Slot(i), "ForeverAI_Answer" + i + ".toc");
			if (!File.Exists(toc) || File.ReadAllText(toc).IndexOf("## Group") < 0) File.WriteAllText(toc,
				"## Interface: 16001\r\n## Group: ForeverAI\r\n## Title: ForeverAI (answer " + i + ")\r\n## Notes: Part of ForeverAI, keep enabled.\r\n"
				+ "## LoadOnDemand: 1\r\n## Dependencies: ForeverAI\r\n\r\nAnswer.lua\r\n", Utf8);
			string lua = Path.Combine(Slot(i), "Answer.lua");
			if (!File.Exists(lua)) File.WriteAllText(lua, "-- Written by the ForeverAI helper.\n", Utf8);
		}
	}

	static string Lua(string s)
	{
		StringBuilder b = new StringBuilder("\"");
		foreach (char c in s ?? "")
		{
			if (c == '\\' || c == '"') b.Append('\\').Append(c);
			else if (c == '\n') b.Append("\\n");
			else if (c < ' ') b.Append(' ');
			else b.Append(c);
		}
		return b.Append('"').ToString();
	}

	static void Publish(string id, string rest)
	{
		string lua = "-- Written by the ForeverAI helper.\nForeverAIAnswer = { id = " + Lua(id) + ", " + rest + " }\n";
		Write(Path.Combine(addons, "ForeverAI", "Answer.lua"), lua);
		// The ones the game loads next, and the first ones in case of a reload.
		for (int i = 1; i <= Slots; i++)
			if (i <= Ahead || (i > used && i <= used + Ahead)) Write(Path.Combine(Slot(i), "Answer.lua"), lua);
	}

	static object Get(object o, string name)
	{
		IDictionary<string, object> d = o as IDictionary<string, object>;
		object v;
		return d != null && d.TryGetValue(name, out v) ? v : null;
	}

	static string Text(object json)
	{
		StringBuilder b = new StringBuilder();
		IList cands = Get(json, "candidates") as IList;
		if (cands == null || cands.Count == 0) return "";
		IList parts = Get(Get(cands[0], "content"), "parts") as IList;
		if (parts == null) return "";
		foreach (object p in parts)
			if (!true.Equals(Get(p, "thought"))) b.Append(Get(p, "text") as string);
		return b.ToString().Trim();
	}

	// A connection that drops is tried again; an answer from Google, also an error, is not.
	static string Ask(string model, string body)
	{
		for (int i = 0; ; i++)
		{
			try { return AskOnce(model, body); }
			catch (WebException e)
			{
				if (i >= 2 || e.Response != null || e.Status == WebExceptionStatus.Timeout) throw;
				Thread.Sleep(1000);
			}
		}
	}

	static string AskOnce(string model, string body)
	{
		HttpWebRequest r = (HttpWebRequest)WebRequest.Create(Url + model + ":generateContent");
		r.Method = "POST";
		r.ContentType = "application/json";
		r.KeepAlive = false;   // Google closes idle connections, so an old one cannot be used for the next question
		r.Headers["x-goog-api-key"] = key;
		r.Timeout = r.ReadWriteTimeout = 60000;
		byte[] data = Utf8.GetBytes(body);
		using (Stream s = r.GetRequestStream()) s.Write(data, 0, data.Length);
		using (WebResponse a = r.GetResponse())
		using (StreamReader sr = new StreamReader(a.GetResponseStream(), Utf8)) return sr.ReadToEnd();
	}

	static Dictionary<string, object> Part(string text)
	{
		return new Dictionary<string, object> { { "parts", new object[] { new Dictionary<string, object> { { "text", text } } } } };
	}

	// Models that just failed are skipped for a while, so the next question does not wait for them again.
	static readonly Dictionary<string, DateTime> Resting = new Dictionary<string, DateTime>();
	static readonly HashSet<string> NoThinkingLevel = new HashSet<string>();

	static void Rest(string model, int minutes) { lock (Resting) Resting[model] = DateTime.UtcNow.AddMinutes(minutes); }

	// Helper\timing.txt: which model was asked, how long it took and why it failed. Never the question.
	static void Timing(string model, DateTime start, string result)
	{
		lock (Resting) try
		{
			string file = Path.Combine(helper, "timing.txt");
			if (File.Exists(file) && new FileInfo(file).Length > 100000) File.Delete(file);
			File.AppendAllText(file, DateTime.Now.ToString("s") + " " + model + " " + Seconds(start) + " s: " + result.Replace("\n", " ") + "\r\n");
		}
		catch { }
	}
	static string Seconds(DateTime start) { return (DateTime.UtcNow - start).TotalSeconds.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture); }

	const int NextAfter = 4;     // seconds without an answer before the next model is asked as well
	const int GiveUp = 70;
	const int RetryFor = 45;         // seconds in which overloaded models are asked again

	// One question. Several models may be working on it; the first answer wins.
	class Job
	{
		public string Quick, Plain, Text, Model, Error = "Gemini gave no answer. Try again.";
		public int Running;
		public List<string> Busy = new List<string>();
		public List<string> Again = new List<string>();   // overloaded, worth another try
		public bool Failed, Stop;    // Failed: start the next model now. Stop: no model can help (bad key).
	}

	static void Work(Job job, string model)
	{
		DateTime start = DateTime.UtcNow;
		string text = null, error = null;
		bool stop = false;
		try { text = AskModel(job, model, start, out error, out stop); }
		catch (Exception e) { Note(e); error = "Helper error: " + e.Message; }
		lock (job)
		{
			job.Running--;
			job.Busy.Remove(model);
			if (text != null) { if (job.Text == null) { job.Text = text; job.Model = model; } }
			else { job.Failed = true; job.Error = error; job.Stop |= stop; }
			Monitor.PulseAll(job);
		}
	}

	static void Answer(string id, string[] p)
	{
		JavaScriptSerializer js = new JavaScriptSerializer();
		js.MaxJsonLength = int.MaxValue;
		List<object> contents = new List<object>();
		for (int i = 5; i < p.Length - 1; i++)
		{
			if (p[i].Length < 2) continue;
			Dictionary<string, object> turn = Part(Uri.UnescapeDataString(p[i].Substring(1)));
			turn["role"] = p[i][0] == 'm' ? "model" : "user";
			contents.Add(turn);
		}
		string system = Uri.UnescapeDataString(p[4]);
		string notes = Path.Combine(addons, "ForeverAI", "Notes.txt");
		if (File.Exists(notes)) system += "\n\nTHE PLAYER'S OWN NOTES, follow them:\n" + File.ReadAllText(notes);
		Dictionary<string, object> request = new Dictionary<string, object> {
			{ "systemInstruction", Part(system) }, { "contents", contents } };
		Job job = new Job();
		job.Plain = js.Serialize(request);
		// The verdicts are calculated already, so a short think is enough.
		request["generationConfig"] = new Dictionary<string, object> {
			{ "thinkingConfig", new Dictionary<string, object> { { "thinkingLevel", "low" } } } };
		job.Quick = js.Serialize(request);

		DateTime begin = DateTime.UtcNow;
		List<string> order = new List<string>();
		lock (Resting)
			foreach (string m in Models)
				if (!Resting.ContainsKey(m) || Resting[m] < DateTime.UtcNow) order.Add(m);
		// The resting ones come last, so there is always another try.
		foreach (string m in Models) if (!order.Contains(m)) order.Add(m);

		lock (job)
		{
			DateTime last = DateTime.MinValue;
			int round = 0;
			for (int next = 0; job.Text == null && !job.Stop && (DateTime.UtcNow - begin).TotalSeconds < GiveUp; )
			{
				if (next < order.Count && (job.Failed || (DateTime.UtcNow - last).TotalSeconds >= NextAfter))
				{
					string model = order[next++];
					job.Failed = false;
					job.Running++;
					job.Busy.Add(model);
					last = DateTime.UtcNow;
					Thread t = new Thread(delegate() { Work(job, model); });
					t.IsBackground = true;
					t.Start();
				}
				else if (next >= order.Count && job.Again.Count > 0 && (DateTime.UtcNow - begin).TotalSeconds < RetryFor)
				{
					// All were asked: the overloaded ones once more after 5, 8, 11... seconds.
					if ((DateTime.UtcNow - last).TotalSeconds < 5 + 3 * round) { Monitor.Wait(job, 250); continue; }
					round++;
					foreach (string m in Models) if (job.Again.Contains(m)) order.Add(m);
					job.Again.Clear();
					job.Failed = true;
				}
				else if (job.Running == 0 && next >= order.Count) break;
				else Monitor.Wait(job, 250);
			}
			// Overtaken by a model that started later: too slow at the moment.
			if (job.Text != null)
				foreach (string m in job.Busy)
					if (order.IndexOf(m) < order.IndexOf(job.Model)) { Rest(m, 10); Timing(m, begin, "overtaken by " + job.Model); }
			if (job.Text != null)
				Publish(id, "ok = true, model = " + Lua(job.Model + " in " + Seconds(begin) + " s") + ", text = " + Lua(job.Text));
			else
				Publish(id, "ok = false, text = " + Lua(job.Error));
		}
	}

	// The answer, or null with the reason.
	static string AskModel(Job job, string model, DateTime start, out string error, out bool stop)
	{
		JavaScriptSerializer js = new JavaScriptSerializer();
		js.MaxJsonLength = int.MaxValue;
		stop = false;
		while (true)
		{
			bool low;
			lock (NoThinkingLevel) low = !NoThinkingLevel.Contains(model);
			try
			{
				string text = Text(js.DeserializeObject(Ask(model, low ? job.Quick : job.Plain)));
				Timing(model, start, text.Length == 0 ? "empty answer" : low ? "ok" : "ok, default thinking");
				error = "Gemini returned an empty answer. Try asking differently.";
				if (text.Length == 0) return null;
				return text.Length > 12000 ? text.Substring(0, 12000) + "..." : text;
			}
			catch (WebException e)
			{
				HttpWebResponse resp = e.Response as HttpWebResponse;
				if (resp == null)
				{
					Timing(model, start, e.Status.ToString());
					bool slow = e.Status == WebExceptionStatus.Timeout;
					if (slow) Rest(model, 10);
					error = slow ? "Gemini is too slow right now. Try again in a minute." : "Could not reach Gemini (" + e.Status + "). Check your internet connection.";
					return null;
				}
				int code = (int)resp.StatusCode;
				string msg = "";
				try
				{
					using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Utf8))
						msg = Get(Get(js.DeserializeObject(sr.ReadToEnd()), "error"), "message") as string ?? "";
				}
				catch { }
				Timing(model, start, "error " + code + " " + msg);
				if (code == 401 || msg.IndexOf("API key", StringComparison.OrdinalIgnoreCase) >= 0)
				{
					error = "Google rejected the API key. Run ForeverAI\\Install.bat again with a valid key. (" + msg + ")";
					stop = true;
					return null;
				}
				if (code == 400 && low)   // perhaps it does not know the thinking level: once more without
				{
					lock (NoThinkingLevel) NoThinkingLevel.Add(model);
					continue;
				}
				if (code == 404) Rest(model, 360);
				else if (code == 429) Rest(model, 10);
				else if (code >= 500)   // "high demand" usually passes quickly
				{
					Rest(model, 3);
					lock (job) job.Again.Add(model);
				}
				if (code == 429) error = "The free Gemini limit is used up for now. Wait a minute; the daily limit resets at midnight Pacific time.";
				else if (code == 503) error = "Google's Gemini models are overloaded right now, also after several tries. Press Enter again in a minute.";
				else error = "Gemini error " + code + ": " + msg;
				return null;
			}
		}
	}

	static void Question(string line)
	{
		string[] p = line.Trim().Split(';');
		long asked;
		// A copy that got cut off has no "end".
		if (p.Length < 7 || p[0] + ";" != Mark || p[p.Length - 1] != "end" || !long.TryParse(p[2], out asked)) return;
		string done = File.Exists(stateFile) ? File.ReadAllText(stateFile) : "";
		if (done.IndexOf(p[1], StringComparison.Ordinal) >= 0) return;
		long now = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds;
		if (Math.Abs(now - asked) > MaxAgeSeconds) return;
		File.WriteAllText(stateFile, p[1] + "\n" + (done.Length > 400 ? done.Substring(0, 400) : done));
		int.TryParse(p[3], out used);
		Publish(p[1], "working = true");
		try { Answer(p[1], p); }
		catch (Exception e) { Note(e); Publish(p[1], "ok = false, text = " + Lua("Helper error: " + e.Message)); }
	}

	static void Pass()
	{
		string copied = FromClipboard();
		if (copied != null) Question(copied);
		string accounts = Path.GetFullPath(Path.Combine(addons, "..", "..", "WTF", "Account"));
		if (!Directory.Exists(accounts)) return;
		foreach (string acc in Directory.GetDirectories(accounts))
		{
			string file = Path.Combine(acc, "SavedVariables", "ForeverAI.lua");
			if (!File.Exists(file)) continue;
			string text;
			using (FileStream fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
			using (StreamReader sr = new StreamReader(fs, Utf8)) text = sr.ReadToEnd();
			Match m = Out.Match(text);
			if (!m.Success) continue;
			Question(m.Groups[1].Value);
		}
	}

	public static string DataUrl = "https://foreverdb.net/";
	static readonly string[] DataFiles = { "Gear", "GearFinder", "GearSources", "GearSets", "GearSetBonus", "QuestForever", "QuestClassic", "QuestGuide", "Dungeons",
		"Enhance", "Talents", "Rotations", "Coach", "Consumables", "Loot", "Raids", "Recipes" };
	static readonly string[] MustHave = { "ns.weights = {|ns.prof = {|ns.gear = {", "ns.gfMeta = {|ns.gfClass = {|\nS\t1\t|\nW\t1\traid\t|\nP\t", "ns.gfItemText = |ns.gfVendor = {|ns.gfInst = {", "ns.gearSets={sets={{", "ns.gearSetBonus={[",
		"ns.qfQuests = {|ns.qfSeen = {|ns.qfNpcNames = {|ns.qfNpcSpots = {|ns.qfByMap = {", "ns.qcQuests = {|ns.qcNpc = {|ns.qcByMap = {|ns.dgClassic = {", "ns.qgQuests = {|ns.qgItems = {", "ns.dungeons = {",
		"ns.gfEnh = {|\traid\t|ns.gfEnhInfo = {", "ns.talentTrees = {", "ForeverDB_Rotations = {|single = {", "ns.coachData = {|profiles[|brackets={|priority={", "ns.consumables = {", "ns.lootDB = {|  inst = {|  vend = {", "ns.raidCover = {", "ns.recipes = {|ns.names = {" };

	static byte[] Fetch(string url)
	{
		HttpWebRequest r = (HttpWebRequest)WebRequest.Create(url);
		r.UserAgent = "ForeverAI-helper";
		r.KeepAlive = false;
		r.Timeout = r.ReadWriteTimeout = 60000;
		r.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
		using (WebResponse a = r.GetResponse())
		using (Stream s = a.GetResponseStream())
		using (MemoryStream m = new MemoryStream())
		{
			byte[] buf = new byte[65536];
			for (int n; (n = s.Read(buf, 0, buf.Length)) > 0; )
			{
				m.Write(buf, 0, n);
				if (m.Length > 10000000) throw new InvalidDataException("Too big: " + url);
			}
			return m.ToArray();
		}
	}

	// The files are Lua that the game will run, so only plain tables get through: no calls, no loops, no functions.
	public static bool OnlyData(string lua)
	{
		string s = Regex.Replace(lua, "\\[==\\[[\\s\\S]*?\\]==\\]|\"(?:[^\"\\\\\n]|\\\\.)*\"|--[^\n]*", delegate(Match m) { return m.Value[0] == '-' ? " " : "\x01"; });
		return s.TrimStart().StartsWith("local _, ns = ...")
			&& Regex.IsMatch(s, "^[\\w\\s=,.;{}\\[\\]\\-\x01]*$")
			&& !Regex.IsMatch(s, "(?<![=,;{\\[\\s])\\s*[\x01{]|[^=,;{\\[\\s]\\s+[\x01{]")
			&& !Regex.IsMatch(s, "\\b(while|for|repeat|until|do|goto|if|function|return|setmetatable|_G)\\b");
	}

	public static void UpdateData()
	{
		string dir = Path.Combine(addons, "ForeverAI", "Data");
		string manifest = Utf8.GetString(Fetch(DataUrl + "downloads/addon-manifest.json"));
		JavaScriptSerializer js = new JavaScriptSerializer();
		js.MaxJsonLength = int.MaxValue;
		IList files = Get(Get(js.DeserializeObject(manifest), "data"), "files") as IList;
		if (files == null) throw new InvalidDataException("ForeverDB manifest: no files");
		byte[][] fresh = new byte[DataFiles.Length][];
		bool any = false;
		for (int i = 0; i < DataFiles.Length; i++)
		{
			object entry = null;
			foreach (object f in files) if ((Get(f, "path") as string) == "Data/" + DataFiles[i] + ".lua") entry = f;
			string url = Get(entry, "url") as string, sha = Get(entry, "sha256") as string;
			if (url == null || sha == null || !url.StartsWith("downloads/addon-data/")) throw new InvalidDataException("ForeverDB manifest: no " + DataFiles[i]);
			string local = Path.Combine(dir, DataFiles[i] + ".lua");
			if (File.Exists(local) && Sha(File.ReadAllBytes(local)) == sha) continue;
			fresh[i] = Fetch(DataUrl + url);
			string text = Utf8.GetString(fresh[i]);
			if (Sha(fresh[i]) != sha) throw new InvalidDataException("ForeverDB " + DataFiles[i] + ": checksum differs");
			if (!OnlyData(text)) throw new InvalidDataException("ForeverDB " + DataFiles[i] + ": not plain data, kept the old file");
			foreach (string need in MustHave[i].Split('|'))
				if (text.IndexOf(need, StringComparison.Ordinal) < 0) throw new InvalidDataException("ForeverDB " + DataFiles[i] + ": format changed, kept the old file");
			any = true;
		}
		if (!any) return;
		// All of them passed, so they change together.
		for (int i = 0; i < DataFiles.Length; i++)
			if (fresh[i] != null) Write(Path.Combine(dir, DataFiles[i] + ".lua"), Utf8.GetString(fresh[i]));
	}

	static string Sha(byte[] b)
	{
		using (SHA256 h = SHA256.Create()) return BitConverter.ToString(h.ComputeHash(b)).Replace("-", "").ToLowerInvariant();
	}

	static void Updates()
	{
		while (true)
		{
			bool ok = true;
			try { UpdateData(); }
			catch (Exception e) { ok = false; if (!(e is WebException)) Note(e); }
			try { FindVersion(); }
			catch (Exception e) { ok = false; if (!(e is WebException)) Note(e); }
			DateTime until = DateTime.UtcNow.AddMinutes(ok ? 360 : 30);
			while (DateTime.UtcNow < until)
			{
				try { if (InstallVersion()) UpdateData(); }
				catch (Exception e) { if (!(e is WebException)) Note(e); }
				Thread.Sleep(30000);
			}
		}
	}

	// ---- New versions of the addon itself ----

	// "owner/name" of the GitHub repository; empty: no automatic updates
	public static string Repo = "h67w8mszct-boop/ForeverAI";
	public static string VersionUrl = Repo == "" ? "" : "https://github.com/" + Repo + "/releases/latest/download/";
	public static string PublicKey = "<RSAKeyValue><Modulus>1QoD92Btm7Rn+Hzl8vBs4UKn9XyvPs8AHI/lJ/1GQtBQA+wYXMmVsg5CYxtR9HwwXJAHFAEVg2fevapiuRzTdpQSVuPxidGqurrhJkaFDOOnzsW3CsfsOnnN8xRsWeVoTdL+lTOOXxRfJpNW02+WVXAPOlT7KB4Ss14axkg4O5IA8wPxGr1yDi3DKZmg1TbiddMSlQwJXw/QlV/vCBTxWvq/W/H9vWb9IoyXVjpUbhC+mtFJtJs2x5VFsIaCgrjqZWnkTj0b8oTN4nLLSH+Ect9Ui9IIld59uDs+uNWhXH99fEsknRHtEeLoOEHPpbOmsTe90sFyPwfBDbTUogkTIu6Ggct8wTeXZ7TJz1H+rKcire1oDMWc5zwFhaE9k75a5B2XQkSKNSjmzUcKwcK9XS7rt07OuXghmCIHUBbO1a0kC9VOia9YkOGSLp7nmT7gcqsD8TD7lblSngSLKIQNyyrKBSHCRGIke9doiLDlwLgMTsknb2UXbUfCEPqC0QMR</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>";
	public static string Game = "Wow";   // processes starting with this name mean the game is open
	public static string Private = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ForeverAI");
	public static bool RestartOthers = true;   // tests: leave the real ForeverCrit helper alone

	// The addons kept up to date. Info names the file on GitHub with the newest version.
	class Addon
	{
		public string Name, Info, Startup;
		public string[] Needs;
		public Dictionary<string, object> Fresh;
		public Version FreshVersion;
		public Addon(string name, string info, string startup, params string[] needs) { Name = name; Info = info; Startup = startup; Needs = needs; }
	}
	static Addon[] Kept = {
		new Addon("ForeverAI", "update.txt", null, "ForeverAI.toc", "Helper/ForeverAIHelper.cs"),
		new Addon("ForeverCrit", "ForeverCrit.txt", "ForeverCritHelper.vbs", "ForeverCrit.toc"),
	};

	// Files that stay as they are when present: they belong to the player or are updated otherwise.
	static bool Mine(Addon a, string f)
	{
		if (a.Name == "ForeverAI") return f == "Answer.lua" || (f.StartsWith("Data/") && f.EndsWith(".lua"));   // item data: UpdateData
		if (a.Name == "ForeverCrit") return f == "Records.lua";
		return false;
	}

	static bool UpdatesOff() { return VersionUrl == "" || File.Exists(Path.Combine(Private, "noupdate.txt")); }

	// null when the addon is not installed
	static Version Installed(Addon a)
	{
		string toc = Path.Combine(addons, a.Name, a.Name + ".toc");
		if (!File.Exists(toc)) return null;
		Match m = Regex.Match(File.ReadAllText(toc), "## Version: (\\d+\\.\\d+\\.\\d+)");
		if (!m.Success) throw new InvalidDataException("No version in " + a.Name + ".toc");
		return new Version(m.Groups[1].Value);
	}

	// Runs every step, then reports the first problem.
	static void Each(Action<Addon> step)
	{
		Exception first = null;
		foreach (Addon a in Kept)
			try { step(a); } catch (Exception e) { if (first == null) first = e; }
		if (first != null) throw first;
	}

	public static void FindVersion() { if (!UpdatesOff()) Each(FindVersion); }

	// <Info>: version, SHA-256 of <Name>.pack, signature of name, version and checksum
	static void FindVersion(Addon a)
	{
		Version now = Installed(a);
		if (now == null) return;
		string[] p = Utf8.GetString(Fetch(VersionUrl + a.Info)).Replace("\r", "").Split('\n');
		if (p.Length < 3 || !Regex.IsMatch(p[0], "^\\d+\\.\\d+\\.\\d+$")) throw new InvalidDataException("Update: " + a.Info + " is not readable");
		Version v = new Version(p[0]);
		if (v <= now || v == a.FreshVersion) return;
		string what = "Update " + a.Name + " " + p[0];
		using (RSACryptoServiceProvider rsa = new RSACryptoServiceProvider())
		{
			rsa.PersistKeyInCsp = false;
			rsa.FromXmlString(PublicKey);
			if (!rsa.VerifyData(Utf8.GetBytes(a.Name + "\n" + p[0] + "\n" + p[1]), "SHA256", Convert.FromBase64String(p[2])))
				throw new InvalidDataException(what + ": the signature is wrong, not installed");
		}
		byte[] pack = Fetch(VersionUrl + a.Name + ".pack");
		if (Sha(pack) != p[1]) throw new InvalidDataException(what + ": checksum differs, not installed");
		string json;
		using (MemoryStream m = new MemoryStream(pack))
		using (System.IO.Compression.GZipStream g = new System.IO.Compression.GZipStream(m, System.IO.Compression.CompressionMode.Decompress))
		using (StreamReader r = new StreamReader(g, Utf8)) json = r.ReadToEnd();
		JavaScriptSerializer js = new JavaScriptSerializer();
		js.MaxJsonLength = int.MaxValue;
		Dictionary<string, object> files = (Dictionary<string, object>)js.DeserializeObject(json);
		foreach (string f in files.Keys)
			if (!Regex.IsMatch(f, "^\\w[\\w. -]*(/\\w[\\w. -]*)*$") || f.Contains("..")) throw new InvalidDataException(what + ": bad file name " + f);
		foreach (string f in a.Needs)
			if (!files.ContainsKey(f)) throw new InvalidDataException(what + ": incomplete");
		a.Fresh = files;
		a.FreshVersion = v;
	}

	static bool GameOpen()
	{
		foreach (System.Diagnostics.Process p in System.Diagnostics.Process.GetProcesses())
			using (p)
				if (p.ProcessName.StartsWith(Game, StringComparison.OrdinalIgnoreCase) && p.ProcessName.IndexOf("Voice", StringComparison.OrdinalIgnoreCase) < 0) return true;
		return false;
	}

	static void CopyAll(string from, string to, bool goOn)
	{
		Directory.CreateDirectory(to);
		foreach (string f in Directory.GetFiles(from))
			try { File.Copy(f, Path.Combine(to, Path.GetFileName(f)), true); } catch { if (!goOn) throw; }
		foreach (string d in Directory.GetDirectories(from)) CopyAll(d, Path.Combine(to, Path.GetFileName(d)), goOn);
	}

	static void Put(string target, byte[] data)
	{
		Directory.CreateDirectory(Path.GetDirectoryName(target));
		string tmp = target + ".new";
		File.WriteAllBytes(tmp, data);
		if (File.Exists(target)) File.Replace(tmp, target, null); else File.Move(tmp, target);
	}

	// True when a new ForeverAI was installed. The main loop then sees the new helper and restarts.
	public static bool InstallVersion()
	{
		if (UpdatesOff() || GameOpen()) return false;
		bool self = false;
		Each(delegate (Addon a) { if (InstallVersion(a) && a.Name == "ForeverAI") self = true; });
		return self;
	}

	static bool InstallVersion(Addon a)
	{
		if (a.Fresh == null) return false;
		Dictionary<string, object> files = a.Fresh;
		a.Fresh = null;
		Version now = Installed(a);
		if (now == null || a.FreshVersion <= now) return false;   // removed or replaced by hand meanwhile
		string root = Path.Combine(addons, a.Name), backup = Path.Combine(Private, a.Name == "ForeverAI" ? "backup" : "backup-" + a.Name);
		if (Directory.Exists(backup)) Directory.Delete(backup, true);
		CopyAll(root, backup, false);
		try
		{
			// The helper comes last, so that it restarts with everything in place.
			for (int pass = 0; pass < 2; pass++)
				foreach (KeyValuePair<string, object> f in files)
				{
					if (f.Key.StartsWith("Helper/") != (pass == 1)) continue;
					string target = Path.Combine(root, f.Key.Replace('/', '\\'));
					if (File.Exists(target) && Mine(a, f.Key)) continue;
					Put(target, Convert.FromBase64String((string)f.Value));
				}
		}
		catch
		{
			a.FreshVersion = null;   // looked for again at the next check
			CopyAll(backup, root, true);   // a locked file was not replaced either
			throw;
		}
		// Another addon's helper: started again the way its Install.bat does it, if it was set up.
		string install = Path.Combine(root, "Helper", "install.ps1");
		if (a.Startup != null && RestartOthers && File.Exists(install)
			&& File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), a.Startup)))
		{
			System.Diagnostics.ProcessStartInfo i = new System.Diagnostics.ProcessStartInfo("powershell.exe",
				"-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + install + "\"");
			i.UseShellExecute = false;
			i.CreateNoWindow = true;
			System.Diagnostics.Process.Start(i).Dispose();
		}
		return true;
	}

	// A new version was copied over this one: the helper's two files differ from
	// those it started with, stayed the same for 5 seconds and compile.
	static string started, seen, refused;
	static DateTime seenAt, nextCheck;

	static string Files()
	{
		string cs = Path.Combine(helper, "ForeverAIHelper.cs"), ps = Path.Combine(helper, "helper.ps1");
		if (!File.Exists(cs) || !File.Exists(ps)) return null;   // the folder is being replaced
		return Sha(File.ReadAllBytes(cs)) + Sha(File.ReadAllBytes(ps));
	}

	static bool NewVersion()
	{
		if (DateTime.UtcNow < nextCheck) return false;
		nextCheck = DateTime.UtcNow.AddSeconds(2);
		string now;
		try { now = Files(); } catch (IOException) { return false; } catch (UnauthorizedAccessException) { return false; }
		if (now == null || now == started || now == refused) { seen = null; return false; }
		if (now != seen) { seen = now; seenAt = DateTime.UtcNow; return false; }
		if (DateTime.UtcNow < seenAt.AddSeconds(5)) return false;
		using (Microsoft.CSharp.CSharpCodeProvider c = new Microsoft.CSharp.CSharpCodeProvider())
		{
			System.CodeDom.Compiler.CompilerParameters p = new System.CodeDom.Compiler.CompilerParameters(
				new string[] { "System.dll", "System.Core.dll", "System.Web.Extensions.dll" });
			p.GenerateInMemory = true;
			System.CodeDom.Compiler.CompilerResults r = c.CompileAssemblyFromSource(p, File.ReadAllText(Path.Combine(helper, "ForeverAIHelper.cs")));
			if (!r.Errors.HasErrors) return true;
			refused = now;
			Note(new InvalidDataException("The new helper version does not compile, the old one keeps running: " + r.Errors[0].ErrorText));
			return false;
		}
	}

	static void StartNew()
	{
		System.Diagnostics.ProcessStartInfo p = new System.Diagnostics.ProcessStartInfo("powershell.exe",
			"-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + Path.Combine(helper, "helper.ps1") + "\"");
		p.UseShellExecute = false;
		p.CreateNoWindow = true;
		p.WorkingDirectory = Environment.SystemDirectory;   // not the addon folder, which would lock it
		System.Diagnostics.Process.Start(p);
	}

	// helperDir is ...\Interface\AddOns\ForeverAI\Helper
	public static void Run(string helperDir, string apiKey, bool once)
	{
		helper = helperDir;
		key = apiKey;
		addons = Path.GetFullPath(Path.Combine(helperDir, "..", ".."));
		stateFile = Path.Combine(helper, "state.txt");
		ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
		ServicePointManager.DefaultConnectionLimit = 16;   // the default of 2 would block the third model
		started = Files();
		bool first, restart = false;
		using (Mutex only = new Mutex(true, "Local\\ForeverAIHelper", out first))
		{
			if (!first) return;   // another helper is already running
			MakeSlots();
			if (!once)
			{
				Thread t = new Thread(Updates);
				t.IsBackground = true;
				t.Start();
			}
			do
			{
				try { Pass(); } catch (Exception e) { Note(e); }
				if (!once)
				{
					Thread.Sleep(300);
					try { restart = NewVersion(); } catch (Exception e) { Note(e); }
				}
			} while (!once && !restart);
		}
		if (restart) StartNew();   // after the mutex is free
	}
}
