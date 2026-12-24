using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>
/// The introduction: one question per page about what the user likes, then Steam and speed, and at the end games that fit.
/// Every page can be passed over; answers are saved at once. Settings can show it again.
/// </summary>
public sealed class Introduction : Dialog
{
    private enum Step { Hello, Genres, Tags, Company, Pace, Mood, Steam, Speed, Picks }
    private static readonly int count = Enum.GetValues<Step>().Length;
    private static readonly Color[] lights = [Color.FromRgb(74, 62, 150), Color.FromRgb(118, 52, 142), Color.FromRgb(158, 48, 104), Color.FromRgb(160, 86, 34), Color.FromRgb(24, 112, 118), Color.FromRgb(34, 84, 160)];
    private Step step;
    private readonly Panel stage = new() { ClipToBounds = false };
    private readonly Border fill = new() { Background = Brushes.White, CornerRadius = new(1), HorizontalAlignment = HorizontalAlignment.Left };
    private readonly GradientStop near = new(lights[0], 0), far = new(Color.FromRgb(12, 11, 18), 1);
    private readonly StackPanel right = Kit.Row(12);
    private readonly Tap back, later;
    private readonly Panel line = new() { Height = 2 };
    private double shown;
    private bool over;
    private static Taste T => Settings.Now.Taste;

    public Introduction() : base(null, new Panel())
    {
        Children.Clear();
        Background = new RadialGradientBrush { Center = new(0.2, 0.05, RelativeUnit.Relative), GradientOrigin = new(0.2, 0.05, RelativeUnit.Relative), RadiusX = new(1.15, RelativeUnit.Relative), RadiusY = new(1.2, RelativeUnit.Relative), GradientStops = { near, far } };
        line.Children.Add(new Border { Background = Kit.White(0.16), CornerRadius = new(1) }); line.Children.Add(fill);
        line.SizeChanged += (_, _) => fill.Width = Math.Max(0, line.Bounds.Width * shown);
        later = Kit.Button(L("Später", "Later"), null, Look.Bare, Finish, 13.5);
        back = Kit.Button(L("Zurück", "Back"), "chevron.left", Look.Bare, () => Go(-1), 13.5);
        var head = new Grid { ColumnDefinitions = new("*,20,Auto"), Height = 36, Children = { line, later.With(x => Grid.SetColumn(x, 2)) } };
        right.HorizontalAlignment = HorizontalAlignment.Right;
        var foot = new Panel { Height = 54, Children = { back, right } };
        var all = new Grid { RowDefinitions = new("Auto,*,Auto"), MaxWidth = 900, MaxHeight = 800, Margin = new(56, 64, 56, 30) };
        Grid.SetRow(stage, 1); Grid.SetRow(foot, 2);
        all.Children.Add(head); all.Children.Add(stage); all.Children.Add(foot);
        Children.Add(all);
        Show(true, false);
    }

    /// <summary>Esc and B go one page back; on the first page they put it all away.</summary>
    public override void Close() { if (!over && step > 0) Go(-1); else Finish(); }
    private void Finish()
    {
        if (over) return;
        over = true;
        Settings.Now.Introduced = true; Settings.Save(false);
        base.Close();
        MainWindow.Now.Say();
    }
    private async void After(Step here) { await Task.Delay(300); if (step == here && !over) Go(1); }
    private void Go(int by)
    {
        if ((int)step + by >= count) { Finish(); return; }
        if (step + by < 0) return;
        Settings.Save(false);
        step += by; Show(by > 0, true);
    }

