using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Medium;

/// <summary>Both languages stand side by side in the code, so no text can miss its translation.</summary>
public static class Text
{
    public static bool German { get; private set; } = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
    public static string L(string german, string english) => German ? german : english;
    public static void Use(string language) => German = language switch
    {
        "de" => true, "en" => false, _ => CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de"
    };
    public static CultureInfo Culture => CultureInfo.GetCultureInfo(German ? "de-DE" : "en-US");
    public static string Steam => German ? "german" : "english";

    public static string Played(int minutes) => minutes < 60
        ? L($"{minutes} Min. gespielt", $"{minutes} min played")
        : L($"{Number(minutes / 60.0)} Std. gespielt", $"{Number(minutes / 60.0)} h played");
    /// <summary>To the minute, for one round.</summary>
    public static string Round(int minutes) => minutes < 60 || minutes % 60 == 0 ? Played(minutes) : L($"{minutes / 60} Std. {minutes % 60} Min. gespielt", $"{minutes / 60} h {minutes % 60} min played");
    private static string Number(double hours) => hours >= 10 ? hours.ToString("N0", Culture) : hours.ToString("0.#", Culture);

    public static string Ago(DateTime then, DateTime now)
    {
        var days = (now.Date - then.Date).Days;
        return days switch
        {
            <= 0 => L("Heute gespielt", "Played today"),
            1 => L("Gestern gespielt", "Played yesterday"),
            < 7 => L($"Vor {days} Tagen gespielt", $"Played {days} days ago"),
            < 14 => L("Vor einer Woche gespielt", "Played a week ago"),
            < 60 => L($"Vor {days / 7} Wochen gespielt", $"Played {days / 7} weeks ago"),
            _ => L($"Zuletzt im {then.ToString("MMMM yyyy", Culture)}", $"Last played {then.ToString("MMMM yyyy", Culture)}")
        };
    }

    /// <summary>When a friend was last there.</summary>
    public static string Last(DateTime then, DateTime now)
    {
        var minutes = (now - then).TotalMinutes; var days = (now.Date - then.Date).Days;
        return minutes switch
        {
            < 2 => L("Gerade noch da", "Here a moment ago"), < 60 => L($"Vor {(int)minutes} Minuten da", $"Here {(int)minutes} minutes ago"),
            _ when days <= 0 => (int)(minutes / 60) == 1 ? L("Vor einer Stunde da", "Here an hour ago") : L($"Vor {(int)(minutes / 60)} Stunden da", $"Here {(int)(minutes / 60)} hours ago"),
            _ => days == 1 ? L("Gestern da", "Here yesterday") : days < 60 ? L($"Vor {days} Tagen da", $"Here {days} days ago") : L($"Zuletzt im {then.ToString("MMMM yyyy", Culture)}", $"Last here in {then.ToString("MMMM yyyy", Culture)}")
        };
    }

    public static string Percent(double part) => part.ToString("P0", Culture);
    public static string Day(DateTime d) => d.ToString(German ? "d. MMMM yyyy" : "MMMM d, yyyy", Culture);
    public static string Size(long bytes) => bytes >= 1L << 30 ? (bytes / (double)(1L << 30)).ToString("0.#", Culture) + " GB" : (bytes / (double)(1L << 20)).ToString("0", Culture) + " MB";
    /// <summary>Letters and digits only: "DOOM® Eternal" and "Doom Eternal" are one game.</summary>
    public static string Plain(string name) => new(name.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());
}

/// <summary>Where Medium keeps its things. Nothing is written outside this folder.</summary>
public static class Paths
{
    /// <summary>MEDIUM_HOME puts everything elsewhere, e.g. on a USB stick next to the program.</summary>
    public static string Home { get; } = Environment.GetEnvironmentVariable("MEDIUM_HOME") is { Length: > 0 } h
        ? h : OperatingSystem.IsWindows() ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Medium")
        : Path.Combine(Path.GetTempPath(), "medium-windows");   // a developer's Mac: the folder there belongs to Medium for the Mac
    public static string Art => Path.Combine(Home, "Art");
    public static string Covers => Path.Combine(Home, "Covers");
    public static string File(string name) => Path.Combine(Home, name);

