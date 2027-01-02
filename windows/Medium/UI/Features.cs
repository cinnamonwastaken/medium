using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Medium.Text;

namespace Medium;

/// <summary>Where a game stands: one control on its page, and one entry in its menu.</summary>
public static class StageChoice
{
    public static void Show(Game g)
    {
        var lib = Library.Now; var now = lib.StageOf(g);
        var all = Enum.GetValues<Stage>().Select(s => (now == s ? "checkmark" : s.Icon(), s.Title(), (Action)(() => lib.SetStage(g, s)))).ToList();
        if (now is not null) all.Add(("xmark", L("Nichts davon", "None of These"), () => lib.SetStage(g, null)));
        MainWindow.Now.Show(Dialog.Menu(g.Name, all));
    }
    public static string Name => L("Stand merken", "Mark Progress");
    public static Tap Button(Game g)
    {
        var t = Library.Now.StageOf(g) is { } s ? Kit.Button(s.Title(), s.Icon(), Look.Soft, () => Show(g), 14).With(b => b.Height = 38)
            : Kit.IconButton("bookmark", Name, () => Show(g));
        return t;
    }
}

/// <summary>What Steam's developer told about a game: comfort and language. Only what is true.</summary>
public static class Suits
{
    public static Control? Part(ShopItem item)
    {
        var facts = GameFacts.Of(item); var col = Kit.Col(12);
        var has = Comfort.Of(facts.Features);
        var main = has.Where(i => Array.FindIndex(Comfort.Features, f => f.Id == i) < Comfort.Main).ToList();
        var more = has.Except(main).ToList();
        if (has.Count > 0)
        {
            var row = new WrapPanel { ItemSpacing = 22, LineSpacing = 8 };
            void Add(int f) => row.Children.Add(Kit.Row(7, new Icon("checkmark", 14), Kit.T(Comfort.Title(f), 14, FontWeight.SemiBold, 0.9)));
            foreach (var f in main) Add(f);
            col.Children.Add(row);
            if (more.Count > 0)
            {
                var all = Kit.Button(L("Alle anzeigen", "Show All"), null, Look.Bare, () => { }, 13);
                all.HorizontalAlignment = HorizontalAlignment.Left; all.Margin = new(-14, -4, 0, 0);
                all.Press = () => { foreach (var f in more) Add(f); col.Children.Remove(all); };
                if (main.Count == 0) row.IsVisible = true;
                col.Children.Add(all);
            }
        }
        var own = Comfort.OwnLanguage;
        if (Comfort.Spoken(facts, own) is { } speech)
        {
            var line = new Tap(Kit.Row(9, new Icon("globe", 15), Kit.T(Comfort.Line(speech, own), 14, FontWeight.SemiBold, 0.9)), Look.Bare, () => Languages(item)) { Corner = 10, Inset = new(10, 6), Margin = new(-10, 0), HorizontalAlignment = HorizontalAlignment.Left };
            col.Children.Add(line);
        }
        return col.Children.Count == 0 ? null : col;
    }
    private static void Languages(ShopItem item)
    {
        var facts = GameFacts.Of(item); var col = Kit.Col(11);
        foreach (var l in Comfort.Listed(facts))
        {
            var g = new Grid { ColumnDefinitions = new("*,16,Auto") };
            var words = Kit.T(Comfort.Words(Comfort.Spoken(facts, l) ?? new(false, false, true)), 13, FontWeight.Normal, 0.66); Grid.SetColumn(words, 2);
            g.Children.Add(Kit.T(Comfort.Name(l), 14, FontWeight.SemiBold)); g.Children.Add(words); col.Children.Add(g);
        }
        MainWindow.Now.Show(new Dialog(L("Sprachen", "Languages"), col, 460, (L("Fertig", "Done"), null)));
    }
}

/// <summary>"Refund possible until about …" while both of Steam's usual limits hold.</summary>
public static class RefundLine
{
    public static string Words(Refund.Clock c)
    {
        var left = c.Left == 120 ? L("2 Std.", "2 h") : c.Left >= 60 ? L($"{c.Left / 60} Std. {c.Left % 60} Min.", $"{c.Left / 60} h {c.Left % 60} min") : L($"{c.Left} Min.", $"{c.Left} min");
        var day = c.Until.ToString(L("d. MMMM", "d MMMM"), Culture);
        return L($"Rückgabe meist bis etwa {day} möglich · noch etwa {left} Spielzeit", $"Refund usually possible until about {day} · about {left} of play left");
    }
    public static Control For(Game g, Refund.Clock c) =>
        new Tap(Kit.Row(9, new Icon("clock", 15), Kit.T(Words(c), 14, c.Urgent ? FontWeight.Bold : FontWeight.Medium, c.Urgent ? 1 : 0.75, true)), Look.Bare, () => Opener.Open(Refund.Page(g.SteamId!.Value))) { Corner = 10, Inset = new(10, 6), Margin = new(-10, 0), HorizontalAlignment = HorizontalAlignment.Left };

