using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>The whole Workshop of a game: search it, open one, subscribe.</summary>
public sealed class WorkshopDialog : Dialog
{
    private const double Wide = 880, Card = 261;
    private readonly Game game; private readonly int app;
    private readonly StackPanel body, below;
    private readonly TextBox field = Kit.Field(L("Im Workshop suchen", "Search the Workshop"), 14.5);
    private readonly WrapPanel grid = new() { Margin = new(0, 0, -20, 0) };
    private readonly StackPanel shelf, foot = Kit.Col(12);
    private Workshop.Order order;
    private readonly List<WorkshopItem> items = [];
    private List<WorkshopItem>? mine;
    private WorkshopItem? open;
    private int number, asked;
    private string words = "";

    public WorkshopDialog(Game g, WorkshopItem? first = null) : this(g, first, Kit.Col(22), Kit.Row(10)) { }
    private WorkshopDialog(Game g, WorkshopItem? first, StackPanel body, StackPanel below) : base("Workshop", Kit.Col(20), Wide)
    {
        (game, app, this.body, this.below) = (g, g.SteamId ?? 0, body, below);
        below.HorizontalAlignment = HorizontalAlignment.Right; body.MinHeight = 460;
        var all = (StackPanel)Inside!; all.Children.Add(body); all.Children.Add(below);
        var glass = new Icon("magnifyingglass", 16) { Margin = new(12, 0, 6, 0) };
        var box = new Border { CornerRadius = new(11), Height = 38, Width = 300, Background = Kit.White(0.1), Child = new DockPanel { Children = { glass, field } } };
        field.GotFocus += (_, _) => box.Background = Kit.White(0.17); field.LostFocus += (_, _) => box.Background = Kit.White(0.1);
        field.TextChanged += (_, _) => { var now = (field.Text ?? "").Trim(); if (now != words) { words = now; _ = Fill(true); } };
        var choice = Kit.Choice<Workshop.Order>([(Workshop.Order.Popular, L("Beliebt", "Popular")), (Workshop.Order.New, L("Neu", "New")), (Workshop.Order.Best, L("Am besten bewertet", "Top Rated")), (Workshop.Order.Mine, L("Abonniert", "Subscribed"))], order, o => { order = o; _ = Fill(false); });
        choice.VerticalAlignment = VerticalAlignment.Center;
        shelf = Kit.Col(20, new WrapPanel { Children = { box.With(b => b.Margin = new(0, 0, 16, 0)), choice } }, grid, foot);
        if (first is not null) One(first); else All();
        _ = Fill(false); _ = Own();
    }
    /// <summary>Escape goes back to the shelf first.</summary>
    public override void Close() { if (open is not null) { All(); return; } base.Close(); }

    private bool Has(WorkshopItem i) => mine?.Exists(m => m.Id == i.Id) == true;
    private async Task Own()
    {
        mine = await Workshop.Mine(app);
        if (open is { } i) One(i); else if (order == Workshop.Order.Mine) _ = Fill(false); else Paint();
    }
    private void All()
    {
        open = null; if (Heading is not null) Heading.Text = $"Workshop · {game.Name}";
        body.Children.Clear(); body.Children.Add(shelf); below.Children.Clear();
        Paint();
    }
    private static TextBlock Quiet(string text) => Kit.T(text, 14.5, FontWeight.Normal, 0.62, true);
    private static string Refused => L("Steam gibt den Workshop gerade nicht heraus.", "Steam does not hand out the Workshop right now.");

    /// <summary>Asks Steam for what stands in the grid. The user's own ones are searched here.</summary>
    private async Task Fill(bool typing)
    {
        var turn = ++asked;
        if (typing) { await Task.Delay(350); if (turn != asked) return; }
        items.Clear(); number = 0; more = false; foot.Children.Clear(); grid.Children.Clear();
        if (order == Workshop.Order.Mine)
        {
            if (mine is null) { foot.Children.Add(Quiet(Refused)); return; }
            var t = new SearchName(words);
            items.AddRange(t.IsEmpty ? mine : mine.Where(m => t.In(new(m.Title)) is not null));
            Paint(); return;
        }
        foot.Children.Add(Quiet(L("Wird geladen …", "Loading…")));
        await Next(turn);
    }
    private bool more;
    private async Task Next(int turn)
    {
        var page = await Workshop.Page(app, order, words, number + 1);
        if (turn != asked) return;
        if (page is not { } p) { foot.Children.Clear(); foot.Children.Add(Quiet(Refused)); return; }
        number++; more = number * Workshop.PerPage < p.Total;
        items.AddRange(p.Items.Where(i => !items.Exists(o => o.Id == i.Id)));
        Paint();
    }
    private void Paint()
    {
        if (open is not null) return;
        grid.Children.Clear(); foot.Children.Clear();
        foreach (var i in items) grid.Children.Add(Tile(i, Card, order != Workshop.Order.Mine && Has(i), () => One(i)).With(t => t.Margin = new(0, 0, 20, 22)));
        if (items.Count == 0 && (number > 0 || order == Workshop.Order.Mine)) foot.Children.Add(Quiet(order == Workshop.Order.Mine && words == "" ? L("Du hast hier noch nichts abonniert.", "You have not subscribed to anything here yet.") : L("Nichts gefunden.", "Nothing found.")));
        else if (items.Count == 0) foot.Children.Add(Quiet(L("Wird geladen …", "Loading…")));
        else if (more) foot.Children.Add(Kit.Button(L("Mehr laden", "Load More"), null, Look.Soft, () => { foot.Children.Clear(); foot.Children.Add(Quiet(L("Wird geladen …", "Loading…"))); _ = Next(asked); }, 13.5).With(b => { b.Height = 38; b.HorizontalAlignment = HorizontalAlignment.Center; }));
    }
    public static Tap Tile(WorkshopItem i, double width, bool has, Action press)
    {
        var art = Kit.Art(i.Picture, width, width * 10 / 16, 12);
        Control top = art;
        if (has) top = new Panel { Children = { art, new Border { Width = 26, Height = 26, CornerRadius = new(13), Background = new SolidColorBrush(Color.FromArgb(158, 0, 0, 0)), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Margin = new(8), Child = new Icon("checkmark", 14) } } };
        var col = Kit.Col(4, top, new GlidingName(i.Title, 14, FontWeight.SemiBold, 1, width).With(n => n.Margin = new(0, 5, 0, 0)), Kit.T(L($"{Short(i.Subscribers)} Abonnenten", $"{Short(i.Subscribers)} subscribers"), 12.5, FontWeight.Medium, 0.62));
        return new Tap(col, Look.Picture, press);
    }
    private static string Short(long n) => n >= 1_000_000 ? (n / 1e6).ToString("0.#", Culture) + L(" Mio.", "M") : n >= 10_000 ? (n / 1e3).ToString("0", Culture) + L(" Tsd.", "K") : n.ToString("N0", Culture);

