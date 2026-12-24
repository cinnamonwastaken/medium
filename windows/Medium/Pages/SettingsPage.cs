using System.Reflection;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>One topic at a time, with a list on the left.</summary>
public sealed class SettingsPage : Page
{
    public string Topic { get; private set; }
    private readonly StackPanel topics = Kit.Col(3), body = Kit.Col(20);
    private static Settings S => Settings.Now;
    public SettingsPage(string topic = "look")
    {
        Topic = topic;
        body.MaxWidth = 600; body.HorizontalAlignment = HorizontalAlignment.Stretch;
        var g = new Grid { ColumnDefinitions = new("200,56,*"), MaxWidth = 900 };
        topics.VerticalAlignment = VerticalAlignment.Top;
        var right = new Scroller(body.With(b => b.Margin = new(0, 88, 14, 70))); Grid.SetColumn(right, 2);
        g.Children.Add(topics.Margin(0, 92, 0, 0)); g.Children.Add(right);
        Children.Add(g.With(x => x.Margin = new(48, 0)));
        Fill();
    }
    public override Tap? FirstTap => topics.Children.OfType<Tap>().FirstOrDefault(t => t.On);

    private void Fill()
    {
        topics.Children.Clear();
        foreach (var (id, name) in new[] { ("look", L("Aussehen", "Look")), ("stores", L("Shops", "Stores")), ("play", L("Spielen", "Playing")), ("general", L("Allgemein", "General")), ("about", L("Über Medium", "About Medium")) })
        {
            var t = new Tap(Kit.T(name, 14.5, FontWeight.SemiBold), Look.Bare, null) { Height = 36, Corner = 10, Inset = new(13, 0), On = id == Topic };
            t.Press = () => { Topic = id; foreach (var o in topics.Children.OfType<Tap>()) o.On = o == t; Show(); };
            topics.Children.Add(t);
        }
        Show();
    }
    private static void Set(Action change) { change(); Settings.Save(); }
    private void Add(params Control?[] all) { foreach (var c in all) if (c is not null) body.Children.Add(c); }

    private void Show()
    {
        body.Children.Clear();
        switch (Topic)
        {
            case "look": Looks(); break;
            case "stores": Stores(); break;
            case "play": Playing(); break;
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
            Kit.Line(L("Schriftgröße", "Text size"), null, Kit.Choice<double>([(1, L("Normal", "Normal")), (1.12, L("Groß", "Large")), (1.25, L("Sehr groß", "Larger"))], S.TextSize, t => Set(() => S.TextSize = t))),
            Kit.Line(L("Bewegung", "Motion"), L("Drehende Discs, gleitende Seiten und fliegende Hüllen.", "Spinning discs, gliding pages and flying cases."), Kit.Switch(S.Motion, on => { S.Motion = on; Settings.Save(false); })),
            Kit.Line(L("Ton beim Öffnen", "Opening sound"), null, Kit.Switch(S.OpeningSound, on => { S.OpeningSound = on; Settings.Save(false); })));
    }
    private static Control Choices(IEnumerable<(Control Picture, string Name, bool On, Action Do)> all)
    {
        var row = Kit.Row(22);
        foreach (var (p, name, on, act) in all)
            row.Children.Add(new Tap(Kit.Col(9, p, Kit.T(name, 12.5, on ? FontWeight.Bold : FontWeight.Medium, on ? 1 : 0.65).With(t => t.HorizontalAlignment = HorizontalAlignment.Center)).With(c => c.Opacity = on ? 1 : 0.75), Look.Picture, act) { Game = null });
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

    private void Playing()
    {
        Add(Kit.Title(L("Spielen", "Playing")),
            Kit.Line(L("Beim Spielen minimieren", "Minimize while playing"), L("Medium kommt zurück, wenn das Spiel endet.", "Medium comes back when the game ends."), Kit.Switch(S.Minimize, on => { S.Minimize = on; Settings.Save(false); })),
            Kit.Line(L("Big Picture mit Controller", "Big Picture with a controller"), L("Öffnet sich, sobald du einen Controller verbindest.", "Opens as soon as you connect a controller."), Kit.Switch(S.BigPictureOnPad, on => { S.BigPictureOnPad = on; Settings.Save(false); })),
            Kit.Line("Controller", Window.Pad.Connected ? L("Verbunden", "Connected") : L("Keiner verbunden. Xbox-Controller gehen sofort, andere über Steam.", "None connected. Xbox controllers work right away, others through Steam."), new Panel()),
            Kit.T(L("Tasten", "Keys"), 15, FontWeight.Bold).Margin(0, 10, 0, 0));
        foreach (var (k, what) in new[] { (L("Pfeile, WASD", "Arrows, WASD"), L("Bewegen", "Move")), (L("Eingabe", "Enter"), L("Auswählen oder spielen", "Select or play")), ("Esc", L("Zurück", "Back")), ("Tab", L("Seite wechseln", "Switch page")), ("Y", L("Zur Spielseite", "Go to game page")), ("X", L("Favorit", "Favorite")), (L("Strg F", "Ctrl F"), L("Suchen", "Search")), ("F11", "Big Picture") })
            Add(new Grid { ColumnDefinitions = new("170,*"), Children = { Kit.T(k, 14, FontWeight.SemiBold), Kit.T(what, 14, FontWeight.Normal, 0.7).With(t => Grid.SetColumn(t, 1)) } });
        body.Spacing = 14;
    }

    private void General()
    {
        body.Spacing = 20;
        Add(Kit.Title(L("Allgemein", "General")),
            Kit.Line(L("Sprache", "Language"), null, Kit.Choice<string>([("", L("Wie Windows", "Same as Windows")), ("de", "Deutsch"), ("en", "English")], S.Language, l => Set(() => { S.Language = l; Text.Use(l); SteamShop.Forget(); Offers.Forget(); }))),
            Kit.Line(L("Spielbilder", "Game pictures"), L($"{Size(Pictures.Used())}. Medium lädt sie neu, wenn es sie braucht.", $"{Size(Pictures.Used())}. Medium downloads them again when needed."), Kit.Button(L("Löschen", "Delete"), "trash", Look.Soft, () => { Pictures.Empty(); Backdrop.Forget(); Show(); }, 13)),
            Kit.Line(L("Daten von Medium", "Medium’s data"), Paths.Home, Kit.Button(L("Öffnen", "Open"), "folder", Look.Soft, () => Opener.Folder(Paths.Home), 13)));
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
