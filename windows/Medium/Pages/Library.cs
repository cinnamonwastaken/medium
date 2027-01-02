using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>A grid that only holds the tiles in sight and a row around them: hundreds of games cost no more than twenty.</summary>
public sealed class TileGrid : Canvas
{
    private List<Game> games = [];
    private readonly Dictionary<int, Tap> live = [];
    private readonly Scroller list;
    private readonly Func<double> top;
    private int columns = 1;
    private double tile, step;
    private const double Gap = 22;
    public TileGrid(Scroller list, Func<double> top)
    {
        this.list = list; this.top = top;
        list.ScrollChanged += (_, _) => Place();
        SizeChanged += (_, _) => Lay();
    }
    /// <summary>Tiles of games that stay the same are moved, not made again.</summary>
    private readonly Dictionary<string, Tap> spare = [];
    public void Show(List<Game> all)
    {
        if (live.Count > 0 && all.SequenceEqual(games)) return;
        games = all;
        foreach (var t in live.Values) if (t.Game is not { } g || !spare.TryAdd(g.Id, t)) Children.Remove(t);
        live.Clear(); Lay();
        foreach (var t in spare.Values) Children.Remove(t);
        spare.Clear();
    }
    private void Lay()
    {
        if (Bounds.Width < 50) return;
        columns = Math.Max(3, (int)((Bounds.Width + Gap) / (158 + Gap)));
        var next = Math.Floor((Bounds.Width - Gap * (columns - 1)) / columns);
        if (Math.Abs(next - tile) > 0.5) { tile = next; foreach (var t in live.Values.Concat(spare.Values)) Children.Remove(t); live.Clear(); spare.Clear(); }
        step = tile * 1.5 + 9 + 20 * Settings.Now.TextSize + 22;
        // The tiles may keep their width while there is room for one more column.
        foreach (var (i, t) in live) { SetLeft(t, i % columns * (tile + Gap)); SetTop(t, i / columns * step); }
        Height = Math.Ceiling(games.Count / (double)columns) * step;
        Place();
    }
    private void Place()
    {
        if (tile < 10 || step < 10) return;
        double from = list.Offset.Y - top() - step * 1.2, to = list.Offset.Y - top() + Math.Max(list.Viewport.Height, 600) + step * 1.2;
        int first = Math.Max(0, (int)(from / step)) * columns, end = Math.Min(games.Count, ((int)(to / step) + 1) * columns);
        foreach (var i in live.Keys.Where(i => i < first || i >= end).ToList()) { if (live[i].Chosen) continue; Children.Remove(live[i]); live.Remove(i); }
        for (var i = first; i < end; i++)
        {
            if (live.ContainsKey(i)) continue;
            var had = spare.Remove(games[i].Id, out var same) && same.Game == games[i];
            if (!had && same is not null) Children.Remove(same);
            var t = live[i] = had ? same! : Tiles.Cover(games[i], tile);
            SetLeft(t, i % columns * (tile + Gap)); SetTop(t, i / columns * step);
            if (!had) Children.Add(t);
        }
    }
}

public sealed class LibraryPage : Page
{
    /// <summary>`shelf`: a collection's name. Empty words filter nothing.</summary>
    private static string show = "all", order = "recent", stage = "", shop = "", shelf = "";
    private static int comfort;
    private static Comfort.Tongue tongue;
    private readonly TextBlock leftOut = Kit.T("", 13, FontWeight.Medium, 0.6, true);
    private readonly TileGrid grid;
    private readonly Scroller list;
    private readonly StackPanel head = Kit.Col(18);
    private readonly Rolling count = new(14, FontWeight.Medium, 0.6);
    private readonly Nothing none = new("square.stack.3d.up");
    public override string Tab => "library";

    private readonly TextBlock title = Kit.Title("");
    private readonly TextBlock said = Kit.T("", 13.5, FontWeight.Medium, 0.66, true);
    private readonly Panel choice = new();
    private readonly StackPanel chosen;
    private readonly Tap almost;

    private static List<(string, string)> Standings() => [("", L("Egal", "Any")), .. Enum.GetValues<Stage>().Select(s => (s.Word(), s.Title())), ("new", L("Noch nie gespielt", "Never played"))];
    private static readonly (string Value, Func<string> Name)[] orders = [("recent", () => L("Zuletzt gespielt", "Last played")), ("name", () => "A–Z"), ("time", () => L("Spielzeit", "Playtime"))];
    private static string TongueName(Comfort.Tongue t) => t switch { Comfort.Tongue.Any => Comfort.Name(Comfort.OwnLanguage), Comfort.Tongue.Voices => L("Mit Sprachausgabe", "With voices"), _ => L("Egal", "Any") };

