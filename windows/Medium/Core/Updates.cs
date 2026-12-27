using System.IO.Compression;
using System.Net;
using System.Reflection.PortableExecutable;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Medium;

/// <summary>What the release says about Medium for Windows.</summary>
public sealed record Release(string Version, long Size, string Sha256, string NotesEn, string NotesDe)
{
    /// <summary>The same as a list; older releases only have the text.</summary>
    public IReadOnlyList<(string Icon, string Title, string Text)> News { get; init; } = [];
    public string Notes => Text.German && NotesDe != "" || NotesEn == "" ? NotesDe : NotesEn;
}

public enum Swapped { Done, NotWritable, Failed }

/// <summary>Updates from Medium's own releases on GitHub. Nothing about the user or the PC goes along.</summary>
public static class Updates
{
    public const string Project = "https://github.com/cinnamonwastaken/medium/releases/latest/download/";
    public const string Manifest = "medium-update.json", Package = "Medium-Windows.zip", Folder = "Medium for Windows";
    private const int ManifestLimit = 64 << 10;
    private const long PackageLimit = 1L << 30, ExeLimit = 400L << 20, TextLimit = 16L << 20;
    /// <summary>The files beside the exe that a new version brings along.</summary>
    private static readonly string[] texts = ["Read Me First.txt", "Licenses.txt", "Credits.html"];

    public static string Current => typeof(Updates).Assembly.GetName().Version?.ToString(3) ?? "0";

    // MARK: Versions, and when to look and ask

    private static int[]? Numbers(string? version)
    {
        var parts = version?.Split('.');
        if (parts is not { Length: >= 1 and <= 4 }) return null;
        var n = new int[4];
        for (var i = 0; i < parts.Length; i++)
            if (parts[i].Length is 0 or > 6 || !parts[i].All(char.IsAsciiDigit) || !int.TryParse(parts[i], out n[i])) return null;
        return n;
    }
    /// <summary>Compared as numbers, 1.0.10 comes after 1.0.9. What is no version is never newer.</summary>
    public static bool Newer(string? offered, string than) => Numbers(offered) is { } a && Numbers(than) is { } b && a.AsSpan().SequenceCompareTo(b) > 0;
    public static bool Same(string? one, string? other) => Numbers(one) is { } a && Numbers(other) is { } b && a.AsSpan().SequenceEqual(b);
    /// <summary>So much time has passed, a day where nothing else is said. A clock that was set far back does not stop it for good.</summary>
    public static bool Due(DateTime? last, DateTime now, double hours = 24) => last is not { } l || (now - l).Duration() >= TimeSpan.FromHours(hours);
    /// <summary>The pop-up may come on its own: this version was not skipped, and not put off within the last day. A newer version asks at once.</summary>
    public static bool Asks(string version, string skipped, string offered, DateTime? at, DateTime now) => version != skipped && (version != offered || Due(at, now));

    // MARK: The release file

    public static Release? Parse(byte[]? data)
    {
        if (data is null || data.Length > ManifestLimit) return null;
        try
        {
            var root = JsonNode.Parse(data.AsSpan().StartsWith((ReadOnlySpan<byte>)[0xEF, 0xBB, 0xBF]) ? data.AsSpan(3) : data);
            if (root.At("format").Int() != 1) return null;
            var w = root.At("windows");
            var version = w.At("version").Str(); var sha = w.At("sha256").Str(); var size = w.At("size").Int() ?? 0;
            if (Numbers(version) is null || w.At("file").Str() != Package || size <= 0 || size > PackageLimit || sha is not { Length: 64 } || !sha.All(char.IsAsciiHexDigit)) return null;
            static string Words(string? s) => s is null ? "" : s.Length > 1500 ? s[..1500] + "…" : s.Trim();
            return new Release(version!, size, sha.ToLowerInvariant(), Words(root.At("notes", "en").Str()), Words(root.At("notes", "de").Str())) { News = Points(root.At("news")) };
        }
        // ArgumentException: the same name twice in one block.
        catch (Exception e) when (e is JsonException or ArgumentException or InvalidOperationException) { return null; }
    }

