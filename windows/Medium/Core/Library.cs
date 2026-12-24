using System.Diagnostics;
using System.Runtime.InteropServices;

namespace Medium;

/// <summary>Everything the user has, from all stores, in one list. Lives on the window's thread.</summary>
public sealed class Library
{
    public sealed class Own { public string Id { get; set; } = ""; public string Name { get; set; } = ""; public string Exe { get; set; } = ""; public string Arguments { get; set; } = ""; }
    public sealed class Played { public int Seconds { get; set; } public DateTime Last { get; set; } }
    /// <summary>What only Medium knows: hearts, hidden games, the user's own programs, play time outside Steam.</summary>
    public sealed class Notes
    {
        public List<Own> Own { get; set; } = [];
        public List<string> Favorites { get; set; } = [];
        public List<string> Hidden { get; set; } = [];
        public List<int> Wishes { get; set; } = [];
        public Dictionary<string, Played> Played { get; set; } = [];
        /// <summary>Steam's number of a game from another store; 0 = Steam does not have it.</summary>
        public Dictionary<string, int> Twins { get; set; } = [];
        public Dictionary<string, string> Covers { get; set; } = [];
    }

    public static Library Now { get; } = new();
    public Notes Mine { get; private set; } = Paths.Load<Notes>(Paths.File("library.json")) ?? new();
    public IReadOnlyList<Game> Games { get; private set; } = [];
    public StoreScan Scan { get; private set; } = new(new WindowsRegistry());
    public bool Loaded { get; private set; }
    public event Action? Changed;

    private List<Game> owned = Paths.Load<List<Game>>(Paths.File("steam-owned.json")) ?? [];
    private List<Game> found = [];
    private bool scanning;

    public void SaveNotes() => Paths.Save(Paths.File("library.json"), Mine);

    /// <summary>Looks at the stores' files again, beside the window's thread.</summary>
    public async Task Refresh(bool online = false)
    {
        if (!scanning)
        {
            scanning = true;
            try
            {
                (Scan, found) = await Task.Run(() => { var s = new StoreScan(new WindowsRegistry()); return (s, s.All()); });
            }
            finally { scanning = false; }
            Rebuild();
            _ = FindTwins();
        }
        if (online && await SteamAccount.Owned() is { Count: > 0 } fresh)
        {
            owned = fresh;
            Paths.Save(Paths.File("steam-owned.json"), owned);
            Rebuild();
        }
    }
    public void ForgetOwned() { owned = []; Rebuild(); }

    private void Rebuild()
    {
        var next = Merge(found, SteamAccount.SignedIn || !OperatingSystem.IsWindows() ? owned : [], Mine);
        var same = Loaded && next.SequenceEqual(Games);
        Games = next; Loaded = true;
        if (!same) Changed?.Invoke();
    }

    public static List<Game> Merge(IEnumerable<Game> found, IEnumerable<Game> owned, Notes notes)
    {
        var all = new Dictionary<string, Game>();
        foreach (var g in found) all.TryAdd(g.Id, g);
        foreach (var o in owned)
            all[o.Id] = all.TryGetValue(o.Id, out var here) ? here with { Minutes = Math.Max(here.Minutes, o.Minutes), LastPlayed = Later(here.LastPlayed, o.LastPlayed) } : o;
        foreach (var o in notes.Own)
            all[o.Id] = new Game { Id = o.Id, Name = o.Name, Store = Store.Own, Installed = File.Exists(o.Exe), Exe = o.Exe, Arguments = o.Arguments, Folder = Path.GetDirectoryName(o.Exe) };
        var hidden = notes.Hidden.ToHashSet();
        return [.. all.Values.Where(g => !hidden.Contains(g.Id)).Select(g => g with
        {
            SteamId = g.SteamId ?? (notes.Twins.GetValueOrDefault(g.Id) is > 0 and var t ? t : null),
            Cover = notes.Covers.GetValueOrDefault(g.Id),
            Minutes = g.Store == Store.Steam ? g.Minutes : (notes.Played.GetValueOrDefault(g.Id)?.Seconds ?? 0) / 60,
            LastPlayed = Later(g.LastPlayed, notes.Played.GetValueOrDefault(g.Id)?.Last)
        }).OrderBy(g => g.Name, StringComparer.CurrentCultureIgnoreCase)];
    }
    private static DateTime? Later(DateTime? a, DateTime? b) => a is null ? b : b is null ? a : a > b ? a : b;

