using System.Diagnostics;
using System.Runtime.InteropServices;

namespace Medium;

/// <summary>When Medium wakes Steam, so that a game does not have to wait for it.</summary>
public enum SteamHead { Never, Page, Start }

/// <summary>
/// What Medium does for a game while it runs: the game goes before other programs, Medium itself steps back, and on wish
/// Windows uses its fastest power plan. Everything ends with the game. Windows' own Game Mode switches itself on for games.
/// </summary>
public static partial class Boost
{
    private static readonly HashSet<int> lifted = [];
    private static bool on;
    private static bool? guarded;

    /// <summary>The game is there.</summary>
    public static void Begin()
    {
        if (on || !OperatingSystem.IsWindows()) return;
        on = true; guarded = null; lock (lifted) lifted.Clear();
        if (Settings.Now.Favor) Self(ProcessPriorityClass.BelowNormal);
        if (Settings.Now.FastPlan) Fast();
    }
    public static void End()
    {
        if (!on) return;
        on = false;
        if (OperatingSystem.IsWindows()) { Self(ProcessPriorityClass.Normal); Recover(); }
    }
    private static void Self(ProcessPriorityClass p)
    {
        try { using var me = Process.GetCurrentProcess(); me.PriorityClass = p; } catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { }
    }

    /// <summary>One step above normal, never more: higher ones can starve sound and mouse. A game that chose for itself keeps its choice.</summary>
    public static void Lift(Game g, IEnumerable<int> programs)
    {
        if (!on || !Settings.Now.Favor || !OperatingSystem.IsWindows()) return;
        // Protection against cheating does not like other programs touching the game.
        if (guarded ??= Guarded(g.Folder)) return;
        foreach (var id in programs)
        {
            lock (lifted) if (!lifted.Add(id)) continue;
            try
            {
                using var p = Process.GetProcessById(id);
                if (p.PriorityClass == ProcessPriorityClass.Normal) p.PriorityClass = ProcessPriorityClass.AboveNormal;
                var full = new Throttling { Version = 1, Control = 1, State = 0 };   // never slowed down to save energy
                SetProcessInformation(p.Handle, 4, full, Marshal.SizeOf<Throttling>());
            }
            catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception) { }   // gone, or it belongs to somebody else
        }
    }
    public static bool Guarded(string? folder)
    {
        if (!Directory.Exists(folder)) return false;
        try
        {
            var deep = new EnumerationOptions { RecurseSubdirectories = true, MaxRecursionDepth = 3, IgnoreInaccessible = true };
            return Directory.EnumerateFileSystemEntries(folder, "*", deep).Take(20_000).Select(p => Path.GetFileName(p).ToLowerInvariant())
                .Any(n => n.Contains("easyanticheat") || n.Contains("battleye") || n.Contains("anticheat") || n.Contains("anti-cheat") || n.StartsWith("start_protected_game"));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return true; }   // not sure: hands off
    }
    [StructLayout(LayoutKind.Sequential)] private struct Throttling { public uint Version, Control, State; }
    [LibraryImport("kernel32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool SetProcessInformation(IntPtr process, int kind, in Throttling value, int size);

    // MARK: Power plan

    private static readonly Guid high = new("8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"), ultimate = new("e9a42b02-d5df-448d-aa00-03f14749eb61");
    private static string Before => Paths.File("power-plan.txt");
    [LibraryImport("powrprof.dll")] private static partial uint PowerGetActiveScheme(IntPtr root, out IntPtr plan);
    [LibraryImport("powrprof.dll")] private static partial uint PowerSetActiveScheme(IntPtr root, in Guid plan);
    [LibraryImport("kernel32.dll")] private static partial IntPtr LocalFree(IntPtr memory);
    [StructLayout(LayoutKind.Sequential)] private struct Power { public byte Plugged, Flag, Percent, Saver; public int Left, Full; }
    [LibraryImport("kernel32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool GetSystemPowerStatus(out Power power);

    public static Guid? Plan()
    {
        if (!OperatingSystem.IsWindows() || PowerGetActiveScheme(0, out var at) != 0 || at == 0) return null;
        try { return Marshal.PtrToStructure<Guid>(at); } finally { LocalFree(at); }
    }
    /// <summary>The plan of before is written down first: even after a crash the next start gives it back.</summary>
    private static void Fast()
    {
        if (GetSystemPowerStatus(out var p) && p.Plugged == 0) return;   // on battery the user wants to play longer, not faster
        if (Plan() is not { } now || now == high || now == ultimate) return;
        Paths.Save(Before, System.Text.Encoding.UTF8.GetBytes(now.ToString()));
        if (!File.Exists(Before)) return;
        if (PowerSetActiveScheme(0, high) != 0) { Log.Write("power", "this PC has no fast plan"); Drop(); }
    }
    /// <summary>Gives back the user's own plan, unless they have chosen another one meanwhile.</summary>
    public static void Recover()
    {
        if (on || !OperatingSystem.IsWindows()) return;
        try
        {
            if (!File.Exists(Before)) return;
            if (Guid.TryParse(File.ReadAllText(Before), out var was) && Plan() == high && PowerSetActiveScheme(0, was) != 0) { Log.Write("power", "could not give back the plan"); return; }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return; }
        Drop();
    }
    private static void Drop() { try { File.Delete(Before); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }

    /// <summary>Windows' own Game Mode: on unless somebody switched it off.</summary>
    public static bool GameMode => new WindowsRegistry().Text("HKCU", @"Software\Microsoft\GameBar", "AutoGameModeEnabled") != "0";

    // MARK: Steam

    private static long warmed = -200_000;
    /// <summary>Starts Steam without its window. Its own start is what a game waits for longest.</summary>
    public static void WarmSteam()
    {
        if (!OperatingSystem.IsWindows() || Environment.TickCount64 - warmed < 120_000) return;
        warmed = Environment.TickCount64;
        _ = Task.Run(() =>
        {
            var running = Process.GetProcessesByName("steam");
            foreach (var p in running) p.Dispose();
            if (running.Length > 0 || new WindowsRegistry().Text("HKCU", @"Software\Valve\Steam", "SteamExe") is not { } exe || !File.Exists(exe)) return;
            try { Process.Start(new ProcessStartInfo(Path.GetFullPath(exe), "-silent") { UseShellExecute = true })?.Dispose(); }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("steam", e.Message); }
        });
    }
}
