using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>Games with most of their achievements, most complete first, and the easiest one still missing.</summary>
public sealed class AlmostPage : Page
{
    public static string Title => L("Fast geschafft", "Almost Done");
    private readonly StackPanel rows = Kit.Col(10);
    public override Tap? FirstTap => rows.Children.OfType<Tap>().FirstOrDefault();

    public AlmostPage()
    {
        var col = Kit.Col(22, Kit.Title(Title), rows);
        col.Margin = new(48, 84, 48, 60); col.MaxWidth = 900;
        Children.Add(new Scroller(col));
        Fill();
    }
    public override Page Fresh() => new AlmostPage();
    public override void Came() { AlmostStore.Now.Changed += Fill; Fill(); _ = AlmostStore.Now.Fetch(); }
    public override void Left() => AlmostStore.Now.Changed -= Fill;

    private string? shown;
    private void Fill()
    {
        var list = AlmostStore.Now.Entries;
        var mark = string.Join(",", list.Select(e => $"{e.App}:{e.Record.Unlocked}/{e.Record.Total}"));
        if (mark == shown) return;
        shown = mark; rows.Children.Clear();
        if (list.Count == 0) { var none = new Nothing("trophy"); none.Say(L("Hier ist noch nichts. Medium fragt nach und nach bei Steam nach deinen Erfolgen.", "Nothing here yet. Medium asks Steam about your achievements bit by bit."), true); rows.Children.Add(none); return; }
        foreach (var e in list)
        {
            if (Library.Now.Steam(e.App) is not { } g) continue;
            var words = Kit.Col(4, Kit.T(g.Name, 16, FontWeight.Bold, 1, true, 2), Kit.T(L($"{e.Record.Unlocked} von {e.Record.Total} Erfolgen", $"{e.Record.Unlocked} of {e.Record.Total} achievements"), 13, FontWeight.Medium, 0.66));
            if (e.Record.Easiest is { } a)
                words.Children.Add(Kit.T(L($"Am leichtesten fehlt: {a.Name} ({a.Share.ToString("0.#", Culture)} % haben ihn)\n", $"Easiest missing: {a.Name} ({a.Share.ToString("0.#", Culture)}% have it)\n") + (a.Hidden ? L("Versteckt", "Hidden") : a.Detail), 13, FontWeight.Normal, 0.8, true));
            words.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(words, 2);
            var grid = new Grid { ColumnDefinitions = new("Auto,18,*"), Children = { Kit.Art(g, false, 80, 120, 10), words } };
            rows.Children.Add(new Tap(grid, Look.Soft, () => Window.Open(Library.Now[g.Id] ?? g)) { Game = g, Corner = 16, Inset = new(12) });
        }
    }
}