    private static List<(string, string, string)> Points(JsonNode? list)
    {
        var all = new List<(string, string, string)>();
        foreach (var i in list as JsonArray ?? [])
        {
            if (all.Count == 8) break;
            if (i.At("in") is JsonArray where && !where.Any(w => w.Str() == "windows") || i.At(Text.German ? "de" : "en") is not JsonArray { Count: 2 } words || words[0].Str() is not { Length: > 0 } title || words[1].Str() is not { } text) continue;
            all.Add((i.At("icon").Str() ?? "", title[..Math.Min(title.Length, 80)], text[..Math.Min(text.Length, 300)]));
        }
        return all;
    }

    // MARK: The network

    public static bool Trusted(Uri u) => u.IsAbsoluteUri && u.Scheme == "https" && u.IsDefaultPort && u.UserInfo == ""
        && (u.Host == "github.com" || u.Host.EndsWith(".githubusercontent.com", StringComparison.Ordinal));

    private static readonly HttpClient client = Client(new SocketsHttpHandler { UseCookies = false, AllowAutoRedirect = false, ConnectTimeout = TimeSpan.FromSeconds(10) });
    public static HttpClient Client(HttpMessageHandler handler)
    {
        var c = new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("Medium");
        return c;
    }

    /// <summary>Follows GitHub's forwarding by hand: every step must stay with GitHub.</summary>
    private static async Task<HttpResponseMessage?> Open(HttpClient http, string address, CancellationToken stop)
    {
        var next = new Uri(address);
        for (var step = 0; step < 6; step++)
        {
            if (!Trusted(next)) return null;
            var r = await http.GetAsync(next, HttpCompletionOption.ResponseHeadersRead, stop).ConfigureAwait(false);
            if ((int)r.StatusCode is not (301 or 302 or 303 or 307 or 308) || r.Headers.Location is not { } to)
            {
                if (r.StatusCode == HttpStatusCode.OK) return r;
                r.Dispose(); return null;
            }
            next = to.IsAbsoluteUri ? to : new Uri(next, to);
            r.Dispose();
        }
        return null;
    }

