using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>What Steam shows everybody, and what the four stores give away. Buying happens on the store's own page.</summary>
public sealed class ShopPage : Page
{
    private static string part = "discover";
    private readonly StackPanel body = Kit.Col(30);
    private readonly Scroller list;
    private int asked;
    public override string Tab => "shop";
    public ShopPage()
    {
        var head = Kit.Col(18, Kit.Title("Shop"), Kit.Choice<string>([("discover", L("Entdecken", "Discover")), ("free", L("Gerade kostenlos", "Currently Free"))], part, p => { part = p; list!.Jump(0); Fill(); body.Appear(); }));
        head.Margin = new(48, 84, 48, 26);
        body.Margin = new(0, 0, 0, 60);
        list = new Scroller(Kit.Col(0, head, body));
        Children.Add(list);
        Fill();
    }
    public override Page Fresh() => new ShopPage();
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
        filled = DateTime.UtcNow; filledFor = Who();
        body.Children.Clear();
        var wait = Note(L("Wird geladen …", "Loading…"));
        body.Children.Add(wait);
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
            ((TextBlock)wait).Text = L("Steam antwortet gerade nicht. Schau später noch einmal vorbei.", "Steam is not answering right now. Try again later.");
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
        var plain = Plain(text);
        var own = Library.Now.Games.Where(g => Plain(g.Name).Contains(plain) && plain != "").OrderByDescending(g => Plain(g.Name).StartsWith(plain)).ThenByDescending(g => g.LastPlayed ?? DateTime.MinValue).Take(20).ToList();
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
