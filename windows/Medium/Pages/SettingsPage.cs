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
    private static Settings S => Settings.Now;
    public SettingsPage(string topic = "look")
    {
        Topic = topic;
        body.MaxWidth = 600; body.HorizontalAlignment = HorizontalAlignment.Stretch;
        var g = new Grid { ColumnDefinitions = new("200,56,*"), MaxWidth = 900 };
        topics.VerticalAlignment = VerticalAlignment.Top;
        var right = list = new Scroller(body.With(b => b.Margin = new(0, 88, 14, 70))); Grid.SetColumn(right, 2);
        g.Children.Add(topics.Margin(0, 92, 0, 0)); g.Children.Add(right);
        Children.Add(g.With(x => x.Margin = new(48, 0)));
        Fill();
    }
    public override Page Fresh() => new SettingsPage(Topic);
    public override void Came() { Updater.Changed += Found; Library.Now.Changed += News; Window.Pad.Changed += Controller; PhoneLink.Now.Changed += Controller; }
    public override void Left() { Updater.Changed -= Found; Library.Now.Changed -= News; Window.Pad.Changed -= Controller; PhoneLink.Now.Changed -= Controller; }
    private void News() { if (Topic is "stores" or "stats" or "storage") Show(false); }
    private void Found() { if (Topic == "general") Show(false); }
    private void Controller() { if (Topic == "play") Show(false); }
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
        foreach (var (id, name) in new[] { ("look", L("Aussehen", "Look")), ("speed", L("Leistung", "Performance")), ("play", L("Spielen", "Playing")), ("taste", L("Dein Geschmack", "Your Taste")), ("stats", L("Statistik", "Statistics")), ("storage", L("Speicher", "Storage")), ("stores", L("Shops", "Stores")), ("general", L("Allgemein", "General")), ("about", L("Über Medium", "About Medium")) })
        {
            var t = new Tap(Kit.T(name, 14.5, FontWeight.SemiBold), Look.Bare, null) { Height = 36, Corner = 10, Inset = new(13, 0), On = id == Topic };
            t.Press = () => { Topic = id; foreach (var o in topics.Children.OfType<Tap>()) o.On = o == t; list.Jump(0); Show(); body.Appear(0.3, 14); };
            topics.Children.Add(t);
        }
        Show();
    }
    private static void Set(Action change) { change(); Settings.Save(); }
    private void Add(params Control?[] all) { foreach (var c in all) if (c is not null) body.Children.Add(c); }

    private void Show(bool fresh = true)
    {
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
            case "general": General(); break;
            default: About(); break;
        }
    }

    private void Looks()
    {
        Add(Kit.Title(L("Aussehen", "Look")));
        var g = Window.Home.Flow.Current ?? new Game { Id = "none", Name = "Medium" };
        Add(Kit.T(L("Hüllen", "Cases"), 15, FontWeight.Bold), Choices(Enum.GetValues<CaseStyle>().Select(c => (new Preview(g, c, null) as Control, c switch { CaseStyle.Plain => L("Schlicht", "Plain"), CaseStyle.Console => L("Konsolenhülle", "Console case"), CaseStyle.Jewel => L("CD-Hülle", "CD case"), CaseStyle.Box => L("Pappschachtel", "Cardboard box"), _ => L("Steckmodul", "Cartridge") }, c == S.Case, (Action)(() => Set(() => S.Case = c))))));
        if (S.Case != CaseStyle.Cartridge) Add(Kit.T("Discs", 15, FontWeight.Bold), Choices(Enum.GetValues<DiscStyle>().Select(d => (new Preview(g, null, d) as Control, d switch { DiscStyle.Printed => L("Bedruckt", "Printed"), DiscStyle.Vinyl => "Vinyl", DiscStyle.Clear => L("Klar", "Clear"), _ => "Gold" }, d == S.Disc, (Action)(() => Set(() => S.Disc = d))))));
        Add(Kit.Line(L("Hintergrund", "Background"), null, Kit.Choice<BackdropStyle>([(BackdropStyle.Picture, L("Spielbild", "Game picture")), (BackdropStyle.Blurred, L("Verschwommen", "Blurred")), (BackdropStyle.Colors, L("Farben", "Colors")), (BackdropStyle.Black, L("Schwarz", "Black"))], S.Backdrop, b => Set(() => S.Backdrop = b))),
            Kit.Line(L("Textgröße", "Text size"), null, Kit.Choice<double>([(1, L("Normal", "Standard")), (1.12, L("Groß", "Large")), (1.25, L("Sehr groß", "Larger"))], S.TextSize, t => Set(() => S.TextSize = t))),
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
        Add(Kit.Line("Steam", signed ? L($"Verbunden als {S.SteamAccount}. {Found(Store.Steam)}.", $"Connected as {S.SteamAccount}. {Found(Store.Steam)}.") : Found(Store.Steam),
            signed ? Kit.Button(L("Trennen", "Disconnect"), null, Look.Soft, () => { SteamAccount.SignOut(); lib.ForgetOwned(); Show(); }, 13) : Kit.Button(L("Verbinden", "Connect"), "qrcode", Look.Soft, () => Window.Show(new SteamSignIn()), 13)));
        foreach (var (s, home) in new[] { (Store.Epic, "https://store.epicgames.com"), (Store.Gog, "https://www.gog.com"), (Store.Itch, "https://itch.io") })
            Add(Kit.Line(s.Title(), Found(s), Kit.Button(L("Website", "Website"), "globe", Look.Soft, () => Opener.Open(home), 13)));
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
            Kit.Line(L("Big Picture mit Controller", "Big Picture with a controller"), L("Öffnet sich, sobald du einen Controller verbindest.", "Opens as soon as you connect a controller."), Kit.Switch(S.BigPictureOnPad, on => { S.BigPictureOnPad = on; Settings.Save(false); })),
            Kit.Line("Controller", Window.Pad.Connected ? L("Verbunden", "Connected") : L("Keiner verbunden. Xbox-Controller gehen sofort, andere über Steam.", "None connected. Xbox controllers work right away, others through Steam."), new Panel()),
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
            Kit.LineOf(L("Spielbilder", "Game art"), used, Kit.Button(L("Löschen", "Delete"), "trash", Look.Soft, async () => { used.Text = L("Wird gelöscht …", "Deleting…"); await Pictures.Empty(); Backdrop.Forget(); Count(); }, 13)),
            Kit.Line(L("Daten von Medium", "Medium’s data"), Paths.Home, Kit.Button(L("Öffnen", "Open"), "folder", Look.Soft, () => Opener.Folder(Paths.Home), 13)));
        Versions();
    }

    /// <summary>The answer of the last press on "Look Now".</summary>
    private string looked = "";
    private bool looking;
    private void Versions()
    {
        var state = Kit.T(looked, 12.5, FontWeight.Normal, 0.62, true);
        Add(Kit.Line(L("Nach Updates suchen", "Look for updates"), L("Einmal am Tag fragt Medium bei GitHub nach. Über dich oder diesen PC geht nichts mit.", "Once a day Medium asks GitHub. Nothing about you or this PC goes along."), Kit.Switch(S.LookForUpdates, on => { S.LookForUpdates = on; Settings.Save(false); })),
            Kit.LineOf($"Version {Updates.Current}", state, Kit.Button(L("Jetzt suchen", "Look Now"), "arrow.clockwise", Look.Soft, async () =>
            {
                if (looking) return;
                looking = true; looked = state.Text = L("Wird gesucht …", "Looking…");
                var answered = await Updater.Look();
                looking = false;
                looked = !answered ? L("Gerade ließ sich nicht nach Updates suchen.", "Could not look for updates right now.") : Updater.Found is null ? L("Du hast die neueste Version.", "You have the latest version.") : "";
                if (Topic == "general") Show(false);
                if (answered && Updater.Found is { } r && Window.Page == this) Window.Show(new UpdateOffer(r));
            }, 13)));
        if (Updater.Found is { } found) Add(Kit.Line(L($"Medium {found.Version} ist da", $"Medium {found.Version} is here"), Size(found.Size), Kit.Button(L("Aktualisieren", "Update"), "arrow.down.circle", Look.Soft, () => Updater.Install(found), 13)));
    }

    private void Countries()
    {
        (string, string, Action) Row(string country, string name) => (S.PriceCountry == country ? "checkmark" : "", name, () => { Set(() => { S.PriceCountry = country; SteamShop.Forget(); Offers.Forget(); }); Show(false); });
        Window.Show(Dialog.Menu(L("Preise für", "Prices for"), PriceRegion.Choices.Select(c => Row(c, PriceRegion.Name(c))).Prepend(Row("", L("Wie Windows", "Same as Windows")))));
    }

    private const string Project = "https://github.com/cinnamonwastaken/medium";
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

