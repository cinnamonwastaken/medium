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
    /// <summary>The game's programs, and whether Medium raised their priority.</summary>
    private static readonly Dictionary<int, bool> lifted = [];
    private static volatile bool on;
    private static (Game? Game, bool Is) guarded;

    /// <summary>The game is there.</summary>
    public static void Begin()
    {
        if (on || !OperatingSystem.IsWindows()) return;
        on = true; lock (lifted) lifted.Clear();
        lock (self) Stand();
        if (Settings.Now.FastPlan) Fast();
        Awake(true);
    }
    /// <summary>A controller does not count as input for Windows: without this the screen goes dark in the middle of a game. Windows keeps the wish per thread, so always the window's.</summary>
    private static void Awake(bool yes) => Avalonia.Threading.Dispatcher.UIThread.Post(() => SetThreadExecutionState(yes && on ? 0x80000003 : 0x80000000));
    [LibraryImport("kernel32.dll")] private static partial uint SetThreadExecutionState(uint flags);
    public static void End()
    {
        if (!on) return;
        on = false; if (OperatingSystem.IsWindows()) Awake(false);
        if (OperatingSystem.IsWindows()) { lock (self) Self(ProcessPriorityClass.Normal); Lower(); Recover(); }
    }
    private static readonly object self = new();
    private static int starting;
    private static void Stand() { if (on && Settings.Now.Favor) Self(starting > 0 ? ProcessPriorityClass.Normal : ProcessPriorityClass.BelowNormal); }
    /// <summary>Windows hands a lowered priority on to what a program starts: for a start Medium stands up again.</summary>
    public static T Plainly<T>(Func<T> start)
    {
        lock (self) { starting++; Stand(); }
        try { return start(); }
        finally { lock (self) { starting--; Stand(); } }
    }

    /// <summary>
    /// For the thread that passes on a phone's buttons: it sleeps nearly all the time, and must not wait behind the game
    /// while Medium stands back. Only "time critical" gets it there from a lowered program.
    /// </summary>
    public static void FirstInLine() { if (OperatingSystem.IsWindows()) SetThreadPriority(GetCurrentThread(), 15); }
    [LibraryImport("kernel32.dll")] private static partial IntPtr GetCurrentThread();
    [LibraryImport("kernel32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool SetThreadPriority(IntPtr thread, int priority);

    /// <summary>A helper may outlive its game: it gets its old place back.</summary>
    private static void Lower()
    {
        KeyValuePair<int, bool>[] all;
        lock (lifted) { all = [.. lifted]; lifted.Clear(); }
        foreach (var (id, raised) in all)
            try
            {
                using var p = Process.GetProcessById(id);
                if (raised && p.PriorityClass == ProcessPriorityClass.AboveNormal) p.PriorityClass = ProcessPriorityClass.Normal;
                var free = new Throttling { Version = 1 };   // Windows decides again
                SetProcessInformation(p.Handle, 4, free, Marshal.SizeOf<Throttling>());
            }
            catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception) { }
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
        // Looked up once for a start, also when the game is lost from sight for a moment.
        if (!ReferenceEquals(guarded.Game, g)) guarded = (g, g.Store is Store.Hoyo or >= Store.Riot || Guarded(g.Folder))   /* their guards have no telling names in the folder */;
        if (guarded.Is) return;
        foreach (var id in programs)
        {
            // Under the lock as a whole: End, which may come from a newer start, then finds either all of it or nothing.
            lock (lifted)
            {
                if (!on) return;
                if (!lifted.TryAdd(id, false)) continue;
                try
                {
                    using var p = Process.GetProcessById(id);
                    if (p.PriorityClass == ProcessPriorityClass.Normal) { p.PriorityClass = ProcessPriorityClass.AboveNormal; lifted[id] = true; }
                    var full = new Throttling { Version = 1, Control = 1, State = 0 };   // never slowed down to save energy
                    SetProcessInformation(p.Handle, 4, full, Marshal.SizeOf<Throttling>());
                }
                catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception) { }   // gone, or it belongs to somebody else
            }
        }
    }
    public static bool Guarded(string? folder)
    {
        if (!Directory.Exists(folder)) return false;
        try
        {
            var deep = new EnumerationOptions { RecurseSubdirectories = true, MaxRecursionDepth = 3, IgnoreInaccessible = true };
            return Directory.EnumerateFileSystemEntries(folder, "*", deep).Take(20_000).Select(p => Path.GetFileName(p).ToLowerInvariant())
                .Any(n => n.Contains("easyanticheat") || n.Contains("battleye") || n.Contains("anticheat") || n.Contains("anti-cheat")
                    || n is "gameguard" or "leagueclient.exe" or "valorant.exe" or "riotclientservices.exe" or "robloxplayerbeta.exe" || n.Contains("xigncode") || n == "x3.xem" || n.StartsWith("start_protected_game"));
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
            try { Plainly(() => Process.Start(new ProcessStartInfo(Path.GetFullPath(exe), "-silent") { UseShellExecute = true }))?.Dispose(); }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("steam", e.Message); }
        });
    }
}
