using Avalonia;
using System.Reflection;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using static Medium.Text;

namespace Medium;

/// <summary>One topic at a time, with a list on the left.</summary>
public sealed class SettingsPage : Page
{
    public string Topic { get; private set; }
    private readonly StackPanel topics = Kit.Col(3), body = Kit.Col(20);
    private readonly TextBlock hint = Kit.T("", 13.5, FontWeight.Medium, 0.72);
    private readonly Scroller list;
    private readonly TextBox seek = Kit.Field(L("Suchen", "Search"), 14);
    private static Settings S => Settings.Now;
    public SettingsPage(string topic = "look")
    {
        Topic = topic;
        body.MaxWidth = 680; body.HorizontalAlignment = HorizontalAlignment.Stretch;
        var g = new Grid { ColumnDefinitions = new("210,40,*"), MaxWidth = 930 };
        topics.VerticalAlignment = VerticalAlignment.Top;
        var right = list = new Scroller(body.With(b => b.Margin = new(0, 88, 14, 24))) { FootFades = true };
        // What the row under the mouse or the keys means: one line for all of them.
        hint.Height = 44; hint.Padding = new(Panels.Gap + Panels.Inset, 12, 0, 0);
        var half = new Grid { RowDefinitions = new("*,Auto"), Children = { right, hint } }; Grid.SetRow(hint, 1); Grid.SetColumn(half, 2);
        var glass = new Icon("magnifyingglass", 15) { Margin = new(13, 0, 9, 0), Opacity = 0.75 };
        var box = new Border { CornerRadius = new(10), Height = 36, Background = Kit.White(0.08), Child = new DockPanel { Children = { glass, seek } } };
        seek.Padding = new(0); seek.MinHeight = 0; seek.VerticalAlignment = VerticalAlignment.Center;
        seek.GotFocus += (_, _) => box.Background = Kit.White(0.15); seek.LostFocus += (_, _) => box.Background = Kit.White(0.08);
        var tap = new Tap(box, Look.Bare, () => seek.Focus()) { Corner = 10 };
        seek.TextChanged += (_, _) => Find();
        g.Children.Add(Kit.Col(16, tap, topics).With(c => { c.VerticalAlignment = VerticalAlignment.Top; c.Margin = new(0, 88, 0, 0); })); g.Children.Add(half);
        Children.Add(g.With(x => x.Margin = new(48, 0)));
        Fill();
    }
    public override Page Fresh() => new SettingsPage(Topic);
    /// <summary>Pages inside another topic, one step further. "speed" was a topic of its own once.</summary>
    private static string Above(string topic) => topic switch { "pad" or "speed" => "play", "taste" or "stats" or "storage" => "you", "help" or "about" => "general", _ => topic };
    private static string Called(string topic) => topic switch
    {
        "look" => L("Aussehen", "Look"), "play" => L("Spielen", "Playing"), "stores" => L("Shops", "Stores"), "you" => L("Du", "You"), "privacy" => L("Datenschutz", "Privacy"), "general" => "Medium",
        "pad" => L("Controller und Handy", "Controller and Phone"), "taste" => L("Dein Geschmack", "Your Taste"), "stats" => L("Statistik", "Statistics"), "storage" => L("Speicher", "Storage"), "help" => L("Hilfe", "Help"), _ => L("Über Medium", "About Medium")
    };
    private static readonly string[] pages = ["look", "play", "pad", "stores", "you", "taste", "stats", "storage", "privacy", "general", "help", "about"];
    private void Step(string topic) { Topic = topic; Panels.Open.Clear(); hint.Text = ""; Mark(); list.Jump(0); Show(); body.Appear(0.3, 14); }
    private void Mark() { foreach (var o in topics.Children.OfType<Tap>()) o.On = !Searching && (string)o.Tag! == Above(Topic); }
    public override bool Back() { if (Searching) { seek.Text = ""; return true; } if (Above(Topic) == Topic) return false; Step(Above(Topic)); return true; }
    public override void Came() { Updater.Changed += Found; Library.Now.Changed += News; Panels.Said += Say; Window.Pad.Changed += Controller; PhoneLink.Now.Changed += Controller; }
    public override void Left() { Updater.Changed -= Found; Library.Now.Changed -= News; Panels.Said -= Say; Window.Pad.Changed -= Controller; PhoneLink.Now.Changed -= Controller; }
    private void Say(string text) => hint.Text = text;
    private void News() { if (Searching) return; if (Topic is "stores" or "stats" or "storage") Show(false); }
    private void Found() { if (Searching) return; if (Topic == "general") Show(false); }
    private void Controller() { if (Searching) return; if (Topic == "pad") Show(false); }
    /// <summary>Right goes from the list into its topic, left back to the list.</summary>
    public override void Edge(Way way)
    {
        var inside = KeyCursor.Current is { } c && body.IsVisualAncestorOf(c);
        if (way == Way.Left && inside) KeyCursor.Choose(FirstTap);
        if (way == Way.Right && !inside && body.GetVisualDescendants().OfType<Tap>().FirstOrDefault(t => t.KeyStop && t.IsEffectivelyVisible) is { } first) KeyCursor.Choose(first);
    }
    public override Tap? FirstTap => topics.Children.OfType<Tap>().FirstOrDefault(t => t.On);

    private void Fill()
    {
        topics.Children.Clear();
        foreach (var (id, icon) in new[] { ("look", "wand.and.stars"), ("play", "gamecontroller"), ("stores", "storefront"), ("you", "person"), ("privacy", "lock.fill"), ("general", "gearshape") })
            topics.Children.Add(new Tap(Kit.Row(12, new Icon(icon, 18), Kit.T(Called(id), 14.5, FontWeight.SemiBold)), Look.Bare, () => { seek.Text = ""; Step(id); }) { Height = 40, Corner = 12, Inset = new(13, 0), Tag = id });
        if (Topic == "speed") Topic = "play";
        Mark();
        Show();
    }
    /// <summary>One line of the settings, as the search finds it.</summary>
    public sealed record Entry(string Topic, string Place, string Title, string? Detail);
    private List<Entry>? index;
    private List<Entry> hits = [];
    private int chosen;
    /// <summary>Other words people look for, in both languages. The rest is read from the pages themselves, so nothing can be forgotten.</summary>
    private static readonly (string Title, string Words)[] also =
    [
        (L("Hintergrund", "Background"), "wallpaper bild picture"), (L("Textgröße", "Text size"), "schrift font groß large"), (L("Bewegung", "Motion"), "animation animationen reduce"),
        (L("Ton beim Öffnen", "Opening sound"), "sound lautstärke volume stumm mute"), (L("Öffnen", "Opening"), "intro start animation"), (L("Hüllen und Discs", "Cases and discs"), "cover sticker design vinyl"),
        (L("Steam-Familie", "Steam family"), "family sharing geliehen lent"), (L("Handy", "Phone"), "android app qr"), (L("Sprache", "Language"), "deutsch english german"), (L("Preise", "Prices"), "land country währung currency euro dollar"),
        (L("Bei Angeboten Bescheid sagen", "Tell me about sales"), "wunschliste wishlist benachrichtigung notification rabatt discount"), (L("Neuigkeiten", "What’s New"), "changelog version"),
        (L("Berichte an den Entwickler", "Reports to the developer"), "sentry absturz crash telemetrie telemetry daten data"), (L("Feedback und Probleme", "Feedback and problems"), "fehler melden bug report"), (L("Medium auf Discord", "Medium on Discord"), "server community hilfe help"),
        (L("Wie Medium entsteht", "How Medium is made"), "ki ai claude"), (L("Spielbilder", "Game art"), "cache speicher storage"), (L("Daten von Medium", "Medium’s data"), "ordner folder logs"),
        (L("Leistung", "Performance"), "fps boost schneller speed"), (L("Spielen", "Playing"), "controller gamepad tasten keys"), (L("Shops", "Stores"), "steam epic gog launcher konto account anmelden sign in"),
    ];

