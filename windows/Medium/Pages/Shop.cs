using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>What Steam shows everybody, and what the four stores give away. Buying happens on the store's own page.</summary>
public sealed class ShopPage : Page
{
    private static string part = "discover";
    /// <summary>What was looked for; still there on the way back from a game.</summary>
    private static ShopQuery query = new();
    private static bool filters;
    private readonly StackPanel filterRows = Kit.Col(12);
    private readonly TextBox field = Kit.Field(L("Im Shop suchen", "Search the shop"), 14);
    private Border parts = null!; private Tap filter = null!;
    private CancellationTokenSource? stop;
    /// <summary>Results stand below instead of a part of the shop.</summary>
    private static bool Finds => part == "foryou" ? !string.IsNullOrWhiteSpace(query.Text) : filters || !query.Empty;
    private readonly StackPanel body = Kit.Col(30);
    private readonly Scroller list;
    private int asked;
    public override string Tab => "shop";
    public ShopPage()
    {
        parts = Kit.Choice<string>([("discover", L("Entdecken", "Discover")), ("foryou", L("Für dich", "For You")), ("free", L("Gerade kostenlos", "Currently Free"))], part, p =>
        {
            part = p; query = new(); filters = false; stop?.Cancel(); field.Text = ""; Rows(); list!.Jump(0); Fill(); body.Appear();
        });
        field.Text = query.Text; field.Padding = new(0); field.MinHeight = 0; field.VerticalAlignment = VerticalAlignment.Center;
        var box = new Border { CornerRadius = new(10), Height = 36, Width = 250, Background = Kit.White(0.08), Child = new DockPanel { Children = { new Icon("magnifyingglass", 15) { Margin = new(13, 0, 9, 0), Opacity = 0.75 }, field } } };
        field.GotFocus += (_, _) => box.Background = Kit.White(0.15); field.LostFocus += (_, _) => box.Background = Kit.White(0.08);
        field.TextChanged += (_, _) => { if ((field.Text ?? "") != query.Text) Ask(query with { Text = field.Text ?? "" }, 350); };
        filter = Kit.Button(L("Filter", "Filters"), "slider.horizontal.3", Look.Soft, () => { filters = !filters; Rows(); Ask(filters ? query : new(query.Text)); }, 13.5);
        filter.Height = 36;
        var seek = Kit.Row(10, new Tap(box, Look.Bare, () => field.Focus()) { Corner = 10 }, filter); seek.HorizontalAlignment = HorizontalAlignment.Right;
        var line = new DockPanel { Children = { seek, parts }, LastChildFill = false }; DockPanel.SetDock(seek, Dock.Right); parts.VerticalAlignment = VerticalAlignment.Center;
        var head = Kit.Col(18, Kit.Title("Shop"), line, filterRows);
        Rows();
        head.Margin = new(48, 84, 48, 26);
        body.Margin = new(0, 0, 0, 60);
        list = new Scroller(Kit.Col(0, head, body));
        Children.Add(list);
        Fill();
    }
    public override Page Fresh() => new ShopPage();
    private static readonly int[] limits = [5, 10, 20, 40];
    private static string Whole(int n) => PriceRegion.Currency switch { "EUR" => $"{n}\u00a0€", "USD" => $"${n}", "GBP" => $"£{n}", _ => $"{n}\u00a0{PriceRegion.Currency}" };
    private void Rows()
    {
        filter.On = filters; filterRows.Children.Clear(); filterRows.IsVisible = filters;
        Marks();
        if (!filters) return;
        void Line(string name, Control what)
        {
            var g = new Grid { ColumnDefinitions = new("250,*"), Children = { Kit.T(name, 13.5, FontWeight.Medium, 0.62).With(t => t.VerticalAlignment = VerticalAlignment.Center), what } };
            Grid.SetColumn(what, 1); filterRows.Children.Add(g);
        }
        Line(L("Preis", "Price"), Kit.Choice<int>([(-1, L("Jeder Preis", "Any price")), (0, L("Kostenlos", "Free")), .. limits.Select(n => (n, L($"bis {Whole(n)}", $"up to {Whole(n)}")))], query.UpTo ?? -1, v => Ask(query with { UpTo = v < 0 ? null : v })));
        Line(L("Reihenfolge", "Order"), Kit.Choice<ShopOrder>([(ShopOrder.Best, L("Beste Treffer", "Best match")), (ShopOrder.Cheapest, L("Günstigste zuerst", "Cheapest first")), (ShopOrder.Discount, L("Größter Rabatt", "Biggest discount"))], query.Order, v => Ask(query with { Order = v })));
        Line(L("Art", "Kind"), Kit.Choice<int>([(0, L("Alles", "Everything")), .. Enum.GetValues<Genre>().Select(g => (g.Tags()[0], g.Title()))], query.Tag ?? 0, v => Ask(query with { Tag = v == 0 ? null : v })).With(b => { b.Background = null; b.Padding = new(3, 0); }));   // no box: its last line would be half empty
        for (var i = 0; i < Comfort.Main; i++)
        {
            var bit = 1 << i;
            Line(Comfort.Title(Comfort.Features[i].Id), Kit.Switch((query.Comfort & bit) != 0, on => Ask(query with { Comfort = on ? query.Comfort | bit : query.Comfort & ~bit })).With(t => { t.HorizontalAlignment = HorizontalAlignment.Left; t.Margin = new(-4, 0); }));
        }
        Line(L("In meiner Sprache", "In my language"), Kit.Choice<Comfort.Tongue>([(Comfort.Tongue.Off, L("Egal", "Any")), (Comfort.Tongue.Any, Comfort.Name(Comfort.OwnLanguage)), (Comfort.Tongue.Voices, L("Mit Sprachausgabe", "With voices"))], query.Tongue, v => Ask(query with { Tongue = v })));
        Line(L("Nur im Angebot", "Only on sale"), Kit.Switch(query.Sale, on => Ask(query with { Sale = on })).With(t => { t.HorizontalAlignment = HorizontalAlignment.Left; t.Margin = new(-4, 0); }));
    }
    /// <summary>While results stand below, no part of the shop is lit up.</summary>
    private void Marks()
    {
        var n = 0; foreach (var t in ((Panel)parts.Child!).Children.OfType<Tap>()) t.On = !Finds && new[] { "discover", "foryou", "free" }[n++] == part;
    }
    private async void Ask(ShopQuery q, int wait = 0)
    {
        var was = Finds; query = q; Marks();
        stop?.Cancel(); var now = (stop = new()).Token;
        if (wait > 0) { try { await Task.Delay(wait, now); } catch (OperationCanceledException) { return; } }
        if (was != Finds) list.Jump(0);
        Fill();
    }