/// <summary>A small case or disc for the settings, in the chosen game's art.</summary>
public sealed class Preview : Control
{
    private SkiaSharp.SKImage? picture;
    private readonly bool disc;
    public Preview(Game g, CaseStyle? style, DiscStyle? print)
    {
        disc = print is not null; Width = disc ? 92 : 78; Height = disc ? 92 : 117; if (!disc) Margin = new(0, 0, 0, 14); HorizontalAlignment = HorizontalAlignment.Center;
        _ = Task.Run(async () =>
        {
            var found = await Pictures.First(disc ? await Pictures.Hero(g) : await Pictures.Portrait(g), disc ? 700 : 300);
            using var art = found?.Picture;
            picture = disc ? Cases.Printed(art, art is not null && art.Width > art.Height * 2.2, print!.Value) : Cases.Draw(art, false, g.Name, 240, style!.Value);
            Avalonia.Threading.Dispatcher.UIThread.Post(InvalidateVisual);
        });
    }
    public override void Render(DrawingContext c)
    {
        if (picture is null) return;
        if (disc) { var s = (float)(Width / picture.Width); c.Custom(new Sheet(new(-20, -20, Width + 40, Height + 40), [new(picture, SkiaSharp.SKMatrix.CreateScale(s, s))])); }
        else c.Custom(new Sheet(new(-20, -20, Width + 40, Height + 60), [new(picture, SkiaSharp.SKMatrix.Concat(Sheet.Tilt(Width / 2, Height / 2, 1, 0, 1000), Sheet.Cover(picture, Height)))]));
    }
}