    /// <summary>Builds each topic once without showing it and reads its lines.</summary>
    public List<Entry> Index()
    {
        var (was, all) = (Topic, new List<Entry>());
        foreach (var id in pages)
        {
            Topic = id; var name = Called(id);
            all.Add(new(id, Above(id) == id ? L("Einstellungen", "Settings") : Called(Above(id)), name, null));
            Show();
            foreach (var l in Lines(body)) if (l.Title != "" && !all.Any(a => a.Topic == Topic && a.Title == l.Title)) all.Add(new(Topic, name, l.Title, l.Detail));
        }
        Topic = was;
        return all;
    }
    private static IEnumerable<TwoSides> Lines(Control c) => c is TwoSides t ? [t] : c is Tap b ? Lines(b.Content) : c is Panel p ? p.Children.SelectMany(Lines) : c is Border { Child: { } i } ? Lines(i) : [];
    /// <summary>Every typed word has to begin a word: first in the title, then in other words for it, last in its sentence.</summary>
    public static List<Entry> Find(IEnumerable<Entry> all, string text)
    {
        static string[] Words(string s) => s.ToLowerInvariant().Split([' ', '-', '.', ',', ':', '(', ')', '/', '„', '“', '”'], StringSplitOptions.RemoveEmptyEntries);
        var typed = Words(text); if (typed.Length == 0) return [];
        bool Has(string words) { var w = Words(words); return typed.All(t => w.Any(x => x.StartsWith(t))); }
        int Rank(Entry e) => Has(e.Title) ? 0 : Has(e.Title + " " + string.Join(" ", also.Where(a => a.Title == e.Title).Select(a => a.Words))) ? 1 : Has(e.Title + " " + e.Detail) ? 2 : 9;
        return [.. all.Select(e => (Entry: e, Rank: Rank(e))).Where(x => x.Rank < 9).OrderBy(x => x.Rank).Select(x => x.Entry).Take(12)];
    }
    private bool Searching => !string.IsNullOrWhiteSpace(seek.Text);
    private void Find()
    {
        Mark(); hint.Text = "";
        if (!Searching) { Show(); return; }
        hits = Find(index ??= Index(), seek.Text!); chosen = 0;
        list.Jump(0); Hits();
    }
    private void Hits()
    {
        body.Children.Clear(); body.Spacing = 2;
        for (var i = 0; i < hits.Count; i++)
        {
            var e = hits[i];
            var row = new Grid { ColumnDefinitions = new("*,Auto"), Children = { Kit.T(e.Title, 15, FontWeight.SemiBold), Kit.T(e.Place, 13, FontWeight.Medium, 0.6).With(t => Grid.SetColumn(t, 1)) } };
            body.Children.Add(new Tap(row, Look.Bare, () => Open(e)) { Corner = 12, Inset = new(14, 12), On = i == chosen });
        }
        if (hits.Count == 0) Add(Kit.T(L($"Keine Einstellung passt zu „{seek.Text!.Trim()}“.", $"No setting matches “{seek.Text!.Trim()}”."), 15, FontWeight.Medium, 0.7, true));
    }
    /// <summary>Goes to the setting and lights it up once.</summary>
    private void Open(Entry e)
    {
        Topic = e.Topic; seek.Text = ""; Window.FocusManager?.ClearFocus();
        Mark();
        list.Jump(0); Show();
        Avalonia.Threading.Dispatcher.UIThread.Post(() =>
        {
            if (Lines(body).FirstOrDefault(l => l.Title == e.Title) is not { } line || line.TranslatePoint(default, body) is not { } at) return;
            list.Go(at.Y + 88 - list.Bounds.Height * 0.4);
            Clock.Glide(0.25, t => line.Lit = t, async () => { await Task.Delay(1300); Clock.Glide(0.7, t => line.Lit = 1 - t); });
        }, Avalonia.Threading.DispatcherPriority.Loaded);
    }
    public override bool Typed(Avalonia.Input.Key key)
    {
        if (!Searching) return false;
        switch (key)
        {
            case Avalonia.Input.Key.Escape: seek.Text = ""; return true;
            case Avalonia.Input.Key.Enter: if (chosen < hits.Count) Open(hits[chosen]); return true;
            case Avalonia.Input.Key.Down or Avalonia.Input.Key.Up:
                chosen = Math.Clamp(chosen + (key == Avalonia.Input.Key.Down ? 1 : -1), 0, Math.Max(0, hits.Count - 1));
                foreach (var (t, i) in body.Children.OfType<Tap>().Select((t, i) => (t, i))) t.On = i == chosen;
                return true;
            default: return false;
        }
    }
    private static void Set(Action change) { change(); Settings.Save(); }
    private void Add(params Control?[] all) { foreach (var c in all) if (c is not null) body.Children.Add(c); }

