using System.Diagnostics;
using System.Reflection;
using System.Runtime.InteropServices;

namespace Medium;

/// <summary>Everything the user has, from all stores, in one list. Lives on the window's thread.</summary>
public sealed class Library
{
    public sealed class Own { public string Id { get; set; } = ""; public string Name { get; set; } = ""; public string Exe { get; set; } = ""; public string Arguments { get; set; } = ""; public string? Work { get; set; } }
    public sealed class Played { public int Seconds { get; set; } public DateTime Last { get; set; } }
    /// <summary>Games the user put together under a name.</summary>
    public sealed class Group { public string Name { get; set; } = ""; public List<string> Games { get; set; } = []; }
    /// <summary>What only Medium knows: hearts, hidden games, the user's own programs, play time outside Steam.</summary>
    public sealed class Notes
    {
        public List<Own> Own { get; set; } = [];
        public List<string> Favorites { get; set; } = [];
        /// <summary>Favourite friends, by their Steam number.</summary>
        public List<string> Friends { get; set; } = [];
        public List<string> Hidden { get; set; } = [];
        public List<int> Wishes { get; set; } = [];
        public Dictionary<string, Played> Played { get; set; } = [];
        /// <summary>Steam's number of a game from another store; 0 = Steam does not have it.</summary>
        public Dictionary<string, int> Twins { get; set; } = [];
        public Dictionary<string, string> Covers { get; set; } = [];
        public List<Group> Collections { get; set; } = [];
        /// <summary>Programs that Windows starts only with administrator rights. Windows asks for them each time; Medium itself never has them.</summary>
        public List<string> Raised { get; set; } = [];
        /// <summary>Where games stand for their player, by their id as the favourites have it. A word a newer Medium wrote stays.</summary>
        public Dictionary<string, string> Stages { get; set; } = [];
        /// <summary>"Never again" for the second chance.</summary>
        public List<string> Unwanted { get; set; } = [];
    }

    public static Library Now { get; } = new();
    public Notes Mine { get; private set; } = Paths.Load<Notes>(Paths.File("library.json")) ?? new();
    public IReadOnlyList<Game> Games { get; private set; } = [];
    public StoreScan Scan { get; private set; } = new(new WindowsRegistry());
    public bool Loaded { get; private set; }
    public event Action? Changed;

    private List<Game> owned = Paths.Load<List<Game>>(Paths.File("steam-owned.json")) ?? [];
    private List<Game> family = Paths.Load<List<Game>>(Paths.File("steam-family.json")) ?? [];
    private List<Game> found = [];
    private Dictionary<string, bool> there = [];
    /// <summary>With the hidden ones: a hidden game must not be offered for sale.</summary>
    private HashSet<string> had = [];
    private bool scanning;
    private int asked, taken;

    /// <summary>Favourites, wishes and collections could not be written. Told once, until it works again.</summary>
    public event Action? NotSaved;
    private bool failed;
    public bool SaveNotes()
    {
        var ok = Paths.Save(Paths.File("library.json"), Mine);
        if (!ok && !failed) NotSaved?.Invoke();
        failed = !ok; return ok;
    }