    private void Show(bool forward, bool move)
    {
        var old = stage.Children.LastOrDefault();
        var next = new Panel { Children = { Make() } };
        stage.Children.Add(next);
        double from = shown, to = ((int)step + 1.0) / count; Color a = near.Color, b = lights[(int)step % lights.Length];
        void Light(double t)
        {
            shown = from + (to - from) * t; fill.Width = Math.Max(0, line.Bounds.Width * shown);
            near.Color = Color.FromRgb((byte)(a.R + (b.R - a.R) * t), (byte)(a.G + (b.G - a.G) * t), (byte)(a.B + (b.B - a.B) * t));
        }
        if (move) Clock.Glide(0.5, Light); else Light(1);
        foreach (var gone in stage.Children.Where(c => c != next).ToList())
        {
            gone.IsHitTestVisible = false; gone.IsEnabled = false;
            var away = new TranslateTransform(); gone.RenderTransform = away; var was = gone.Opacity;
            Clock.Glide(0.24, t => { gone.Opacity = was * (1 - t); away.X = (forward ? -40 : 40) * t; }, () => stage.Children.Remove(gone));
        }
        if (move && Clock.Moves) { var here = new TranslateTransform(); next.RenderTransform = here; Clock.Glide(0.5, t => { next.Opacity = t; here.X = (forward ? 70 : -70) * (1 - t); }); }
        back.IsVisible = step > 0; later.IsVisible = step != Step.Picks;
        Foot();
        if (KeyCursor.Active) KeyCursor.Choose(FirstTap, false);
    }
    private void Foot()
    {
        var open = step switch { Step.Genres => T.Genres.Count == 0, Step.Tags => T.Tags.Count == 0, Step.Steam => !SteamAccount.SignedIn, _ => false };
        right.Children.Clear();
        var next = Kit.Button(step == Step.Picks ? L("Los geht’s", "Let’s Go") : open ? L("Überspringen", "Skip") : L("Weiter", "Next"), null, Look.White, () => Go(1), 14);
        right.Children.Add(next); SetFirst(next);
    }

    // MARK: Pages

    private Control Make() => step switch
    {
        Step.Hello => Hello(),
        Step.Genres => Question(T.Name == "" ? L("Was spielst du gern?", "What do you like to play?") : L($"Was spielst du gern, {T.Name}?", $"What do you like to play, {T.Name}?"), L("Wähle so viel, wie du magst.", "Choose as many as you like."),
            Pills(Enum.GetValues<Genre>().Select(g => (g, g.Title())), T.Genres, 15.5)),
        Step.Tags => Question(L("Und was genau?", "And what exactly?"), L("Tipp alles an, was dich anspricht. Je mehr, desto besser die Vorschläge.", "Pick whatever appeals to you. The more, the better the suggestions."),
            new Scroller(Kit.Col(20, [.. TasteWords.Groups.Select(g => Kit.Col(9, Kit.T(g.Title, 14, FontWeight.SemiBold, 0.65), Pills(g.Tags.Select(t => (t.Id, t.Name)), T.Tags, 13.5)))]).Margin(12, 4, 0, 40)).Margin(-12, 0, 0, 0)),
        Step.Company => One(L("Allein oder mit anderen?", "Alone or with others?"), T.Company, v => T.Company = v, (Company.Alone, L("Allein", "Alone"), ""), (Company.Friends, L("Mit Freunden", "With Friends"), ""), (Company.Both, L("Mal so, mal so", "Bit of Both"), "")),
        Step.Pace => One(L("Wie lange spielst du am Stück?", "How long do you play at a time?"), T.Pace, v => T.Pace = v, (Pace.Short, L("Kurze Runden", "Short Rounds"), L("Mal eben eine halbe Stunde", "Half an hour here and there")), (Pace.Long, L("Lange Abende", "Long Evenings"), L("Spiele, in denen man versinkt", "Games to get lost in")), (Pace.Any, L("Ganz verschieden", "It Varies"), L("Je nach Tag", "Depends on the day"))),
        Step.Mood => One(L("Worauf hast du meistens Lust?", "What are you usually in the mood for?"), T.Mood, v => T.Mood = v, (Mood.Relaxed, L("Entspannen", "Relaxing"), ""), (Mood.Story, L("Eine gute Geschichte", "A Good Story"), ""), (Mood.Challenge, L("Eine Herausforderung", "A Challenge"), ""), (Mood.Any, L("Von allem etwas", "A Bit of Everything"), "")),
        Step.Steam => Steam(),
        Step.Speed => Question(L("Mehr Tempo beim Spielen", "More Speed for Your Games"), L("Medium hält deinen Spielen den Rücken frei. Alles endet mit dem Spiel und steht auch in den Einstellungen.", "Medium clears the way for your games. Everything ends with the game and is also in Settings."), Speed().With(s => { s.MaxWidth = 620; s.HorizontalAlignment = HorizontalAlignment.Left; })),
        _ => Fitting()
    };