    /// <summary>Games of other stores borrow Steam's pictures and texts when Steam has a game of the same name.</summary>
    private async Task FindTwins()
    {
        var news = false;
        foreach (var g in Games.Where(g => g.SteamId is null && !Mine.Twins.ContainsKey(g.Id)).ToList())
            if (await SteamShop.Twin(g.Name) is { } id) { Mine.Twins[g.Id] = id; news = true; }
        if (news) { SaveNotes(); Rebuild(); }
    }

    public Game? this[string id] => Games.FirstOrDefault(g => g.Id == id);
    public Game? Steam(int id) => this[$"steam:{id}"];
    public bool IsFavorite(Game g) => Mine.Favorites.Contains(g.Id);
    public bool IsWished(int id) => Mine.Wishes.Contains(id);
    public void Favorite(Game g) { if (!Mine.Favorites.Remove(g.Id)) Mine.Favorites.Insert(0, g.Id); SaveNotes(); Changed?.Invoke(); }
    public void Wish(int id) { if (!Mine.Wishes.Remove(id)) Mine.Wishes.Insert(0, id); SaveNotes(); Changed?.Invoke(); }
    public void Hide(Game g) { if (!Mine.Hidden.Contains(g.Id)) Mine.Hidden.Add(g.Id); SaveNotes(); Rebuild(); }
    public void ShowAll() { Mine.Hidden.Clear(); SaveNotes(); Rebuild(); }

    public Game Add(string exe, string? name = null)
    {
        if (Mine.Own.FirstOrDefault(o => o.Exe.Equals(exe, StringComparison.OrdinalIgnoreCase)) is not { } own)
        {
            own = new Own { Id = "own:" + Guid.NewGuid().ToString("N")[..12], Exe = exe, Name = name ?? NameOf(exe) };
            Mine.Own.Add(own);
        }
        SaveNotes(); Rebuild(); _ = FindTwins();
        return this[own.Id]!;
    }
    public void Remove(Game g) { Mine.Own.RemoveAll(o => o.Id == g.Id); SaveNotes(); Rebuild(); }

    /// <summary>What the program calls itself, else its file name.</summary>
    public static string NameOf(string exe)
    {
        try { if (exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && FileVersionInfo.GetVersionInfo(exe).ProductName?.Trim() is { Length: > 1 } n && !n.Contains("Unity", StringComparison.Ordinal) && n != "BootstrapPackagedGame") return n; }
        catch (IOException) { }
        return Path.GetFileNameWithoutExtension(exe).Replace('_', ' ').Replace('-', ' ').Trim();
    }

    /// <summary>What was played last, then what is new, then the rest.</summary>
    public List<Game> Recent() => [.. Games.Where(g => g.Installed || g.Progress is not null || g.LastPlayed is not null).OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).ThenByDescending(g => g.Installed).ThenBy(g => g.Name).Take(60)];

    public void CountPlay(string id, TimeSpan time)
    {
        var p = Mine.Played.TryGetValue(id, out var old) ? old : Mine.Played[id] = new();
        p.Seconds += (int)time.TotalSeconds; p.Last = DateTime.Now;
        SaveNotes(); Rebuild();
    }
}

/// <summary>Starts games and notices when they end.</summary>
public sealed partial class Launcher
{
    public static Launcher Now { get; } = new();
    public Game? Running { get; private set; }
    /// <summary>Started, but not seen yet: the store's program may still be opening.</summary>
    public bool Starting { get; private set; }
    public event Action? Changed;
    private Process? process;
    private DateTime since;
    private CancellationTokenSource? watch;