    /// <summary>Games by name, price and kind, at Steam, Epic Games and GOG at once.</summary>
    private async Task Results(int mine)
    {
        var q = query; var token = (stop ??= new()).Token;
        ShopSearch.Found found;
        // Nothing asked yet: what is on sale.
        try { found = await ShopSearch.Ask(q.Empty ? q with { Sale = true } : q, token, first => Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (mine == asked) _ = Lay(mine, q, first, null); })); }
        catch (OperationCanceledException) { return; }
        await Window.Calm();
        if (mine != asked) return;
        if (found.Missing.Count > 0) filled = default;
        if (found.Deals.Count > 0) { await Lay(mine, q, found.Deals, found.Missing); return; }
        Clear();
        body.Children.Add(Note(found.Missing.Contains(Store.Steam) && (found.Missing.Count == 3 || q.Tag is not null || q.Suited) ? L("Die Shops antworten gerade nicht.", "The stores are not answering right now.") : q.Filters ? L("Mit diesen Filtern gibt es nichts.", "Nothing matches these filters.") : L("Nichts gefunden.", "Nothing found.")));
        if (q.Filters) body.Children.Add(Kit.Button(L("Filter zurücksetzen", "Reset Filters"), null, Look.Soft, () => { query = new(query.Text); Rows(); Ask(query); }).Margin(48, 0));
    }
    private int laid;
    /// <summary>Null: Epic Games and GOG have not answered yet.</summary>
    private async Task Lay(int mine, ShopQuery q, List<Deal> deals, List<Store>? missing)
    {
        var now = ++laid;
        Clear();
        var says = q.Suited ? L("Nur von Steam, und nur Spiele, zu denen Steam etwas sagt.", "From Steam only, and only games Steam says something about.")
            : q.Tag is not null ? L("Nur von Steam: Die anderen Shops verraten nicht, was für ein Spiel es ist.", "From Steam only: the other stores don’t say what kind of game it is.")
            : missing is null ? L("Epic Games und GOG antworten noch …", "Epic Games and GOG are still answering…")
            : L("Von Steam, Epic Games und GOG (über CheapShark). Preise mit ≈ sind aus Dollar umgerechnet und können abweichen.", "From Steam, Epic Games and GOG (through CheapShark). Prices marked ≈ are converted from dollars and may differ.");
        body.Children.Add(Kit.Col(4, q.Empty ? Kit.T(L("Gerade im Angebot", "On Sale Now"), 19, FontWeight.Bold) : null, Kit.T(says, 13.5, FontWeight.Medium, 0.6, true)).Margin(48, 0));
        var grid = new WrapPanel { Margin = new(48, 0, 28, 0) }; body.Children.Add(grid);
        foreach (var (d, n) in deals.Select((d, n) => (d, n)))
        {
            if (n >= 16 && n % 4 == 0) { await Task.Delay(20); await Window.Calm(); if (mine != asked || now != laid) return; }
            grid.Children.Add(Tiles.Priced(d).With(t => t.Margin = new(0, 0, 20, 26)));
        }
        if (missing?.Count > 0) body.Children.Add(Note(L("Keine Antwort von: ", "No answer from: ") + string.Join(", ", missing.Select(s => s.Title()))));
        Window.Settle(this);
    }
    private void Clear() { body.Children.Clear(); body.Opacity = 1; }

    /// <summary>Where games will stand in a moment, so that the page never lies empty while a store answers.</summary>
    private static Control Ghosts(bool shelves)
    {
        Border Card(double w, double h, double round = 12) => new() { Width = w, Height = h, CornerRadius = new(round), Background = Kit.White(0.08), HorizontalAlignment = HorizontalAlignment.Left };
        StackPanel Tile() => Kit.Col(8, Card(268, 268 * 215 / 460.0), Card(150, 12, 5), Card(90, 10, 4));
        Panel all;
        if (shelves)
        {
            all = Kit.Col(38);
            for (var n = 0; n < 2; n++) { var row = Kit.Row(18); for (var i = 0; i < 12; i++) row.Children.Add(Tile()); all.Children.Add(Kit.Col(16, Card(150, 18, 7), new Panel { ClipToBounds = true, Children = { new Canvas { Height = 170, Children = { row } } } })); }
        }
        else { all = new WrapPanel(); for (var i = 0; i < 12; i++) all.Children.Add(Tile().With(x => x.Margin = new(0, 0, 20, 26))); }
        all.Margin = new(48, 0, shelves ? 0 : 28, 0); all.IsHitTestVisible = false;
        Avalonia.Automation.AutomationProperties.SetName(all, L("Wird geladen …", "Loading…"));
        return all;
    }
    /// <summary>Words take the place of what was waited for.</summary>
    private void Tell(Control wait, string text) { var at = body.Children.IndexOf(wait); if (at >= 0) body.Children[at] = Note(text); else body.Children.Insert(0, Note(text)); }

    private async Task Yours(int mine, Control wait)
    {
        var q = query;
        if (Settings.Now.Taste.Empty)
        {
            Tell(wait, L("Sag Medium, was du gern spielst, dann stehen hier Spiele, die zu dir passen.", "Tell Medium what you like to play, and games that suit you will show up here."));
            body.Children.Add(Kit.Button(L("Fragen beantworten", "Answer the Questions"), null, Look.Soft, Window.Introduce).Margin(48, 0));
            await Alike(mine); return;
        }
        var kinds = await Picks.Kinds(); var picks = await Picks.ForYou();
        if (mine != asked) return;
        if (kinds is null || picks is null) { filled = default; Tell(wait, L("Steam antwortet gerade nicht. Schau später noch einmal vorbei.", "Steam is not answering right now. Try again later.")); return; }
        var rows = Picks.Rows([.. picks.Select(p => p.Item)], kinds, q, 10, L($"Für dich bis {Whole(10)}", $"For You up to {Whole(10)}"), i => Library.Now.Has(i.Id));
        foreach (var r in rows) if (!await Put(mine, () => new Shelf(r.Title, r.Items.Select(i => Tiles.Wide(i))), wait)) return;
        if (!q.Filters) { await Alike(mine); return; }
        if (rows.Count > 0) return;
        Tell(wait, L("Mit diesen Filtern gibt es nichts.", "Nothing matches these filters."));
        body.Children.Add(Kit.Button(L("Filter zurücksetzen", "Reset Filters"), null, Look.Soft, () => { query = new(); Rows(); Ask(query); }).Margin(48, 0));
    }

    private static Control Note(string text) => Kit.T(text, 15, FontWeight.Medium, 0.6, true).Margin(48, 0, 48, 0);

    /// <summary>When and for whom the shelves were filled: the page stays, prices and suggestions do not.</summary>
    private DateTime filled;
    private string filledFor = "";
    private static string Who() => $"{DateTime.Today:d} {System.Text.Json.JsonSerializer.Serialize(Settings.Now.Taste)} {Library.Now.Games.Count(g => g.SteamId is not null)}";
    private bool been;
    public override void Came() { if (been && (DateTime.UtcNow - filled > TimeSpan.FromMinutes(30) || filledFor != Who())) Fill(); been = true; }
    /// <summary>Adds something once nothing moves; false: another list is wanted by now.</summary>
    private async Task<bool> Put(int mine, Func<Control> what, Control? instead = null)
    {
        await Window.Calm();
        if (mine != asked) return false;
        if (instead is not null) body.Children.Remove(instead);
        body.Children.Add(IsVisible ? what().Appear() : what());
        Window.Settle(this);
        await Task.Delay(IsVisible ? 40 : 10);
        return mine == asked;
    }

    private async void Fill()
    {
        var mine = ++asked;
        try { await Fill(mine); }
        // Whatever goes wrong, the page never stays with the places of games that will not come.
        catch (Exception e)
        {
            Log.Write("shop", e.ToString()); Reports.Tell(e);
            if (mine != asked) return;
            filled = default; Clear(); body.Children.Add(Note(L("Die Shops antworten gerade nicht.", "The stores are not answering right now.")));
        }
    }
    private async Task Fill(int mine)
    {
        filled = DateTime.UtcNow; filledFor = Who();
        var wait = Ghosts(!Finds);
        // Another filter: the games from before stay, dimmed, until the new ones are here.
        if (Finds && body.Children.OfType<WrapPanel>().Any(g => g.IsHitTestVisible)) body.Opacity = 0.4;
        else { Clear(); body.Children.Add(wait); }
        if (Finds) { await Results(mine); return; }
        if (part == "foryou") { await Yours(mine, wait); return; }
        if (part == "discover")
        {
            var any = false;
            if (await Picks.ForYou() is { Count: > 4 } mineToo)
            {
                if (mine != asked) return;
                any = true;
                if (!await Put(mine, () => new Shelf(Settings.Now.Taste.Name is { Length: > 0 } who ? L($"Für dich, {who}", $"For You, {who}") : L("Für dich", "For You"), mineToo.Select(p => (Control)Kit.Col(2, Tiles.Wide(p.Item), Kit.T(p.Why, 12, FontWeight.Medium, 0.55).With(t => t.Width = 268)))), wait)) return;
            }
            if (mine != asked) return;
            (SteamShop.List, string)[] all = [(SteamShop.List.Top, L("Gerade beliebt", "Popular Now")), (SteamShop.List.Deals, L("Im Angebot", "On Sale")), (SteamShop.List.New, L("Neu erschienen", "New Releases")), (SteamShop.List.Soon, L("Erscheint bald", "Coming Soon"))];
            foreach (var (which, title) in all)
            {
                var found = await SteamShop.Of(which);
                if (mine != asked) return;
                if (found is null && !any) break;   // no answer: the other lists would only wait as long
                if (found is not { Length: > 0 }) continue;
                any = true;
                if (!await Put(mine, () => new Shelf(title, found.Take(24).Select(i => Tiles.Wide(i, which == SteamShop.List.Top ? 340 : 268))), wait)) return;
            }
            if (any)
            {
                await Alike(mine);
                if (mine == asked && Settings.Now.Taste.Empty) await Put(mine, () => Kit.Button(L("Sag Medium, was du gern spielst", "Tell Medium What You Like to Play"), "dice", Look.Soft, Window.Introduce).Margin(48));
                return;
            }
            filled = default;   // the next visit asks again
            Tell(wait, L("Steam antwortet gerade nicht. Schau später noch einmal vorbei.", "Steam is not answering right now. Try again later."));
            return;
        }
        var free = await Offers.Free();
        await Window.Calm();
        if (mine != asked) return;
        if (free.Missing.Count > 0 || free.Dollars) filled = default;
        body.Children.Clear();
        foreach (var s in new[] { Store.Epic, Store.Steam, Store.Gog })
        {
            var some = free.Now.Where(o => o.Store == s).Take(30).ToList();
            if (some.Count > 0) body.Children.Add(new Shelf(s.Title(), some.Select(Gift)).Appear());
        }
        if (body.Children.Count == 0) body.Children.Add(Note(free.Missing.Count == 3 ? L("Keiner der Shops antwortet gerade.", "None of the stores is answering right now.") : L("Gerade verschenkt niemand etwas.", "Nobody is giving anything away right now.")));
        else if (free.Missing.Count > 0) body.Children.Add(Note(L("Keine Antwort von: ", "No answer from: ") + string.Join(", ", free.Missing.Select(s => s.Title()))));
        if (free.Now.Any(o => o.Store != Store.Steam)) body.Children.Add(Note(L("Angebote von Epic Games und GOG: CheapShark", "Epic Games and GOG offers: CheapShark")));
    }

    /// <summary>What the user plays most says what they like; only Steam's public tags are used.</summary>
    private async Task Alike(int mine)
    {
        foreach (var g in Library.Now.Games.Where(g => g.SteamId is not null && g.Minutes > 0).OrderByDescending(g => g.Minutes).Take(3).ToList())
        {
            if (await SteamShop.One(g.SteamId!.Value) is not [{ Tags.Length: > 1 } me] || await SteamShop.Tagged([.. me.Tags.Take(2)]) is not { } like) continue;
            if (mine != asked) return;
            var fresh = like.Where(i => !Library.Now.Has(i.Id) && i.Id != g.SteamId).Take(16).ToList();
            if (fresh.Count > 4 && !await Put(mine, () => new Shelf(L($"Weil du {g.Name} spielst", $"Because you play {g.Name}"), fresh.Select(i => Tiles.Wide(i))))) return;
        }
    }

    public static Tap Gift(Offer o)
    {
        const double width = 268;
        var when = o.Ends is { } to ? L($"Bis {Day(to)}", $"Until {Day(to)}") : L("Kostenlos", "Free");
        var line = Kit.Row(8, Kit.T(when, 12.5, FontWeight.SemiBold, 0.75), o.Before is null ? null : Tiles.Old(o.Before));
        var body = Kit.Col(5, Kit.Art(o.Wide ?? o.Tall, width, width * 9 / 16, 12), Kit.T(o.Name, 13.5, FontWeight.SemiBold).With(t => t.Width = width), line);
        return new Tap(body, Look.Picture, () => Opener.Open(o.Link));
    }
}