    private static Control Question(string title, string text, Control answers)
    {
        var g = new Grid { RowDefinitions = new("Auto,Auto,*"), Margin = new(0, 26, 0, 0) };
        var words = Kit.T(text, 15, FontWeight.Normal, 0.72, true).Margin(0, 8, 0, 0); words.IsVisible = text != "";
        answers.Margin = new(answers.Margin.Left, 26, 0, 0); answers.VerticalAlignment = answers is Scroller ? VerticalAlignment.Stretch : VerticalAlignment.Top;
        Grid.SetRow(words, 1); Grid.SetRow(answers, 2);
        g.Children.Add(Kit.Title(title, 38).With(t => t.TextWrapping = TextWrapping.Wrap)); g.Children.Add(words); g.Children.Add(answers);
        return g;
    }
    private WrapPanel Pills<V>(IEnumerable<(V Value, string Name)> all, List<V> chosen, double size)
    {
        var row = new WrapPanel();
        foreach (var (v, name) in all)
        {
            var t = new Tap(Kit.T(name, size, FontWeight.SemiBold), Look.Pill, null) { Height = size * 2.7, Corner = 100, Inset = new(size * 1.25, 0), On = chosen.Contains(v), Margin = new(0, 0, 9, 9) };
            t.Press = () => { if (!chosen.Remove(v)) chosen.Add(v); t.On = chosen.Contains(v); Foot(); };
            row.Children.Add(t);
        }
        return row;
    }
    private Control One<V>(string title, V now, Action<V> choose, params (V Value, string Name, string Detail)[] all)
    {
        var col = Kit.Col(8); col.MaxWidth = 460; col.HorizontalAlignment = HorizontalAlignment.Left;
        var here = step;
        foreach (var (v, name, detail) in all)
        {
            var words = Kit.Col(2, Kit.T(name, 17, FontWeight.SemiBold), detail == "" ? null : Kit.T(detail, 13.5, FontWeight.Normal, 0.7)); words.VerticalAlignment = VerticalAlignment.Center;
            var t = new Tap(words, Look.Pill, null) { MinHeight = 60, MinWidth = 460, Corner = 18, Inset = new(20, 10), On = Equals(v, now) };
            t.Press = () => { foreach (var o in col.Children.OfType<Tap>()) o.On = o == t; choose(v); After(here); };
            col.Children.Add(t);
        }
        return Question(title, "", col);
    }

