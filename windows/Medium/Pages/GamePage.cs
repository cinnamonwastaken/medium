using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using Avalonia.Media.Imaging;
using static Medium.Text;

namespace Medium;

/// <summary>One game: its case and disc, one white button, and what is worth knowing.</summary>
public sealed class GamePage : Page
{
    private Game game;
    public CaseView? Case { get; }
    private readonly StackPanel body = Kit.Col(38);
    /// <summary>In a narrow window the last ones go on in a second line instead of running out of it.</summary>
    private readonly WrapPanel buttons = new() { ItemSpacing = 11, LineSpacing = 10 };
    private readonly TextBlock line = Kit.T("", 14, FontWeight.Medium, 0.78);
    private readonly TextBlock name;
    private readonly Image logo = new() { MaxHeight = 118, MaxWidth = 420, Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Left, IsVisible = false };
    private ShopItem? item;
    private Tap? white;
    private bool beat;
    public override Game Subject => game;
    public override double SceneStrength => 0.6;
    public override Tap? FirstTap => white;
    public override Game? Pointed => KeyCursor.Current?.Game ?? game;

    public GamePage(Game g, Handover? from)
    {
        game = g;
        Case = new CaseView(g, CaseHeight, from) { VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Left };
        name = Kit.Title(g.Name, 40).With(t => { t.TextWrapping = TextWrapping.Wrap; t.MaxLines = 3; });
        RenderOptions.SetBitmapInterpolationMode(logo, BitmapInterpolationMode.HighQuality);
        var words = Kit.Col(14, new Panel { Children = { name, logo }, MinHeight = 60 }, line, buttons.Margin(0, 6));
        words.VerticalAlignment = VerticalAlignment.Bottom; words.Margin = new(WordsAt, 0, 0, 14);
        var head = new Panel { Height = CaseHeight, Children = { words, Case }, ClipToBounds = false };
        var col = Kit.Col(66, head, body);
        col.MaxWidth = Widest; col.Margin = new(Side, 104, Side, 70);
        Children.Add(new Scroller(col));
        Paint();
        _ = Load();
    }
    /// <summary>Where the name and the buttons begin. Every game has a disc, also one without pictures: it lies beside the case and swings out
    /// further on its way (`Sheet.Reaches`), and nothing of it may ever cover a letter.</summary>
    internal const double CaseHeight = 316, WordsAt = 342;
    private const double Widest = 1060, Side = 56;
    protected override Size MeasureOverride(Size size)
    {
        if (!double.IsInfinity(size.Width))
        {
            var room = Math.Min(Widest, size.Width - 2 * Side) - WordsAt;
            buttons.ItemSpacing = room < 520 ? 6 : 11;
            var fits = TitleSize(game.Name, room - 2, Settings.Now.TextSize, (s, at) => { using var l = new Avalonia.Media.TextFormatting.TextLayout(s, new Typeface(name.FontFamily, FontStyle.Normal, name.FontWeight), at, null); return l.WidthIncludingTrailingWhitespace; });
            if (Math.Abs(name.FontSize - fits) > 0.1) name.FontSize = fits;
        }
        return base.MeasureOverride(size);
    }
    /// <summary>The largest letters with which a name stands in three lines and no word breaks in two. `wide`: how wide words are at a size.</summary>
    internal static double TitleSize(string name, double room, double scale, Func<string, double, double> wide)
    {
        var size = (name.Length > 30 ? 30 : 40) * scale;
        while (size > 18 && !Fits()) size = Math.Max(18, size * 0.94);
        return size;
        bool Fits()
        {
            var lines = 1; var line = "";
            foreach (var word in name.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            {
                if (wide(word, size) > room) return false;
                var longer = line == "" ? word : line + " " + word;
                if (wide(longer, size) <= room) line = longer; else { lines++; line = word; }
            }
            return lines <= 3;
        }
    }
    public override Page Fresh() => new GamePage(game, null);
    private bool here, been;
    public override void Came()
    {
        Library.Now.Changed += Refresh; Launcher.Now.Changed += Paint; Launcher.Now.Seen += Paint; here = true;
        if (been) Refresh();   // it may have been installed or played while another page was in front
        been = true;
        if (Settings.Now.SteamHead != SteamHead.Never && game is { Store: Store.Steam, Installed: true }) _ = Warm();
        // Somebody who stays for a moment will probably play.
        async Task Warm() { await Task.Delay(900); if (here) Boost.WarmSteam(); }
    }
    public override void Left() { here = false; Library.Now.Changed -= Refresh; Launcher.Now.Changed -= Paint; Launcher.Now.Seen -= Paint; }
    public override void WindowActive(bool yes) { if (Case is null) return; Case.WindowActive = yes; if (yes) { Case.Show(game); Case.Wake(); } }
    private void Refresh() { var before = game.SteamId; game = Library.Now[game.Id] ?? (game.SteamId is { } id ? Library.Now.Steam(id) : null) ?? game; Case?.Show(game); Paint(); if (offer is not null) Offer(); if (before is null && game.SteamId is not null) { body.Children.Clear(); _ = Load(); } }

    private void Paint()
    {
        var lib = Library.Now;
        var chosen = KeyCursor.Current is { } now ? buttons.Children.OfType<Tap>().ToList().IndexOf(now) : -1;
        var stood = white?.Content as Wording;
        buttons.Children.Clear();
        if (chosen >= 0) Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (KeyCursor.Active && KeyCursor.Current is null && buttons.Children.OfType<Tap>().ElementAtOrDefault(chosen) is { } same) KeyCursor.Choose(same, false); }, Avalonia.Threading.DispatcherPriority.Loaded);
        if (game.Owned)
        {
            white = HomePage.PlayButton(game, 15);
            buttons.Children.Add(white);
            buttons.Children.Add(Kit.IconButton(lib.IsFavorite(game) ? "heart.fill" : "heart", lib.IsFavorite(game) ? L("Kein Favorit mehr", "Remove from Favorites") : L("Zu Favoriten hinzufügen", "Add to Favorites"), () => { beat = !lib.IsFavorite(game); lib.Favorite(game); }));
            Beat();
            buttons.Children.Add(StageChoice.Button(game));
        }
        else if (game.SteamId is { } id)
        {
            var price = item?.PriceText ?? "";
            white = item is { Free: true, Price: null } ? Kit.Worded(L("Kostenlos spielen", "Play for Free"), "tray.and.arrow.down", Look.White, () => Launcher.Install(game), 15)
                : Kit.Worded(price == "" || item!.Soon ? L("Bei Steam ansehen", "View on Steam") : L("Kaufen", "Buy") + " · " + price, "bag", Look.White, () => ShopWindow.Open(game), 15);
            buttons.Children.Add(white);
            if (item is { Demos: [var demo, ..] }) buttons.Children.Add(Kit.Button(L("Demo ausprobieren", "Try the Demo"), "play.fill", Look.Soft, () => Launcher.Install(new Game { Id = $"steam:{demo}", Name = game.Name, Store = Store.Steam, SteamId = demo }), 14).With(t => t.Height = 38));
            if (item?.Price is { Discount: > 0 } p) buttons.Children.Add(Kit.Row(7, Tiles.Percent(p.Discount), p.Before is null ? null : Tiles.Old(p.Before)).Margin(2, 0, 4, 0));
            buttons.Children.Add(Kit.IconButton(lib.IsWished(id) ? "heart.fill" : "heart", lib.IsWished(id) ? L("Von der Wunschliste nehmen", "Remove from Wishlist") : L("Auf die Wunschliste", "Add to Wishlist"), () => { beat = !lib.IsWished(id); if (beat) Case?.Lift(); lib.Wish(id); Paint(); }));
            Beat();
        }
        (white?.Content as Wording)?.After(stood);   // the words turn over, the button does not jump
        // The heart is a new one each time: one that was just switched on springs back filled.
        void Beat() { if (beat && buttons.Children[^1] is Tap heart) { heart.Sign()?.Beat(); double t = 0; Clock.Run(dt => (t += dt) < 0.2 || (beat = false)); } }
        if (game.Owned) buttons.Children.Add(Kit.Button(L("Gestalten", "Customize"), "wand.and.stars", Look.Soft, Customize, 14).With(t => t.Height = 38));
        if (game.Owned || game.SteamId is not null) buttons.Children.Add(Kit.Button(L("Teilen", "Share"), "square.and.arrow.up", Look.Soft, Share, 14).With(t => t.Height = 38));
        if (game.SteamId is not null) buttons.Children.Add(Kit.IconButton("globe", L("Auf Steam", "On Steam"), OnSteam));
        if (game.Owned) buttons.Children.Add(Kit.IconButton("ellipsis", L("Mehr", "More"), More));
        var parts = new List<string>();
        if (game.Owned) parts.Add(HomePage.Subline(game));
        else if (item is not null) { if (item.Developer != "") parts.Add(item.Developer); if (item.Rating != "") parts.Add(item.Reviews > 0 ? L($"{item.Rating}, {item.Positive} % positiv", $"{item.Rating}, {item.Positive}% positive") : item.Rating); }
        if (game.Owned && game.Store != Store.Steam) parts.Add(game.Store.Title());
        line.Text = string.Join(" · ", parts);
    }

    private void OnSteam()
    {
        var id = game.SteamId;
        Window.Show(Dialog.Menu(L("Auf Steam", "On Steam"),
        [
            ("bag", L("Shop-Seite", "Store Page"), () => ShopWindow.Open(game)),
            ("person.2", L("Community-Hub", "Community Hub"), () => Opener.Open($"https://steamcommunity.com/app/{id}")),
            ("book", L("Anleitungen", "Guides"), () => Opener.Open($"https://steamcommunity.com/app/{id}/guides")),
            ("trophy", L("Erfolge", "Achievements"), () => Opener.Open($"https://steamcommunity.com/stats/{id}/achievements"))
        ]));
    }
    /// <summary>A game that runs or starts stays: its program would go on without it, and its time would be written for nobody.</summary>
    private bool Busy()
    {
        if (!Launcher.Now.Holds(game)) return false;
        Window.Say(L("Aus Medium entfernen", "Remove from Medium"), L($"„{game.Name}“ läuft gerade. Beende das Spiel, dann lässt es sich entfernen.", $"“{game.Name}” is running. Quit the game, then you can remove it."));
        return true;
    }
    /// <summary>Nobody has a picture of it, neither its store nor Steam.</summary>
    internal static bool Bare(Game g) => g is { Owned: true, SteamId: null, Cover: null, Poster: null, Wide: null };
    private Control? offer;
    private void Offer()
    {
        if (Bare(game) == offer is not null) return;
        if (offer is not null) { body.Children.Remove(offer); offer = null; return; }
        offer = Kit.Row(14, Kit.Row(9, new Icon("photo", 18), Kit.T(L("Dieses Spiel hat noch kein Titelbild.", "This game has no cover yet."), 15)).With(r => { r.Opacity = 0.7; r.VerticalAlignment = VerticalAlignment.Center; }),
            Kit.Button(L("Titelbild suchen", "Find a Cover"), null, Look.Soft, FindCover, 13.5));
        body.Children.Insert(0, offer);
    }
    private void FindCover() => Window.Show(new Designer(game, side: Designer.Side.Front, searches: true));
    /// <summary>Everything that changes how this game looks on the shelf.</summary>
    private void Customize()
    {
        var all = new List<(string, string, Action)>
        {
            ("magnifyingglass", L("Titelbild online suchen …", "Find a Cover Online…"), () => FindCover()),
            ("photo", L("Eigenes Titelbild …", "Custom Cover…"), () => Window.Show(new Designer(game, side: Designer.Side.Front))),
            ("sticker", L("Sticker aufkleben …", "Add Stickers…"), () => Window.Show(new Designer(game, side: Designer.Side.Stickers))),
            ("wand.and.stars", L("Hülle gestalten …", "Design Case…"), () => Window.Show(new Designer(game)))
        };
        Window.Show(Dialog.Menu(L("Gestalten", "Customize"), all));
    }
    /// <summary>For a friend: the game itself, or a case made for them.</summary>
    private void Share() => Window.Show(Dialog.Menu(L("Teilen", "Share"),
    [
        ("person.2", L("Spiel empfehlen …", "Recommend Game…"), () => Window.Show(new SendDialog(new(ParcelKind.Game) { Games = [Parcel.Of(game)] }))),
        ("sparkles", L("Hülle verschenken …", "Gift a Case…"), () => Window.Show(new Designer(game, true)))
    ]));
    private void More()
    {
        var all = new List<(string, string, Action)>();
        if (Directory.Exists(game.Folder)) all.Add(("folder", L("Ordner öffnen", "Open Folder"), () => Opener.Folder(game.Folder!)));
        if (game.Store == Store.Hoyo && StoreScan.HoyoPlay is { } hoyo) all.Add(("arrow.clockwise", L("In HoYoPlay öffnen", "Open in HoYoPlay"), () => { try { using var _ = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(hoyo, "--game=" + game.Id["hoyo:".Length..]) { UseShellExecute = true }); } catch (System.ComponentModel.Win32Exception e) { Log.Write("open", e.Message); } }));
        if (Launcher.ByFile(game)) all.Add(Library.Now.IsRaised(game) ? ("lock.fill", L("Ohne Administratorrechte starten", "Start Without Administrator Rights"), () => Library.Now.Raise(game, false))
            : ("key", L("Immer als Administrator starten", "Always Start as Administrator"), () => Library.Now.Raise(game, true)));
        all.Add(("square.stack.3d.up", L("Sammlungen …", "Collections…"), () => Window.Show(new Shelving(game))));
        if (game is { Store: Store.Steam, Installed: true }) all.Add(("checkmark.shield", L("Dateien prüfen", "Verify Files"), () => Opener.Open($"steam://validate/{game.SteamId}")));
        all.Add(("flag", L("Problem melden …", "Report a Problem…"), () => Window.Show(new ProblemDialog(game))));
        if (game.Store == Store.Own) all.Add(("trash", L("Aus Medium entfernen", "Remove from Medium"), () => { if (!Busy()) Window.Show(new Dialog(L("Aus Medium entfernen?", "Remove from Medium?"), Kit.T(L("Das Programm selbst bleibt auf deinem PC.", "The program itself stays on your PC."), 14, FontWeight.Normal, 0.85, true), (L("Entfernen", "Remove"), () => { if (Busy()) return; Library.Now.Remove(game); Window.GoBack(); }), (L("Abbrechen", "Cancel"), null))); }));
        else
        {
            all.Add(("xmark.circle", L("In Medium ausblenden", "Hide in Medium"), () => { Library.Now.Hide(game); Window.GoBack(); }));
            // Steam asks again itself.
            if (game is { Store: Store.Steam, Installed: true }) all.Add(("trash", L("Deinstallieren …", "Uninstall…"), () => Launcher.Uninstall(game)));
        }
        Window.Show(Dialog.Menu(game.Name, all));
    }

    // MARK: Below the header

    private static Control Part(string title, Control inside) => Kit.Col(14, Kit.T(title, 19, FontWeight.Bold), inside);

    private async Task Load()
    {
        if (game.SteamId is not { } id) { Offer(); body.Children.Add(Facts()); return; }
        _ = Logo(id);
        var about = SteamShop.About(id); var news = SteamShop.News(id); var trophies = SteamShop.Achievements(id);
        // Everything that arrives waits until the page stands.
        var one = await SteamShop.One(id); await Window.Calm();
        if (one is [var found]) { item = found; FactStore.Now.Keep([found], DateTime.Now); Paint(); }
        var found_ = item;
        var a = await about; await Window.Calm();
        var words = a?.About is { Length: > 0 } s ? s : item?.Summary ?? "";
        var top = new Grid { ColumnDefinitions = new("*,48,270") };
        var text = words == "" ? new Panel() : (Control)Kit.T(words, 15.5, FontWeight.Normal, 0.9, true).With(t => t.VerticalAlignment = VerticalAlignment.Top);
        var facts = Facts(a); Grid.SetColumn(facts, 2);
        top.Children.Add(text); top.Children.Add(facts);
        body.Children.Add(top.Appear());
        if (found_ is not null) Extras(found_);
        if (!game.Owned && item?.Price is { } price) _ = Worth(id, price);
        if (a?.Shots is { Length: > 0 } shots)
        {
            var some = shots.Take(14).ToArray();
            body.Children.Add(new Shelf(L("Bilder", "Pictures"), some.Select((x, i) => (Control)new Tap(Kit.Art(x.Small, 260, 146, 12), Look.Picture, () => Window.Show(new Gallery(some, i)))), 14, null, 0));
        }
        await Task.Delay(30);   // a part per picture, not all in one
        if (a?.Workshop == true && SteamAccount.User is not null) _ = Players(id, body.Children.Count);
        if (await trophies is { Length: > 0 } list) { await Window.Calm(); body.Children.Add(Trophies(list, id)); await Task.Delay(30); }
        if (await news is { Length: > 0 } posts)
        {
            await Window.Calm();
            var col = Kit.Col(4); col.Margin = new(-16, 0, -16, 0);
            foreach (var n in posts.Take(4))
            {
                var row = Kit.Col(4, Kit.Row(10, Kit.T(n.Title, 15, FontWeight.SemiBold).With(t => t.MaxWidth = 720), n.Patch ? Kit.T(L("Update", "Update"), 12, FontWeight.Bold, 0.55) : null), Kit.T(n.Text.Length > 220 ? n.Text[..220] + "…" : n.Text, 13, FontWeight.Normal, 0.68, true, 2), Kit.T(Day(n.Date), 12, FontWeight.Medium, 0.5));
                col.Children.Add(new Tap(row, Look.Bare, () => Opener.Open(n.Link)) { Corner = 14, Inset = new(16, 12) });
            }
            body.Children.Add(Part(L("Neuigkeiten", "News"), col));
        }
    }
    /// <summary>Refund, comfort, language, add-ons and the series. The slow ones keep their place and fill it when Steam answers.</summary>
    private void Extras(ShopItem found)
    {
        if (RefundClock.Now.For(game, found, DateTime.Now) is { } clock) body.Children.Add(RefundLine.For(game, clock));
        if (Suits.Part(found) is { } suits) body.Children.Add(suits);
        var addons = new Panel { IsVisible = false }; var series = new Panel { IsVisible = false };
        body.Children.Add(addons); body.Children.Add(series);
        _ = More(found, addons); _ = Parts(found, series);
    }
    private async Task More(ShopItem found, Panel into)
    {
        if (game.Store != Store.Steam || found.Type != 0 || await SteamShop.About(found.Id) is not { Dlc: { Length: > 0 } ids }) return;
        if (await SteamShop.Items([.. ids.Take(100)]) is not { } items || AddOns.Order(items) is not { Count: > 0 } all) return;
        await Window.Calm(); into.Children.Add(AddOns.Part(all).Appear()); into.IsVisible = true;
    }
    private async Task Parts(ShopItem found, Panel into)
    {
        if (await Series.Find(found, id => Library.Now.Steam(id) is { Owned: true }) is not { Count: > 1 } list) return;
        await Window.Calm(); into.Children.Add(SeriesPart.Of(list, found.Id).Appear()); into.IsVisible = true;
    }
    /// <summary>A look into the game's Workshop; it comes when Steam answers and holds nothing else up.</summary>
    private async Task Players(int id, int at)
    {
        var page = await Workshop.Page(id, Workshop.Order.Popular, "", 1); await Window.Calm();
        if (page is { Items.Count: 0 } || SteamAccount.User is null) return;
        Control inside = page is { } p
            ? new Shelf("Workshop", [.. p.Items.Take(8).Select(i => (Control)WorkshopDialog.Tile(i, 230, false, () => Window.Show(new WorkshopDialog(game, i)))),
                new Tap(Kit.T(L("Alle anzeigen", "Show All"), 14.5, FontWeight.SemiBold).With(t => { t.HorizontalAlignment = HorizontalAlignment.Center; t.VerticalAlignment = VerticalAlignment.Center; }), Look.Soft, () => Window.Show(new WorkshopDialog(game))) { Width = 150, Height = 144, Corner = 12, VerticalAlignment = VerticalAlignment.Top }], 14, null, 0)
            : Part("Workshop", Kit.Col(12, Kit.T(L("Steam gibt den Workshop gerade nicht heraus.", "Steam does not hand out the Workshop right now."), 14, FontWeight.Normal, 0.62),
                Kit.Button(L("Auf Steam ansehen", "View on Steam"), null, Look.Soft, () => Opener.Open($"https://steamcommunity.com/app/{id}/workshop/"), 13.5).With(b => { b.Height = 38; b.HorizontalAlignment = HorizontalAlignment.Left; })));
        body.Children.Insert(Math.Min(at, body.Children.Count), inside.Appear());
    }
    /// <summary>Is this price a good one? Today's against the lowest ever.</summary>
    private async Task Worth(int id, Price price)
    {
        var at = body.Children.Count;
        if (await LowestPrice.Of(id) is not { } low || !this.IsAttachedToVisualTree()) return;
        var now = 1 - price.Discount / 100.0;
        var title = low.Say(now) switch
        {
            LowestPrice.Verdict.Best => L("So günstig wie nie oder fast nie", "At or Near Its Lowest Price"), LowestPrice.Verdict.Good => L("Guter Preis, war aber schon günstiger", "Good Price, but It Has Been Lower"),
            LowestPrice.Verdict.Wait => L("Warten lohnt sich, es war schon deutlich günstiger", "Worth Waiting, It Has Been Much Cheaper"), _ => L("Kaum je im Angebot", "Hardly Ever on Sale")
        };
        const double wide = 420;
        var bar = new Panel { Width = wide, Height = 18, HorizontalAlignment = HorizontalAlignment.Left };
        void Bar(double part, double alpha) => bar.Children.Add(new Border { Width = Math.Max(8, wide * part), Height = 8, CornerRadius = new(4), Background = Kit.White(alpha), HorizontalAlignment = HorizontalAlignment.Left });
        void Dot(double part, double size, IBrush ink) => bar.Children.Add(new Border { Width = size, Height = size, CornerRadius = new(size / 2), Background = ink, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(Math.Clamp(wide * part - size / 2, 0, wide - size), 0, 0, 0) });
        Bar(1, 0.14); Bar(now, 0.4); Dot(now, 18, Brushes.White); Dot(low.Share, 12, new SolidColorBrush(Color.FromRgb(104, 214, 122)));
        await Rates.Refresh(); var dollars = PriceRegion.Money(low.Dollars); var month = low.Date.ToString("MMMM yyyy", Culture);
        var part_ = Kit.Col(12, bar, Kit.T(L($"Heute {price.Text}. Bestpreis {dollars} im {month}, alle Shops zusammen. Quelle: CheapShark", $"Today {price.Text}. Lowest {dollars} in {month}, across all stores. Source: CheapShark"), 13.5, FontWeight.Normal, 0.7, true),
            low.Offer is { } link ? Kit.Button(L("Günstigstes Angebot auf CheapShark", "Cheapest Offer on CheapShark"), "globe", Look.Soft, () => Opener.Open(link), 13) : null);
        body.Children.Insert(Math.Min(at, body.Children.Count), Part(title, part_).Appear());
    }
    private async Task Logo(int id)
    {
        if (await Pictures.Load($"logo {id}", () => Task.FromResult(new[] { SteamArt.Logo(id) }), 840) is not { } b || game.Cover is not null) return;
        logo.Source = b; logo.IsVisible = true;
        Clock.Glide(0.25, t => { logo.Opacity = t; name.Opacity = 1 - t; });
    }

    private Control Facts(Details? a = null)
    {
        var col = Kit.Col(11);
        void Add(string what, string? is_)
        {
            if (string.IsNullOrEmpty(is_)) return;
            var g = new Grid { ColumnDefinitions = new("Auto,16,*") };
            var v = Kit.T(is_, 13.5, FontWeight.SemiBold).With(t => { t.TextAlignment = TextAlignment.Right; t.HorizontalAlignment = HorizontalAlignment.Right; }); Grid.SetColumn(v, 2);
            ToolTip.SetTip(v, is_);
            g.Children.Add(Kit.T(what, 13.5, FontWeight.Medium, 0.58)); g.Children.Add(v);
            col.Children.Add(g);
        }
        if (item is { Reviews: > 0 }) Add(L("Bewertung", "Rating"), L($"{item.Positive} %", $"{item.Positive}%"));
        Add(L("Von", "By"), a?.Developers.FirstOrDefault() ?? item?.Developer);
        Add(L("Erschienen", "Released"), a?.Released);
        Add(L("Genre", "Genre"), a is null ? null : string.Join(", ", a.Genres.Take(2)));
        if (game.Owned) { if (game.Minutes > 0) Add(L("Spielzeit", "Playtime"), Played(game.Minutes).Replace(L(" gespielt", " played"), "")); if (game.Size > 0) Add(L("Größe", "Size"), Size(game.Size)); Add(L("Shop", "Store"), game.Store.Title()); }
        col.MaxWidth = 420; if (a is null && item is null) col.HorizontalAlignment = HorizontalAlignment.Left; col.MinWidth = 270;
        return col;
    }

    private static Control Trophies(Achievement[] all, int id)
    {
        var mine = all.Count(a => a.Unlocked);
        var grid = new WrapPanel { Margin = new(0, 0, -16, 0) };
        foreach (var a in all.Take(6))
        {
            var words = Kit.Col(2, Kit.T(a.Name, 13.5, FontWeight.SemiBold), Kit.T(a.Unlocked && a.When is { } w ? Day(w) : a.Detail != "" ? a.Detail : L($"{a.Share.ToString("0.#", Culture)} % haben ihn", $"{a.Share.ToString("0.#", Culture)}% have it"), 12, FontWeight.Normal, 0.6));
            words.VerticalAlignment = VerticalAlignment.Center; words.Width = 250;
            grid.Children.Add(Kit.Row(13, Kit.Art(a.Icon, 46, 46, 9).With(b => b.Opacity = mine > 0 && !a.Unlocked ? 0.5 : 1), words).Margin(0, 0, 16, 14));
        }
        Control inside = grid;
        if (mine > 0)
        {
            var bar = new Border { Height = 5, CornerRadius = new(3), Background = Kit.White(0.15), Child = new Border { Background = Brushes.White, CornerRadius = new(3), Width = 420.0 * mine / all.Length, HorizontalAlignment = HorizontalAlignment.Left }, Width = 420, HorizontalAlignment = HorizontalAlignment.Left };
            inside = Kit.Col(16, bar, grid);
        }
        return Part(mine > 0 ? L($"Erfolge, {mine} von {all.Length}", $"Achievements, {mine} of {all.Length}") : all.Length == 1 ? L("1 Erfolg", "1 Achievement") : L($"{all.Length} Erfolge", $"{all.Length} Achievements"), inside);
    }
}