    /// <summary>Looks at the stores' files again, beside the window's thread.</summary>
    public async Task Refresh(bool online = false)
    {
        if (!scanning)
        {
            scanning = true;
            try
            {
                var own = Mine.Own.Select(o => o.Exe).ToList();
                // A program on a network drive that is away can take Windows many seconds.
                Dictionary<string, (string, string, string?)> behind;
                (Scan, found, there, behind) = await Task.Run(() =>
                {
                    var s = new StoreScan(new WindowsRegistry());
                    // Shortcuts saved by an earlier version are followed to their programs.
                    var links = own.Where(e => e.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase)).Distinct().ToDictionary(e => e, Behind);
                    return (s, s.All(), own.Distinct().ToDictionary(e => e, File.Exists), links);
                });
                if (Follow(Mine.Own, behind)) SaveNotes();
            }
            finally { scanning = false; }
            Rebuild();
            _ = FindTwins();
        }
        if (!online) return;
        var who = SteamAccount.User;
        var mine = ++asked;
        // An older answer that comes late never replaces a newer one.
        if (await SteamAccount.Owned() is { Count: > 0 } fresh && SteamAccount.SignedIn && SteamAccount.User == who && mine > taken)
        {
            taken = mine;
            owned = fresh;
            RefundClock.Now.Saw(who ?? "", [.. fresh.Where(g => g.SteamId is not null).Select(g => g.SteamId!.Value)], DateTime.Now);
            Paths.Save(Paths.File("steam-owned.json"), owned);
            Rebuild();
        }
        // On its own: somebody without a single game of their own still plays what the family lends. Without an answer the last list stays.
        if (who is null || !SteamAccount.SignedIn || mine != asked) return;
        var lent = await SteamAccount.Family();
        if (!SteamAccount.SignedIn || SteamAccount.User != who || mine != asked) return;
        FamilyAnswered = lent is not null;
        if (lent is not null) { family = lent; Paths.Save(Paths.File("steam-family.json"), family); Rebuild(); }
    }
    /// <summary>null: not asked yet.</summary>
    public bool? FamilyAnswered { get; private set; }
    public int Lent => family.Count;
    public void ForgetOwned() { FamilyAnswered = null; owned = family = []; Rebuild(); }

    private void Rebuild()
    {
        var mine = SteamAccount.SignedIn || !OperatingSystem.IsWindows() ? [.. owned, .. family.ExceptBy(owned.Select(o => o.Id), g => g.Id)] : new List<Game>();
        had = [.. found.Concat(mine).Select(g => g.Id)];
        var next = Merge(found, mine, Mine, e => there.TryGetValue(e, out var yes) ? yes : there[e] = File.Exists(e));
        var same = Loaded && next.SequenceEqual(Games);
        Games = next; Loaded = true;
        if (!same) Changed?.Invoke();
    }

    public static List<Game> Merge(IEnumerable<Game> found, IEnumerable<Game> owned, Notes notes, Func<string, bool>? exists = null)
    {
        var all = new Dictionary<string, Game>();
        foreach (var g in found) all.TryAdd(g.Id, g);
        foreach (var o in owned)
            all[o.Id] = all.TryGetValue(o.Id, out var here) ? here with { Minutes = Math.Max(here.Minutes, o.Minutes), LastPlayed = Later(here.LastPlayed, o.LastPlayed), Shared = o.Shared } : o;
        foreach (var o in notes.Own)
            all[o.Id] = new Game { Id = o.Id, Name = o.Name, Store = Store.Own, Installed = (exists ?? File.Exists)(o.Exe), Exe = o.Exe, Arguments = o.Arguments, WorkingFolder = o.Work, Folder = Path.GetDirectoryName(o.Exe) };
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
        if (twinning || DateTime.UtcNow < twinsAfter) return;
        twinning = true;
        var news = false;
        try
        {
            foreach (var g in Games.Where(g => g.SteamId is null && !Mine.Twins.ContainsKey(g.Id)).ToList())
            {
                if (await SteamShop.Twin(g.Name) is not { } id) { twinsAfter = DateTime.UtcNow.AddMinutes(10); break; }   // no answer: not at every look
                Mine.Twins[g.Id] = id; news = true; SaveNotes();
            }
        }
        finally { twinning = false; }
        if (news) Rebuild();
    }
    private bool twinning;
    private DateTime twinsAfter;
    public Game? this[string id] => Games.FirstOrDefault(g => g.Id == id);
    public Game? Steam(int id) => this[$"steam:{id}"];
    /// <summary>Also true for a hidden game.</summary>
    public bool Has(int id) => had.Contains($"steam:{id}");
    internal static bool Below(string path, string folder) => path.StartsWith(folder.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase);
    public bool IsFavorite(Game g) => Mine.Favorites.Contains(g.Id);
    /// <summary>null also for a word this Medium does not know.</summary>
    public Stage? StageOf(Game g) => Mine.Stages.GetValueOrDefault(g.Id) is { } word ? Stages.Of(word) : null;
    public void SetStage(Game g, Stage? s)
    {
        if (s is { } stage) { if (Mine.Stages.GetValueOrDefault(g.Id) == stage.Word()) return; Mine.Stages[g.Id] = stage.Word(); }
        else if (!Mine.Stages.Remove(g.Id)) return;
        SaveNotes(); Changed?.Invoke();
    }
    public void Unwant(Game g) { if (!Mine.Unwanted.Contains(g.Id)) { Mine.Unwanted.Add(g.Id); SaveNotes(); } }
    /// <summary>The games of one stage, the ones played last first.</summary>
    public List<Game> Staged(Stage s) => [.. Games.Where(g => StageOf(g) == s).OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).ThenBy(g => g.Name, StringComparer.CurrentCultureIgnoreCase)];
    public void Keep(string friend, bool on) { Mine.Friends.Remove(friend); if (on) Mine.Friends.Insert(0, friend); SaveNotes(); Changed?.Invoke(); }
    public bool IsWished(int id) => Mine.Wishes.Contains(id);
    public void Favorite(Game g) { if (!Mine.Favorites.Remove(g.Id)) Mine.Favorites.Insert(0, g.Id); SaveNotes(); Changed?.Invoke(); }
    public void Wish(int id) { if (!Mine.Wishes.Remove(id)) Mine.Wishes.Insert(0, id); SaveNotes(); Changed?.Invoke(); }
    public void Shelve(Group c, Game g) { if (!c.Games.Remove(g.Id)) c.Games.Add(g.Id); SaveNotes(); Changed?.Invoke(); }
    /// <summary>A new collection, or the one that already has the name.</summary>
    public void Collect(string name, Game g)
    {
        var c = Mine.Collections.FirstOrDefault(c => c.Name.Equals(name, StringComparison.OrdinalIgnoreCase));
        if (c is null) Mine.Collections.Add(c = new Group { Name = name });
        if (!c.Games.Contains(g.Id)) c.Games.Add(g.Id);
        SaveNotes(); Changed?.Invoke();
    }
    /// <summary>Makes a friend's collection from what the user has; the rest goes on the wish list if they want that. Returns its name.</summary>
    public string Take(Parcel p, bool wishes)
    {
        var name = LookTheme.Free(p.Title, n => Mine.Collections.Any(c => c.Name.Equals(n, StringComparison.OrdinalIgnoreCase)));
        Mine.Collections.Add(new Group { Name = name, Games = [.. p.Games.Select(Parcel.Mine).OfType<Game>().Select(g => g.Id).Distinct()] });
        if (wishes) foreach (var id in p.Games.Where(g => Parcel.Mine(g) is null).Select(g => g.Id).OfType<int>().Reverse()) if (!IsWished(id)) Mine.Wishes.Insert(0, id);
        SaveNotes(); Changed?.Invoke();
        return name;
    }
    public void Drop(string name) { Mine.Collections.RemoveAll(c => c.Name == name); SaveNotes(); Changed?.Invoke(); }
    public void Hide(Game g) { if (!Mine.Hidden.Contains(g.Id)) Mine.Hidden.Add(g.Id); SaveNotes(); Rebuild(); }
    public void ShowAll() { Mine.Hidden.Clear(); SaveNotes(); Rebuild(); }

    public Game Add(string file, string? name = null)
    {
        var (exe, arguments, work) = Behind(file);
        // A program of a launcher's game: the game is there already, and started through its launcher it also works.
        if (Games.FirstOrDefault(g => g.Store is Store.Hoyo or >= Store.Riot && g.Installed && (g.Folder is { Length: > 3 } f && Below(exe, f) || exe.Equals(g.Exe, StringComparison.OrdinalIgnoreCase) && arguments.Length > 0 && g.Arguments is { } a && a.Split(' ')[0] == arguments.Split(' ')[0])) is { } known) return known;
        if (Same(Mine.Own, exe, arguments) is not { } own)
        {
            own = new Own { Id = "own:" + Guid.NewGuid().ToString("N")[..12], Exe = exe, Arguments = arguments, Work = work, Name = name ?? NameOf(file) };
            Mine.Own.Add(own);
        }
        Mine.Hidden.Remove(own.Id);   // who adds a hidden game again wants to see it
        there.Remove(exe); SaveNotes(); Rebuild(); _ = FindTwins();
        return this[own.Id]!;
    }
    /// <summary>The entry a program already has. The same program with other arguments is another game: an emulator, a launcher's shortcuts.</summary>
    public static Own? Same(List<Own> own, string exe, string arguments) => own.FirstOrDefault(o => o.Exe.Equals(exe, StringComparison.OrdinalIgnoreCase) && (arguments.Length == 0 || o.Arguments == arguments));
    /// <summary>Everything that hangs on the id of a program the user added.</summary>
    public static void Forget(Notes n, string id)
    {
        n.Own.RemoveAll(o => o.Id == id);
        n.Raised.Remove(id); n.Stages.Remove(id); n.Unwanted.Remove(id); n.Favorites.Remove(id); n.Hidden.Remove(id); n.Covers.Remove(id); n.Twins.Remove(id);   // play time stays: it was played
        foreach (var c in n.Collections) c.Games.Remove(id);
    }
    public bool IsRaised(Game g) => Mine.Raised.Contains(g.Id);
    public void Raise(Game g, bool on) { Mine.Raised.Remove(g.Id); if (on) Mine.Raised.Add(g.Id); SaveNotes(); Changed?.Invoke(); }
    public void Remove(Game g) { if (Mine.Covers.ContainsKey(g.Id)) SetCover(g, null); Forget(Mine, g.Id); SaveNotes(); Rebuild(); }

    /// <summary>Games added as shortcuts get their program. Name, cover and play time hang on the id and stay.</summary>
    public static bool Follow(List<Own> own, IReadOnlyDictionary<string, (string Exe, string Arguments, string? Work)> behind)
    {
        var news = false;
        foreach (var o in own)
            if (behind.TryGetValue(o.Exe, out var b) && b.Exe != o.Exe) { (o.Exe, o.Arguments, o.Work) = (b.Exe, b.Arguments, b.Work); news = true; }
        return news;
    }

    /// <summary>A shortcut is followed to its program: only that one can be seen running. Store apps and addresses stay shortcuts.</summary>
    private static (string Exe, string Arguments, string? Work) Behind(string file)
    {
        if (!file.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) || !OperatingSystem.IsWindows() || Type.GetTypeFromProgID("WScript.Shell") is not { } kind) return (file, "", null);
        object? shell = null, link = null;
        try
        {
            shell = Activator.CreateInstance(kind);
            link = kind.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, [file])!;
            string Get(string what) => link.GetType().InvokeMember(what, BindingFlags.GetProperty, null, link, null) as string ?? "";
            var target = Get("TargetPath");
            // Windows' own programs only pass on to the game, and everything beside them would count as it.
            if (target.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && File.Exists(target) && !target.StartsWith(Environment.GetFolderPath(Environment.SpecialFolder.Windows) + "\\", StringComparison.OrdinalIgnoreCase))
                return (target, Get("Arguments"), Get("WorkingDirectory") is { Length: > 0 } w ? w : null);
        }
        catch (Exception e) when (e is COMException or TargetInvocationException or UnauthorizedAccessException or IOException) { Log.Write("shortcut", e.Message); }
        finally { if (link is not null) Marshal.FinalReleaseComObject(link); if (shell is not null) Marshal.FinalReleaseComObject(shell); }
        return (file, "", null);
    }

    /// <summary>The user's own picture for a game, or none. The copy it replaces goes.</summary>
    public void SetCover(Game g, string? file)
    {
        var old = Mine.Covers.GetValueOrDefault(g.Id);
        if (file is null) Mine.Covers.Remove(g.Id); else Mine.Covers[g.Id] = file;
        var saved = SaveNotes();
        Rebuild();   // at once, also while the stores are still being read
        if (!saved || old is null || Path.GetDirectoryName(old) != Paths.Covers || Mine.Covers.ContainsValue(old)) return;
        try { File.Delete(old); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("cover", e.Message); }
    }

    /// <summary>What the program calls itself, else its file name.</summary>
    public static string NameOf(string exe)
    {
        try { if (exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && FileVersionInfo.GetVersionInfo(exe).ProductName?.Trim() is { Length: > 1 } n && !n.Contains("Unity", StringComparison.Ordinal) && n != "BootstrapPackagedGame") return Mended(n); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }   // Windows guards some folders: then the file's name has to do
        return Path.GetFileNameWithoutExtension(exe).Replace('_', ' ').Replace('-', ' ').Trim();
    }

    /// <summary>Some programs carry their name in the wrong alphabet: "PokÃ©" is "Poké". Signs of trademarks go.</summary>
    public static string Mended(string n)
    {
        if (n.All(c => c < 256) && n.Any(c => c is >= '\u00C2' and <= '\u00F4'))
            try { n = new System.Text.UTF8Encoding(false, true).GetString(System.Text.Encoding.Latin1.GetBytes(n)); } catch (System.Text.DecoderFallbackException) { }   // it was right
        return n.Replace("®", "").Replace("™", "").Replace("©", "").Trim();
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

/// <summary>Where a game stands for its player. Nothing sets it by itself.</summary>
public enum Stage { Playing, Finished, Later }
public static class Stages
{
    public static string Word(this Stage s) => s.ToString().ToLowerInvariant();
    public static Stage? Of(string word) => Enum.GetValues<Stage>().Where(s => s.Word() == word).Select(s => (Stage?)s).FirstOrDefault();
    public static string Title(this Stage s) => s switch { Stage.Playing => Text.L("Spiele ich gerade", "Playing"), Stage.Finished => Text.L("Durchgespielt", "Finished"), _ => Text.L("Für später", "Later") };
    public static string Icon(this Stage s) => s switch { Stage.Playing => "gamecontroller", Stage.Finished => "checkmark", _ => "clock" };
}

/// <summary>Starts games and notices when they end.</summary>
public sealed partial class Launcher
{
    public static Launcher Now { get; } = new();
    public Game? Running { get; private set; }
    /// <summary>Started, but not seen yet: the store's program may still be opening.</summary>
    public bool Starting { get; private set; }
    public event Action? Changed;
    /// <summary>A game that was seen running has ended: when it was started, how long it ran, and its exit code where Windows tells one.</summary>
    public event Action<Game, DateTime, TimeSpan, int?>? Ended;
    private Process? process;
    private DateTime launched;            // by the clock on the wall: only compared with when programs started
    private long began, looked, saved;    // milliseconds that no change of the clock moves
    private TimeSpan played;
    private bool lost;
    private CancellationTokenSource? watch;

    /// <summary>null = on its way; else what went wrong.</summary>
    public async Task<string?> Play(Game g)
    {
        coming = g.Id; Trail.Add(Trail.Step.Play); Timing.Starts(g.Id);
        try
        {
            var wrong = await Begin(g);
            if (wrong is null) Timing.HandedOver(g.Id); else if (wrong == "" || Refused) Timing.Forget(); else Timing.Runs(g.Id, false);
            if (wrong is { Length: > 0 } && !Refused /* first the person tries it with administrator rights */) Reports.Problem(missing ? "The game's program is gone" : "A game could not be started", g, failure);
            return wrong;
        }
        finally { coming = null; failure = null; missing = false; }
    }
    private string? coming, failure;
    private bool missing;
    /// <summary>The last start failed because Windows denied it: with administrator rights it may work.</summary>
    public bool Refused { get; private set; }
    internal static string DeniedWords => Text.L("Windows verweigert den Zugriff auf dieses Programm. Mit Administratorrechten kann es klappen. Windows fragt dich dann bei jedem Start, Medium selbst bekommt keine.", "Windows denies access to this program. It may work with administrator rights. Windows then asks you at every start, Medium itself gets none.");
    /// <summary>The program is the launcher's, not the game's: it stays open for good, so only the game's own folder tells whether it runs.</summary>
    internal static bool Through(Game g) => g.Store >= Store.Riot && g is { Exe: { } exe, Folder: { Length: > 3 } folder } && !StoreScan.Within(exe, folder);
    /// <summary>A game that Medium starts by its file, so administrator rights can be asked for it.</summary>
    public static bool ByFile(Game g) => g.Installed && g.Exe is not null && g.Store is not (Store.Steam or Store.Epic) && !Through(g);
    /// <summary>The game runs, or is on its way.</summary>
    public bool Holds(Game g) => Running?.Id == g.Id || coming == g.Id;
    private async Task<string?> Begin(Game g)
    {
        // Started, but nothing came of it (cancelled in the store, crashed at once): then it may be tried again.
        if (Running?.Id == g.Id && !lost && (!Starting || Environment.TickCount64 - began < 10_000)) return null;
        var before = DateTime.Now;
        Process? fresh = null; Refused = false;
        if (g.Store is Store.Steam or Store.Epic || g is { Exe: null, Link: { } l } && !l.StartsWith("shell:", StringComparison.Ordinal))
        {
            if (g.Store == Store.Steam) { coming = g.Id; Hush.Begin(() => coming == g.Id || Running?.Id == g.Id && Starting); }
            if (g.Link is null || !Opener.Open(g.Link)) return Text.L($"{g.Store.Title()} ließ sich nicht öffnen. Ist es installiert?", $"{g.Store.Title()} could not be opened. Is it installed?");
        }
        // A Store program picked by hand: Windows denies access to its file, but starts it by its name.
        else if ((g is { Exe: null, Link: { } own } ? own : g is { Store: Store.Own, Exe: { } file } ? await Task.Run(() => new StoreScan(new WindowsRegistry()).AppOfFile(file)) : null) is { } app)
        {
            if (!await Task.Run(() => Opener.App(app))) return Text.L($"Windows konnte {g.Name} nicht starten.", $"Windows could not start {g.Name}.");
        }
        else
        {
            if (g.Exe is not { } exe || !await Task.Run(() => File.Exists(exe))) { missing = true; return Text.L("Das Programm ist nicht mehr da. Vielleicht wurde es verschoben oder gelöscht.", "The program is gone. Maybe it was moved or deleted."); }
            var raised = Library.Now.IsRaised(g) && ByFile(g);
            try
            {
                // A drive that wakes up or Windows' own question may take a while: the window must not stand still.
                fresh = await Task.Run(() => Boost.Plainly(() => Process.Start(new ProcessStartInfo(exe) { UseShellExecute = true, Verb = raised ? "runas" : "", Arguments = g.Arguments ?? "", WorkingDirectory = Directory.Exists(g.WorkingFolder) ? g.WorkingFolder : Path.GetDirectoryName(exe) ?? "" })));
            }
            catch (System.ComponentModel.Win32Exception e) when (e.NativeErrorCode == 1223) { return ""; }   // the user said no to Windows' question
            // 5: access denied, 740: the program asks for administrator rights
            catch (System.ComponentModel.Win32Exception e) when (e.NativeErrorCode is 5 or 740 && ByFile(g))
            {
                Log.Write("play", e.Message); failure = $"{e.GetType().Name} {e.NativeErrorCode}{(raised ? " as administrator" : "")}"; Refused = !raised;
                return raised ? Text.L("Windows verweigert den Zugriff auch mit Administratorrechten. Oft gehört das Programm zu einem Launcher und startet nur über ihn, oder ein Virenschutz blockiert es.", "Windows denies access even with administrator rights. Often the program belongs to a launcher and only starts through it, or an antivirus program blocks it.")
                    : DeniedWords;
            }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException or PlatformNotSupportedException) { Log.Write("play", e.Message); failure = $"{e.GetType().Name}: {e.Message}"; return Text.L("Windows konnte das Spiel nicht starten: ", "Windows could not start the game: ") + e.Message; }
        }
        if (Through(g)) { fresh?.Dispose(); fresh = null; }
        Settle(); Boost.End();   // the game before this one keeps its time
        process?.Dispose(); process = fresh;
        seen = null;
        Running = g; Starting = true; lost = false; launched = before; began = looked = saved = Environment.TickCount64; played = TimeSpan.Zero;
        Changed?.Invoke();
        watch?.Cancel();
        _ = Watch(g, (watch = new()).Token);
        if (g.Store == Store.BattleNet && Through(g)) _ = Again(g, watch.Token);
        return null;
    }

    /// <summary>Battle.net forgets the wish while it is still opening and signing in. It is told again until the game is there, for a minute at most; more often does no harm.</summary>
    private async Task Again(Game g, CancellationToken stop)
    {
        try
        {
            for (var i = 0; i < 12; i++)
            {
                await Task.Delay(5000, stop);
                if (Running?.Id != g.Id || !Starting) return;
                await Task.Run(() => { try { Process.Start(new ProcessStartInfo(g.Exe!) { UseShellExecute = true, Arguments = g.Arguments ?? "" })?.Dispose(); } catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("play", e.Message); } }, stop);
            }
        }
        catch (OperationCanceledException) { }
    }

    /// <summary>Writes down how long the running game has been played. Steam counts its own.</summary>
    public void Settle()
    {
        if (Running is not { } g || Starting || played < TimeSpan.FromSeconds(1)) return;
        var time = played; played = TimeSpan.Zero; saved = Environment.TickCount64;
        PlayLog.Now.Add(g.Id, time, DateTime.Now);
        if (g.Store != Store.Steam) Library.Now.CountPlay(g.Id, time);
    }

    /// <summary>false: Windows knows no program for it, so the store itself is missing.</summary>
    public static bool Install(Game g) => g.SteamId is { } id && g.Store == Store.Steam ? Opener.Open($"steam://install/{id}") : g.Link is not null && Opener.Open(g.Link);
    public static void Uninstall(Game g) { if (g.Store == Store.Steam && g.SteamId is { } id) Opener.Open($"steam://uninstall/{id}"); }

    private async Task Watch(Game g, CancellationToken stop)
    {
        // A store may update the game first: three minutes until Medium stops waiting.
        int missing = 0, looks = 0; var ran = 0L;
        try
        {
            while (true)
            {
                await Task.Delay(2000, stop);
                bool alive;
                // One look that fails must not leave the game "running" for good.
                try { alive = await Task.Run(() => Alive(g), stop); }
                catch (Exception e) when (e is not OperationCanceledException) { Log.Write("watch", e.Message); alive = false; }
                stop.ThrowIfCancellationRequested();   // another game was started meanwhile
                var now = Environment.TickCount64;
                if (Starting && alive) { Trail.Add(Trail.Step.GameRuns); Timing.Runs(g.Id); Starting = false; looked = saved = now; Boost.Begin(); Changed?.Invoke(); }
                else if (Starting && now - began > 180_000) break;
                // A PC that slept did not play: one look never counts for more than ten seconds.
                else if (alive) { var more = Math.Min(now - looked, 10_000); played += TimeSpan.FromMilliseconds(more); ran += more; looked = now; }
                // A game often starts more programs in its first half minute; later a look now and then is enough.
                if (alive && (looks < 15 || looks % 15 == 0)) await Task.Run(() => { try { Boost.Lift(g, Programs(g)); } catch (Exception e) { Log.Write("boost", e.Message); } }, stop);
                if (alive) looks++;
                if (alive && now - saved > 300_000) Settle();   // a crash costs five minutes at most
                missing = alive || Starting ? 0 : missing + 1; lost = missing > 0;
                if (missing > 0) looked = now;
                // Outside Steam Medium may wait on for a minute; its help ends at once and begins again with the game.
                if (missing == 2) { Boost.End(); looks = 0; } else if (alive) Boost.Begin();
                // Outside Steam a launcher may take up to a minute to hand over to the game.
                if (missing >= (g.Store != Store.Steam && now - began < 180_000 ? 30 : 2)) break;
            }
        }
        catch (OperationCanceledException) { return; }
        Settle();
        int? code = null;
        try { if (process is { HasExited: true } p) code = p.ExitCode; } catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception or NotSupportedException) { }
        if (Starting) Timing.Runs(g.Id, false);
        Trail.Add(Starting ? Trail.Step.DidNotStart : Trail.Step.GameEnds);
        if (Starting) Reports.Problem(g.Store == Store.Own ? "A game did not start" : "The store did not start the game", g, null, code);
        else if (ran < 20_000 && code is { } c && c != 0) Reports.Problem("A game ended right away", g, null, c);
        var seen_ = !Starting; var began_ = launched;
        process?.Dispose(); process = null;
        Running = null; Starting = false;
        Boost.End();
        Changed?.Invoke();
        if (seen_) Ended?.Invoke(g, began_, TimeSpan.FromMilliseconds(ran), code);
        if (g.Store == Store.Steam) { await Task.Delay(4000, CancellationToken.None); await Library.Now.Refresh(); }   // Steam writes the time a little later
    }

    /// <summary>Asks the running game to close, as its window's X would. Medium never ends one by force: it might lose what was not saved.</summary>
    public async Task Quit()
    {
        if (Running is not { } g || !OperatingSystem.IsWindows()) return;
        await Task.Run(() =>
        {
            foreach (var id in Programs(g))
                try { using var p = Process.GetProcessById(id); p.CloseMainWindow(); } catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception) { }
        });
    }

    /// <summary>Steam's games that run right now, by number, also those Medium did not start.</summary>
    private HashSet<int> open = [];
    /// <summary>Steam started or ended a game. Not `Changed`: a small game in the background must not hold anything up.</summary>
    public event Action? Seen;
    public bool Runs(Game g) => Running?.Id == g.Id && !Starting || g is { Store: Store.Steam, SteamId: { } id } && open.Contains(id);

    /// <summary>Looks at Steam's notes in the registry every few seconds, as long as Medium is open.</summary>
    public async void Follow()
    {
        while (OperatingSystem.IsWindows())
        {
            try
            {
                var ids = Library.Now.Games.Where(g => g is { Store: Store.Steam, Installed: true, SteamId: not null }).Select(g => g.SteamId!.Value).ToList();
                var now = await Task.Run(() => SteamAlive() ? Open(new WindowsRegistry(), ids) : []);
                if (!now.SetEquals(open)) { open = now; Seen?.Invoke(); }
            }
            // One look that fails must not be the last one.
            catch (Exception e) { Log.Write("follow", e.Message); }
            await Task.Delay(4000);
        }
    }
    internal static HashSet<int> Open(IRegistry r, IEnumerable<int> ids) => [.. ids.Where(id => Noted(r, id))];
    // RunningAppID holds one game only; with two open the other place still knows.
    private static bool Noted(IRegistry r, int id) => r.Text("HKCU", @"Software\Valve\Steam", "RunningAppID") == $"{id}" || r.Text("HKCU", $@"Software\Valve\Steam\Apps\{id}", "Running") == "1";
    /// <summary>After a crash Steam's notes stay as they were.</summary>
    private static bool SteamAlive()
    {
        if (!int.TryParse(new WindowsRegistry().Text("HKCU", @"Software\Valve\Steam\ActiveProcess", "pid"), out var pid) || pid == 0) return false;
        try { using var p = Process.GetProcessById(pid); return p.ProcessName.Equals("steam", StringComparison.OrdinalIgnoreCase); } catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception or NotSupportedException) { return false; }
    }

    /// <summary>The game's window comes to the front.</summary>
    public async Task BringForward(Game g)
    {
        if (!OperatingSystem.IsWindows()) return;
        await Task.Run(() =>
        {
            foreach (var id in Programs(g))
                try { using var p = Process.GetProcessById(id); if (p.MainWindowHandle is var w && w != 0) { if (IsIconic(w)) ShowWindow(w, 9); SetForegroundWindow(w); return; } } catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception) { }
        });
    }
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool IsIconic(IntPtr w);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool ShowWindow(IntPtr w, int how);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool SetForegroundWindow(IntPtr w);

    private bool Alive(Game g)
    {
        if (!OperatingSystem.IsWindows()) return false;
        if (g.Store == Store.Steam) return g.SteamId is { } steam && SteamAlive() && Noted(new WindowsRegistry(), steam);
        try { if (process is { HasExited: false }) return true; } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { }
        // While the program seen last still runs, there is no need to go through every process on the PC.
        if (seen is { } s && ReferenceEquals(s.Game, g) && Program(s.Id) == s.Path) return true;
        var found = Programs(g);
        seen = found.Count > 0 && Program(found[0]) is { } path ? (g, found[0], path) : null;
        return found.Count > 0;
    }
    private (Game Game, int Id, string Path)? seen;

    /// <summary>The game's running programs.</summary>
    private List<int> Programs(Game g)
    {
        var found = new List<int>();
        // The user's own programs may lie in a folder with others, e.g. Downloads: there only the program itself counts, and what started after it.
        if (g.Store == Store.Minecraft) { Crafts(found, g.Folder); return found; }
        if ((g.Store == Store.Own ? g.Exe : g.Folder) is not { Length: > 3 } place) return found;
        var root = g.Store == Store.Own ? Path.GetFullPath(place) : Path.GetFullPath(place).TrimEnd('\\') + "\\";
        var beside = Path.GetDirectoryName(root) + "\\";
        // The Store shows one folder and runs the game from another.
        var stored = g.Store == Store.Xbox ? StoreScan.GameProgram(place) : null;
        foreach (var p in Process.GetProcesses())
            using (p) if (Program(p.Id) is { } path && (g.Store != Store.Own ? path.StartsWith(root, StringComparison.OrdinalIgnoreCase) || stored is not null && path.EndsWith("\\" + stored, StringComparison.OrdinalIgnoreCase)
                : path.Equals(root, StringComparison.OrdinalIgnoreCase) || path.StartsWith(beside, StringComparison.OrdinalIgnoreCase) && Fresh(p))) found.Add(p.Id);
        return found;
    }

    /// <summary>The launcher and the game it starts, which runs on a Java of its own in .minecraft or in the launcher's folder for Store programs.</summary>
    private static void Crafts(List<int> found, string? folder)
    {
        foreach (var p in Process.GetProcesses())
            using (p) if (Program(p.Id) is { } path && Craft(path, folder)) found.Add(p.Id);
    }
    /// <summary>The Store shows its programs below WindowsApps and runs them from a folder for games on a drive of the user's choice, so their own names count too.</summary>
    internal static bool Craft(string path, string? folder)
    {
        bool In(string part) => path.Contains(part, StringComparison.OrdinalIgnoreCase);
        if (folder is { Length: > 3 } && Library.Below(path, folder) || In(@"\.minecraft\") || In(@"\Packages\Microsoft.4297127D64EC6_")) return true;
        if (In(@"\Minecraft Launcher\") || In(@"\Minecraft for Windows\") || In(@"\Microsoft.4297127D64EC6_") || In(@"\Microsoft.MinecraftUWP_")) return true;
        return path[(path.LastIndexOf('\\') + 1)..].ToLowerInvariant() is "minecraftlauncher.exe" or "minecraft.exe" or "minecraft.windows.exe";
    }

    private bool Fresh(Process p) { try { return p.StartTime >= launched; } catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { return false; } }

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
