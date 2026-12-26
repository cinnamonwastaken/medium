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
    private static string filter = "all", order = "recent";
    private readonly TileGrid grid;
    private readonly Scroller list;
    private readonly StackPanel head = Kit.Col(18);
    private readonly Rolling count = new(14, FontWeight.Medium, 0.6);
    private readonly Nothing none = new("square.stack.3d.up");
    public override string Tab => "library";

    private readonly List<(string, string)> kinds = Kinds();
    private static List<(string, string)> Kinds()
    {
        var lib = Library.Now;
        var kinds = new List<(string, string)> { ("all", L("Alle", "All")), ("installed", L("Installiert", "Installed")), ("hearts", L("Favoriten", "Favorites")), ("new", L("Noch nie gespielt", "Never played")) };
        kinds.AddRange(lib.Games.Select(g => g.Store).Distinct().Order().Select(s => (s.ToString(), s.Title())));
        kinds.AddRange(lib.Mine.Collections.Select(c => ("c:" + c.Name, c.Name)));
        return kinds;
    }
    /// <summary>A store or a collection has come or gone.</summary>
    public override bool Stale => base.Stale || !kinds.SequenceEqual(Kinds());

    public LibraryPage()
    {
        var lib = Library.Now;
        if (kinds.All(k => k.Item1 != filter)) filter = "all";
        var title = Kit.Row(14, Kit.Title(L("Mediathek", "Library")), count.With(c => { c.VerticalAlignment = VerticalAlignment.Bottom; c.Margin = new(0, 0, 0, 6); }));
        var add = Kit.Button(L("Programm hinzufügen", "Add a Program"), "plus", Look.Soft, Pick.Program, 13.5); var from = Kit.Button(L("Von einem Freund", "From a Friend"), "tray.and.arrow.down", Look.Soft, () => Window.Show(new OpenDialog()), 13.5);
        var right = Kit.Row(10, from, add); right.HorizontalAlignment = HorizontalAlignment.Right;
        var choices = new WrapPanel { Children = { Kit.Choice(kinds, filter, f => { filter = f; list!.Jump(0); Fill(); grid!.Appear(); }).Margin(0, 0, 14, 8), Kit.Choice<string>([("recent", L("Zuletzt", "Recent")), ("name", "A–Z"), ("time", L("Spielzeit", "Playtime"))], order, o => { order = o; Fill(); grid!.Appear(); }).Margin(0, 0, 0, 8) } };
        choices.Children.Add(give.Margin(0, 0, 0, 8)); choices.Children.Add(drop.Margin(0, 0, 0, 8));
        give.Press = () => { if (lib.Mine.Collections.FirstOrDefault(c => "c:" + c.Name == filter) is { } c && c.Games.Select(id => lib[id]).OfType<Game>().ToList() is { Count: > 0 } some) Window.Show(new SendDialog(new(ParcelKind.List) { Title = c.Name, Games = [.. some.Select(Parcel.Of)] })); };
        drop.Press = () => Window.Show(new Dialog(L("Sammlung löschen?", "Delete the collection?"), Kit.T(L("Die Spiele darin bleiben in deiner Mediathek.", "The games in it stay in your library."), 14, FontWeight.Normal, 0.85, true),
            (L("Löschen", "Delete"), () => { var name = filter[2..]; filter = "all"; lib.Drop(name); Window.Renew(); }), (L("Abbrechen", "Cancel"), null)));
        head.Children.Add(new Panel { Children = { title, right } }); head.Children.Add(choices); head.Children.Add(none);
        var box = new StackPanel { Margin = new(48, 84, 48, 60) };
        list = new Scroller(box);
        grid = new TileGrid(list, () => 84 + head.Bounds.Height + 14);
        box.Children.Add(head); box.Children.Add(grid.Margin(0, 14));
        Children.Add(list);
        Fill();
    }
    private readonly Tap drop = Kit.Button(L("Sammlung löschen", "Delete Collection"), "trash", Look.Bare, () => { }, 13);
    private readonly Tap give = Kit.Button(L("Teilen …", "Share…"), "person.2", Look.Bare, () => { }, 13);
    /// <summary>The page with this collection chosen.</summary>
    public static LibraryPage At(string collection) { filter = "c:" + collection; return new(); }
    public override Page Fresh() => new LibraryPage();
    private bool been;
    public override void Came() { Library.Now.Changed += Fill; if (been) Fill(); been = true; }
    public override void Left() => Library.Now.Changed -= Fill;
    private void Fill()
    {
        var lib = Library.Now;
        var some = lib.Games.Where(g => filter switch { "all" => true, "installed" => g.Installed, "hearts" => lib.IsFavorite(g), "new" => g is { Minutes: 0, LastPlayed: null }, ['c', ':', .. var name] => lib.Mine.Collections.Any(c => c.Name == name && c.Games.Contains(g.Id)), _ => g.Store.ToString() == filter });
        var all = (order switch { "name" => some.OrderBy(g => g.Name, StringComparer.CurrentCultureIgnoreCase), "time" => some.OrderByDescending(g => g.Minutes), _ => some.OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).ThenByDescending(g => g.Installed) }).ToList();
        count.Text = all.Count == 1 ? L("1 Spiel", "1 game") : L($"{all.Count} Spiele", $"{all.Count} games");
        give.IsVisible = drop.IsVisible = filter.StartsWith("c:"); none.IsVisible = all.Count == 0;
        none.Say(filter == "hearts" ? L("Tippe bei einem Spiel auf das Herz, dann steht es hier.", "Press the heart on a game and it shows up here.") : L("Hier ist noch nichts.", "Nothing here yet."), all.Count == 0, filter == "hearts" ? "heart" : "square.stack.3d.up");
        var chosen = KeyCursor.Current is { Game: { } c } t && grid.Children.Contains(t) ? c.Id : null;
        grid.Show(all);
        if (chosen is not null) Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (KeyCursor.Active && KeyCursor.Current is null && grid.Children.OfType<Tap>().FirstOrDefault(x => x.Game?.Id == chosen) is { } same) KeyCursor.Choose(same, false); }, Avalonia.Threading.DispatcherPriority.Loaded);
    }
}
