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
    private readonly Scroller list;
    private readonly TextBox seek = Kit.Field(L("Suchen", "Search"), 14);
    private static Settings S => Settings.Now;
    public SettingsPage(string topic = "look")
    {
        Topic = topic;
        body.MaxWidth = 600; body.HorizontalAlignment = HorizontalAlignment.Stretch;
        var g = new Grid { ColumnDefinitions = new("200,56,*"), MaxWidth = 900 };
        topics.VerticalAlignment = VerticalAlignment.Top;
        var right = list = new Scroller(body.With(b => b.Margin = new(0, 88, 14, 70))); Grid.SetColumn(right, 2);
        var glass = new Icon("magnifyingglass", 15) { Margin = new(13, 0, 9, 0), Opacity = 0.75 };
        var box = new Border { CornerRadius = new(10), Height = 36, Background = Kit.White(0.08), Child = new DockPanel { Children = { glass, seek } } };
        seek.Padding = new(0); seek.MinHeight = 0; seek.VerticalAlignment = VerticalAlignment.Center;
        seek.GotFocus += (_, _) => box.Background = Kit.White(0.15); seek.LostFocus += (_, _) => box.Background = Kit.White(0.08);
        var tap = new Tap(box, Look.Bare, () => seek.Focus()) { Corner = 10 };
        seek.TextChanged += (_, _) => Find();
        g.Children.Add(Kit.Col(16, tap, topics).With(c => { c.VerticalAlignment = VerticalAlignment.Top; c.Margin = new(0, 88, 0, 0); })); g.Children.Add(right);
        Children.Add(g.With(x => x.Margin = new(48, 0)));
        Fill();
    }
    public override Page Fresh() => new SettingsPage(Topic);
    public override void Came() { Updater.Changed += Found; Library.Now.Changed += News; Window.Pad.Changed += Controller; PhoneLink.Now.Changed += Controller; }
    public override void Left() { Updater.Changed -= Found; Library.Now.Changed -= News; Window.Pad.Changed -= Controller; PhoneLink.Now.Changed -= Controller; }
    private void News() { if (Searching) return; if (Topic is "stores" or "stats" or "storage") Show(false); }
    private void Found() { if (Searching) return; if (Topic == "general") Show(false); }
    private void Controller() { if (Searching) return; if (Topic == "play") Show(false); }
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
        foreach (var (id, name) in new[] { ("look", L("Aussehen", "Look")), ("speed", L("Leistung", "Performance")), ("play", L("Spielen", "Playing")), ("taste", L("Dein Geschmack", "Your Taste")), ("stats", L("Statistik", "Statistics")), ("storage", L("Speicher", "Storage")), ("stores", L("Shops", "Stores")), ("privacy", L("Datenschutz", "Privacy")), ("general", L("Allgemein", "General")), ("help", L("Hilfe", "Help")), ("about", L("Über Medium", "About Medium")) })
        {
            var t = new Tap(Kit.T(name, 14.5, FontWeight.SemiBold), Look.Bare, null) { Height = 36, Corner = 10, Inset = new(13, 0), On = id == Topic, Tag = id };
            t.Press = () => { seek.Text = ""; Topic = id; foreach (var o in topics.Children.OfType<Tap>()) o.On = o == t; list.Jump(0); Show(); body.Appear(0.3, 14); };
            topics.Children.Add(t);
        }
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
        foreach (var t in topics.Children.OfType<Tap>())
        {
            Topic = (string)t.Tag!; var name = ((TextBlock)t.Content).Text ?? "";
            all.Add(new(Topic, L("Einstellungen", "Settings"), name, null));
            Show();
            foreach (var l in Lines(body)) if (l.Title != "" && !all.Any(a => a.Topic == Topic && a.Title == l.Title)) all.Add(new(Topic, name, l.Title, l.Detail));
        }
        Topic = was;
        return all;
    }
    private static IEnumerable<TwoSides> Lines(Control c) => c is TwoSides t ? [t] : c is Panel p ? p.Children.SelectMany(Lines) : c is Border { Child: { } i } ? Lines(i) : [];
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
        foreach (var o in topics.Children.OfType<Tap>()) o.On = !Searching && (string)o.Tag! == Topic;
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
            body.Children.Add(new Tap(row, Look.Bare, () => Open(e)) { Corner = 12, Inset = new(14, 12), On = i == chosen, Margin = new(-14, 0) });
        }
        if (hits.Count == 0) Add(Kit.T(L($"Keine Einstellung passt zu „{seek.Text!.Trim()}“.", $"No setting matches “{seek.Text!.Trim()}”."), 15, FontWeight.Medium, 0.7, true));
    }
    /// <summary>Goes to the setting and lights it up once.</summary>
    private void Open(Entry e)
    {
        Topic = e.Topic; seek.Text = ""; Window.FocusManager?.ClearFocus();
        foreach (var o in topics.Children.OfType<Tap>()) o.On = (string)o.Tag! == Topic;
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
        switch (Topic)
        {
            case "look": Looks(); break;
            case "stores": Stores(); break;
            case "play": Playing(); break;
            case "speed": Speed(); break;
            case "taste": Likes(); break;
            case "stats": Stats(); break;
            case "storage": Storage(); break;
            case "privacy": Privacy(); break;
            case "help": Helps(); break;
            case "general": General(); break;
            default: About(); break;
        }
    }

    private void Looks()
    {
        var themes = LookTheme.All; var now = themes.FirstOrDefault(t => t.On);
        Add(Kit.Title(L("Aussehen", "Look")));
        Tap Small(string name, Action act) => Kit.Button(name, null, Look.Soft, act, 13);
        Control end = now is not null ? Kit.Row(8,
                now.Own ? Small(L("Bearbeiten …", "Edit…"), () => Window.Show(new Designer(null, look: now))) : null,
                Small(L("Teilen …", "Share…"), () => Window.Show(new SendDialog(new(ParcelKind.Look) { Title = now.Title, Design = now.Design, Shelf = now.Shelf }))),
                now.Own ? Kit.IconButton("ellipsis", L("Mehr", "More"), () => Window.Show(Dialog.Menu(now.Title, [
                    ("doc.text", L("Umbenennen …", "Rename…"), () => Window.Show(new AskText(L("Look umbenennen", "Rename Look"), L("Name", "Name"), L("Speichern", "Save"), n => { now.Change(n.Length > 24 ? n[..24] : n); Show(false); }, now.Title))),
                    ("trash", L("Look löschen …", "Delete Look…"), () => Window.Show(new Dialog(L($"Look „{now.Title}“ löschen?", $"Delete the look “{now.Title}”?"), Kit.T(L("Dein Regal bleibt, wie es gerade aussieht.", "Your shelf stays the way it looks now."), 14, FontWeight.Normal, 0.85, true), (L("Löschen", "Delete"), () => { now.Drop(); Show(false); }), (L("Abbrechen", "Cancel"), null))))])), size: 34) : null)
            : Kit.Row(8, LookTheme.Base is { } old ? Small(L($"In „{old.Title}“ übernehmen", $"Update “{old.Title}”"), () => { old.Change(); Show(false); }) : null, Kit.Button(L("Diesen Look speichern …", "Save This Look…"), null, Look.Soft, () => Window.Show(new AskText(L("Look speichern", "Save Look"), L("Mein Look", "My look"), L("Speichern", "Save"), n => { LookTheme.Save(n.Length > 24 ? n[..24] : n); Show(false); })), 13));
        var games = Library.Now.Games.OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).Take(themes.Count).ToList();
        if (games.Count == 0) games.Add(new Game { Id = "none", Name = "Medium" });
        Add(Kit.Col(8, Kit.Line("Themes", null, end), Choices(themes.Select((t, i) => (new Preview(games[i % games.Count], t.Design, 112) as Control, t.Title, t.On, (Action)t.Use)))));
        Add(Kit.Line(L("Hüllen und Discs", "Cases and discs"), L("Eine einzelne Hülle gestaltest du auf der Seite des Spiels unter „Gestalten“.", "You design the case of a single game on its page, under “Customize”."), Kit.Button(L("Gestalten …", "Design…"), null, Look.Soft, () => Window.Show(new Designer(null)), 13)));
        Add(Kit.Line(L("Von einem Freund", "From a friend"), L("Looks, Hüllen, Spiele und Sammlungen kommen als verpackte Disc.", "Looks, cases, games and collections arrive as a packaged disc."), Small(L("Öffnen …", "Open…"), () => Window.Show(new OpenDialog()))));
        var made = S.Designs.Keys.Union(S.Stickers.Keys).Count();
        if (made > 0) Add(Kit.Line(L($"Eigene Hüllen: {made}", $"Cases of their own: {made}"), null, Kit.Button(L("Alle zurücksetzen …", "Reset All…"), null, Look.Soft, () =>
            Window.Show(new Dialog(L("Alle eigenen Hüllen zurücksetzen?", "Reset all individual cases?"), Kit.T(L("Alle Spiele sehen dann wieder gleich aus.", "All games will look the same again."), 14.5, FontWeight.Normal, 0.8, true), (L("Zurücksetzen", "Reset"), () => Set(() => { S.Designs = []; S.Stickers = []; })), (L("Abbrechen", "Cancel"), null))), 13)));
        Add(Kit.Line(L("Spiegelung", "Reflection"), null, Kit.Choice<ShelfFloor>([(ShelfFloor.Off, L("Aus", "Off")), (ShelfFloor.Soft, L("Sanft", "Soft")), (ShelfFloor.Strong, L("Stark", "Strong"))], S.ShelfFloor, v => Set(() => S.ShelfFloor = v))),
            Kit.Line(L("Abstand", "Spacing"), null, Kit.Choice<ShelfSpacing>([(ShelfSpacing.Tight, L("Eng", "Close")), (ShelfSpacing.Normal, L("Normal", "Standard")), (ShelfSpacing.Wide, L("Weit", "Wide"))], S.ShelfSpacing, v => Set(() => S.ShelfSpacing = v))),
            Kit.Line(L("Neigung", "Tilt"), null, Kit.Choice<ShelfLean>([(ShelfLean.Flat, L("Flach", "Flat")), (ShelfLean.Normal, L("Normal", "Standard")), (ShelfLean.Steep, L("Stark", "Strong"))], S.ShelfLean, v => Set(() => S.ShelfLean = v))),
            Kit.Line(L("Disc schaut heraus", "Disc shows beside its case"), null, Kit.Switch(S.ShelfDisc, on => Set(() => S.ShelfDisc = on))));
        if (S.ShelfDisc) Add(Kit.Line(L("Disc dreht sich", "Disc spins"), null, Kit.Choice<ShelfSpin>([(ShelfSpin.Still, L("Steht", "Still")), (ShelfSpin.Slow, L("Langsam", "Slow")), (ShelfSpin.Normal, L("Normal", "Standard")), (ShelfSpin.Fast, L("Schnell", "Fast"))], S.ShelfSpin, v => Set(() => S.ShelfSpin = v))));
        Add(Kit.Line(L("Hintergrund", "Background"), null, Kit.Choice<BackdropStyle>([(BackdropStyle.Picture, L("Spielbild", "Game picture")), (BackdropStyle.Blurred, L("Verschwommen", "Blurred")), (BackdropStyle.Colors, L("Farben", "Colors")), (BackdropStyle.Own, L("Eigenes Bild", "Your own")), (BackdropStyle.Black, L("Schwarz", "Black"))], S.Backdrop, b => { if (b == BackdropStyle.Own && !File.Exists(S.OwnBackdrop)) { Show(false); Pick.Backdrop(); } else Set(() => S.Backdrop = b); })));
        if (S.Backdrop == BackdropStyle.Own) Add(Kit.Line(L("Eigenes Bild", "Your own"), null, Kit.Button(L("Anderes Bild …", "Another Picture…"), null, Look.Soft, Pick.Backdrop, 13)));
        if (S.Backdrop != BackdropStyle.Black) Add(Kit.Line(L("Helligkeit", "Brightness"), null, Kit.Choice<BackdropLight>([(BackdropLight.Dark, L("Dunkel", "Dark")), (BackdropLight.Normal, L("Normal", "Standard")), (BackdropLight.Bright, L("Hell", "Bright"))], S.BackdropLight, v => Set(() => S.BackdropLight = v))));
        Add(Kit.Line(L("Textgröße", "Text size"), null, Kit.Choice<double>([(1, L("Normal", "Standard")), (1.12, L("Groß", "Large")), (1.25, L("Sehr groß", "Larger"))], S.TextSize, t => Set(() => S.TextSize = t))),
            Kit.Line(L("Bewegung", "Motion"), Clock.Still ? L("In Windows sind die Animationseffekte aus, deshalb bewegt sich nichts.", "Animation effects are off in Windows, so nothing moves.") : L("Drehende Discs, gleitende Seiten und fliegende Hüllen.", "Spinning discs, gliding pages and flying cases."), Kit.Switch(S.Motion, on => { S.Motion = on; Settings.Save(false); })),
            Kit.Line(L("Öffnen", "Opening"), null, Kit.Choice<OpeningStyle>([(OpeningStyle.Changing, L("Wechselnd", "Changing")), (OpeningStyle.Focus, L("Schärfe", "Focus")), (OpeningStyle.Turn, L("Drehen", "Turn")), (OpeningStyle.Rise, L("Aufsteigen", "Rise")), (OpeningStyle.Fade, L("Kurz einblenden", "Short fade"))], S.Opening, o => { S.Opening = o; Settings.Save(false); })),
            Kit.Line(L("Ton beim Öffnen", "Opening sound"), null, Kit.Switch(S.OpeningSound, on => { S.OpeningSound = on; Settings.Save(false); })));
    }
    private static Control Choices(IEnumerable<(Control Picture, string Name, bool On, Action Do)> all)
    {
        // A small window takes a second line; the margins take back the gap after the last one.
        var row = new WrapPanel { Margin = new(0, 0, -22, -14) };
        foreach (var (p, name, on, act) in all)
            row.Children.Add(new Tap(Kit.Col(9, p, Kit.T(name, 12.5, on ? FontWeight.Bold : FontWeight.Medium, on ? 1 : 0.65).With(t => t.HorizontalAlignment = HorizontalAlignment.Center)).With(c => c.Opacity = on ? 1 : 0.75), Look.Picture, act) { Game = null, Margin = new(0, 0, 22, 14) });
        return row;
    }

    private void Stores()
    {
        Add(Kit.Title(L("Shops", "Stores")), Kit.T(L("Medium liest nur, was die Programme der Shops auf diesem PC abgelegt haben. Es ändert dort nichts.", "Medium only reads what the stores’ own programs left on this PC. It changes nothing there."), 14, FontWeight.Normal, 0.68, true));
        var lib = Library.Now;
        string Found(Store s) { var n = lib.Games.Count(g => g.Store == s && g.Installed); return n == 0 ? L("Keine installierten Spiele gefunden", "No installed games found") : n == 1 ? L("1 Spiel installiert", "1 game installed") : L($"{n} Spiele installiert", $"{n} games installed"); }
        var signed = SteamAccount.SignedIn;
        Add(Kit.Line("Steam", signed ? L($"Verbunden als {S.SteamAccount}. {Found(Store.Steam)}.", $"Connected as {S.SteamAccount}. {Found(Store.Steam)}.") : Found(Store.Steam) + L(". Verbinde dich, dann siehst du auch alles Übrige aus deinem Konto und was deine Steam-Familie dir leiht.", ". Connect to also see the rest of your account and what your Steam family lends you."),
            signed ? Kit.Button(L("Trennen", "Disconnect"), null, Look.Soft, () => { SteamAccount.SignOut(); lib.ForgetOwned(); Show(); }, 13) : Kit.Button(L("Verbinden", "Connect"), "qrcode", Look.Soft, () => Window.Show(new SteamSignIn()), 13)));
        if (ShopWeb.Known) Add(Kit.Line(L("Steams Shop in Medium", "Steam’s shop in Medium"), L("Merkt sich deine Anmeldung beim Kaufen, getrennt vom Browser.", "Remembers your sign-in for buying, apart from your browser."), Kit.Button(L("Vergessen", "Forget"), null, Look.Soft, () => { ShopWeb.Forget(); Show(); }, 13)));
        if (signed) Add(Kit.Line(L("Steam-Familie", "Steam family"), lib.Lent > 0 ? lib.Lent == 1 ? L("1 Spiel geliehen", "1 game lent to you") : L($"{lib.Lent} Spiele geliehen", $"{lib.Lent} games lent to you")
            : lib.FamilyAnswered switch { null => L("Medium fragt Steam noch.", "Medium is still asking Steam."), false => L("Steam hat nicht geantwortet. „Neu suchen“ fragt noch einmal.", "Steam did not answer. “Search again” asks once more."),
                _ => SteamAccount.InFamily == true ? L("Deine Familie verleiht gerade keine Spiele.", "Your family lends no games right now.") : L("Dieses Konto ist in keiner Steam-Familie.", "This account is in no Steam family.") }, new Panel()));
        foreach (var (s, home) in new[] { (Store.Epic, "https://store.epicgames.com"), (Store.Gog, "https://www.gog.com"), (Store.Itch, "https://itch.io") })
            Add(Kit.Line(s.Title(), Found(s), Kit.Button(L("Website", "Website"), "globe", Look.Soft, () => Opener.Open(home), 13)));
        // Every launcher Medium knows would be a long list: those with games stand here, the others in one line.
        var more = Enum.GetValues<Store>().Where(s => s > Store.Own).ToList();
        foreach (var s in more.Where(s => lib.Games.Any(g => g.Store == s && g.Installed))) Add(Kit.Line(s.Title(), Found(s), new Panel()));
        var others = more.Where(s => s != Store.Solo && !lib.Games.Any(g => g.Store == s && g.Installed)).Select(s => s.Title()).ToList();
        string Listing(string and) => others.Count == 1 ? others[0] : string.Join(", ", others.SkipLast(1)) + $" {and} {others[^1]}";
        if (others.Count > 0) Add(Kit.Line(L("Weitere Launcher", "More launchers"), L($"Medium findet auch installierte Spiele von {Listing(L("und", "and"))}.", $"Medium also finds installed games from {Listing(L("und", "and"))}."), new Panel()));
        Add(Kit.Line(L("Eigene Programme", "Your own programs"), lib.Mine.Own.Count == 0 ? L("Jedes Spiel mit einer .exe geht.", "Any game with an .exe works.") : lib.Mine.Own.Count == 1 ? L("1 Programm", "1 program") : L($"{lib.Mine.Own.Count} Programme", $"{lib.Mine.Own.Count} programs"), Kit.Button(L("Hinzufügen", "Add"), "plus", Look.Soft, Pick.Program, 13)),
            Kit.Line(L("Neu suchen", "Search again"), L("Medium macht das auch von selbst, wenn du zurückkommst.", "Medium also does this by itself when you come back."), Kit.Button(L("Suchen", "Search"), "arrow.clockwise", Look.Soft, async () => { await lib.Refresh(true); if (Topic == "stores") Show(); }, 13)));
        if (lib.Mine.Hidden.Count > 0) Add(Kit.Line(L("Ausgeblendete Spiele", "Hidden games"), $"{lib.Mine.Hidden.Count}", Kit.Button(L("Alle zeigen", "Show All"), null, Look.Soft, () => { lib.ShowAll(); Show(); }, 13)));
    }

    private void Speed()
    {
        Add(Kit.Title(L("Leistung", "Performance")), Kit.T(L("Was Medium für deine Spiele tut, solange sie laufen. Danach ist alles wieder wie vorher.", "What Medium does for your games while they run. Afterwards everything is as before."), 14, FontWeight.Normal, 0.68, true), Introduction.Speed(),
            Kit.Line(L("Spielmodus von Windows", "Windows Game Mode"), Boost.GameMode ? L("Eingeschaltet. Windows aktiviert ihn bei Spielen von selbst.", "On. Windows uses it for games by itself.") : L("Ausgeschaltet. Mit ihm stört Windows beim Spielen weniger.", "Off. With it Windows gets in the way less while you play."), Kit.Button(L("In Windows öffnen", "Open in Windows"), "gearshape", Look.Soft, () => Opener.Open(Opener.GameMode), 13)),
            Kit.T(L("Spiele mit Schutz vor Schummeln (Easy Anti-Cheat, BattlEye) fasst Medium nicht an. Wie viel das alles bringt, hängt vom PC ab: am meisten, wenn nebenher viel läuft.", "Medium leaves games with anti-cheat protection (Easy Anti-Cheat, BattlEye) alone. How much all this helps depends on the PC: most when a lot runs beside the game."), 13, FontWeight.Normal, 0.6, true));
    }

    private void Likes()
    {
        var t = S.Taste;
        Add(Kit.Title(L("Dein Geschmack", "Your Taste")), Kit.T(L("Danach sucht Medium Spiele für dich aus. Deine Antworten bleiben auf diesem PC.", "Medium picks games for you by this. Your answers stay on this PC."), 14, FontWeight.Normal, 0.68, true));
        if (t.Empty) Add(Kit.T(L("Du hast noch nichts gewählt.", "You have not chosen anything yet."), 15, FontWeight.Medium, 0.8));
        else
        {
            var all = TasteWords.Groups.SelectMany(g => g.Tags).ToDictionary(x => x.Id, x => x.Name);
            var words = new WrapPanel();
            foreach (var n in t.Genres.Select(g => g.Title()).Concat(t.Tags.Select(x => all.GetValueOrDefault(x)).OfType<string>())) words.Children.Add(new Border { Background = Kit.White(0.12), CornerRadius = new(15), Padding = new(13, 6), Margin = new(0, 0, 8, 8), Child = Kit.T(n, 13, FontWeight.SemiBold) });
            Add(words);
        }
        Add(Kit.Button(L("Einführung noch einmal ansehen", "Show the Introduction Again"), "arrow.counterclockwise", Look.Soft, Window.Introduce, 13));
    }

    private void Stats()
    {
        var games = Library.Now.Games; var played = games.Where(g => g.Minutes > 0).OrderByDescending(g => g.Minutes).ToList(); var minutes = played.Sum(g => g.Minutes); var hours = minutes / 60;
        Add(Kit.Title(L("Statistik", "Statistics")));
        if (minutes == 0) { Add(Kit.T(L("Noch keine Spielzeit. Spiel eine Runde, dann siehst du hier, wohin deine Stunden gehen.", "No play time yet. Play a round, then you will see here where your hours go."), 14.5, FontWeight.Normal, 0.75, true)); return; }
        var days = minutes / 1440;
        Add(Kit.Col(0, Kit.T(L("Du hast bisher", "So far you have spent"), 16, FontWeight.Normal, 0.7), Kit.Title(minutes == 1 ? L("1 Minute", "1 minute") : hours == 0 ? L($"{minutes} Minuten", $"{minutes} minutes") : hours == 1 ? L("1 Stunde", "1 hour") : L($"{hours.ToString("N0", Culture)} Stunden", $"{hours.ToString("N0", Culture)} hours"), 54),
            Kit.T((played.Count == 1 ? L("mit einem Spiel verbracht.", "in one game.") : L($"mit {played.Count} Spielen verbracht.", $"in {played.Count} games.")) + (days < 2 ? "" : L($" Das sind {days.ToString("N0", Culture)} ganze Tage.", $" That is {days.ToString("N0", Culture)} whole days.")), 16, FontWeight.Normal, 0.7)));
        var week = PlayLog.Now.Week(DateTime.Now); var most = Math.Max(1, week.Max(d => d.Minutes));
        if (week.Any(d => d.Minutes > 0))
        {
            var row = Kit.Row(14);
            foreach (var (day, m) in week)
                row.Children.Add(Kit.Col(6, new Panel { Height = 96, Width = 44, Children = { new Border { Height = Math.Max(4, 92.0 * m / most), CornerRadius = new(8), Background = Kit.White(m > 0 ? 0.85 : 0.14), VerticalAlignment = VerticalAlignment.Bottom } } }, Kit.T(day.ToString("ddd", Culture), 12, FontWeight.SemiBold, 0.65).With(x => x.HorizontalAlignment = HorizontalAlignment.Center), Kit.T(m == 0 ? "" : m < 60 ? L($"{m} Min.", $"{m} min") : L($"{(m / 60.0).ToString("0.#", Culture)} Std.", $"{(m / 60.0).ToString("0.#", Culture)} h"), 11.5, FontWeight.Medium, 0.55).With(x => x.HorizontalAlignment = HorizontalAlignment.Center)));
            Add(Kit.T(L("Diese Woche, mit Medium gespielt", "This Week, Played Through Medium"), 17, FontWeight.Bold).Margin(0, 10, 0, 0), row);
        }
        Add(Kit.T(L("Meistgespielt", "Most Played"), 17, FontWeight.Bold).Margin(0, 10, 0, 0));
        var col = Kit.Col(2); col.Margin = new(-12, 0);
        foreach (var g in played.Take(8)) col.Children.Add(Line(g, Played(g.Minutes).Replace(L(" gespielt", " played"), ""), g.Minutes / (double)played[0].Minutes));
        Add(col);
        var never = games.Count(g => g is { Minutes: 0, LastPlayed: null });
        if (never > 0) Add(Kit.Line(never == 1 ? L("Ein Spiel hast du noch nie gestartet", "You have never started one of your games") : L($"{never} Spiele hast du noch nie gestartet", $"You have never started {never} of your games"), null, Kit.Button(L("Such mir was aus", "Pick for Me"), "dice", Look.Soft, () => Window.Show(new Tonight()), 13)));
        Add(Kit.T(L("Die Zeiten kommen von Steam. Bei anderen Spielen zählt Medium selbst mit.", "The times come from Steam. For other games Medium counts itself."), 12.5, FontWeight.Normal, 0.55, true));
    }
    private static Tap Line(Game g, string right, double part)
    {
        var bar = new Border { Height = 4, CornerRadius = new(2), Background = Kit.White(0.8), HorizontalAlignment = HorizontalAlignment.Left };
        var words = Kit.Col(7, Kit.T(g.Name, 14.5, FontWeight.SemiBold), bar); words.VerticalAlignment = VerticalAlignment.Center; words.Margin = new(0, 0, 18, 0);
        words.SizeChanged += (_, e) => bar.Width = Math.Max(4, Math.Min(300, e.NewSize.Width) * part);
        var row = new Grid { ColumnDefinitions = new("108,*,Auto") }; Grid.SetColumn(words, 1);
        row.Children.Add(Kit.Art(g, true, 92, 43, 7).With(a => a.HorizontalAlignment = HorizontalAlignment.Left)); row.Children.Add(words); row.Children.Add(Kit.T(right, 13.5, FontWeight.SemiBold, 0.7).With(t => Grid.SetColumn(t, 2)));
        return new Tap(row, Look.Bare, () => Window.Open(g)) { Corner = 14, Inset = new(12, 8), Game = g };
    }

    /// <summary>Installed games that nobody has touched for two months, the largest first.</summary>
    private void Storage()
    {
        Add(Kit.Title(L("Speicher", "Storage")));
        var all = Library.Now.Games.Where(g => g is { Installed: true, Size: > 0 }).ToList();
        Add(Kit.T(all.Count == 0 ? L("Medium kennt von keinem Spiel die Größe.", "Medium does not know the size of any game.") : L($"Deine Spiele belegen {Size(all.Sum(g => g.Size))}. Bei eigenen Programmen kennt Medium die Größe nicht.", $"Your games take up {Size(all.Sum(g => g.Size))}. For your own programs Medium does not know the size."), 14.5, FontWeight.Normal, 0.75, true));
        var old = all.Where(g => g.LastPlayed is null || DateTime.Now - g.LastPlayed > TimeSpan.FromDays(60)).OrderByDescending(g => g.Size).Take(10).ToList();
        void List(string title, List<Game> some)
        {
            if (some.Count == 0) return;
            var col = Kit.Col(2); col.Margin = new(-12, 0);
            foreach (var g in some) col.Children.Add(Line(g, Size(g.Size), g.Size / (double)some[0].Size));
            Add(Kit.T(title, 17, FontWeight.Bold).Margin(0, 10, 0, 0), col);
        }
        List(L("Lange nicht angerührt", "Not Played in a While"), old);
        List(L("Am größten", "Largest"), [.. all.Except(old).OrderByDescending(g => g.Size).Take(6)]);
        if (all.Count > 0) Add(Kit.T(L("Auf der Seite eines Steam-Spiels steht unter „Mehr“ das Deinstallieren.", "On a Steam game’s page, uninstalling is under “More”."), 12.5, FontWeight.Normal, 0.55, true));
    }

    private void Playing()
    {
        Add(Kit.Title(L("Spielen", "Playing")),
            Kit.Line(L("Beim Spielen minimieren", "Minimize while playing"), L("Medium kommt zurück, wenn das Spiel endet.", "Medium comes back when the game ends."), Kit.Switch(S.Minimize, on => { S.Minimize = on; Settings.Save(false); })),
            Discord.App == "" ? null : Kit.Line(L("Auf Discord zeigen, was du spielst", "Show what you play on Discord"), L("Name, Bild und Spielzeit, solange das Spiel läuft und Discord offen ist.", "Its name, picture and play time, while it runs and Discord is open."), Kit.Switch(S.DiscordStatus, on => { S.DiscordStatus = on; Settings.Save(false); Discord.Look(); })),
            Kit.Line(L("Big Picture mit Controller", "Big Picture with a controller"), L("Öffnet sich, sobald du einen Controller verbindest.", "Opens as soon as you connect a controller."), Kit.Switch(S.BigPictureOnPad, on => { S.BigPictureOnPad = on; Settings.Save(false); })),
            Kit.Line("Controller", Window.Pad.Connected ? L("Verbunden", "Connected") : L("Keiner verbunden. Xbox-Controller gehen sofort, andere über Steam.", "None connected. Xbox controllers work right away, others through Steam."), new Panel()),
            Kit.Line(L("Vor leerem Controller warnen", "Warn about a low controller battery"), L("Windows meldet sich einmal, wenn der Akku fast leer ist, auch im Spiel.", "Windows tells you once when its battery is almost empty, also during a game."), Kit.Switch(S.TellBattery, on => { S.TellBattery = on; Settings.Save(false); })),
            Kit.Line(L("Handy", "Phone"), L("Mit der Medium-App für Android: Spiele starten, stöbern und das Handy als Controller benutzen.", "With the Medium app for Android: start games, browse, and use the phone as a controller."), Kit.Button(L("Verbinden", "Connect"), "qrcode", Look.Soft, () => Window.Show(new PhonePairing()), 13)));
        foreach (var p in PhoneLink.Now.Phones.ToList())
            Add(Kit.Line(p.Name, PhoneLink.Now.IsConnected(p) ? L("Verbunden", "Connected") : L("Gekoppelt", "Paired"), Kit.Button(L("Entfernen", "Remove"), null, Look.Soft, () => PhoneLink.Now.Forget(p), 13)));
        // The driver is the user's own choice: Medium only shows where it is.
        if (PhoneLink.Now.Phones.Count > 0)
            Add(Kit.Line(L("Handy in Spielen", "Phone in games"), VirtualPad.Present ? L("Der Treiber ViGEmBus ist da: Spiele sehen das Handy als Xbox-Controller. Manche Anti-Cheat-Programme mögen das nicht.", "The ViGEmBus driver is installed: games see the phone as an Xbox controller. Some anti-cheat programs object to that.")
                : L("Dafür braucht Windows den kostenlosen Treiber ViGEmBus. Er wird nicht mehr weiterentwickelt, und manche Anti-Cheat-Programme mögen ihn nicht. Ohne ihn steuert das Handy nur Medium.", "Windows needs the free ViGEmBus driver for this. It is no longer developed, and some anti-cheat programs object to it. Without it the phone controls Medium only."),
                VirtualPad.Present ? new Panel() : Kit.Button(L("Ansehen", "View"), null, Look.Soft, () => Opener.Open("https://github.com/nefarius/ViGEmBus/releases"), 13)));
        Add(Kit.T(L("Tasten", "Keys"), 15, FontWeight.Bold).Margin(0, 10, 0, 0));
        foreach (var (k, what) in new[] { (L("Pfeile, WASD", "Arrows, WASD"), L("Bewegen", "Move")), (L("Eingabe", "Enter"), L("Auswählen oder spielen", "Select or play")), ("Esc", L("Zurück", "Back")), ("Tab", L("Seite wechseln", "Switch page")), ("Y", L("Zur Spielseite", "Go to game page")), ("X", L("Favorit", "Favorite")), (L("Strg F", "Ctrl F"), L("Suchen", "Search")), ("F11", "Big Picture") })
            Add(new Grid { ColumnDefinitions = new("170,*"), Children = { Kit.T(k, 14, FontWeight.SemiBold), Kit.T(what, 14, FontWeight.Normal, 0.7).With(t => Grid.SetColumn(t, 1)) } });
        body.Spacing = 14;
    }

    private void General()
    {
        // Counting and deleting thousands of files takes a moment: not on the window's thread.
        var used = Kit.T(L("Wird gezählt …", "Counting…"), 13, FontWeight.Normal, 0.6, true);
        async void Count() { var n = await Task.Run(Pictures.Used); used.Text = L($"{Size(n)}. Medium lädt sie neu, wenn es sie braucht.", $"{Size(n)}. Medium downloads them again when needed."); }
        Count();
        Add(Kit.Title(L("Allgemein", "General")),
            Kit.Line(L("Sprache", "Language"), null, Kit.Choice<string>([("", L("Wie Windows", "Same as Windows")), ("de", "Deutsch"), ("en", "English")], S.Language, l => Set(() => { S.Language = l; Text.Use(l); SteamShop.Forget(); Offers.Forget(); }))),
            Kit.Line(L("Preise", "Prices"), L("Für welches Land der Shop Preise zeigt. Kaufen kannst du nur im Land deines Steam-Kontos.", "Which country’s prices the shop shows. You can only buy in the country of your Steam account."),
                Kit.Button(S.PriceCountry == "" ? L($"Wie Windows ({PriceRegion.Name(Web.Country)})", $"Same as Windows ({PriceRegion.Name(Web.Country)})") : PriceRegion.Name(S.PriceCountry), "globe", Look.Soft, Countries, 13)),
            Kit.Line(L("Bei Angeboten Bescheid sagen", "Tell me about sales"), L("Windows meldet sich, wenn etwas von deiner Wunschliste günstiger wird. Dafür muss Medium offen sein.", "Windows tells you when something on your wishlist gets cheaper. Medium has to be open for that."), Kit.Switch(S.TellSales, on => { S.TellSales = on; Settings.Save(false); })),
            Kit.LineOf(L("Spielbilder", "Game art"), used, Kit.Button(L("Löschen", "Delete"), "trash", Look.Soft, async () => { used.Text = L("Wird gelöscht …", "Deleting…"); await Pictures.Empty(); Backdrop.Forget(); Count(); }, 13)),
            Kit.Line(L("Daten von Medium", "Medium’s data"), Paths.Home, Kit.Button(L("Öffnen", "Open"), "folder", Look.Soft, () => Opener.Folder(Paths.Home), 13)));
        Versions();
        Add(Kit.Line(L("Feedback an den Entwickler", "Feedback for the developer"), L("Eine Idee, ein Lob oder etwas, das nicht klappt.", "An idea, praise or something that doesn’t work."), Kit.Button(L("Schreiben", "Write"), null, Look.Soft, () => Window.Show(new ProblemDialog(null)), 13)));
        Add(Kit.Line(L("Medium auf Discord", "Medium on Discord"), L("Fragen, Ideen und Leute zum Mitspielen.", "Questions, ideas and people to play with."), Kit.Button(L("Beitreten", "Join"), null, Look.Soft, () => Opener.Open("https://discord.gg/5yNquwsZMH"), 13)));
    }

    /// <summary>The answer of the last press on "Look Now".</summary>
    private string looked = "";
    private bool looking;
    private void Versions()
    {
        var state = Kit.T(looked, 12.5, FontWeight.Normal, 0.62, true);
        Add(Kit.Line(L("Nach Updates suchen", "Look for updates"), L("Bei jedem Öffnen und jede Stunde. Installiert wird erst, wenn du es willst.", "Every time you open Medium, and every hour. Nothing installs until you say so."), Kit.Switch(S.LookForUpdates, on => { S.LookForUpdates = on; Settings.Save(false); })),
            Kit.LineOf($"Version {Updates.Current}", state, Kit.Button(L("Jetzt suchen", "Look Now"), "arrow.clockwise", Look.Soft, async () =>
            {
                if (looking) return;
                looking = true; looked = state.Text = L("Wird gesucht …", "Looking…");
                var answered = await Updater.Look();
                looking = false;
                looked = !answered ? L("Gerade ließ sich nicht nach Updates suchen.", "Could not look for updates right now.") : Updater.Found is null ? L("Du hast die neueste Version.", "You have the latest version.") : "";
                if (Topic == "general") Show(false);
                if (answered && Updater.Found is { } r && Window.Page == this) Window.Show(new UpdateOffer(r));
            }, 13), name => BlankDisc.Small(name, () => Window.Show(new BlankDisc()))));
        if (InstallOffer.Fits) Add(Kit.Line(L("Medium installieren", "Install Medium"), L("Mit Symbol auf dem Desktop und im Startmenü.", "With an icon on the desktop and in the Start menu."), Kit.Button(L("Installieren", "Install"), null, Look.Soft, InstallOffer.Now, 13)));
        Add(Kit.Line(L("Neuigkeiten", "What’s New"), L("Was mit jeder Version dazugekommen ist.", "What came with each version."), Kit.Button(L("Ansehen", "View"), null, Look.Soft, () => Window.Show(new NewsDialog(L("Neuigkeiten", "What’s New"), Medium.News.All)), 13)));
        if (Updater.Found is { } found) Add(Kit.Line(L($"Medium {found.Version} ist da", $"Medium {found.Version} is here"), Size(found.Size), Kit.Button(L("Aktualisieren", "Update"), "arrow.down.circle", Look.Soft, () => Updater.Install(found), 13)));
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
        Control Words(string s) { var w = Kit.T(s, 15.5, FontWeight.Normal, 0.92, true); w.LineHeight = 23; return w; }
        var by = Kit.T(L("Vom Entwickler von Medium", "From the developer of Medium"), 13.5, FontWeight.SemiBold, 0.62);
        Add(Kit.Col(14, Kit.Title(L("Deine Daten gehören dir.", "Your data is yours."), 32), Words(L("Ich halte nichts davon, Daten über Menschen zu sammeln. Daten sind wichtig, und sie gehören dem, um den es geht. Deshalb hat Medium keine Werbung, kein Tracking, kein eigenes Konto und keinen Server, der etwas über dich erfahren könnte.", "I don’t believe in collecting data about people. Data matters, and it belongs to the person it is about. That’s why Medium has no ads, no tracking, no account of its own and no server that could learn anything about you.")),
            Words(L("Ich will dir nichts verkaufen, und ich verkaufe nichts über dich. Ich möchte Produkte machen, die wirklich helfen und die Menschen gern benutzen.", "I don’t want to sell you anything, and I don’t sell anything about you. I want to make products that actually help and that people enjoy using.")),
            Words(L("Wenn etwas kaputtgeht, hilft mir ein Bericht, es zu reparieren. Er geht nur mit deinem Ja raus, und du entscheidest hier, was drinstehen darf.", "When something breaks, a report helps me fix it. It only goes out with your yes, and you decide here what may be in it.")), by).With(c => { c.MaxWidth = 600; c.HorizontalAlignment = Avalonia.Layout.HorizontalAlignment.Left; c.Margin = new(0, 0, 0, 16); }));
        Add(Kit.Line(L("Wie Medium entsteht", "How Medium is made"), L("Mit KI, als Hobby und dank vieler anderer.", "With AI, as a hobby, and thanks to many others."), Kit.Button(L("Lesen", "Read"), null, Look.Soft, () => Window.Show(new LetterDialog()), 13)));
        Add(Kit.Line(L("Berichte an den Entwickler", "Reports to the developer"), ReportChoice.Summary, Kit.Button(L("Auswählen", "Choose"), null, Look.Soft, () => Window.Show(new ReportSettings(new(), () => { if (Topic == "privacy") Show(false); })), 13)));
        if (Settings.Now is { ReportNumbered: true, ReportNumber: { Length: > 0 } number })
            Add(Kit.Line(L("Zufällige Nummer", "Random number"), number, Kit.Button(L("Neu erzeugen", "Renew"), null, Look.Soft, () => { Settings.Now.ReportNumber = Reports.Roll(); Settings.Save(false); if (Topic == "privacy") Show(false); }, 13)));
        Add(Kit.Line(L("Fragen, wenn etwas schiefgeht", "Ask when something goes wrong"), L("Nach einem Absturz oder gescheiterten Start, wenn solche Berichte aus sind. Du siehst den Bericht vorher.", "After a crash or failed start, while such reports are off. You see the report first."), Kit.Switch(Settings.Now.AskAfterTrouble, on => { Settings.Now.AskAfterTrouble = on; Settings.Save(false); })));
        Add(Kit.Line(L("Feedback und Probleme", "Feedback and problems"), L("Sag mir, was fehlt, was dir gefällt oder was nicht klappt. Geht auch, wenn Berichte aus sind.", "Tell me what’s missing, what you like or what doesn’t work. Also possible while reports are off."), Kit.Button(L("Schreiben", "Write"), null, Look.Soft, () => Window.Show(new ProblemDialog(null)), 13)));
        Add(Kit.Line(L("Alles im Einzelnen", "Everything in detail"), L("Was Medium speichert und womit es sich verbindet.", "What Medium stores and what it connects to."), Kit.Button(L("Ansehen", "View"), null, Look.Soft, () => Opener.Open(Project + "/blob/main/windows/docs/privacy.md"), 13)));
        Add(Letter.Thanks().With(c => { c.MaxWidth = 600; c.HorizontalAlignment = Avalonia.Layout.HorizontalAlignment.Left; c.Margin = new(0, 20, 0, 0); }));
    }

    private void Helps()
    {
        foreach (var p in Help.All) Add(HelpDialog.Words(p));
        Add(Kit.Col(14, Kit.T(L("Mehr Hilfe", "More help"), 20, FontWeight.Bold), Kit.Row(10, Kit.Button(L("Steams Hilfe zu Käufen", "Steam’s Help with Purchases"), null, Look.Soft, () => Opener.Open("https://help.steampowered.com/"), 13), Kit.Button(L("Auf Discord fragen", "Ask on Discord"), null, Look.Soft, () => Opener.Open("https://discord.gg/5yNquwsZMH"), 13)),
            Kit.T(L("Medium ist ein unabhängiges Projekt und gehört nicht zu Valve, Epic Games, GOG, PayPal oder CheapShark.", "Medium is an independent project and not affiliated with Valve, Epic Games, GOG, PayPal or CheapShark."), 13, FontWeight.Normal, 0.62, true)));
    }

    private void About()
    {
        body.Spacing = 20;
        Add(Kit.Title(L("Über Medium", "About Medium")), Kit.T(L("Medium für Windows ", "Medium for Windows ") + Assembly.GetExecutingAssembly().GetName().Version?.ToString(3), 15, FontWeight.SemiBold),
            Kit.T(L("Alle deine Spiele an einem Ort. Diese Ausgabe übersetzt nichts: Windows-Spiele laufen hier von selbst. Medium für den Mac macht sie auch auf Apple-Chips spielbar.", "All your games in one place. This edition translates nothing: Windows games run here by themselves. Medium for the Mac also makes them playable on Apple silicon."), 14.5, FontWeight.Normal, 0.82, true),
            Kit.T(L("Medium gehört nicht zu Valve, Epic Games, GOG oder itch.io. Namen und Bilder der Spiele gehören ihren Rechteinhabern.", "Medium is not affiliated with Valve, Epic Games, GOG or itch.io. Names and pictures of games belong to their owners."), 13, FontWeight.Normal, 0.6, true),
            Kit.T(L("Quelltext unter der MIT-Lizenz. Medium steht auf der Arbeit vieler anderer, von .NET und Avalonia bis zu den Icons und dem Ton am Anfang.", "Source code under the MIT license. Medium stands on the work of many others, from .NET and Avalonia to the icons and the opening sound."), 13, FontWeight.Normal, 0.6, true),
            Kit.Row(10, Kit.Button(L("Mitwirkende", "Credits"), "heart", Look.Soft, () => Opener.Open(Project + "/blob/main/CREDITS.md"), 13.5),
                Kit.Button(L("Projekt auf GitHub", "Project on GitHub"), "globe", Look.Soft, () => Opener.Open(Project), 13.5)));
    }
}