    private void One(WorkshopItem i, string? problem = null, bool busy = false)
    {
        open = i; if (Heading is not null) Heading.Text = i.Title;
        body.Children.Clear();
        var facts = Kit.Col(11);
        void Fact(string what, string value) => facts.Children.Add(new DockPanel { Children = { Kit.T(what, 14, FontWeight.Normal, 0.62).With(t => { t.Margin = new(0, 0, 18, 0); DockPanel.SetDock(t, Dock.Left); }), Kit.T(value, 14, FontWeight.SemiBold, 1, true, 2).With(t => t.TextAlignment = TextAlignment.Right) } });
        Fact(L("Abonnenten", "Subscribers"), i.Subscribers.ToString("N0", Culture));
        if (i.Liked is { } l) Fact(L("Bewertung", "Rating"), L($"{l} % positiv", $"{l}% positive"));
        if (i.Bytes > 0) Fact(L("Größe", "Size"), i.Bytes >= 1 << 30 ? (i.Bytes / (double)(1 << 30)).ToString("0.#", Culture) + " GB" : i.Bytes >= 1 << 20 ? (i.Bytes / (double)(1 << 20)).ToString("0.#", Culture) + " MB" : Math.Max(1, i.Bytes >> 10).ToString("N0", Culture) + " KB");
        if (i.Updated is { } d) Fact(L("Aktualisiert", "Updated"), d.ToString("d", Culture));
        if (i.Tags.Length > 0) Fact(L("Art", "Type"), string.Join(", ", i.Tags.Take(3)));
        var head = new Grid { ColumnDefinitions = new("420,26,*") };
        Grid.SetColumn(facts, 2); head.Children.Add(Kit.Art(i.Picture, 420, 262, 14)); head.Children.Add(facts);
        body.Children.Add(head);
        var has = Has(i);
        if (problem is not null) body.Children.Add(Kit.T(problem, 14, FontWeight.SemiBold, 1, true).With(t => t.Foreground = new SolidColorBrush(Color.FromRgb(255, 170, 80))));
        if (has) body.Children.Add(Quiet(L("Abonniert. Steam lädt es, sobald Steam läuft.", "Subscribed. Steam downloads it as soon as Steam runs.")));
        else if (i.NeedsOthers) body.Children.Add(Quiet(L("Braucht weitere Inhalte aus dem Workshop. Steam lädt sie mit.", "Needs other items from the Workshop. Steam downloads them too.")));
        body.Children.Add(Kit.T(i.Words, 15, FontWeight.Normal, 0.88, true));
        // Below: the way back, Steam's page, and the one white button.
        below.Children.Clear();
        void Under(Tap t) { t.Height = 38; below.Children.Add(t); }
        Under(Kit.Button(L("Alle anzeigen", "Show All"), "chevron.left", Look.Soft, All, 13.5));
        Under(Kit.Button(L("Auf Steam ansehen", "View on Steam"), null, Look.Soft, () => Opener.Open(i.Page), 13.5));
        if (mine is null || busy) return;
        var act = Kit.Button(has ? L("Abo beenden", "Unsubscribe") : L("Abonnieren", "Subscribe"), null, has ? Look.Soft : Look.White, () => Change(i, !has), 13.5);
        Under(act); SetFirst(act);
    }
    private async void Change(WorkshopItem i, bool on)
    {
        One(i, null, true);
        var done = await Workshop.Subscribe(i.Id, app, on);
        if (done && mine is not null) { mine.RemoveAll(m => m.Id == i.Id); if (on) mine.Insert(0, i); if (order == Workshop.Order.Mine) { items.Clear(); items.AddRange(mine); } }
        if (open?.Id != i.Id) { Paint(); return; }
        One(i, done ? null : on ? L("Steam hat das Abo nicht angenommen. Auf Steams Seite geht es vielleicht.", "Steam did not accept the subscription. It may work on Steam’s page.") : L("Steam hat das Abo nicht beendet. Auf Steams Seite geht es vielleicht.", "Steam did not end the subscription. It may work on Steam’s page."));
    }
}