    public LibraryPage()
    {
        var add = Kit.IconButton("plus", L("Hinzufügen", "Add"), () => Window.Show(Dialog.Menu(L("Hinzufügen", "Add"), [("plus", L("Programm hinzufügen", "Add a Program"), Pick.Program), ("tray.and.arrow.down", L("Von einem Freund", "From a Friend"), () => Window.Show(new OpenDialog()))])));
        almost = Kit.IconButton("trophy", AlmostPage.Title, () => Window.Go(new AlmostPage()));
        var right = Kit.Row(10, almost, add); right.HorizontalAlignment = HorizontalAlignment.Right;
        var name = Kit.Row(14, title, count.With(c => { c.VerticalAlignment = VerticalAlignment.Bottom; c.Margin = new(0, 0, 0, 6); }));
        var more = Kit.Button(L("Sortieren und filtern", "Sort & Filter"), "slider.horizontal.3", Look.Soft, () => { _ = Learn(); Window.Show(new Dialog(L("Sortieren und filtern", "Sort & Filter"), Rows(), 540, (L("Fertig", "Done"), null))); }, 13.5);
        more.HorizontalAlignment = HorizontalAlignment.Right;
        choice.HorizontalAlignment = HorizontalAlignment.Left;
        chosen = Kit.Row(6, said.With(t => t.VerticalAlignment = VerticalAlignment.Center), Kit.Button(L("Zurücksetzen", "Reset"), null, Look.Bare, () => { stage = shop = shelf = ""; comfort = 0; tongue = Comfort.Tongue.Off; Again(); }, 13.5), give, drop);
        give.Press = () => { if (Library.Now.Mine.Collections.FirstOrDefault(c => c.Name == shelf) is { } c && c.Games.Select(id => Library.Now[id]).OfType<Game>().ToList() is { Count: > 0 } some) Window.Show(new SendDialog(new(ParcelKind.List) { Title = c.Name, Games = [.. some.Select(Parcel.Of)] })); };
        drop.Press = () => Window.Show(new Dialog(L("Sammlung löschen?", "Delete the collection?"), Kit.T(L("Die Spiele darin bleiben in deiner Mediathek.", "The games in it stay in your library."), 14, FontWeight.Normal, 0.85, true),
            (L("Löschen", "Delete"), () => { var gone = shelf; shelf = ""; Library.Now.Drop(gone); Window.Renew(); }), (L("Abbrechen", "Cancel"), null)));
        head.Children.Add(new Panel { Children = { name, right } }); head.Children.Add(new Panel { Children = { choice, more } }); head.Children.Add(chosen); head.Children.Add(leftOut); head.Children.Add(none);
        var box = new StackPanel { Margin = new(48, 84, 48, 60) };
        list = new Scroller(box);
        grid = new TileGrid(list, () => 84 + head.Bounds.Height + 20);
        box.Children.Add(head); box.Children.Add(grid.Margin(0, 20));
        Children.Add(list);
        Shows(); Fill();
    }
    private void Shows()
    {
        choice.Children.Clear();
        choice.Children.Add(Kit.Choice<string>([("all", L("Alle", "All")), ("installed", L("Installiert", "Installed")), ("hearts", L("Favoriten", "Favorites"))], show, f => { show = f; Again(); }));
    }
    private void Again() { list.Jump(0); Fill(); grid.Appear(); }
    /// <summary>What the pop-up offers. Every choice works at once.</summary>
    private Control Rows()
    {
        var lib = Library.Now; var any = L("Egal", "Any");
        Control One<V>(string name, IReadOnlyList<(V Value, string Name)> all, V now, Action<V> choose)
        {
            var value = Kit.T(all.FirstOrDefault(a => Equals(a.Value, now)).Name ?? "", 14.5, FontWeight.Medium, 0.66);
            return Panels.Fold(name, value, () => Kit.Choice(all, now, v => { now = v; value.Text = all.First(a => Equals(a.Value, v)).Name; choose(v); Again(); }).With(c => { c.HorizontalAlignment = HorizontalAlignment.Left; c.Margin = new(Panels.Inset, 2, Panels.Inset, 12); }), null);
        }
        var stores = lib.Games.Select(g => g.Store).Distinct().Order().Select(s => (s.ToString(), s.Title())).ToList();
        var shelves = lib.Mine.Collections.Select(c => (c.Name, c.Name)).ToList();
        return Kit.Col(14,
            Panels.Card(null, One(L("Reihenfolge", "Order"), [.. orders.Select(o => (o.Value, o.Name()))], order, v => order = v)),
            Panels.Card(null,
                One(L("Stand", "Status"), Standings(), stage, v => stage = v),
                stores.Count > 1 ? One(L("Shop", "Store"), [("", any), .. stores], shop, v => shop = v) : null,
                shelves.Count > 0 ? One(L("Sammlung", "Collection"), [("", any), .. shelves], shelf, v => shelf = v) : null),
            Panels.Card(null, [
                .. Enumerable.Range(0, Comfort.Main).Select(i => (Control)Panels.Toggle(Comfort.Title(Comfort.Features[i].Id), (comfort & 1 << i) != 0, on => { comfort = on ? comfort | 1 << i : comfort & ~(1 << i); Again(); })),
                One(L("In meiner Sprache", "In my language"), [.. Enum.GetValues<Comfort.Tongue>().Select(t => (t, TongueName(t)))], tongue, v => tongue = v)]));
    }
    /// <summary>Asks Steam about the games it has not told of yet, only once somebody filters.</summary>
    private async Task Learn()
    {
        await FactStore.Now.Learn(Library.Now.Games.Select(g => g.SteamId).OfType<int>());
        Fill();
    }
    private readonly Tap drop = Kit.Button(L("Sammlung löschen", "Delete Collection"), "trash", Look.Bare, () => { }, 13);
    private readonly Tap give = Kit.Button(L("Teilen …", "Share…"), "person.2", Look.Bare, () => { }, 13);
    /// <summary>The page with this collection chosen.</summary>
    public static LibraryPage At(string collection) { show = "all"; stage = shop = ""; comfort = 0; tongue = Comfort.Tongue.Off; shelf = collection; return new(); }
    public override Page Fresh() => new LibraryPage();
    private bool been;
    public override void Came() { Library.Now.Changed += Fill; if (been) { Shows(); Fill(); } been = true; }
    public override void Left() => Library.Now.Changed -= Fill;
    private void Fill()
    {
        var lib = Library.Now;
        if (shelf != "" && lib.Mine.Collections.All(c => c.Name != shelf)) shelf = "";
        if (shop != "" && lib.Games.All(g => g.Store.ToString() != shop)) shop = "";
        var some = lib.Games.Where(g => show switch { "installed" => g.Installed, "hearts" => lib.IsFavorite(g), _ => true });
        if (stage != "") some = some.Where(g => stage == "new" ? g is { Minutes: 0, LastPlayed: null } : lib.StageOf(g) == Stages.Of(stage));
        if (shop != "") some = some.Where(g => g.Store.ToString() == shop);
        if (lib.Mine.Collections.FirstOrDefault(c => c.Name == shelf) is { } mine) some = some.Where(g => mine.Games.Contains(g.Id));
        var unknown = 0;
        if (comfort != 0 || tongue != Comfort.Tongue.Off)
        {
            var own = Comfort.OwnLanguage; var these = some.ToList();
            GameFacts? Of(Game g) => g.SteamId is { } id ? FactStore.Now[id] : null;
            unknown = these.Count(g => Of(g) is not { } f || comfort != 0 && f.Features is null || tongue != Comfort.Tongue.Off && f.Menus is null);
            some = these.Where(g => Comfort.Lets(Of(g), comfort, tongue, own));
        }
        leftOut.IsVisible = unknown > 0;
        leftOut.Text = unknown == 1 ? L("1 Spiel fehlt, weil Steam dazu nichts sagt.", "1 game is left out because Steam says nothing about it.") : L($"{unknown} Spiele fehlen, weil Steam dazu nichts sagt.", $"{unknown} games are left out because Steam says nothing about them.");
        var all = (order switch { "name" => some.OrderBy(g => g.Name, StringComparer.CurrentCultureIgnoreCase), "time" => some.OrderByDescending(g => g.Minutes), _ => some.OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).ThenByDescending(g => g.Installed) }).ToList();
        count.Text = all.Count == 1 ? L("1 Spiel", "1 game") : L($"{all.Count} Spiele", $"{all.Count} games");
        title.Text = shelf != "" ? shelf : L("Mediathek", "Library"); almost.IsVisible = AlmostStore.Now.Entries.Count > 0;
        List<string> words = [];
        if (stage != "") words.Add(Standings().First(x => x.Item1 == stage).Item2);
        if (shop != "") words.Add(lib.Games.First(g => g.Store.ToString() == shop).Store.Title());
        for (var i = 0; i < Comfort.Main; i++) if ((comfort & 1 << i) != 0) words.Add(Comfort.Title(Comfort.Features[i].Id));
        if (tongue != Comfort.Tongue.Off) words.Add(TongueName(tongue));
        said.Text = string.Join(" · ", words); said.IsVisible = words.Count > 0;
        give.IsVisible = drop.IsVisible = shelf != ""; chosen.IsVisible = words.Count > 0 || shelf != ""; none.IsVisible = all.Count == 0;
        var hearts = show == "hearts" && !chosen.IsVisible;
        none.Say(hearts ? L("Tippe bei einem Spiel auf das Herz, dann steht es hier.", "Press the heart on a game and it shows up here.") : chosen.IsVisible ? L("Damit gibt es hier nichts.", "Nothing matches these filters.") : L("Hier ist noch nichts.", "Nothing here yet."), all.Count == 0, hearts ? "heart" : "square.stack.3d.up");
        var was = KeyCursor.Current is { Game: { } c } t && grid.Children.Contains(t) ? c.Id : null;
        grid.Show(all);
        if (was is not null) Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (KeyCursor.Active && KeyCursor.Current is null && grid.Children.OfType<Tap>().FirstOrDefault(x => x.Game?.Id == was) is { } same) KeyCursor.Choose(same, false); }, Avalonia.Threading.DispatcherPriority.Loaded);
    }
}