    /// <summary>Written beside the old file first: a crash or a full disk never leaves half a file.</summary>
    public static bool Save(string path, byte[] data)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            // A name of its own: two threads may save the same picture at once.
            var fresh = $"{path}.{Guid.NewGuid():N}.new";
            try { System.IO.File.WriteAllBytes(fresh, data); System.IO.File.Move(fresh, path, true); }
            catch { System.IO.File.Delete(fresh); throw; }
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("save", e.Message); return false; }
    }
    /// <summary>For a file without a path of its own: nothing is cut off before all of the new content is written.</summary>
    internal static async Task Overwrite(Stream to, byte[] data)
    {
        if (to.CanSeek) to.Position = 0;
        await to.WriteAsync(data); await to.FlushAsync();
        if (to.CanSeek) to.SetLength(data.Length);
    }
    /// <summary>Files that exist but could not be read. They hold what the user did, so they are set aside before anything takes their place.</summary>
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, bool> unread = new();
    public static bool Save<T>(string path, T value)
    {
        if (unread.ContainsKey(path))
        {
            try { if (System.IO.File.Exists(path)) System.IO.File.Copy(path, $"{path}.{DateTime.Now:yyyyMMdd-HHmmss-fff}.bad"); unread.TryRemove(path, out _); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("save", $"{Path.GetFileName(path)} is left alone: {e.Message}"); return false; }
        }
        return Save(path, JsonSerializer.SerializeToUtf8Bytes(value, Json.Options));
    }
    public static T? Load<T>(string path) where T : class
    {
        for (var again = 0; ; again++)
        {
            try { return System.IO.File.Exists(path) ? JsonSerializer.Deserialize<T>(System.IO.File.ReadAllBytes(path), Json.Options) : null; }
            catch (IOException) when (again < 4) { Thread.Sleep(50); }   // a virus scanner or a backup lets go again soon
            catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { unread[path] = true; Log.Write("load", $"{Path.GetFileName(path)}: {e.Message}"); return null; }
        }
    }
}

public static class Json
{
    public static readonly JsonSerializerOptions Options = new() { WriteIndented = true };
    public static JsonNode? Parse(byte[]? data) { try { return data is null ? null : JsonNode.Parse(data); } catch (JsonException) { return null; } }
    public static JsonNode? At(this JsonNode? n, params string[] way)
    {
        foreach (var k in way) n = n is JsonObject o && o.TryGetPropertyValue(k, out var v) ? v : null;
        return n;
    }
    public static IEnumerable<JsonNode> List(this JsonNode? n) => n is JsonArray a ? a.OfType<JsonNode>() : [];
    public static string? Str(this JsonNode? n) => n is JsonValue v ? Words(v) : null;
    private static string? Words(JsonValue v) { try { return v.TryGetValue(out string? s) ? s : v.ToString(); } catch (InvalidOperationException) { return null; } }   // broken letters
    /// <summary>Steam sends 64-bit numbers as text.</summary>
    public static long? Int(this JsonNode? n) => n.Str() is { } s && double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? (long)d : null;
    public static double? Num(this JsonNode? n) => n.Str() is { } s && double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null;
    public static bool Yes(this JsonNode? n) => n is JsonValue v && v.TryGetValue(out bool b) && b;
}