    /// <summary>null = no answer or a bad one. The bytes come back too, to be kept.</summary>
    public static async Task<(Release Release, byte[] Data)?> Look(HttpClient? http = null)
    {
        try
        {
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(25));
            using var r = await Open(http ?? client, Project + Manifest, limit.Token).ConfigureAwait(false);
            if (r is null || r.Content.Headers.ContentLength > ManifestLimit) return null;
            using var from = await r.Content.ReadAsStreamAsync(limit.Token).ConfigureAwait(false);
            var buffer = new byte[ManifestLimit + 1];
            var n = await from.ReadAtLeastAsync(buffer, buffer.Length, false, limit.Token).ConfigureAwait(false);
            var data = buffer[..n];
            return Parse(data) is { } release ? (release, data) : null;
        }
        catch (Exception e) when (e is HttpRequestException or IOException or OperationCanceledException) { return null; }
    }

    /// <summary>Downloads the package into `path` and checks size and checksum. false leaves no file behind.</summary>
    public static async Task<bool> Download(Release release, string path, Action<double> progress, CancellationToken stop, HttpClient? http = null)
    {
        var good = false;
        try
        {
            using var stall = CancellationTokenSource.CreateLinkedTokenSource(stop);
            stall.CancelAfter(TimeSpan.FromSeconds(30));
            using var r = await Open(http ?? client, Project + Package, stall.Token).ConfigureAwait(false);
            if (r is null || r.Content.Headers.ContentLength is { } said && said != release.Size) return false;
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            long got = 0;
            using (var from = await r.Content.ReadAsStreamAsync(stall.Token).ConfigureAwait(false))
            using (var to = File.Create(path))
            {
                var buffer = new byte[1 << 16];
                while (true)
                {
                    stall.CancelAfter(TimeSpan.FromSeconds(30));
                    var n = await from.ReadAsync(buffer, stall.Token).ConfigureAwait(false);
                    if (n == 0) break;
                    if ((got += n) > release.Size) return false;
                    hash.AppendData(buffer, 0, n);
                    await to.WriteAsync(buffer.AsMemory(0, n), stall.Token).ConfigureAwait(false);
                    progress(got / (double)release.Size);
                }
            }
            return good = got == release.Size && Convert.ToHexStringLower(hash.GetHashAndReset()) == release.Sha256;
        }
        catch (Exception e) when (e is HttpRequestException or IOException or UnauthorizedAccessException or OperationCanceledException) { Log.Write("update", e.GetType().Name); return false; }
        finally { if (!good) Delete(path); }
    }

    // MARK: The package

    /// <summary>Takes Medium.exe and the text files out of the zip into `into`. Anything with another path refuses the whole zip.</summary>
    public static string? Unpack(string zip, string into)
    {
        try
        {
            using var archive = ZipFile.OpenRead(zip);
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var take = new List<(ZipArchiveEntry Entry, string Name)>();
            foreach (var e in archive.Entries)
            {
                if (e.FullName == Folder + "/") continue;
                if (!e.FullName.StartsWith(Folder + "/", StringComparison.Ordinal)) return null;
                var name = e.FullName[(Folder.Length + 1)..];
                if (name is "" or "." or ".." || name.IndexOfAny(['/', '\\', ':']) >= 0 || !seen.Add(name)) return null;
                if (name == "Medium.exe" || texts.Contains(name)) take.Add((e, name));
            }
            if (!take.Any(t => t.Name == "Medium.exe")) return null;
            Directory.CreateDirectory(into);
            foreach (var (entry, name) in take)
            {
                var most = name == "Medium.exe" ? ExeLimit : TextLimit;
                using var from = entry.Open();
                using var to = File.Create(Path.Combine(into, name));
                var buffer = new byte[1 << 16]; long got = 0; int n;
                while ((n = from.Read(buffer)) > 0)
                {
                    if ((got += n) > most) return null;   // what the zip says about sizes is not believed
                    to.Write(buffer, 0, n);
                }
            }
            return Path.Combine(into, "Medium.exe");
        }
        catch (Exception e) when (e is IOException or InvalidDataException or UnauthorizedAccessException or NotSupportedException) { Log.Write("update", e.Message); return null; }
    }

    /// <summary>A Windows program for 64-bit PCs that says it is this version.</summary>
    public static bool IsProgram(string path, string version)
    {
        try
        {
            using var pe = new PEReader(File.OpenRead(path));
            return pe.PEHeaders is { IsCoffOnly: false } h && h.CoffHeader.Machine == Machine.Amd64 && Same(FileVersion(pe), version);
        }
        catch (Exception e) when (e is IOException or BadImageFormatException or UnauthorizedAccessException or InvalidOperationException or ArgumentException or OverflowException) { return false; }
    }

    /// <summary>The number in the version resource of a Windows file, read by hand so that it is the same on every system.</summary>
    public static string? FileVersion(PEReader pe)
    {
        if (pe.PEHeaders.PEHeader?.ResourceTableDirectory is not { RelativeVirtualAddress: > 0 } table) return null;
        var tree = pe.GetSectionData(table.RelativeVirtualAddress).GetContent();
        uint At(int o) => BitConverter.ToUInt32(tree.AsSpan().Slice(o, 4));
        int Count(int dir) => BitConverter.ToUInt16(tree.AsSpan().Slice(dir + 12, 2)) + BitConverter.ToUInt16(tree.AsSpan().Slice(dir + 14, 2));
        // Three levels: kind (16 = version), name, language.
        var at = 0;
        for (var level = 0; level < 3; level++)
        {
            var entry = -1;
            for (var i = 0; i < Count(at); i++) if (level > 0 || At(at + 16 + i * 8) == 16) { entry = at + 16 + i * 8; break; }
            if (entry < 0) return null;
            var to = At(entry + 4);
            if ((to & 0x80000000) != 0 != level < 2) return null;
            at = (int)(to & 0x7FFFFFFF);
        }
        var data = pe.GetSectionData((int)At(at)).GetContent().AsSpan();
        var length = (int)Math.Min(At(at + 4), (uint)data.Length);
        for (var o = 0; o + 16 <= length; o += 4)
        {
            if (BitConverter.ToUInt32(data[o..]) != 0xFEEF04BD) continue;
            uint high = BitConverter.ToUInt32(data[(o + 8)..]), low = BitConverter.ToUInt32(data[(o + 12)..]);
            return $"{high >> 16}.{high & 0xFFFF}.{low >> 16}.{low & 0xFFFF}";
        }
        return null;
    }

    // MARK: The swap

    public static string Beside(string exe, string what) => Path.Combine(Path.GetDirectoryName(exe)!, $"{Path.GetFileNameWithoutExtension(exe)}.{what}.exe");

    /// <summary>
    /// Puts `fresh` in the place of the running exe. Windows lets a running program be renamed, not overwritten.
    /// Whatever fails, the version in use is put back. `start` starts the new one; false takes it back too.
    /// </summary>
    public static Swapped Swap(string exe, string fresh, Func<bool> start, Action<string, string>? move = null)
    {
        move ??= (from, to) => File.Move(from, to);
        string waiting = Beside(exe, "new"), old = Beside(exe, "old");
        try { File.Copy(fresh, waiting, true); }
        catch (Exception e) when (Blocked(e)) { Log.Write("update", e.Message); Delete(waiting); return Swapped.NotWritable; }
        try { File.Delete(old); move(exe, old); }
        catch (Exception e) when (Blocked(e)) { Log.Write("update", e.Message); Delete(waiting); return Swapped.NotWritable; }
        var placed = false;
        try
        {
            move(waiting, exe); placed = true;
            if (start()) return Swapped.Done;
        }
        catch (Exception e) when (Blocked(e)) { Log.Write("update", e.Message); }
        // Back to the version in use. A virus scanner may hold a fresh file for a moment.
        for (var again = 0; again < 10; again++)
        {
            try { if (placed) { move(exe, waiting); placed = false; } move(old, exe); break; }
            catch (Exception e) when (Blocked(e)) { Log.Write("update", "putting back: " + e.Message); Thread.Sleep(200); }
        }
        if (!File.Exists(exe)) try { File.Copy(old, exe); } catch (Exception e) when (Blocked(e)) { Log.Write("update", "putting back: " + e.Message); }
        Delete(waiting);
        return Swapped.Failed;
    }
    private static bool Blocked(Exception e) => e is IOException or UnauthorizedAccessException;

    /// <summary>Licence and read-me beside the exe: only those already there are replaced.</summary>
    public static void Texts(string from, string exe)
    {
        foreach (var name in texts)
        {
            string source = Path.Combine(from, name), target = Path.Combine(Path.GetDirectoryName(exe)!, name);
            try { if (File.Exists(source) && File.Exists(target)) File.Copy(source, target, true); }
            catch (Exception e) when (Blocked(e)) { Log.Write("update", e.Message); }
        }
    }

    /// <summary>What an update left behind: the old exe and downloads of some days ago.</summary>
    public static bool Tidy(string? exe, string downloads, DateTime now)
    {
        var clean = true;
        if (exe is not null) foreach (var what in new[] { "old", "new" }) { var p = Beside(exe, what); Delete(p); clean &= !File.Exists(p); }
        try
        {
            if (Directory.Exists(downloads))
                foreach (var d in Directory.GetDirectories(downloads))
                    if (now - Directory.GetLastWriteTimeUtc(d) > TimeSpan.FromDays(3)) Directory.Delete(d, true);
        }
        catch (Exception e) when (Blocked(e)) { Log.Write("update", e.Message); }
        return clean;
    }
    private static void Delete(string path) { try { File.Delete(path); } catch (Exception e) when (Blocked(e)) { } }
}
