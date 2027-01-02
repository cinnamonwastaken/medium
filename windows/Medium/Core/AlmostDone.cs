namespace Medium;

/// <summary>Games that are nearly finished: 60 % of the achievements or more, and at least one missing. The same rules stand in
/// launcher/Sources/Medium/Model/AlmostDone.swift.</summary>
public static class AlmostDone
{
    public const int PerDay = 40, Most = 20;

    /// <param name="Share">Percent of all players who have it.</param>
    public sealed record Easiest(string Name, string Detail, double Share, bool Hidden, string? Icon);
    /// <param name="Minutes">Playtime then: only a game played since is asked for again soon.</param>
    public sealed record Record(int Unlocked, int Total, Easiest? Easiest, DateTime Fetched, int Minutes, string Language = "");
    public sealed record Entry(int App, Record Record);

    public static Record Read(IReadOnlyList<Achievement> list, int minutes, DateTime now, string language = "")
    {
        var open = list.Where(a => !a.Unlocked).MaxBy(a => a.Share);
        return new(list.Count(a => a.Unlocked), list.Count, open is null ? null : new(open.Name, open.Hidden ? "" : open.Detail, open.Share, open.Hidden, open.Icon), now, minutes, language);
    }
    public static bool Qualifies(Record r) => r.Total > 0 && r.Unlocked < r.Total && r.Unlocked * 100 >= 60 * r.Total;

    /// <summary>Most complete first.</summary>
    public static List<Entry> List(IReadOnlyDictionary<int, Record> records, Func<int, bool> owned) =>
        [.. records.Where(r => owned(r.Key) && Qualifies(r.Value)).Select(r => new Entry(r.Key, r.Value))
            .OrderByDescending(e => e.Record.Unlocked / (double)e.Record.Total).ThenBy(e => e.Record.Total - e.Record.Unlocked).ThenBy(e => e.App).Take(Most)];

    /// <summary>What to ask for now, most played first: never asked, played since, or a month old. `today`: asked already.</summary>
    public static List<int> Due(IEnumerable<(int App, int Minutes)> played, IReadOnlyDictionary<int, Record> records, int today, DateTime now) => today >= PerDay ? [] :
        [.. played.Where(p => p.Minutes > 0).OrderByDescending(p => p.Minutes).ThenBy(p => p.App).Where(p =>
        {
            if (!records.TryGetValue(p.App, out var r)) return true;
            var age = now - r.Fetched;
            return age > TimeSpan.FromDays(30) || r.Minutes != p.Minutes && age > TimeSpan.FromHours(20);
        }).Take(PerDay - today).Select(p => p.App)];
}

/// <summary>Fetches the achievements of the most played games, slowly, and keeps them.</summary>
public sealed class AlmostStore(string file)
{
    public sealed class Kept { public string Account { get; set; } = ""; public DateTime Day { get; set; } public int Asked { get; set; } public Dictionary<int, AlmostDone.Record> Records { get; set; } = []; }
    public static AlmostStore Now { get; } = new(Paths.File("almost.json"));
    private Kept kept = Paths.Load<Kept>(file) ?? new();
    public event Action? Changed;
    private bool running;

    /// <summary>Nothing without a sign-in: the counts are the person's own.</summary>
    public List<AlmostDone.Entry> Entries => SteamAccount.SignedIn || !OperatingSystem.IsWindows()
        ? AlmostDone.List(kept.Records, id => Library.Now.Steam(id) is { Owned: true }) : [];

    public void Put(int app, AlmostDone.Record r) { kept.Records[app] = r; Paths.Save(file, kept); Changed?.Invoke(); }
    public void Forget()
    {
        kept = new();
        try { File.Delete(file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("almost", e.Message); }
        Changed?.Invoke();
    }

    /// <summary>Two at a time, forty a day, never while a game runs. Call from the window's thread.</summary>
    public async Task Fetch()
    {
        if (running || !SteamAccount.SignedIn) return;
        running = true;
        var failed = new HashSet<int>();
        try
        {
            while (SteamAccount.SignedIn && Launcher.Now.Running is null)
            {
                var who = Settings.Now.SteamId;
                if (kept.Account != who) kept = new() { Account = who };
                if (kept.Day != DateTime.Today) { kept.Day = DateTime.Today; kept.Asked = 0; }
                // Names in another language are asked for again.
                var known = kept.Records.Where(r => r.Value.Language == Text.Steam).ToDictionary();
                var due = AlmostDone.Due(Library.Now.Games.Where(g => g is { Store: Store.Steam, Owned: true, SteamId: not null }).Select(g => (g.SteamId!.Value, g.Minutes)).Where(g => !failed.Contains(g.Item1)), known, kept.Asked, DateTime.Now);
                if (due.Count == 0) break;
                var two = due.Take(2).ToList();
                var lists = await Task.WhenAll(two.Select(a => SteamShop.Achievements(a, true)));
                if (Settings.Now.SteamId != who) break;
                foreach (var (app, list) in two.Zip(lists))
                {
                    kept.Asked++;
                    // No answer: nothing is written down as "none".
                    if (list is null) { failed.Add(app); continue; }
                    kept.Records[app] = AlmostDone.Read(list, Library.Now.Steam(app)?.Minutes ?? 0, DateTime.Now, Text.Steam);
                }
                Paths.Save(file, kept); Changed?.Invoke();
                if (lists.All(l => l is null)) break;   // Steam is not answering: another time
                await Task.Delay(4000);
            }
        }
        finally { running = false; }
    }
}