public sealed class WishPage : Page
{
    private readonly WrapPanel grid = new();
    private readonly Nothing none = new("heart");
    private readonly StackPanel note = Kit.Row(12).With(r => r.IsVisible = false);
    private int asked;
    private static int[]? steam;
    private static long heard = -60_001;
    /// <summary>Another account, or none.</summary>
    public static void Forget() { steam = null; heard = -60_001; }
    public override string Tab => "wishes";
    public WishPage()
    {
        Children.Add(new Scroller(Kit.Col(18, Head(), note, none, grid.Margin(0, 4, -20, 0)).With(c => c.Margin = new(48, 84, 48, 60))));
        Fill();
    }
    public override Page Fresh() => new WishPage();
    private static Control Head()
    {
        var tells = Kit.Row(8, Kit.T(L("Bei Angeboten Bescheid sagen", "Tell Me About Sales"), 14, FontWeight.Medium, 0.8).With(t => t.VerticalAlignment = VerticalAlignment.Center), Kit.Switch(Settings.Now.TellSales, on => { Settings.Now.TellSales = on; Settings.Save(false); }));
        tells.HorizontalAlignment = HorizontalAlignment.Right; tells.VerticalAlignment = VerticalAlignment.Center;
        return new Panel { Children = { Kit.Title(L("Wunschliste", "Wishlist")), tells } };
    }
    /// <summary>Why the wishes from Steam are missing.</summary>
    private void Say(bool answered)
    {
        note.Children.Clear(); note.IsVisible = !answered || !SteamAccount.SignedIn;
        if (!note.IsVisible) return;
        note.Children.Add(Kit.T(SteamAccount.SignedIn ? L("Deine Wunschliste von Steam ist gerade nicht erreichbar.", "Your Steam wishlist can’t be reached right now.")
            : L("Verbinde dich mit Steam, dann steht deine Wunschliste von dort auch hier.", "Connect to Steam to see your wishlist from there here too."), 14, FontWeight.Medium, 0.68, true).With(t => t.VerticalAlignment = VerticalAlignment.Center));
        note.Children.Add(SteamAccount.SignedIn ? Kit.Button(L("Neu versuchen", "Try Again"), null, Look.Soft, () => { heard = -60_001; Fill(); }, 13) : Kit.Button(L("Verbinden", "Connect"), null, Look.Soft, () => Window.Show(new SteamSignIn()), 13));
    }
    private bool been;
    public override void Came() { Library.Now.Changed += Fill; if (been) Fill(); been = true; }
    public override void Left() => Library.Now.Changed -= Fill;
    private async void Fill()
    {
        var mine = ++asked;
        if (grid.Children.Count == 0 && !none.Empty) none.Say(L("Wird geladen …", "Loading…"), false);
        // Steam's list does not change by the minute, and one answer that failed must not empty the page.
        if (Environment.TickCount64 - heard > 60_000 || steam is null)
            if (await SteamAccount.Wishes() is { } now) { steam = now; heard = Environment.TickCount64; }
        if (!SteamAccount.SignedIn) steam = null;
        if (mine != asked) return;
        Say(steam is not null);
        var ids = Library.Now.Mine.Wishes.Concat(steam ?? []).Distinct().Where(i => !Library.Now.Has(i)).Take(200).ToArray();
        ShopItem[]? items = ids.Length == 0 ? steam is null && SteamAccount.SignedIn ? null : [] : await SteamShop.Items(ids);
        await Window.Calm();
        if (mine != asked) return;
        if (items is null && grid.Children.Count > 0) return;
        none.IsVisible = items is not { Length: > 0 };
        none.Say(items is null ? L("Steam antwortet gerade nicht.", "Steam is not answering right now.") : L("Noch leer. Das Herz auf der Seite eines Spiels aus dem Shop setzt es auf diese Liste.", "Still empty. The heart on a shop game’s page puts it on this list."), items is { Length: 0 });
        // What is on sale comes first.
        var all = (items ?? []).OrderByDescending(i => i.Price?.Discount > 0).ToList();
        var says = string.Join("|", all.Select(i => $"{i.Id} {i.PriceText} {i.Price?.Discount} {i.Name}"));
        if (says == shown && (all.Count == 0 || grid.Children.Count > 0)) return;   // the same as before: nothing to build
        shown = "";   // only a list that stands complete is kept: a second look in the middle of it would find half of it
        if (grid.Children.Count == 0 && IsVisible) grid.Appear();
        grid.Children.Clear();
        foreach (var (i, n) in all.Select((i, n) => (i, n)))
        {
            // First what can be seen, then a few at a time.
            if (n >= 16 && n % 4 == 0) { await Task.Delay(20); await Window.Calm(); if (mine != asked) return; }
            grid.Children.Add(Tiles.Wide(i).With(t => t.Margin = new(0, 0, 20, 26)));
        }
        shown = says;
        Window.Settle(this);
    }
    private string shown = "";
}