    private Control Hello()
    {
        var field = Kit.Field(L("Dein Name", "Your name"), 22); field.Text = T.Name; field.MaxLength = 40;
        field.TextChanged += (_, _) => T.Name = (field.Text ?? "").Trim();
        field.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Go(1); } };
        field.AttachedToVisualTree += (_, _) => Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (!MainWindow.Now.PadUsed && step == Step.Hello) field.Focus(); }, Avalonia.Threading.DispatcherPriority.Background);
        var under = new Border { Height = 1, Background = Kit.White(0.35) };
        var col = Kit.Col(8, Kit.T(L("Wie heißt du?", "What is your name?"), 18, FontWeight.Bold), field, under, Kit.T(L("Du kannst das Feld auch leer lassen. Dein Name bleibt auf diesem PC.", "You can leave this empty. Your name stays on this PC."), 12.5, FontWeight.Normal, 0.62, true));
        col.MaxWidth = 440; col.HorizontalAlignment = HorizontalAlignment.Left; col.MinWidth = 440;
        return Question(L("Willkommen bei Medium", "Welcome to Medium"), L("Ein paar kurze Fragen, dann sucht Medium Spiele aus, die zu dir passen.", "A few short questions, then Medium picks games that suit you."), col);
    }

    private Control Steam()
    {
        var lib = Library.Now;
        var col = Kit.Col(4); col.MaxWidth = 520; col.HorizontalAlignment = HorizontalAlignment.Left; col.MinWidth = 520;
        col.Children.Add(Kit.T(L("Auf diesem PC gefunden", "Found on this PC"), 14, FontWeight.SemiBold, 0.65).Margin(0, 0, 0, 6));
        foreach (var s in new[] { Store.Steam, Store.Epic, Store.Gog, Store.Itch })
        {
            var n = lib.Games.Count(g => g.Store == s && g.Installed);
            var row = new Grid { ColumnDefinitions = new("*,Auto"), Height = 34, Opacity = n > 0 ? 1 : 0.5 };
            row.Children.Add(Kit.T(s.Title(), 15, FontWeight.SemiBold));
            row.Children.Add(Kit.T(n > 0 ? n == 1 ? L("1 Spiel", "1 game") : L($"{n} Spiele", $"{n} games") : L("Nichts gefunden", "Nothing found"), 15, FontWeight.SemiBold).With(t => Grid.SetColumn(t, 1)));
            col.Children.Add(row);
        }
        col.Children.Add(SteamAccount.SignedIn ? Kit.T(L($"Steam ist verbunden: {Settings.Now.SteamAccount}", $"Steam is connected: {Settings.Now.SteamAccount}"), 15, FontWeight.SemiBold).Margin(0, 22, 0, 0)
            : Kit.Button(L("Mit Steam verbinden", "Connect Steam"), "qrcode", Look.Soft, () => MainWindow.Now.Show(new SteamSignIn { Closed = () => { if (step == Step.Steam && !over) Show(true, false); } }), 15).Margin(0, 22, 0, 0));
        return Question(L("Deine Spiele", "Your Games"), L("Mit Steam siehst du auch Spiele, die gerade nicht installiert sind. Ohne Passwort: Du bestätigst in der Steam-App.", "With Steam you also see games that are not installed right now. No password: you confirm in the Steam app."), col);
    }

    /// <summary>The same switches stand in Settings.</summary>
    public static StackPanel Speed()
    {
        var s = Settings.Now;
        return Kit.Col(20,
            Kit.Line(L("Spiele bevorzugen", "Put games first"), L("Das Spiel bekommt Vorrang vor anderen Programmen, Medium selbst hält sich zurück.", "The game goes before other programs, and Medium itself steps back."), Kit.Switch(s.Favor, on => { s.Favor = on; Settings.Save(false); })),
            Kit.Line(L("Schnellster Energieplan", "Fastest power plan"), L("Windows schaltet beim Spielen auf „Höchstleistung“ und danach wieder zurück. Braucht mehr Strom, nur am Netzteil.", "Windows switches to “High performance” while you play and back afterwards. Uses more power, only when plugged in."), Kit.Switch(s.FastPlan, on => { s.FastPlan = on; Settings.Save(false); })),
            Kit.Line(L("Steam bereithalten", "Keep Steam ready"), L("Medium startet Steam leise im Hintergrund, damit ein Spiel nicht darauf warten muss.", "Medium starts Steam quietly in the background, so a game does not have to wait for it."),
                Kit.Choice<SteamHead>([(SteamHead.Never, L("Nie", "Never")), (SteamHead.Page, L("Auf der Spielseite", "On a Game’s Page")), (SteamHead.Start, L("Mit Medium", "With Medium"))], s.SteamHead, v => { s.SteamHead = v; Settings.Save(false); if (v == SteamHead.Start) Boost.WarmSteam(); })));
    }

    private Control Fitting()
    {
        var grid = new WrapPanel { Margin = new(12, 12, 0, 40) };
        var wait = Kit.T(T.Empty ? L("Deine Antworten änderst du jederzeit in den Einstellungen.", "You can change your answers in Settings at any time.") : L("Medium sucht Spiele für dich …", "Medium is looking for games for you…"), 15, FontWeight.Medium, 0.72, true);
        if (!T.Empty) _ = Fill();
        return Question(T.Empty ? L("Alles bereit", "All Set") : L("Das passt zu dir", "These Suit You"), "", T.Empty ? wait : new Scroller(Kit.Col(4, wait.Margin(12, 0, 0, 0), grid)).Margin(-12, 0, 0, 0));
        async Task Fill()
        {
            var found = await Picks.ForYou();
            if (step != Step.Picks || over) return;
            wait.Text = found is null ? L("Steam antwortet gerade nicht. Deine Vorschläge findest du später im Shop.", "Steam is not answering right now. You will find your suggestions in the Shop later.") : L("Du findest sie auch im Shop. Deine Antworten änderst du in den Einstellungen.", "You will also find them in the Shop. You can change your answers in Settings.");
            foreach (var p in (found ?? []).Take(9))
            {
                var t = Tiles.Wide(p.Item, 262); var open = t.Press; t.Margin = new(0, 0, 20, 22);
                t.Press = () => { Finish(); open?.Invoke(); };
                grid.Children.Add(t);
            }
            grid.Appear();
        }
    }
}