    /// <summary>One message per game, and only for somebody who switched messages about games on.</summary>
    public static async void Watch()
    {
        while (true)
        {
            await Task.Delay(TimeSpan.FromMinutes(1));
            try
            {
                if (Settings.Now.TellSales && !Updater.Playing) await Warn();
            }
            catch (Exception e) { Log.Write("refund", e.GetType().Name); }
            await Task.Delay(TimeSpan.FromHours(1));
        }
    }
    private static async Task Warn()
    {
        var clocks = RefundClock.Now;
        // Urgent by the clock alone first: Steam is only asked about those.
        var near = Library.Now.Games.Where(g => g is { Store: Store.Steam, Owned: true, Shared: false, SteamId: not null } && !clocks.Told(g.SteamId.Value) && Refund.Of(clocks.Seen(g.SteamId.Value), g.Minutes, DateTime.Now) is { Urgent: true }).Take(20).ToList();
        if (near.Count == 0 || await SteamShop.Items([.. near.Select(g => g.SteamId!.Value)]) is not { } items) return;
        foreach (var g in near)
            if (clocks.For(g, items.FirstOrDefault(i => i.Id == g.SteamId), DateTime.Now) is { Urgent: true } c)
            {
                clocks.Tell(g.SteamId!.Value);
                Notice.Send(g.Name, Words(c), () => MainWindow.Now.Open(Library.Now[g.Id] ?? g));
                break;   // one at a time
            }
    }
}

/// <summary>All games of the same series, in the order they came out.</summary>
public static class SeriesPart
{
    private static bool Played(int app) => Library.Now.Steam(app) is { } g && (g.Minutes >= 30 || Library.Now.StageOf(g) == Stage.Finished);
    public static Control Of(List<ShopItem> list, int current)
    {
        var next = Series.Next([.. list.Where(i => !i.Soon).Select(i => i.Id)], Played);
        var items = list.Select(i =>
        {
            var g = Library.Now.Steam(i.Id) ?? i.Game;
            var words = new List<string>();
            if (i.Soon) words.Add(L("Erscheint bald", "Coming soon")); else if (Series.First(i) is { } d) words.Add($"{d.Year}");
            if (Played(i.Id)) words.Add(L("Gespielt", "Played")); else if (g.Owned) words.Add(L("Deins", "Yours")); else if (!i.Soon && i.PriceText != "") words.Add(i.PriceText);
            var mark = i.Id == current ? L("Dieses Spiel", "This game") : i.Id == next ? L("Als Nächstes für dich", "Next for you") : null;
            var body = Kit.Col(6, Kit.Art(g, false, 140, 210, 12), new GlidingName(i.Name, 13, FontWeight.SemiBold, 1, 140), Kit.T(string.Join(" · ", words), 12, FontWeight.Medium, 0.6).With(t => t.Width = 140),
                mark is null ? null : Kit.T(mark, 12, FontWeight.Bold).With(t => t.Width = 140));
            return (Control)new Tap(body, Look.Picture, () => { if (i.Id != current) MainWindow.Now.Open(Library.Now.Steam(i.Id) ?? g); }) { Game = g };
        }).ToList();
        return new Shelf(L("Die Reihe", "The Series"), items, 16, null, 0);
    }
}