    /// <summary>null = on its way; else what went wrong.</summary>
    public string? Play(Game g)
    {
        if (Running?.Id == g.Id) return null;
        Process? fresh = null;
        if (g.Store is Store.Steam or Store.Epic)
        {
            if (g.Link is null || !Opener.Open(g.Link)) return Text.L($"{g.Store.Title()} ließ sich nicht öffnen. Ist es installiert?", $"{g.Store.Title()} could not be opened. Is it installed?");
        }
        else
        {
            if (g.Exe is null || !File.Exists(g.Exe)) return Text.L("Das Programm ist nicht mehr da. Vielleicht wurde es verschoben oder gelöscht.", "The program is gone. Maybe it was moved or deleted.");
            try
            {
                fresh = Process.Start(new ProcessStartInfo(g.Exe) { UseShellExecute = true, Arguments = g.Arguments ?? "", WorkingDirectory = Directory.Exists(g.WorkingFolder) ? g.WorkingFolder : Path.GetDirectoryName(g.Exe) ?? "" });
            }
            catch (System.ComponentModel.Win32Exception e) when (e.NativeErrorCode == 1223) { return ""; }   // the user said no to Windows' question
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException or PlatformNotSupportedException) { Log.Write("play", e.Message); return Text.L("Windows konnte das Spiel nicht starten: ", "Windows could not start the game: ") + e.Message; }
        }
        Settle();   // the game before this one keeps its time
        process?.Dispose(); process = fresh;
        Running = g; Starting = true; since = DateTime.Now;
        Changed?.Invoke();
        watch?.Cancel();
        _ = Watch(g, (watch = new()).Token);
        return null;
    }

    /// <summary>Writes down how long the running game has been played. Steam counts its own.</summary>
    public void Settle()
    {
        if (Running is not { } g || Starting || g.Store == Store.Steam) return;
        var time = DateTime.Now - since; since = DateTime.Now;
        Library.Now.CountPlay(g.Id, time);
    }

    public static void Install(Game g) { if (g.SteamId is { } id && g.Store == Store.Steam) Opener.Open($"steam://install/{id}"); else if (g.Link is not null) Opener.Open(g.Link); }
    public static void Uninstall(Game g) { if (g.Store == Store.Steam && g.SteamId is { } id) Opener.Open($"steam://uninstall/{id}"); }

    private async Task Watch(Game g, CancellationToken stop)
    {
        // A store may update the game first: three minutes until Medium stops waiting.
        var missing = 0;
        try
        {
            while (true)
            {
                await Task.Delay(2000, stop);
                var alive = await Task.Run(() => Alive(g), stop);
                if (Starting && alive) { Starting = false; since = DateTime.Now; Changed?.Invoke(); }
                else if (Starting && DateTime.Now - since > TimeSpan.FromMinutes(3)) break;
                missing = alive || Starting ? 0 : missing + 1;
                if (missing >= 2) break;   // a launcher may hand over to the game for a moment
            }
        }
        catch (OperationCanceledException) { return; }
        Settle();
        process?.Dispose(); process = null;
        Running = null; Starting = false;
        Changed?.Invoke();
        if (g.Store == Store.Steam) { await Task.Delay(4000, CancellationToken.None); await Library.Now.Refresh(); }   // Steam writes the time a little later
    }

    private bool Alive(Game g)
    {
        if (!OperatingSystem.IsWindows()) return false;
        if (g.Store == Store.Steam) return new WindowsRegistry().Text("HKCU", @"Software\Valve\Steam", "RunningAppID") == $"{g.SteamId}";
        try { if (process is { HasExited: false }) return true; } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { }
        // The user's own programs may lie in a folder with others, e.g. Downloads: there only the program itself counts.
        if ((g.Store == Store.Own ? g.Exe : g.Folder) is not { Length: > 3 } place) return false;
        var root = g.Store == Store.Own ? Path.GetFullPath(place) : Path.GetFullPath(place).TrimEnd('\\') + "\\";
        foreach (var p in Process.GetProcesses())
            using (p) if (Program(p.Id) is { } path && (g.Store == Store.Own ? path.Equals(root, StringComparison.OrdinalIgnoreCase) : path.StartsWith(root, StringComparison.OrdinalIgnoreCase))) return true;
        return false;
    }

    [LibraryImport("kernel32.dll")] private static partial IntPtr OpenProcess(int access, [MarshalAs(UnmanagedType.Bool)] bool inherit, int id);
    [LibraryImport("kernel32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool CloseHandle(IntPtr h);
    [LibraryImport("kernel32.dll", EntryPoint = "QueryFullProcessImageNameW", StringMarshalling = StringMarshalling.Utf16)] [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool Name(IntPtr process, int flags, [Out] char[] name, ref int size);
    private static string? Program(int id)
    {
        const int limited = 0x1000;
        var h = OpenProcess(limited, false, id);
        if (h == 0) return null;
        try { var b = new char[1024]; var n = b.Length; return Name(h, 0, b, ref n) ? new string(b, 0, n) : null; }
        finally { CloseHandle(h); }
    }
}