/// <summary>"What fits today?": time, mood, and one answer.</summary>
public sealed class Tonight : Dialog
{
    private Mood mood; private Pace pace;
    private readonly Panel answer;
    private readonly StackPanel buttons;
    private List<Game> list = [];
    private Dictionary<int, ShopItem>? facts;
    private int at, seed = System.Random.Shared.Next(100_000);

    public Tonight() : this(new Panel { MinHeight = 216 }, Kit.Row(10), Kit.Col(12)) { }
    private Tonight(Panel answer, StackPanel buttons, StackPanel body) : base(L("Was passt heute?", "What Fits Today?"), body, 580)
    {
        this.answer = answer; this.buttons = buttons;
        buttons.HorizontalAlignment = HorizontalAlignment.Right;
        body.Children.Add(Kit.Line(L("Zeit", "Time"), null, Kit.Choice<Pace>([(Pace.Any, L("Egal", "Any")), (Pace.Short, L("Kurz", "Short")), (Pace.Long, L("Ganzer Abend", "All Evening"))], pace, v => { pace = v; Rank(); })));
        body.Children.Add(Kit.Line(L("Stimmung", "Mood"), null, Kit.Choice<Mood>([(Mood.Any, L("Egal", "Any")), (Mood.Relaxed, L("Ruhig", "Calm")), (Mood.Story, L("Geschichte", "Story")), (Mood.Challenge, L("Fordernd", "Challenging"))], mood, v => { mood = v; Rank(); })));
        body.Children.Add(answer.Margin(0, 8, 0, 0)); body.Children.Add(buttons);
        Rank();
        _ = Learn();
    }
    private async Task Learn()
    {
        var ids = Library.Now.Games.Where(g => g.SteamId is not null).OrderByDescending(g => g.Installed).ThenByDescending(g => g.LastPlayed ?? DateTime.MinValue).Select(g => g.SteamId!.Value).Distinct().Take(300).ToArray();
        if (ids.Length == 0 || await SteamShop.Items(ids) is not { } found) return;
        facts = found.GroupBy(i => i.Id).ToDictionary(g => g.Key, g => g.First());
        if (mood != Mood.Any || pace != Pace.Any) Rank();
    }
    private void Rank()
    {
        list = Picks.Tonight(Library.Now.Games.Where(g => g.Installed || g is { Store: Store.Steam, Owned: true }), facts ?? [], mood, pace, seed, DateTime.Now); at = 0; Paint();
    }
    private void Paint()
    {
        if (list.ElementAtOrDefault(at) is not { } g) { answer.Children.Clear(); answer.Children.Add(Kit.T(L("Dafür braucht Medium erst ein paar Spiele.", "Medium needs a few games for this first."), 15, FontWeight.Medium, 0.7, true)); return; }
        var lines = new List<string> { g.Minutes == 0 ? L("Noch nie gespielt", "Never played") : Played(g.Minutes) };
        if (g.SteamId is { } id && facts?.GetValueOrDefault(id) is { Reviews: > 0 } f) lines.Add(L($"{f.Positive} % mögen es", $"{f.Positive}% like it"));
        lines.Add(g.Installed ? L("Kann sofort losgehen", "Ready to play") : L("Noch nicht installiert", "Not installed yet"));
        var words = Kit.Col(6, Kit.Title(g.Name, 25).With(t => { t.TextWrapping = TextWrapping.Wrap; t.MaxLines = 3; }), Kit.T(string.Join("\n", lines), 14, FontWeight.Medium, 0.72, true)); words.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(words, 1);
        answer.Children.Clear();
        answer.Children.Add(new Grid { ColumnDefinitions = new("168,*"), Children = { Kit.Art(g, false, 144, 216, 14).With(a => a.HorizontalAlignment = HorizontalAlignment.Left), words } }.Appear(0.3, 12));
        var again = KeyCursor.Current is { } now && buttons.Children.IndexOf(now) == 0;
        buttons.Children.Clear();
        var other = Kit.Button(L("Etwas anderes", "Something Else"), "dice", Look.Soft, () => { if (++at >= Math.Min(list.Count, 12)) { seed++; Rank(); } else Paint(); }, 13.5); other.Height = 38;
        var play = Kit.Button(g.Installed ? L("Spielen", "Play") : L("Zum Spiel", "Go to Game"), null, Look.White, () => { Close(); if (g.Installed) MainWindow.Now.Play(g); else MainWindow.Now.Open(g); }, 13); play.Height = 38;
        buttons.Children.Add(other); buttons.Children.Add(play); SetFirst(play);
        if (again) KeyCursor.Choose(other, false);
    }
}