/// <summary>A short log for finding faults. Never holds tokens or addresses with tokens.</summary>
public static class Log
{
    private static readonly Lock gate = new();
    public static string File => Paths.File("medium.log");
    public static void Write(string what, string text)
    {
        lock (gate)
        {
            try
            {
                Directory.CreateDirectory(Paths.Home);
                if (System.IO.File.Exists(File) && new FileInfo(File).Length > 512 << 10) System.IO.File.Delete(File);
                System.IO.File.AppendAllText(File, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {what}: {text}\n");
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }
}

/// <summary>Opens addresses and folders, but only kinds Medium means to open.</summary>
public static class Opener
{
    private static readonly HashSet<string> kinds = ["https", "steam", "com.epicgames.launcher", "goggalaxy", "itch", "uplay", "origin2", "amazon-games"];
    /// <summary>The one page of Windows' settings that Medium opens.</summary>
    public const string GameMode = "ms-settings:gaming-gamemode";
    public static bool Allowed(string address) => address == GameMode || Uri.TryCreate(address, UriKind.Absolute, out var u) && kinds.Contains(u.Scheme);

    public static bool Open(string address)
    {
        if (!Allowed(address)) return false;
        try { Boost.Plainly(() => Process.Start(new ProcessStartInfo(address) { UseShellExecute = true }))?.Dispose(); return true; }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException or PlatformNotSupportedException) { Log.Write("open", e.Message); return false; }
    }

    /// <summary>A program from the Microsoft Store by its own address, nothing else.</summary>
    public static bool App(string address)
    {
        if (!OperatingSystem.IsWindows() || !System.Text.RegularExpressions.Regex.IsMatch(address, @"^shell:AppsFolder\\[A-Za-z0-9.\-]+_[a-z0-9]+![A-Za-z0-9._\-]+$")) return false;
        try { Boost.Plainly(() => Process.Start(new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe")) { UseShellExecute = false, ArgumentList = { address } }))?.Dispose(); return true; }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("open", e.Message); return false; }
    }

    public static void Folder(string path)
    {
        if (!Directory.Exists(path)) return;
        try
        {
            var p = new ProcessStartInfo(OperatingSystem.IsWindows() ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe") : "/usr/bin/open") { UseShellExecute = false };
            p.ArgumentList.Add(path);
            Process.Start(p)?.Dispose();
        }
        catch (System.ComponentModel.Win32Exception e) { Log.Write("folder", e.Message); }
    }
}

/// <summary>Sign-ins, encrypted by Windows for this user account (DPAPI). Elsewhere nothing is kept.</summary>
public static partial class Secrets
{
    private static string Name(string key) => Paths.File(key + ".secret");
    public static bool Has(string key) => File.Exists(Name(key));

    public static void Write(string key, string? value)
    {
        if (string.IsNullOrEmpty(value)) { try { File.Delete(Name(key)); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } return; }
        if (OperatingSystem.IsWindows() && Turn(System.Text.Encoding.UTF8.GetBytes(value), true) is { } sealed_) Paths.Save(Name(key), sealed_);
    }

    public static string? Read(string key)
    {
        try { return OperatingSystem.IsWindows() && Has(key) && Turn(File.ReadAllBytes(Name(key)), false) is { } open ? System.Text.Encoding.UTF8.GetString(open) : null; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    [StructLayout(LayoutKind.Sequential)] private struct Blob { public int Size; public IntPtr Data; }
    [LibraryImport("crypt32.dll", EntryPoint = "CryptProtectData", SetLastError = true)] [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool Protect(in Blob input, IntPtr name, IntPtr extra, IntPtr reserved, IntPtr prompt, int flags, out Blob output);
    [LibraryImport("crypt32.dll", EntryPoint = "CryptUnprotectData", SetLastError = true)] [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool Unprotect(in Blob input, IntPtr name, IntPtr extra, IntPtr reserved, IntPtr prompt, int flags, out Blob output);
    [LibraryImport("kernel32.dll")] private static partial IntPtr LocalFree(IntPtr memory);

    private static byte[]? Turn(byte[] data, bool seal)
    {
        var pin = GCHandle.Alloc(data, GCHandleType.Pinned);
        try
        {
            var input = new Blob { Size = data.Length, Data = pin.AddrOfPinnedObject() };
            const int silent = 1;
            Blob output;
            if (!(seal ? Protect(input, 0, 0, 0, 0, silent, out output) : Unprotect(input, 0, 0, 0, 0, silent, out output))) { Log.Write("secrets", $"Windows error {Marshal.GetLastPInvokeError()}"); return null; }
            var result = new byte[output.Size];
            Marshal.Copy(output.Data, result, 0, output.Size);
            LocalFree(output.Data);
            return result;
        }
        finally { pin.Free(); }
    }
}