/// <summary>Add-ons of a game, at most six until asked for all. A press opens Steam's page as buying does.</summary>
public static class AddOns
{
    public const int Few = 6;
    /// <summary>Soundtracks last, otherwise as Steam lists them.</summary>
    public static List<ShopItem> Order(IEnumerable<ShopItem> all) => [.. all.Where(i => !i.Adult && i.Type is 4 or 11).OrderBy(i => i.Type == 11 ? 1 : 0)];
    public static Control Part(List<ShopItem> all)
    {
        var rows = Kit.Col(2); var shown = 0;
        void More(int to)
        {
            foreach (var i in all.Skip(shown).Take(to - shown)) rows.Children.Add(Row(i));
            shown = Math.Min(to, all.Count);
        }
        More(Few);
        var col = Kit.Col(10, Kit.T(L("Erweiterungen", "Add-ons"), 19, FontWeight.Bold), new Border { Background = Kit.White(0.075), CornerRadius = new(16), Padding = new(6), Child = rows });
        if (all.Count > Few)
        {
            var rest = Kit.Button(L("Alle anzeigen", "Show All"), null, Look.Soft, () => { }, 13);
            rest.HorizontalAlignment = HorizontalAlignment.Left; rest.Height = 34;
            rest.Press = () => { More(all.Count); col.Children.Remove(rest); };
            col.Children.Add(rest);
        }
        return col;
    }
    private static Control Row(ShopItem i)
    {
        var grid = new Grid { ColumnDefinitions = new("Auto,14,*,14,Auto") };
        var art = Kit.Art(i.Header, 104, 49, 8);
        var name = Kit.T(i.Name, 14, FontWeight.SemiBold, 1, true, 2); name.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(name, 2);
        var owned = Library.Now.Has(i.Id);
        var price = Kit.Row(8, !owned && i.Price is { Discount: > 0 } p ? Tiles.Percent(p.Discount) : null, !owned && i.Price is { Before: { } b, Discount: > 0 } ? Tiles.Old(b) : null,
            Kit.T(owned ? L("In deiner Mediathek", "In your library") : i.PriceText, 13.5, FontWeight.SemiBold, 0.8));
        price.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(price, 4);
        grid.Children.Add(art); grid.Children.Add(name); grid.Children.Add(price);
        return new Tap(grid, Look.Bare, () => ShopWindow.Open(i.Game)) { Corner = 10, Inset = new(8, 6) };
    }
}

/// <summary>The card after a round.</summary>
public sealed class RecapCard : Dialog
{
    public const int Rows = 3;
    public RecapCard(Game g, Recap r) : base(null, Card(g, r, out var finished), r.Small ? 420 : 520, (L("Schließen", "Close"), null)) => finished.Close = Close;
    private sealed class Door { public Action Close = () => { }; }
    private static Control Card(Game g, Recap r, out Door door)
    {
        var d = door = new Door();
        var words = Kit.Col(5, Kit.Title(g.Name, 22).With(t => { t.TextWrapping = TextWrapping.Wrap; t.MaxLines = 3; }), Kit.T(Round((int)r.Played.TotalMinutes), 14, FontWeight.Medium, 0.75, true));
        words.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(words, 2);
        var head = new Grid { ColumnDefinitions = new("Auto,18,*"), Children = { Kit.Art(g, false, r.Small ? 72 : 96, r.Small ? 108 : 144, 12), words } };
        var col = Kit.Col(16, head);
        foreach (var a in r.Achievements.Take(Rows))
        {
            var t = Kit.Col(2, Kit.T(a.Name, 14, FontWeight.SemiBold, 1, true), a.Detail == "" ? null : Kit.T(a.Detail, 12.5, FontWeight.Normal, 0.62, true, 2));
            t.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(t, 2);
            col.Children.Add(new Grid { ColumnDefinitions = new("Auto,13,*"), Children = { Kit.Art(a.Icon, 44, 44, 9), t } });
        }
        if (r.Achievements.Count > Rows) col.Children.Add(Kit.T(L($"und {r.Achievements.Count - Rows} weitere", $"and {r.Achievements.Count - Rows} more"), 13, FontWeight.Medium, 0.6));
        if (Library.Now.StageOf(g) != Stage.Finished)
        {
            var done = Kit.Button(Stage.Finished.Title(), "checkmark", Look.Soft, () => { Library.Now.SetStage(Library.Now[g.Id] ?? g, Stage.Finished); d.Close(); }, 13.5);
            done.Height = 38; done.HorizontalAlignment = HorizontalAlignment.Left; col.Children.Add(done);
        }
        return col;
    }

    private static Recap? waiting;
    private static bool following;
    public static void Follow()
    {
        if (following) return;
        following = true;
        global::Medium.Launcher.Now.Ended += async (g, start, ran, code) =>
        {
            if (!Settings.Now.Recap || !Recap.Due(ran, code)) return;
            var card = new Recap(g.Id, start, DateTime.Now, ran);
            if (g.SteamId is { } id)
            {
                await Task.Delay(5000);   // Steam hands up what was unlocked a little later
                if (await SteamShop.Achievements(id) is { } all) card = card with { Achievements = Recap.Unlocked(all, start) };
            }
            waiting = card;
        };
        DispatcherTimer.Run(() =>
        {
            if (waiting is not { } r) return true;
            if (r.Stale(DateTime.Now) || !Settings.Now.Recap) { waiting = null; return true; }
            if (!MainWindow.Now.Free || Updater.Playing || Trouble.Waits) return true;
            waiting = null;
            if (Library.Now[r.Game] is { } g) MainWindow.Now.Show(new RecapCard(g, r));
            return true;
        }, TimeSpan.FromSeconds(1));
    }
}