/// <summary>A short text, e.g. the name of a collection.</summary>
public sealed class AskText : Dialog
{
    public AskText(string title, string hint, string ok, Action<string> done) : this(title, Kit.Field(hint, 18), ok, done) { }
    private AskText(string title, TextBox field, string ok, Action<string> done) : base(title, new Border { Background = Kit.White(0.1), CornerRadius = new(12), Padding = new(14, 8), Child = field }, 420, (ok, () => { if (field.Text?.Trim() is { Length: > 0 } t) done(t); }), (L("Abbrechen", "Cancel"), null))
    {
        field.MaxLength = 40;
        field.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; FirstTap?.Press?.Invoke(); } };
        field.AttachedToVisualTree += (_, _) => Avalonia.Threading.Dispatcher.UIThread.Post(() => field.Focus(), Avalonia.Threading.DispatcherPriority.Background);
    }
}

/// <summary>In which of the user's collections a game stands.</summary>
public sealed class Shelving : Dialog
{
    public Shelving(Game g) : this(g, Kit.Col(4)) { }
    private Shelving(Game g, StackPanel col) : base(L("Sammlungen", "Collections"), col, 380, (L("Fertig", "Done"), null)) => Fill(g, col);
    private static void Fill(Game g, StackPanel col)
    {
        col.Children.Clear();
        foreach (var c in Library.Now.Mine.Collections)
        {
            var mark = new Icon("checkmark", 17) { Opacity = c.Games.Contains(g.Id) ? 1 : 0, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            var t = new Tap(new Panel { Children = { Kit.T(c.Name, 14.5, FontWeight.SemiBold), mark } }, Look.Bare, null) { Height = 42, Corner = 12, Inset = new(12, 0), Margin = new(-12, 0) };
            t.Press = () => { Library.Now.Shelve(c, g); mark.Opacity = c.Games.Contains(g.Id) ? 1 : 0; };
            col.Children.Add(t);
        }
        col.Children.Add(new Tap(Kit.Row(12, new Icon("plus", 17), Kit.T(L("Neue Sammlung …", "New Collection…"), 14.5, FontWeight.SemiBold)), Look.Bare, () => MainWindow.Now.Show(new AskText(L("Neue Sammlung", "New Collection"), L("Name", "Name"), L("Anlegen", "Create"), n => { Library.Now.Collect(n, g); Fill(g, col); }))) { Height = 42, Corner = 12, Inset = new(12, 0), Margin = new(-12, 0) });
    }
}