public sealed class SearchPage : Page
{
    private readonly TextBox field = Kit.Field(L("Spiele suchen", "Search for games"), 24);
    private readonly StackPanel found = Kit.Col(26);
    private CancellationTokenSource? stop;
    private static string last = "";
    public SearchPage()
    {

        var glass = new Icon("magnifyingglass", 24) { Margin = new(20, 0, 14, 0) };
        var row = new DockPanel { Children = { glass, field } };
        var box = new Border { CornerRadius = new(18), Height = 62, Background = Kit.White(0.1), Child = row };
        // No outline: the field lights up.
        field.GotFocus += (_, _) => box.Background = Kit.White(0.17); field.LostFocus += (_, _) => box.Background = Kit.White(0.1);
        var tap = new Tap(box, Look.Picture, () => field.Focus()) { Steers = _ => false };
        field.TextChanged += (_, _) => Find(field.Text ?? "");
        Children.Add(new Scroller(Kit.Col(28, tap.Margin(48, 0, 48, 0), found).With(c => c.Margin = new(0, 92, 0, 60))));
        field.Text = last;
    }
    public override void Came() => Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (!Window.PadUsed && Last is null) { field.Focus(); field.SelectAll(); } });
    public override Page Fresh() => new SearchPage();
    public override Tap? FirstTap => null;

    private async void Find(string text)
    {
        last = text = text.Trim();
        stop?.Cancel();
        var now = (stop = new()).Token;
        found.Children.Clear();
        if (text.Length == 0) return;
        var own = SearchName.Find(text, Library.Now.Games).Take(20).ToList();
        if (own.Count > 0) found.Children.Add(new Shelf(L("Deine Spiele", "Your Games"), own.Select(g => Tiles.Cover(g))));
        try
        {
            await Task.Delay(320, now);   // the user is still typing
            var shop = await SteamShop.Search(text, now);
            if (now.IsCancellationRequested) return;
            var fresh = shop?.Where(i => own.All(g => g.SteamId != i.Id)).ToList();
            if (fresh is { Count: > 0 })
            {
                var grid = new WrapPanel { Margin = new(48, 12, 28, 0) };
                foreach (var i in fresh) grid.Children.Add(Tiles.Wide(i).With(t => t.Margin = new(0, 0, 20, 26)));
                found.Children.Add(Kit.Col(0, Kit.T(L("Im Steam-Shop", "In the Steam Store"), 19, FontWeight.Bold).Margin(48), grid));
            }
            else if (own.Count == 0) found.Children.Add(Kit.T(shop is null ? L("Steam antwortet gerade nicht.", "Steam is not answering right now.") : L($"Nichts gefunden für „{text}“.", $"Nothing found for “{text}”."), 15, FontWeight.Medium, 0.6).Margin(48));
        }
        catch (OperationCanceledException) { }
    }
}
