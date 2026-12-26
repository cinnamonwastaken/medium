using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

namespace Medium;

/// <summary>
/// Steam shows a window of its own ("Launching…") when a game is started from outside. While Medium shows the start,
/// exactly that window stays out of sight. Everything Steam asks has other titles and stays; if the start takes long,
/// the window comes back. On the Mac: SteamHush.swift and rosetta/steamwebhelper.
/// </summary>
public static partial class Hush
{
    private static readonly byte[] key = Encoding.UTF8.GetBytes("\"GameAction_LaunchingDialog_Title\":");
    private static List<string>? titles;
    private static int round;

    /// <summary>The window's title in every language Steam brings along.</summary>
    public static List<string> Titles(string steam)
    {
        var found = new HashSet<string>(StringComparer.Ordinal);
        try
        {
            foreach (var f in Directory.EnumerateFiles(Path.Combine(steam, "steamui", "localization"), "steamui_*.js"))
                try { if (new FileInfo(f).Length < 20_000_000 && Title(File.ReadAllBytes(f)) is { } t) found.Add(t); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        return [.. found.Order(StringComparer.Ordinal)];
    }
    public static string? Title(ReadOnlySpan<byte> text)
    {
        var at = text.IndexOf(key); if (at < 0) return null;
        text = text[(at + key.Length)..]; if (text.IsEmpty || text[0] != '"') return null;
        var end = 1; while (end < text.Length && text[end] != '"') end += text[end] == '\\' ? 2 : 1;
        if (end >= text.Length) return null;
        try { return System.Text.Json.Nodes.JsonNode.Parse(text[..(end + 1)])?.GetValue<string>() is { Length: > 0 } t && !t.Contains('\n') ? t : null; } catch (System.Text.Json.JsonException) { return null; }
    }

    /// <summary>Hides it as long as the game is on its way, for 45 seconds at most.</summary>
    public static void Begin(Func<bool> starting)
    {
        if (!OperatingSystem.IsWindows()) return;
        var mine = Interlocked.Increment(ref round);
        _ = Task.Run(async () =>
        {
            titles ??= new StoreScan(new WindowsRegistry()).SteamFolder is { } s && Titles(s) is { Count: > 0 } t ? t : null;
            if (titles is not { } names) return;
            var hidden = new Dictionary<IntPtr, nint>(); var clock = Stopwatch.StartNew(); double? there = null; var slow = false;
            while (mine == Volatile.Read(ref round))
            {
                if (!starting()) there ??= clock.Elapsed.TotalSeconds;
                // The game is there: Steam closes its window by itself a few seconds later.
                if (there is { } since && clock.Elapsed.TotalSeconds - since > 8) break;
                if (there is null && clock.Elapsed.TotalSeconds > 45) { slow = true; break; }
                foreach (var n in names)
                    for (var w = FindWindowEx(0, 0, null, n); w != 0; w = FindWindowEx(0, w, null, n))
                    {
                        if (!hidden.ContainsKey(w))
                        {
                            if (!IsSteams(w)) continue;
                            // See-through first: it may not be on the screen yet, and then never flashes up.
                            hidden[w] = GetWindowLongPtr(w, -20);
                            SetWindowLongPtr(w, -20, hidden[w] | 0x80000); SetLayeredWindowAttributes(w, 0, 0, 2);
                        }
                        if (IsWindowVisible(w)) ShowWindowAsync(w, 0);
                    }
                await Task.Delay(20);
            }
            foreach (var (w, style) in hidden)
            {
                if (!IsWindow(w)) continue;
                SetLayeredWindowAttributes(w, 0, 255, 2); SetWindowLongPtr(w, -20, style);
                if (slow || mine != Volatile.Read(ref round)) ShowWindowAsync(w, 8);
            }
        }).ContinueWith(t => Log.Write("hush", t.Exception!.InnerException?.Message ?? ""), TaskContinuationOptions.OnlyOnFaulted);
    }

    private static bool IsSteams(IntPtr window)
    {
        GetWindowThreadProcessId(window, out var id);
        try { using var p = Process.GetProcessById((int)id); return p.ProcessName.ToLowerInvariant() is "steam" or "steamwebhelper"; }
        catch (Exception e) when (e is ArgumentException or InvalidOperationException) { return false; }
    }
    [LibraryImport("user32.dll", EntryPoint = "FindWindowExW", StringMarshalling = StringMarshalling.Utf16)] private static partial IntPtr FindWindowEx(IntPtr parent, IntPtr after, string? kind, string title);
    [LibraryImport("user32.dll")] private static partial uint GetWindowThreadProcessId(IntPtr window, out uint id);
    [LibraryImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] private static partial nint GetWindowLongPtr(IntPtr window, int index);
    [LibraryImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] private static partial nint SetWindowLongPtr(IntPtr window, int index, nint value);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool SetLayeredWindowAttributes(IntPtr window, uint colour, byte alpha, uint flags);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool IsWindowVisible(IntPtr window);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool IsWindow(IntPtr window);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool ShowWindowAsync(IntPtr window, int how);
}