    private void Show(bool fresh = true)
    {
        if (!fresh && Searching) return;
        var chosen = !fresh && KeyCursor.Current is { } now && body.IsVisualAncestorOf(now) ? body.GetVisualDescendants().OfType<Tap>().ToList().IndexOf(now) : -1;
        if (chosen >= 0) Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (KeyCursor.Active && KeyCursor.Current is null && body.GetVisualDescendants().OfType<Tap>().ElementAtOrDefault(chosen) is { } same) KeyCursor.Choose(same, false); }, Avalonia.Threading.DispatcherPriority.Loaded);
        body.Children.Clear(); body.Spacing = 20;
        Panels.Quiet = true;
        if (Above(Topic) == Topic) Add(new Panel { Height = 40, Children = { Kit.Title(Called(Topic)).With(t => t.VerticalAlignment = VerticalAlignment.Center) } });
        else Add(Kit.Row(6, new Tap(new Icon("chevron.left", 20), Look.Bare, () => Back()) { Width = 40, Height = 40, Corner = 12, Inset = new(10, 0), Margin = new(-8, 0, 0, 0) }.With(b => Avalonia.Automation.AutomationProperties.SetName(b, L("Zurück", "Back"))), Kit.Title(Called(Topic))));
        switch (Topic)
        {
            case "look": Looks(); break;
            case "play": Playing(); break;
            case "pad": Controls(); break;
            case "stores": Stores(); break;
            case "you": You(); break;
            case "taste": Likes(); break;
            case "stats": Stats(); break;
            case "storage": Storage(); break;
            case "privacy": Privacy(); break;
            case "general": General(); break;
            case "help": Helps(); break;
            default: About(); break;
        }
        Panels.Quiet = false;
    }

    private void Looks()
    {
        var themes = LookTheme.All; var now = themes.FirstOrDefault(t => t.On);
        Tap Small(string name, Action act) => Panels.Word(name, act);
        Control end = now is not null ? Kit.Row(4,
                now.Own ? Small(L("Bearbeiten …", "Edit…"), () => Window.Show(new Designer(null, look: now))) : null,
                Small(L("Teilen …", "Share…"), () => Window.Show(new SendDialog(new(ParcelKind.Look) { Title = now.Title, Design = now.Design, Shelf = now.Shelf }))),
                now.Own ? Kit.IconButton("ellipsis", L("Mehr", "More"), () => Window.Show(Dialog.Menu(now.Title, [
                    ("doc.text", L("Umbenennen …", "Rename…"), () => Window.Show(new AskText(L("Look umbenennen", "Rename Look"), L("Name", "Name"), L("Speichern", "Save"), n => { now.Change(n.Length > 24 ? n[..24] : n); Show(false); }, now.Title))),
                    ("trash", L("Look löschen …", "Delete Look…"), () => Window.Show(new Dialog(L($"Look „{now.Title}“ löschen?", $"Delete the look “{now.Title}”?"), Kit.T(L("Dein Regal bleibt, wie es gerade aussieht.", "Your shelf stays the way it looks now."), 14, FontWeight.Normal, 0.85, true), (L("Löschen", "Delete"), () => { now.Drop(); Show(false); }), (L("Abbrechen", "Cancel"), null))))])), size: 34) : null)
            : Kit.Row(4, LookTheme.Base is { } old ? Small(L($"In „{old.Title}“ übernehmen", $"Update “{old.Title}”"), () => { old.Change(); Show(false); }) : null, Small(L("Diesen Look speichern …", "Save This Look…"), () => Window.Show(new AskText(L("Look speichern", "Save Look"), L("Mein Look", "My look"), L("Speichern", "Save"), n => { LookTheme.Save(n.Length > 24 ? n[..24] : n); Show(false); }))));
        var games = Library.Now.Games.OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).Take(themes.Count).ToList();
        if (games.Count == 0) games.Add(new Game { Id = "none", Name = "Medium" });
        Add(Panels.Card(null, Panels.Info("Themes", right: end), Choices([.. themes.Select((t, i) => (new Preview(games[i % games.Count], t.Design, 112) as Control, t.Title, t.On, (Action)t.Use))])));
        var made = S.Designs.Keys.Union(S.Stickers.Keys).Count();
        Add(Panels.Card(L("Regal", "Shelf"),
            Panels.Link(L("Hüllen und Discs", "Cases and discs"), L("Gestalten", "Design"), () => Window.Show(new Designer(null)), L("Eine einzelne Hülle gestaltest du auf der Seite des Spiels unter „Gestalten“.", "You design the case of a single game on its page, under “Customize”.")),
            Panels.Choice(L("Abstand", "Spacing"), [(ShelfSpacing.Tight, L("Eng", "Close")), (ShelfSpacing.Normal, L("Normal", "Standard")), (ShelfSpacing.Wide, L("Weit", "Wide"))], S.ShelfSpacing, v => Set(() => S.ShelfSpacing = v)),
            Panels.Choice(L("Neigung", "Tilt"), [(ShelfLean.Flat, L("Flach", "Flat")), (ShelfLean.Normal, L("Normal", "Standard")), (ShelfLean.Steep, L("Stark", "Strong"))], S.ShelfLean, v => Set(() => S.ShelfLean = v)),
            Panels.Choice(L("Spiegelung", "Reflection"), [(ShelfFloor.Off, L("Aus", "Off")), (ShelfFloor.Soft, L("Sanft", "Soft")), (ShelfFloor.Strong, L("Stark", "Strong"))], S.ShelfFloor, v => Set(() => S.ShelfFloor = v)),
            Panels.Toggle(L("Disc schaut heraus", "Disc shows beside its case"), S.ShelfDisc, on => Set(() => S.ShelfDisc = on)),
            S.ShelfDisc ? Panels.Choice(L("Disc dreht sich", "Disc spins"), [(ShelfSpin.Still, L("Steht", "Still")), (ShelfSpin.Slow, L("Langsam", "Slow")), (ShelfSpin.Normal, L("Normal", "Standard")), (ShelfSpin.Fast, L("Schnell", "Fast"))], S.ShelfSpin, v => Set(() => S.ShelfSpin = v)) : null,
            made > 0 ? Panels.Link(L($"Eigene Hüllen: {made}", $"Cases of their own: {made}"), L("Alle zurücksetzen", "Reset All"), () =>
                Window.Show(new Dialog(L("Alle eigenen Hüllen zurücksetzen?", "Reset all individual cases?"), Kit.T(L("Alle Spiele sehen dann wieder gleich aus.", "All games will look the same again."), 14.5, FontWeight.Normal, 0.8, true), (L("Zurücksetzen", "Reset"), () => Set(() => { S.Designs = []; S.Stickers = []; })), (L("Abbrechen", "Cancel"), null)))) : null,
            Panels.Link(L("Von einem Freund", "From a friend"), L("Öffnen", "Open"), () => Window.Show(new OpenDialog()), L("Looks, Hüllen, Spiele und Sammlungen kommen als verpackte Disc.", "Looks, cases, games and collections arrive as a packaged disc."))));
        Add(Panels.Card(L("Bildschirm", "Display"),
            Panels.Choice(L("Hintergrund", "Background"), [(BackdropStyle.Picture, L("Spielbild", "Game picture")), (BackdropStyle.Blurred, L("Verschwommen", "Blurred")), (BackdropStyle.Colors, L("Farben", "Colors")), (BackdropStyle.Own, L("Eigenes Bild", "Your own")), (BackdropStyle.Black, L("Schwarz", "Black"))], S.Backdrop, b => { if (b == BackdropStyle.Own && !File.Exists(S.OwnBackdrop)) { Show(false); Pick.Backdrop(); } else Set(() => S.Backdrop = b); }),
            S.Backdrop == BackdropStyle.Own ? Panels.Link(L("Eigenes Bild", "Your own"), L("Anderes Bild", "Another Picture"), Pick.Backdrop) : null,
            S.Backdrop != BackdropStyle.Black ? Panels.Choice(L("Helligkeit", "Brightness"), [(BackdropLight.Dark, L("Dunkel", "Dark")), (BackdropLight.Normal, L("Normal", "Standard")), (BackdropLight.Bright, L("Hell", "Bright"))], S.BackdropLight, v => Set(() => S.BackdropLight = v)) : null,
            Panels.Choice<double>(L("Textgröße", "Text size"), [(1, L("Normal", "Standard")), (1.12, L("Groß", "Large")), (1.25, L("Sehr groß", "Larger"))], S.TextSize, t => Set(() => S.TextSize = t)),
            Panels.Toggle(L("Bewegung", "Motion"), S.Motion, on => { S.Motion = on; Settings.Save(false); }, L("Drehende Discs, gleitende Seiten und fliegende Hüllen.", "Spinning discs, gliding pages and flying cases."), Clock.Still ? L("In Windows sind die Animationseffekte aus, deshalb bewegt sich nichts.", "Animation effects are off in Windows, so nothing moves.") : null)));
        Add(Panels.Card(L("Beim Öffnen", "When Medium Opens"),
            Panels.Choice(L("Öffnen", "Opening"), [(OpeningStyle.Changing, L("Wechselnd", "Changing")), (OpeningStyle.Focus, L("Schärfe", "Focus")), (OpeningStyle.Turn, L("Drehen", "Turn")), (OpeningStyle.Rise, L("Aufsteigen", "Rise")), (OpeningStyle.Fade, L("Kurz einblenden", "Short fade"))], S.Opening, o => { S.Opening = o; Settings.Save(false); }),
            Panels.Toggle(L("Ton beim Öffnen", "Opening sound"), S.OpeningSound, on => { S.OpeningSound = on; Settings.Save(false); })));
    }
    /// <summary>One full row, or two that are as even as can be.</summary>
    private static Control Choices(List<(Control Picture, string Name, bool On, Action Do)> all)
    {
        var grid = new Avalonia.Controls.Primitives.UniformGrid { Columns = all.Count < 8 ? Math.Max(all.Count, 6) : Math.Min((all.Count + 1) / 2, 7), Margin = new(0, 4, 0, 8) };
        foreach (var (p, name, on, act) in all)
            grid.Children.Add(new Tap(Kit.Col(9, p, Kit.T(name, 12.5, on ? FontWeight.Bold : FontWeight.Medium, on ? 1 : 0.65).With(t => t.HorizontalAlignment = HorizontalAlignment.Center)).With(c => { c.Opacity = on ? 1 : 0.75; c.Margin = new(2, 8); }), Look.Picture, act) { Game = null });
        return grid;
    }

    private void Stores()
    {
        var lib = Library.Now;
        string Found(Store s) { var n = lib.Games.Count(g => g.Store == s && g.Installed); return n == 0 ? L("Keine installierten Spiele gefunden", "No installed games found") : n == 1 ? L("1 Spiel installiert", "1 game installed") : L($"{n} Spiele installiert", $"{n} games installed"); }
        var signed = SteamAccount.SignedIn;
        Add(Panels.Card("Steam",
            signed ? Panels.Link(S.SteamAccount, L("Trennen", "Disconnect"), () => { SteamAccount.SignOut(); lib.ForgetOwned(); Show(); }, state: Found(Store.Steam))
                : Panels.Link(L("Nicht verbunden", "Not connected"), L("Verbinden", "Connect"), () => Window.Show(new SteamSignIn()), state: L("Mit Steam siehst du dein ganzes Konto und was deine Familie dir leiht.", "With Steam you see your whole account and what your family lends you.")),
            signed ? Panels.Info(L("Steam-Familie", "Steam family"), lib.Lent > 0 ? lib.Lent == 1 ? L("1 Spiel geliehen", "1 game lent to you") : L($"{lib.Lent} Spiele geliehen", $"{lib.Lent} games lent to you")
                : lib.FamilyAnswered switch { null => L("Medium fragt Steam noch.", "Medium is still asking Steam."), false => L("Steam hat nicht geantwortet. „Neu suchen“ fragt noch einmal.", "Steam did not answer. “Search again” asks once more."),
                    _ => SteamAccount.InFamily == true ? L("Deine Familie verleiht gerade keine Spiele.", "Your family lends no games right now.") : L("Dieses Konto ist in keiner Steam-Familie.", "This account is in no Steam family.") }) : null,
            ShopWeb.Known ? Panels.Link(L("Steams Shop in Medium", "Steam’s shop in Medium"), L("Vergessen", "Forget"), () => { ShopWeb.Forget(); Show(); }, L("Merkt sich deine Anmeldung beim Kaufen, getrennt vom Browser.", "Remembers your sign-in for buying, apart from your browser.")) : null));
        // Every launcher Medium knows would be a long list: those with games stand here, the others in one line.
        var more = Enum.GetValues<Store>().Where(s => s > Store.Own).ToList();
        var others = more.Where(s => s != Store.Solo && !lib.Games.Any(g => g.Store == s && g.Installed)).Select(s => s.Title()).ToList();
        string Listing(string and) => others.Count == 1 ? others[0] : string.Join(", ", others.SkipLast(1)) + $" {and} {others[^1]}";
        Add(Panels.Card(L("Andere Shops", "Other Stores"), [
            .. new[] { (Store.Epic, "https://store.epicgames.com"), (Store.Gog, "https://www.gog.com"), (Store.Itch, "https://itch.io") }.Select(x => (Control)Panels.Link(x.Item1.Title(), L("Website", "Website"), () => Opener.Open(x.Item2), state: Found(x.Item1))),
            .. more.Where(s => lib.Games.Any(g => g.Store == s && g.Installed)).Select(s => Panels.Info(s.Title(), Found(s))),
            others.Count > 0 ? Panels.Fold(L("Weitere Launcher", "More launchers"), "", () => Panels.In(Kit.T(L($"Medium findet auch installierte Spiele von {Listing(L("und", "and"))}.", $"Medium also finds installed games from {Listing(L("und", "and"))}."), 14, FontWeight.Normal, 0.75, true), 0, 14)) : null]));
        Add(Panels.Card(L("Bibliothek", "Library"),
            Panels.Link(L("Eigene Programme", "Your own programs"), L("Hinzufügen", "Add"), Pick.Program, L("Jedes Spiel mit einer .exe geht.", "Any game with an .exe works."), lib.Mine.Own.Count == 0 ? null : lib.Mine.Own.Count == 1 ? L("1 Programm", "1 program") : L($"{lib.Mine.Own.Count} Programme", $"{lib.Mine.Own.Count} programs")),
            Panels.Link(L("Neu suchen", "Search again"), L("Suchen", "Search"), async () => { await lib.Refresh(true); if (Topic == "stores") Show(); }, L("Medium macht das auch von selbst, wenn du zurückkommst.", "Medium also does this by itself when you come back.")),
            lib.Mine.Hidden.Count > 0 ? Panels.Link(L($"Ausgeblendete Spiele: {lib.Mine.Hidden.Count}", $"Hidden games: {lib.Mine.Hidden.Count}"), L("Alle zeigen", "Show All"), () => { lib.ShowAll(); Show(); }) : null));
        Add(Panels.Out(Kit.T(L("Medium liest nur, was die Shops auf diesem PC abgelegt haben, und ändert dort nichts.", "Medium only reads what the stores left on this PC, and changes nothing there."), 13, FontWeight.Normal, 0.6, true)));
    }

    private void You()
    {
        var hours = Library.Now.Games.Sum(g => g.Minutes) / 60;
        Add(Panels.Card(null,
            Panels.Link(L("Dein Geschmack", "Your Taste"), S.Taste.Empty ? L("Nichts gewählt", "Nothing chosen") : "", () => Step("taste"), L("Danach sucht Medium Spiele für dich aus.", "Medium picks games for you by this.")),
            Panels.Link(L("Statistik", "Statistics"), hours > 0 ? L($"{hours.ToString("N0", Culture)} Std.", $"{hours.ToString("N0", Culture)} h") : "", () => Step("stats"), L("Wie viel du gespielt hast und was am meisten.", "How much you have played, and what the most.")),
            Panels.Link(L("Speicher", "Storage"), "", () => Step("storage"), L("Was deine Spiele belegen und welche du lange nicht angerührt hast.", "What your games take up, and which you have not touched in a while."))));
    }

    private void Likes()
    {
        var t = S.Taste;
        Add(Panels.Out(Kit.T(L("Danach sucht Medium Spiele für dich aus. Deine Antworten bleiben auf diesem PC.", "Medium picks games for you by this. Your answers stay on this PC."), 14, FontWeight.Normal, 0.68, true)));
        var again = Panels.Link(L("Einführung noch einmal ansehen", "Show the introduction again"), L("Zeigen", "Show"), Window.Introduce);
        if (t.Empty) Add(Panels.Card(null, Panels.Info(L("Du hast noch nichts gewählt.", "You have not chosen anything yet.")), again));
        else
        {
            var all = TasteWords.Groups.SelectMany(g => g.Tags).ToDictionary(x => x.Id, x => x.Name);
            var words = new WrapPanel();
            foreach (var n in t.Genres.Select(g => g.Title()).Concat(t.Tags.Select(x => all.GetValueOrDefault(x)).OfType<string>())) words.Children.Add(new Border { Background = Kit.White(0.12), CornerRadius = new(15), Padding = new(13, 6), Margin = new(0, 0, 8, 8), Child = Kit.T(n, 13, FontWeight.SemiBold) });
            Add(Panels.Card(null, Panels.In(words, 14, 4), again));
        }
    }

    private void Stats()
    {
        var games = Library.Now.Games; var played = games.Where(g => g.Minutes > 0).OrderByDescending(g => g.Minutes).ToList(); var minutes = played.Sum(g => g.Minutes); var hours = minutes / 60;
        if (minutes == 0) { Add(Panels.Card(null, Panels.In(Kit.T(L("Noch keine Spielzeit. Spiel eine Runde, dann siehst du hier, wohin deine Stunden gehen.", "No play time yet. Play a round, then you will see here where your hours go."), 14.5, FontWeight.Normal, 0.75, true)))); return; }
        var days = minutes / 1440;
        Add(Panels.Out(Kit.Col(0, Kit.T(L("Du hast bisher", "So far you have spent"), 16, FontWeight.Normal, 0.7), Kit.Title(minutes == 1 ? L("1 Minute", "1 minute") : hours == 0 ? L($"{minutes} Minuten", $"{minutes} minutes") : hours == 1 ? L("1 Stunde", "1 hour") : L($"{hours.ToString("N0", Culture)} Stunden", $"{hours.ToString("N0", Culture)} hours"), 54),
            Kit.T((played.Count == 1 ? L("mit einem Spiel verbracht.", "in one game.") : L($"mit {played.Count} Spielen verbracht.", $"in {played.Count} games.")) + (days < 2 ? "" : L($" Das sind {days.ToString("N0", Culture)} ganze Tage.", $" That is {days.ToString("N0", Culture)} whole days.")), 16, FontWeight.Normal, 0.7))));
        var week = PlayLog.Now.Week(DateTime.Now); var most = Math.Max(1, week.Max(d => d.Minutes));
        if (week.Any(d => d.Minutes > 0))
        {
            var row = Kit.Row(14);
            foreach (var (day, m) in week)
                row.Children.Add(Kit.Col(6, new Panel { Height = 96, Width = 44, Children = { new Border { Height = Math.Max(4, 92.0 * m / most), CornerRadius = new(8), Background = Kit.White(m > 0 ? 0.85 : 0.14), VerticalAlignment = VerticalAlignment.Bottom } } }, Kit.T(day.ToString("ddd", Culture), 12, FontWeight.SemiBold, 0.65).With(x => x.HorizontalAlignment = HorizontalAlignment.Center), Kit.T(m == 0 ? "" : m < 60 ? L($"{m} Min.", $"{m} min") : L($"{(m / 60.0).ToString("0.#", Culture)} Std.", $"{(m / 60.0).ToString("0.#", Culture)} h"), 11.5, FontWeight.Medium, 0.55).With(x => x.HorizontalAlignment = HorizontalAlignment.Center)));
            Add(Panels.Card(L("Diese Woche, mit Medium gespielt", "This Week, Played Through Medium"), Panels.In(row, 16, 12)));
        }
        Add(Panels.Card(L("Meistgespielt", "Most Played"), [.. played.Take(8).Select(g => (Control)Line(g, Played(g.Minutes).Replace(L(" gespielt", " played"), ""), g.Minutes / (double)played[0].Minutes))]));
        var never = games.Count(g => g is { Minutes: 0, LastPlayed: null });
        if (never > 0) Add(Panels.Card(null, Panels.Link(L($"Noch nie gestartet: {never}", $"Never started: {never}"), L("Such mir was aus", "Pick for Me"), () => Window.Show(new Tonight()))));
        Add(Panels.Out(Kit.T(L("Die Zeiten kommen von Steam. Bei anderen Spielen zählt Medium selbst mit.", "The times come from Steam. For other games Medium counts itself."), 13, FontWeight.Normal, 0.6, true)));
    }
    private static Tap Line(Game g, string right, double part)
    {
        var bar = new Border { Height = 4, CornerRadius = new(2), Background = Kit.White(0.8), HorizontalAlignment = HorizontalAlignment.Left };
        var words = Kit.Col(7, Kit.T(g.Name, 14.5, FontWeight.SemiBold), bar); words.VerticalAlignment = VerticalAlignment.Center; words.Margin = new(0, 0, 18, 0);
        words.SizeChanged += (_, e) => bar.Width = Math.Max(4, Math.Min(300, e.NewSize.Width) * part);
        var row = new Grid { ColumnDefinitions = new("108,*,Auto") }; Grid.SetColumn(words, 1);
        row.Children.Add(Kit.Art(g, true, 92, 43, 7).With(a => a.HorizontalAlignment = HorizontalAlignment.Left)); row.Children.Add(words); row.Children.Add(Kit.T(right, 13.5, FontWeight.SemiBold, 0.7).With(t => Grid.SetColumn(t, 2)));
        return new Tap(row, Look.Bare, () => Window.Open(g)) { Corner = Panels.Corner - Panels.Gap, Inset = new(10, 8, Panels.Inset, 8), Game = g };
    }

    /// <summary>Installed games that nobody has touched for two months, the largest first.</summary>
    private void Storage()
    {
        var all = Library.Now.Games.Where(g => g is { Installed: true, Size: > 0 }).ToList();
        if (all.Count == 0) { Add(Panels.Card(null, Panels.In(Kit.T(L("Noch keine Spiele mit bekannter Größe. Installierte Spiele stehen dann hier.", "No games with a known size yet. Installed games will show up here."), 14.5, FontWeight.Normal, 0.75, true)))); return; }
        Add(Panels.Out(Kit.T(L($"Deine Spiele belegen {Size(all.Sum(g => g.Size))}. Bei eigenen Programmen kennt Medium die Größe nicht.", $"Your games take up {Size(all.Sum(g => g.Size))}. For your own programs Medium does not know the size."), 14.5, FontWeight.Normal, 0.75, true)));
        var old = all.Where(g => g.LastPlayed is null || DateTime.Now - g.LastPlayed > TimeSpan.FromDays(60)).OrderByDescending(g => g.Size).Take(10).ToList();
        void List(string title, List<Game> some)
        {
            if (some.Count == 0) return;
            Add(Panels.Card(title, [.. some.Select(g => (Control)Line(g, Size(g.Size), g.Size / (double)some[0].Size))]));
        }
        List(L("Lange nicht angerührt", "Not Played in a While"), old);
        List(L("Am größten", "Largest"), [.. all.Except(old).OrderByDescending(g => g.Size).Take(6)]);
        if (all.Count > 0) Add(Panels.Out(Kit.T(L("Auf der Seite eines Steam-Spiels steht unter „Mehr“ das Deinstallieren.", "On a Steam game’s page, uninstalling is under “More”."), 12.5, FontWeight.Normal, 0.55, true)));
    }

    private void Playing()
    {
        Add(Introduction.Speed());
        Add(Panels.Card(L("Beim Spielen", "While You Play"),
            Panels.Link(L("Spielmodus von Windows", "Windows Game Mode"), Boost.GameMode ? L("An", "On") : L("Aus", "Off"), () => Opener.Open(Opener.GameMode), L("Mit ihm stört Windows beim Spielen weniger. Öffnet die Einstellungen von Windows.", "With it Windows gets in the way less while you play. Opens Windows’ settings.")),
            Panels.Toggle(L("Rückblick nach dem Spielen", "Recap after playing"), S.Recap, on => { S.Recap = on; Settings.Save(false); }, L("Nach mindestens fünf Minuten: Spielzeit und neue Erfolge.", "After at least five minutes: time played and new achievements.")),
            Panels.Toggle(L("Beim Spielen minimieren", "Minimize while playing"), S.Minimize, on => { S.Minimize = on; Settings.Save(false); }, L("Medium kommt zurück, wenn das Spiel endet.", "Medium comes back when the game ends.")),
            Discord.App == "" ? null : Panels.Toggle(L("Auf Discord zeigen, was du spielst", "Show what you play on Discord"), S.DiscordStatus, on => { S.DiscordStatus = on; Settings.Save(false); Discord.Look(); }, L("Name, Bild und Spielzeit, solange das Spiel läuft und Discord offen ist.", "Its name, picture and play time, while it runs and Discord is open."))));
        Add(Panels.Card(L("Steuerung", "Controls"), Panels.Link(Called("pad"), Window.Pad.Connected ? L("Verbunden", "Connected") : L("Nicht verbunden", "Not connected"), () => Step("pad"))));
        Add(Panels.Out(Kit.T(L("Spiele mit Schutz vor Schummeln wie Easy Anti-Cheat und BattlEye fasst Medium nicht an.", "Medium leaves games with anti-cheat protection such as Easy Anti-Cheat and BattlEye alone."), 13, FontWeight.Normal, 0.6, true)));
    }

    private void GameLanguages()
    {
        (string, string, Action) Row(int? id, string name) => (S.GameLanguage == id ? "checkmark" : "", name, () => { Set(() => S.GameLanguage = id); Show(false); });
        Window.Show(Dialog.Menu(L("Sprache der Spiele", "Language of games"), [Row(null, L("Wie Medium", "Same as Medium")), .. Comfort.Languages.Select(l => (Id: l.Id, Name: Comfort.Name(l.Id))).OrderBy(l => l.Name).Select(l => Row(l.Id, l.Name))]));
    }

    private void Controls()
    {
        Add(Panels.Card("Controller",
            Panels.Info("Controller", Window.Pad.Connected ? L("Verbunden", "Connected") : L("Keiner verbunden. Xbox-Controller gehen sofort, andere über Steam.", "None connected. Xbox controllers work right away, others through Steam.")),
            Panels.Toggle(L("Big Picture mit Controller", "Big Picture with a controller"), S.BigPictureOnPad, on => { S.BigPictureOnPad = on; Settings.Save(false); }, L("Öffnet sich, sobald du einen Controller verbindest.", "Opens as soon as you connect a controller.")),
            Panels.Toggle(L("Vor leerem Controller warnen", "Warn about a low controller battery"), S.TellBattery, on => { S.TellBattery = on; Settings.Save(false); }, L("Windows meldet sich einmal, wenn der Akku fast leer ist, auch im Spiel.", "Windows tells you once when its battery is almost empty, also during a game."))));
        // The driver is the user's own choice: Medium only shows where it is.
        Add(Panels.Card(L("Handy", "Phone"), [
            Panels.Link(L("Handy", "Phone"), L("Verbinden", "Connect"), () => Window.Show(new PhonePairing()), L("Mit der Medium-App für Android: Spiele starten, stöbern und das Handy als Controller benutzen.", "With the Medium app for Android: start games, browse, and use the phone as a controller.")),
            .. PhoneLink.Now.Phones.ToList().Select(p => (Control)Panels.Link(p.Name, L("Entfernen", "Remove"), () => PhoneLink.Now.Forget(p), state: PhoneLink.Now.IsConnected(p) ? L("Verbunden", "Connected") : L("Gekoppelt", "Paired"))),
            PhoneLink.Now.Phones.Count == 0 ? null : VirtualPad.Present ? Panels.Info(L("Handy in Spielen", "Phone in games"), L("Der Treiber ViGEmBus ist da: Spiele sehen das Handy als Xbox-Controller. Manche Anti-Cheat-Programme mögen das nicht.", "The ViGEmBus driver is installed: games see the phone as an Xbox controller. Some anti-cheat programs object to that."))
                : Panels.Link(L("Handy in Spielen", "Phone in games"), L("Ansehen", "View"), () => Opener.Open("https://github.com/nefarius/ViGEmBus/releases"), state: L("Dafür braucht Windows den kostenlosen Treiber ViGEmBus. Er wird nicht mehr weiterentwickelt, und manche Anti-Cheat-Programme mögen ihn nicht. Ohne ihn steuert das Handy nur Medium.", "Windows needs the free ViGEmBus driver for this. It is no longer developed, and some anti-cheat programs object to it. Without it the phone controls Medium only."))]));
        Add(Panels.Card(L("Tasten", "Keys"), [.. new[] { (L("Pfeile, WASD", "Arrows, WASD"), L("Bewegen", "Move")), (L("Eingabe", "Enter"), L("Auswählen oder spielen", "Select or play")), ("Esc", L("Zurück", "Back")), ("Tab", L("Seite wechseln", "Switch page")), ("Y", L("Zur Spielseite", "Go to game page")), ("X", L("Favorit", "Favorite")), (L("Strg F", "Ctrl F"), L("Suchen", "Search")), ("F11", "Big Picture") }
            .Select(x => (Control)new Grid { Height = 36, Margin = new(Panels.Inset, 0), Children = { Kit.T(x.Item1, 14, FontWeight.SemiBold), Kit.T(x.Item2, 14, FontWeight.Medium, 0.66).With(t => t.HorizontalAlignment = HorizontalAlignment.Right) } })]));
    }

    private void General()
    {
        Add(Panels.Card(null,
            Panels.Choice<string>(L("Sprache", "Language"), [("", L("Wie Windows", "Same as Windows")), ("de", "Deutsch"), ("en", "English")], S.Language, l => Set(() => { S.Language = l; Text.Use(l); SteamShop.Forget(); Offers.Forget(); })),
            Panels.Link(L("Preise", "Prices"), S.PriceCountry == "" ? L($"Wie Windows ({PriceRegion.Name(Web.Country)})", $"Same as Windows ({PriceRegion.Name(Web.Country)})") : PriceRegion.Name(S.PriceCountry), Countries, L("Für welches Land der Shop Preise zeigt. Kaufen kannst du nur im Land deines Steam-Kontos.", "Which country’s prices the shop shows. You can only buy in the country of your Steam account.")),
            Panels.Link(L("Sprache der Spiele", "Language of games"), S.GameLanguage is { } spoken ? Comfort.Name(spoken) : L($"Wie Medium ({Comfort.Name(Comfort.OwnLanguage)})", $"Same as Medium ({Comfort.Name(Comfort.OwnLanguage)})"), GameLanguages, L("In welcher Sprache du spielen willst. Danach richten sich Spielseite und Filter.", "The language you want to play in. Game pages and filters follow it.")),
            Panels.Toggle(L("Bei Angeboten Bescheid sagen", "Tell me about sales"), S.TellSales, on => { S.TellSales = on; Settings.Save(false); }, L("Wenn etwas von deiner Wunschliste günstiger wird oder eine Rückgabefrist ausläuft, solange Medium offen ist.", "When something on your wishlist gets cheaper or a refund period runs out, while Medium is open."))));
        Versions();
        Add(Panels.Card(L("Hilfe und Kontakt", "Help and Contact"),
            Panels.Link(L("Hilfe", "Help"), "", () => Step("help"), L("Wie Kaufen, Preise und die Anmeldung im Shop funktionieren.", "How buying, prices and signing in to the shop work.")),
            Panels.Link(L("Feedback an den Entwickler", "Feedback for the developer"), L("Schreiben", "Write"), () => Window.Show(new ProblemDialog(null)), L("Eine Idee, ein Lob oder etwas, das nicht klappt.", "An idea, praise or something that doesn’t work.")),
            Panels.Link(L("Medium auf Discord", "Medium on Discord"), L("Beitreten", "Join"), () => Opener.Open("https://discord.gg/5yNquwsZMH"), L("Fragen, Ideen und Leute zum Mitspielen.", "Questions, ideas and people to play with."))));
        // Counting and deleting thousands of files takes a moment: not on the window's thread.
        var used = Kit.T(L("Wird gezählt …", "Counting…"), 13, FontWeight.Normal, 0.66, true);
        async void Count() { var n = await Task.Run(Pictures.Used); used.Text = L($"{Size(n)}. Medium lädt sie neu, wenn es sie braucht.", $"{Size(n)}. Medium downloads them again when needed."); }
        Count();
        Add(Panels.Card(L("Auf diesem PC", "On This PC"),
            Panels.Link(L("Spielbilder", "Game art"), L("Löschen", "Delete"), async () => { used.Text = L("Wird gelöscht …", "Deleting…"); await Pictures.Empty(); Backdrop.Forget(); Count(); }, changing: used),
            Panels.Link(L("Daten von Medium", "Medium’s data"), L("Öffnen", "Open"), () => Opener.Folder(Paths.Home), Paths.Home),
            Panels.Link(Called("about"), "", () => Step("about"))));
    }

    /// <summary>The answer of the last press on "Look Now".</summary>
    private string looked = "";
    private bool looking;
    private void Versions()
    {
        var state = Kit.T(looked, 13, FontWeight.Normal, 0.66, true);
        async void Look()
        {
            if (looking) return;
            looking = true; state.Text = looked = L("Wird gesucht …", "Looking…"); state.IsVisible = true;
            var answered = await Updater.Look();
            looking = false;
            looked = !answered ? L("Gerade ließ sich nicht nach Updates suchen.", "Could not look for updates right now.") : Updater.Found is null ? L("Du hast die neueste Version.", "You have the latest version.") : "";
            if (Topic == "general") Show(false);
            if (answered && Updater.Found is { } r && Window.Page == this) Window.Show(new UpdateOffer(r));
        }
        state.IsVisible = looked != "";
        Add(Panels.Card("Updates",
            Updater.Found is { } found ? Panels.Link(L($"Medium {found.Version} ist da", $"Medium {found.Version} is here"), L("Aktualisieren", "Update"), () => Updater.Install(found), state: Size(found.Size)) : null,
            Panels.Info($"Version {Updates.Current}", right: Panels.Word(L("Jetzt suchen", "Look Now"), Look), changing: state, around: name => BlankDisc.Small(name, () => Window.Show(new BlankDisc()))),
            Panels.Toggle(L("Nach Updates suchen", "Look for updates"), S.LookForUpdates, on => { S.LookForUpdates = on; Settings.Save(false); }, L("Bei jedem Öffnen und jede Stunde. Installiert wird erst, wenn du es willst.", "Every time you open Medium, and every hour. Nothing installs until you say so.")),
            Panels.Link(L("Neuigkeiten", "What’s New"), "", () => Window.Show(new NewsDialog(L("Neuigkeiten", "What’s New"), Medium.News.All)), L("Was mit jeder Version dazugekommen ist.", "What came with each version.")),
            InstallOffer.Fits ? Panels.Link(L("Medium installieren", "Install Medium"), L("Installieren", "Install"), InstallOffer.Now, L("Mit Symbol auf dem Desktop und im Startmenü.", "With an icon on the desktop and in the Start menu.")) : null));
    }

    private void Countries()
    {
        (string, string, Action) Row(string country, string name) => (S.PriceCountry == country ? "checkmark" : "", name, () => { Set(() => { S.PriceCountry = country; SteamShop.Forget(); Offers.Forget(); }); Show(false); });
        Window.Show(Dialog.Menu(L("Preise für", "Prices for"), PriceRegion.Choices.Select(c => Row(c, PriceRegion.Name(c))).Prepend(Row("", L("Wie Windows", "Same as Windows")))));
    }

    private const string Project = "https://github.com/cinnamonwastaken/medium";
    /// <summary>What Medium stands for, in its developer's own words, and what may be sent. The same words stand in CrashReportViews.swift.</summary>
    private void Privacy()
    {
        Control Words(string s) { var w = Kit.T(s, 15, FontWeight.Normal, 0.9, true); w.LineHeight = 22; return w; }
        var by = Kit.T(L("Vom Entwickler von Medium", "From the developer of Medium"), 13.5, FontWeight.SemiBold, 0.62);
        Add(Panels.Card(null, Panels.In(Kit.Col(12, Kit.T(L("Deine Daten gehören dir.", "Your data is yours."), 20, FontWeight.Bold), Words(L("Ich halte nichts davon, Daten über Menschen zu sammeln. Daten sind wichtig, und sie gehören dem, um den es geht. Deshalb hat Medium keine Werbung, kein Tracking, kein eigenes Konto und keinen Server, der etwas über dich erfahren könnte.", "I don’t believe in collecting data about people. Data matters, and it belongs to the person it is about. That’s why Medium has no ads, no tracking, no account of its own and no server that could learn anything about you.")),
            Words(L("Ich will dir nichts verkaufen, und ich verkaufe nichts über dich. Ich möchte Produkte machen, die wirklich helfen und die Menschen gern benutzen.", "I don’t want to sell you anything, and I don’t sell anything about you. I want to make products that actually help and that people enjoy using.")),
            Words(L("Wenn etwas kaputtgeht, hilft mir ein Bericht, es zu reparieren. Er geht nur mit deinem Ja raus, und du entscheidest hier, was drinstehen darf.", "When something breaks, a report helps me fix it. It only goes out with your yes, and you decide here what may be in it.")), by), 16, 16)));
        Add(Panels.Card(L("Berichte", "Reports"),
            Panels.Link(L("Berichte an den Entwickler", "Reports to the developer"), L("Auswählen", "Choose"), () => Window.Show(new ReportSettings(new(), () => { if (Topic == "privacy") Show(false); })), state: ReportChoice.Summary),
            Settings.Now is { ReportNumbered: true, ReportNumber: { Length: > 0 } number } ? Panels.Link(L("Zufällige Nummer", "Random number"), L("Neu erzeugen", "Renew"), () => { Settings.Now.ReportNumber = Reports.Roll(); Settings.Save(false); if (Topic == "privacy") Show(false); }, state: number) : null,
            Panels.Toggle(L("Fragen, wenn etwas schiefgeht", "Ask when something goes wrong"), Settings.Now.AskAfterTrouble, on => { Settings.Now.AskAfterTrouble = on; Settings.Save(false); }, L("Nach einem Absturz, wenn solche Berichte aus sind. Du siehst den Bericht vorher.", "After a crash, while such reports are off. You see the report first.")),
            Panels.Link(L("Feedback und Probleme", "Feedback and problems"), L("Schreiben", "Write"), () => Window.Show(new ProblemDialog(null)), L("Sag mir, was fehlt oder nicht klappt. Geht auch, wenn Berichte aus sind.", "Tell me what’s missing or doesn’t work. Also possible while reports are off."))));
        Add(Panels.Card(L("Mehr dazu", "More About It"),
            Panels.Link(L("Wie Medium entsteht", "How Medium is made"), L("Lesen", "Read"), () => Window.Show(new LetterDialog()), L("Mit KI, als Hobby und dank vieler anderer.", "With AI, as a hobby, and thanks to many others.")),
            Panels.Link(L("Alles im Einzelnen", "Everything in detail"), L("Ansehen", "View"), () => Opener.Open(Project + "/blob/main/windows/docs/privacy.md"), L("Was Medium speichert und womit es sich verbindet.", "What Medium stores and what it connects to."))));
        Add(Panels.Card(L("Besonderer Dank", "Special Thanks"), Panels.In(Letter.Thanks(false), 16, 16)));
    }

    private void Helps()
    {
        foreach (var p in Help.All) Add(HelpDialog.Words(p));
        Add(Panels.Card(L("Mehr Hilfe", "More Help"),
            Panels.Link(L("Steams Hilfe zu Käufen", "Steam’s help with purchases"), L("Öffnen", "Open"), () => Opener.Open("https://help.steampowered.com/")),
            Panels.Link(L("Auf Discord fragen", "Ask on Discord"), L("Beitreten", "Join"), () => Opener.Open("https://discord.gg/5yNquwsZMH"))));
        Add(Panels.Out(Kit.T(L("Medium ist ein unabhängiges Projekt und gehört nicht zu Valve, Epic Games, GOG, PayPal oder CheapShark.", "Medium is an independent project and not affiliated with Valve, Epic Games, GOG, PayPal or CheapShark."), 13, FontWeight.Normal, 0.62, true)));
    }

    private void About()
    {
        Add(Panels.Card(null, Panels.In(Kit.Col(12,
            Kit.T(L("Medium für Windows ", "Medium for Windows ") + Assembly.GetExecutingAssembly().GetName().Version?.ToString(3), 15, FontWeight.SemiBold),
            Kit.T(L("Alle deine Spiele an einem Ort. Diese Ausgabe übersetzt nichts: Windows-Spiele laufen hier von selbst. Medium für den Mac macht sie auch auf Apple-Chips spielbar.", "All your games in one place. This edition translates nothing: Windows games run here by themselves. Medium for the Mac also makes them playable on Apple silicon."), 14.5, FontWeight.Normal, 0.82, true),
            Kit.T(L("Quelltext unter der MIT-Lizenz. Medium steht auf der Arbeit vieler anderer, von .NET und Avalonia bis zu den Icons und dem Ton am Anfang.", "Source code under the MIT license. Medium stands on the work of many others, from .NET and Avalonia to the icons and the opening sound."), 14.5, FontWeight.Normal, 0.82, true)), 16, 16)));
        Add(Panels.Card(null,
            Panels.Link(L("Mitwirkende", "Credits"), L("Ansehen", "View"), () => Opener.Open(Project + "/blob/main/CREDITS.md")),
            Panels.Link(L("Projekt auf GitHub", "Project on GitHub"), L("Öffnen", "Open"), () => Opener.Open(Project))));
        Add(Panels.Out(Kit.T(L("Medium gehört nicht zu Valve, Epic Games, GOG oder itch.io. Namen und Bilder der Spiele gehören ihren Rechteinhabern.", "Medium is not affiliated with Valve, Epic Games, GOG or itch.io. Names and pictures of games belong to their owners."), 13, FontWeight.Normal, 0.6, true)));
    }
}