/// <summary>The rows below the covers on Home: what is being played, this week's second chance, what is almost done, what is for later.</summary>
public static class HomeRows
{
    /// <summary>Changes when the rows would look different.</summary>
    public static string Mark()
    {
        var lib = Library.Now;
        var second = Second();
        return string.Join("|", Version.Of(Stage.Playing), Version.Of(Stage.Later), second is { } s ? $"{s.Game.Id}{s.Game.Installed}{s.Item.Header}" : "", string.Join(",", AlmostStore.Now.Entries.Select(e => $"{e.App}:{e.Record.Unlocked}")), Text.German);
    }
    private static class Version { public static string Of(Stage s) => string.Join(",", Library.Now.Staged(s).Select(g => $"{g.Id}{g.Installed}{g.Cover}")); }
    private static (Game Game, ShopItem Item)? Second() => SecondStore.Now.State is { App: { } id } s && s.Week == SecondChance.Week(DateTime.Today) && Library.Now.Steam(id) is { Owned: true } g && Library.Now.StageOf(g) != Stage.Finished
        && !Library.Now.Mine.Unwanted.Contains(g.Id) && SecondStore.Now.Items.TryGetValue(id, out var i) ? (g, i) : null;

    public static List<Control> Build()
    {
        var lib = Library.Now; var rows = new List<Control>();
        Shelf Games(Stage s, List<Game> games) => new(s.Title(), games.Take(30).Select(g => (Control)Tiles.Cover(g, 140)).ToList());
        if (lib.Staged(Stage.Playing) is { Count: > 0 } playing) rows.Add(Games(Stage.Playing, playing));
        if (Second() is var (game, item)) rows.Add(Chance(game, item));
        if (AlmostStore.Now.Entries is { Count: > 0 } almost)
        {
            var more = Kit.Button(L("Alle anzeigen", "Show All"), null, Look.Bare, () => MainWindow.Now.Go(new AlmostPage()), 13);
            rows.Add(new Shelf(AlmostPage.Title, almost.Select(e => Library.Now.Steam(e.App) is { } g ? (Control)Kit.Col(2, Tiles.Cover(g, 140), Kit.T($"{e.Record.Unlocked} {L("von", "of")} {e.Record.Total}", 12, FontWeight.Medium, 0.6)) : new Panel()).ToList(), 18, more));
        }
        if (lib.Staged(Stage.Later) is { Count: > 0 } later) rows.Add(Games(Stage.Later, later));
        return rows;
    }
    private static Control Chance(Game g, ShopItem item)
    {
        var play = Kit.Button(g.Installed ? L("Spielen", "Play") : L("Installieren", "Install"), g.Installed ? "play.fill" : "tray.and.arrow.down", Look.White, () => MainWindow.Now.Play(g), 14);
        var skip = Kit.Button(L("Nicht das", "Not This One"), null, Look.Soft, () => _ = SecondStore.Now.Skip(), 13.5);
        var never = Kit.Button(L("Nie wieder", "Never Again"), null, Look.Bare, () => _ = SecondStore.Now.Never(g), 13.5);
        var buttons = new WrapPanel { ItemSpacing = 10, LineSpacing = 8, Children = { play, skip, never } };
        foreach (var b in new[] { play, skip, never }) b.Height = 38;
        var words = Kit.Col(8, Kit.T(L("Noch eine Chance", "Second Chance"), 13, FontWeight.SemiBold, 0.6), Kit.Title(g.Name, 22).With(t => { t.TextWrapping = TextWrapping.Wrap; t.MaxLines = 2; }),
            Kit.T(SecondChance.Sentence(SecondStore.Now.State.Reason, item.Positive, g.Minutes), 14, FontWeight.Medium, 0.75, true), buttons.Margin(0, 6, 0, 0));
        words.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(words, 2);
        var art = new Tap(Kit.Art(g.Wide is null && g.Poster is null && item.Header is not null ? g with { Wide = item.Header } : g, true, 300, 140, 12), Look.Picture, () => MainWindow.Now.Open(g)) { Game = g, VerticalAlignment = VerticalAlignment.Center };
        Avalonia.Automation.AutomationProperties.SetName(art, g.Name);
        var grid = new Grid { ColumnDefinitions = new("Auto,22,*"), Children = { art, words } };
        return new Border { Background = Kit.White(0.075), CornerRadius = new(20), Padding = new(16), Margin = new(48, 0), MaxWidth = 860, HorizontalAlignment = HorizontalAlignment.Left, Child = grid };
    }
}
