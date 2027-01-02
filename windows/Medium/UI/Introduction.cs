using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using static Medium.Text;

namespace Medium;

/// <summary>
/// The introduction: one question per page about what the user likes, then Steam and speed, and at the end games that fit.
/// Every page can be passed over; answers are saved at once. Settings can show it again.
/// </summary>
public sealed class Introduction : Dialog
{
    private enum Step { Hello, Letter, Genres, Tags, Company, Pace, Mood, Steam, Speed, Reports, Picks }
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
    private bool over, asking;
    /// <summary>Counts the pages shown: what was meant for one must not turn another.</summary>
    private int visit;
    /// <summary>The opening's word is still in the middle of the window: the first page takes it over.</summary>
    private bool arrives;
    private readonly Panel behind = new() { IsHitTestVisible = false };
    private readonly Grid foot, head;
    private TextBox? name;
    /// <summary>For checking: which page shows, from 0.</summary>
    internal int Page => (int)step;
    private static double Time => Environment.TickCount64 / 1000.0;
    private static Taste T => Settings.Now.Taste;

    public Introduction(bool opened = false) : base(null, new Panel())
    {
        Children.Clear();
        arrives = opened && Clock.Moves;
        if (opened) { Solid = true; Opacity = 1; }
        Background = new RadialGradientBrush { Center = new(0.2, 0.05, RelativeUnit.Relative), GradientOrigin = new(0.2, 0.05, RelativeUnit.Relative), RadiusX = new(1.15, RelativeUnit.Relative), RadiusY = new(1.2, RelativeUnit.Relative), GradientStops = { near, far } };
        line.Children.Add(new Border { Background = Kit.White(0.16), CornerRadius = new(1) }); line.Children.Add(fill);
        line.SizeChanged += (_, _) => fill.Width = Math.Max(0, line.Bounds.Width * shown);
        later = Kit.Button(L("Alles überspringen", "Skip Everything"), null, Look.Bare, Ask, 13.5); later.Margin = new(0, 0, -12, 0);
        back = Kit.Button(L("Zurück", "Back"), "chevron.left", Look.Bare, () => Go(-1), 13.5);
        head = new Grid { ColumnDefinitions = new("*,20,Auto"), Height = 36, Children = { line, later.With(x => Grid.SetColumn(x, 2)) } };
        right.HorizontalAlignment = HorizontalAlignment.Right;
        foot = new Grid { Height = 54, Children = { back, right } };
        var all = new Grid { RowDefinitions = new("Auto,*,Auto"), MaxWidth = 900, MaxHeight = 800, Margin = new(56, 64, 56, 30) };
        Grid.SetRow(stage, 1); Grid.SetRow(foot, 2);
        all.Children.Add(head); all.Children.Add(stage); all.Children.Add(foot);
        Children.Add(behind); Children.Add(all);
        if (arrives)
        {
            // From the opening's black to the page's colours, while the word is on its way.
            var night = new Border { Background = Brushes.Black, IsHitTestVisible = false }; Children.Insert(1, night);
            Clock.Glide(0.9, t => night.Opacity = 1 - t, () => Children.Remove(night));
        }
        Show(true, false);
    }

    /// <summary>Esc and a controller's B never end it at once: they ask.</summary>
    public override void Close() => Ask();
    /// <summary>Nothing happens beside the answers: the page has no outside.</summary>
    protected override void Beside() { }
    private void Ask()
    {
        if (over || asking) return;
        // How Medium is made is the one page nobody passes over unseen.
        if (step == Step.Hello && !Settings.Now.LetterRead) { Turn(1); return; }
        asking = true;
        MainWindow.Now.Show(new SkipQuestion(Finish) { Closed = () => { asking = false; if (!over && step == Step.Hello && !MainWindow.Now.PadUsed) name?.Focus(); } });
    }
    private void Finish()
    {
        if (over) return;
        over = true; Solid = false;
        Settings.Now.Introduced = true; Settings.Save(false);
        base.Close();
        MainWindow.Now.Say();
    }
    /// <summary>One answer was enough: on to the next page, unless something else happened meanwhile.</summary>
    private async void After(int here) { await Task.Delay(420); if (visit == here && !over && !asking) Turn(1); }
    /// <summary>"Next" counts only on a page that has stood for a moment.</summary>
    private void Go(int by) { if (!over && !asking && (by < 0 || Guard.Next(Time))) Turn(by); }
    private void Turn(int by)
    {
        if ((int)step + by >= count) { Finish(); return; }
        if (step + by < 0) return;
        if (step == Step.Reports && by > 0) reports.Save(answered || Settings.Now is { ReportsAnswered: true, ReportMore: true });   // passed over: what was on before goes on, new people have nothing on
        Settings.Save(false);
        step += by; Show(by > 0, true);
    }

#if DEBUG
    /// <summary>For pictures: straight to a page.</summary>
    internal void At(string page) { step = Enum.Parse<Step>(page); Show(true, false); }
#endif

    private void Show(bool forward, bool move)
    {
        var old = stage.Children.LastOrDefault();
        visit++; name = null;
        var made = Make(); var next = new Panel { Children = { made } };
        stage.Children.Add(next);
        double from = shown, to = ((int)step + 1.0) / count; Color a = near.Color, b = lights[(int)step % lights.Length];
        void Light(double t)
        {
            shown = from + (to - from) * t; fill.Width = Math.Max(0, line.Bounds.Width * shown);
            near.Color = Color.FromRgb((byte)(a.R + (b.R - a.R) * t), (byte)(a.G + (b.G - a.G) * t), (byte)(a.B + (b.B - a.B) * t));
        }
        if (move) Clock.Glide(0.5, Light); else Light(1);
        // What leaves goes to the side it is sent to, what comes enters from the other, one part after the other.
        foreach (var gone in stage.Children.OfType<Panel>().Where(c => c != next).ToList())
        {
            gone.IsHitTestVisible = false; gone.IsEnabled = false;
            Slide(Parts(gone.Children[0], true), forward ? -60 : 60, false, 0.17, 0.02, 0, () => stage.Children.Remove(gone));
        }
        var parts = Parts(made); var late = 0.0;
        if (arrives)
        {
            // The headline takes care of itself; then the rest, and the button last.
            late = Welcome.Follows + 0.2;
            Slide([.. parts.Skip(1), foot], 0, true, 0.4, 0.12, late); Slide([head], 0, true, 0.4, 0, late + 0.36);
            late += 0.36; arrives = false;
        }
        else if (move) Slide(parts, forward ? 80 : -80, true, 0.42, 0.04, 0.13);
        Behind();
        Guard.Shown(Time + late);
        back.IsVisible = step > 0; later.IsVisible = step != Step.Picks;
        Foot();
        if (KeyCursor.Active) KeyCursor.Choose(FirstTap, false);
    }
    /// <summary>The headline, the words below it and then each answer.</summary>
    private static List<Control> Parts(Control page, bool leaves = false)
    {
        if (page is not Grid g) return [page];
        var all = g.Children.Take(2).ToList();
        var answers = (g.Children[2] as Scroller)?.Content as Control ?? g.Children[2];
        all.AddRange(!leaves && answers is Panel p && p.Children.Count > 0 && p.Children.All(c => c is not Tap) ? p.Children : [answers]);
        return all;
    }
    private static void Slide(List<Control> parts, double way, bool comes, double takes, double apart, double wait, Action? done = null)
    {
        // Without movement a short fade, everything at once.
        if (!Clock.Moves) { way = apart = wait = 0; takes = 0.15; }
        var moves = parts.Select(p => { var m = new TranslateTransform(); p.RenderTransform = m; return (Part: p, Move: m, Was: p.Opacity); }).ToList();
        double t = 0, all = wait + takes + apart * Math.Min(parts.Count - 1, 9);
        Show(); Clock.Run(dt =>
        {
            t += dt; Show();
            if (t < all) return true;
            if (comes) foreach (var (p, m, _) in moves) if (p.RenderTransform == m) p.RenderTransform = null;
            done?.Invoke(); return false;
        });
        void Show()
        {
            for (var i = 0; i < moves.Count; i++)
            {
                var (p, m, was) = moves[i];
                if (p.RenderTransform != m) continue;   // already on its way out again
                var x = Math.Clamp((t - wait - apart * Math.Min(i, 9)) / takes, 0, 1);
                var e = comes ? 1 - Math.Pow(1 - x, 3) : x * x;
                p.Opacity = was * (comes ? e : 1 - e); m.X = way * (comes ? 1 - e : e);
            }
        }
    }
    /// <summary>The user's own covers pass behind the first page, and only there.</summary>
    private void Behind()
    {
        if (step != Step.Hello && behind.Children.Count == 0) return;
        if (behind.Children.Count > 0 && step == Step.Hello) { var low = behind.Opacity; Clock.Glide(0.5, t => { if (step == Step.Hello) behind.Opacity = low + (1 - low) * t; }); return; }
        if (step != Step.Hello) { var gone = behind.Children[0]; var was = behind.Opacity; Clock.Glide(0.35, t => { if (step != Step.Hello) behind.Opacity = was * (1 - t); }, () => { if (step != Step.Hello) behind.Children.Remove(gone); }); return; }
        var games = Library.Now.Games.Where(g => g.Installed).OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue).Take(8).ToList();
        // Nothing installed yet: Medium's own disc, as in the installer.
        behind.Children.Add(games.Count == 0 ? new TurningDisc() : new Passing(games)); Clock.Glide(1.6, t => { if (step == Step.Hello) behind.Opacity = t; });
    }
    private void Foot()
    {
        var open = step switch { Step.Genres => T.Genres.Count == 0, Step.Tags => T.Tags.Count == 0, Step.Steam => !SteamAccount.SignedIn, Step.Reports => reports.None, _ => false };
        right.Children.Clear();
        var next = Kit.Button(step == Step.Picks ? L("Los geht’s", "Get Started") : open ? L("Jetzt nicht", "Not Now") : L("Weiter", "Continue"), null, Look.White, () => Go(1), 14);
        next.May = n => Guard.Next(Time, n);
        right.Children.Add(next); SetFirst(next);
    }

    // MARK: Pages

    private Control Make() => step switch
    {
        Step.Hello => Hello(),
        Step.Letter => Question(Letter.Title, "", Letter.Page()),
        Step.Genres => Question(T.Name == "" ? L("Was spielst du gern?", "What do you like to play?") : L($"Was spielst du gern, {T.Name}?", $"What do you like to play, {T.Name}?"), L("Wähle so viel, wie du magst.", "Pick as many as you like."),
            Pills(Enum.GetValues<Genre>().Select(g => (g, g.Title())), T.Genres, 15.5)),
        Step.Tags => Question(L("Und was genau?", "And what exactly?"), L("Tipp alles an, was dich anspricht. Je mehr, desto besser die Vorschläge.", "Pick everything that appeals to you. The more, the better the suggestions."),
            new Scroller(Kit.Col(20, [.. TasteWords.Groups.Select(g => Kit.Col(9, Kit.T(g.Title, 14, FontWeight.SemiBold, 0.65), Pills(g.Tags.Select(t => (t.Id, t.Name)), T.Tags, 13.5)))]).Margin(12, 4, 0, 40)).Margin(-12, 0, 0, 0)),
        Step.Company => One(L("Allein oder mit anderen?", "Alone or with others?"), T.Company, v => T.Company = v, (Company.Alone, L("Allein", "On my own"), ""), (Company.Friends, L("Mit Freunden", "With friends"), ""), (Company.Both, L("Mal so, mal so", "A bit of both"), "")),
        Step.Pace => One(L("Wie lange spielst du am Stück?", "How long do you play in one go?"), T.Pace, v => T.Pace = v, (Pace.Short, L("Kurze Runden", "Short sessions"), L("Mal eben eine halbe Stunde", "Half an hour here and there")), (Pace.Long, L("Lange Abende", "Long evenings"), L("Spiele, in denen man versinkt", "Games to get lost in")), (Pace.Any, L("Ganz verschieden", "It varies"), L("Je nach Tag", "Depends on the day"))),
        Step.Mood => One(L("Worauf hast du meistens Lust?", "What are you usually in the mood for?"), T.Mood, v => T.Mood = v, (Mood.Relaxed, L("Entspannen", "Unwind"), ""), (Mood.Story, L("Eine gute Geschichte", "A good story"), ""), (Mood.Challenge, L("Eine Herausforderung", "A challenge"), ""), (Mood.Any, L("Von allem etwas", "A bit of everything"), "")),
        Step.Steam => Steam(),
        Step.Reports => Reports(),
        Step.Speed => Question(L("Mehr Tempo beim Spielen", "More Speed for Your Games"), L("Medium hält deinen Spielen den Rücken frei. Alles endet mit dem Spiel und steht auch in den Einstellungen.", "Medium clears the way for your games. Everything ends with the game and is also in Settings."), Speed().With(s => { s.MaxWidth = 620; s.HorizontalAlignment = HorizontalAlignment.Left; })),
        _ => Fitting()
    };

    private static Control Question(string title, string text, Control answers, bool linked = false)
    {
        var g = new Grid { RowDefinitions = new("Auto,Auto,*"), Margin = new(0, 26, 0, 0) };
        var words = Kit.T(text, 15, FontWeight.Normal, 0.72, true).Margin(0, 8, 0, 0); words.IsVisible = text != "";
        // In a small window the answers scroll instead of running under the buttons.
        if (answers is not Scroller) { answers.Margin = new(12, 0, 12, 40); answers.VerticalAlignment = VerticalAlignment.Top; answers = new Scroller(answers).Margin(-12, 0, 0, 0); }
        answers.Margin = new(answers.Margin.Left, 26, 0, 0); answers.VerticalAlignment = answers is Scroller ? VerticalAlignment.Stretch : VerticalAlignment.Top;
        Grid.SetRow(words, 1); Grid.SetRow(answers, 2);
        var head = Kit.Title(title, 38).With(t => t.TextWrapping = TextWrapping.Wrap);
        g.Children.Add(linked ? Kit.Col(18, new LinkPicture(60), head) : head); g.Children.Add(words); g.Children.Add(answers);
        return g;
    }
    private WrapPanel Pills<V>(IEnumerable<(V Value, string Name)> all, List<V> chosen, double size)
    {
        var row = new WrapPanel();
        foreach (var (v, name) in all)
        {
            // The tick has its place in the pill's left end; the word makes room for it, the pill stays as wide.
            var on = chosen.Contains(v); var tick = new Tick(size * 0.82, on) { HorizontalAlignment = HorizontalAlignment.Left, Margin = new(-size * 0.72, 0, 0, 0) };
            var room = new TranslateTransform(on ? size * 0.4 : 0, 0); var word = Kit.T(name, size, FontWeight.SemiBold); word.RenderTransform = room;
            var t = new Tap(new Panel { Children = { word, tick } }, Look.Pill, null) { Height = size * 2.7, Corner = 100, Inset = new(size * 1.4, 0), On = on, Margin = new(0, 0, 9, 9) };
            t.Press = () =>
            {
                if (!chosen.Remove(v)) chosen.Add(v);
                t.On = tick.On = chosen.Contains(v); t.Dip(); Foot();
                double from = room.X, to = t.On ? size * 0.4 : 0; Clock.Glide(0.2, k => room.X = from + (to - from) * k);
            };
            row.Children.Add(new Panel { Children = { t } });
        }
        return row;
    }
    private Control One<V>(string title, V now, Action<V> choose, params (V Value, string Name, string Detail)[] all)
    {
        var all_ = new List<(Tap, Tick)>();
        var col = Kit.Col(8); col.MaxWidth = 460; col.HorizontalAlignment = HorizontalAlignment.Left;
        var here = visit;
        foreach (var (v, name, detail) in all)
        {
            var words = Kit.Col(2, Kit.T(name, 17, FontWeight.SemiBold), detail == "" ? null : Kit.T(detail, 13.5, FontWeight.Normal, 0.7)); words.VerticalAlignment = VerticalAlignment.Center;
            var tick = new Tick(20, Equals(v, now)) { HorizontalAlignment = HorizontalAlignment.Right };
            var t = new Tap(new Panel { Children = { words, tick } }, Look.Pill, null) { May = n => Guard.Next(Time, n), MinHeight = 60, MinWidth = 460, Corner = 18, Inset = new(20, 10), On = Equals(v, now) };
            all_.Add((t, tick));
            t.Press = () =>
            {
                if (visit != here || !Guard.Next(Time)) return;
                foreach (var (o, sign) in all_) o.On = sign.On = o == t;
                t.Dip(); choose(v); After(here);
            };
            col.Children.Add(new Panel { Children = { t } });
        }
        return Question(title, "", col);
    }

    private readonly ReportChoice reports = new();
    /// <summary>Something on the page about reports was pressed. Passed over, an older yes does not grow.</summary>
    private bool answered;
    private Control Reports()
    {
        var here = visit;
        // Kept at once, then on to the next page. Every press counts, also one right after the page came.
        void Answer(bool all)
        {
            if (visit != here || over) return;
            if (all) reports.All(); else reports.Nothing();
            answered = true; reports.Save(); Foot(); After(here);
        }
        var page = reports.Choice(Answer, () => { answered = true; Foot(); }); page.MaxWidth = 560; page.HorizontalAlignment = HorizontalAlignment.Left; page.MinWidth = 420;
        return Question(ReportChoice.Name, ReportChoice.Sentry, page, true);
    }

    private Control Hello()
    {
        var field = name = Kit.Field(L("Dein Name", "Your name"), 22); field.Text = T.Name; field.MaxLength = 40;
        field.TextChanged += (_, _) => T.Name = (field.Text ?? "").Trim();
        field.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Go(1); } };
        field.AttachedToVisualTree += (_, _) => Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (!MainWindow.Now.PadUsed && step == Step.Hello && !asking) field.Focus(); }, Avalonia.Threading.DispatcherPriority.Background);
        var under = new Border { Height = 1, Background = Kit.White(0.35) };
        var col = Kit.Col(8, Kit.T(L("Wie heißt du?", "What is your name?"), 18, FontWeight.Bold), field, under, Kit.T(L("Du kannst das Feld auch leer lassen. Dein Name bleibt auf diesem PC.", "You can leave this empty. Your name stays on this PC."), 12.5, FontWeight.Normal, 0.62, true));
        col.Children.Add(Kit.T(L("Medium ist noch eine Beta. Wenn etwas nicht klappt, sag es mir über die Flagge oben rechts.", "Medium is still a beta. If something doesn’t work, tell me with the flag at the top right."), 14, FontWeight.Normal, 0.72, true).Margin(0, 34, 0, 0));
        col.MaxWidth = 440; col.HorizontalAlignment = HorizontalAlignment.Left; col.MinWidth = 440;
        var page = (Grid)Question("", L("Alle deine Spiele an einem Ort.\nEin paar kurze Fragen, dann findet Medium neue, die zu dir passen.", "All your games in one place.\nA few short questions, then Medium finds new ones that suit you."), col);
        page.Children[0] = new Welcome(L("Willkommen bei ", "Welcome to "), arrives ? this : null);
        return page;
    }

    private Control Steam()
    {
        var lib = Library.Now;
        var col = Kit.Col(0); col.MaxWidth = 520; col.HorizontalAlignment = HorizontalAlignment.Left; col.MinWidth = 520;
        var found = new List<Control>();
        foreach (var s in new[] { Store.Steam, Store.Epic, Store.Gog, Store.Itch }.Concat(Enum.GetValues<Store>().Where(s => s > Store.Own).Where(s => lib.Games.Any(g => g.Store == s))))
        {
            var n = lib.Games.Count(g => g.Store == s && g.Installed);
            var row = new Grid { ColumnDefinitions = new("*,Auto"), Height = 40, Margin = new(Panels.Inset, 0), Opacity = n > 0 ? 1 : 0.5 };
            row.Children.Add(Kit.T(s.Title(), 15, FontWeight.SemiBold));
            row.Children.Add(Kit.T(n > 0 ? n == 1 ? L("1 Spiel", "1 game") : L($"{n} Spiele", $"{n} games") : L("Nichts gefunden", "Nothing found"), 15, FontWeight.SemiBold).With(t => Grid.SetColumn(t, 1)));
            found.Add(row);
        }
        col.Children.Add(Panels.Card(L("Auf diesem PC gefunden", "Found on This PC"), [.. found]));
        col.Children.Add(SteamAccount.SignedIn ? Kit.T(L($"Steam ist verbunden: {Settings.Now.SteamAccount}", $"Steam is connected: {Settings.Now.SteamAccount}"), 15, FontWeight.SemiBold).Margin(0, 22, 0, 0)
            : Kit.Button(L("Mit Steam verbinden", "Connect to Steam"), "qrcode", Look.Soft, () => MainWindow.Now.Show(new SteamSignIn { Closed = () => { if (step == Step.Steam && !over) Show(true, false); } }), 15).Margin(0, 22, 0, 0));
        return Question(L("Deine Spiele", "Your Games"), L("Mit Steam siehst du auch Spiele, die gerade nicht installiert sind. Ohne Passwort: Du bestätigst in der Steam-App.", "With Steam you also see games that are not installed right now. No password: you confirm in the Steam app."), col);
    }

    /// <summary>The same switches stand in Settings.</summary>
    public static Control Speed()
    {
        var s = Settings.Now;
        return Panels.Card(null,
            Panels.Toggle(L("Spiele bevorzugen", "Put games first"), s.Favor, on => { s.Favor = on; Settings.Save(false); }, L("Das Spiel bekommt Vorrang vor anderen Programmen, Medium selbst hält sich zurück.", "The game goes before other programs, and Medium itself steps back.")),
            Panels.Toggle(L("Schnellster Energieplan", "Fastest power plan"), s.FastPlan, on => { s.FastPlan = on; Settings.Save(false); }, L("Windows schaltet beim Spielen auf „Höchstleistung“ und danach wieder zurück. Braucht mehr Strom, nur am Netzteil.", "Windows switches to “High performance” while you play and back afterwards. Uses more power, only when plugged in.")),
            Panels.Choice<SteamHead>(L("Steam bereithalten", "Keep Steam ready"), [(SteamHead.Never, L("Nie", "Never")), (SteamHead.Page, L("Auf der Spielseite", "On a game’s page")), (SteamHead.Start, L("Mit Medium", "With Medium"))], s.SteamHead, v => { s.SteamHead = v; Settings.Save(false); if (v == SteamHead.Start) Boost.WarmSteam(); }, L("Medium startet Steam leise im Hintergrund, damit ein Spiel nicht darauf warten muss.", "Medium starts Steam quietly in the background, so a game does not have to wait for it.")));
    }

    /// <summary>The games are dealt out from the middle, one after the other.</summary>
    private static void Deal(Panel table, List<Panel> cards)
    {
        const double takes = 0.5, apart = 0.08;
        var ways = cards.Select((c, i) => (Card: c, From: new Vector(table.Bounds.Width / 2 - c.Bounds.Center.X, 170 - c.Bounds.Center.Y), Lean: (i % 2 == 0 ? -1 : 1) * 0.1)).ToList();
        foreach (var c in cards) { c.RenderTransformOrigin = RelativePoint.Center; if (!Clock.Moves) c.Opacity = 1; }
        if (!Clock.Moves) return;
        double t = 0;
        Clock.Run(dt =>
        {
            t += dt;
            for (var i = 0; i < ways.Count; i++)
            {
                var (c, from, lean) = ways[i]; var x = Math.Clamp((t - i * apart) / takes, 0, 1); var left = Math.Pow(1 - x, 3);
                c.Opacity = Math.Min(1, x * 5); c.ZIndex = x is > 0 and < 1 ? 1 : 0;
                c.RenderTransform = x >= 1 ? null : new MatrixTransform(Matrix.CreateRotation(lean * left) * Matrix.CreateTranslation(from * left));
            }
            return t < takes + apart * (ways.Count - 1);
        });
    }

    private Control Fitting()
    {
        var grid = new WrapPanel { Margin = new(12, 12, 0, 40) };
        var wait = Kit.T(T.Empty ? L("Deine Antworten änderst du jederzeit in den Einstellungen.", "You can change your answers in Settings at any time.") : L("Medium sucht Spiele für dich …", "Medium is looking for games for you…"), 15, FontWeight.Medium, 0.72, true);
        if (!T.Empty) _ = Fill();
        return Question(T.Empty ? L("Alles bereit", "All Set") : L("Das passt zu dir", "Games for you"), "", T.Empty ? wait : new Scroller(Kit.Col(4, wait.Margin(12, 0, 0, 0), grid)).Margin(-12, 0, 0, 0));
        async Task Fill()
        {
            var found = await Picks.ForYou();
            if (step != Step.Picks || over) return;
            wait.Text = found is null ? L("Steam antwortet gerade nicht. Deine Vorschläge findest du später im Shop.", "Steam is not answering right now. You will find your suggestions in the Shop later.") : L("Du findest sie auch im Shop. Deine Antworten änderst du in den Einstellungen.", "You will also find them in the Shop. You can change your answers in Settings.");
            var cards = new List<Panel>();
            foreach (var p in (found ?? []).Take(9))
            {
                var t = Tiles.Wide(p.Item, 262); var open = t.Press; t.Margin = new(0, 0, 20, 22);
                t.Press = () => { Finish(); open?.Invoke(); };
                var card = new Panel { Children = { t }, Opacity = 0 }; cards.Add(card); grid.Children.Add(card);
            }
            Avalonia.Threading.Dispatcher.UIThread.Post(() => Deal(grid, cards), Avalonia.Threading.DispatcherPriority.Loaded);
        }
    }
}

/// <summary>Leaving the introduction is a decision, not a slip.</summary>
public sealed class SkipQuestion(Action skip) : Dialog(L("Einführung überspringen?", "Skip the introduction?"), Kit.T(L("Du kannst sie jederzeit in den Einstellungen noch einmal ansehen.", "You can see it again in Settings at any time."), 14, FontWeight.Normal, 0.85, true), 420,
    (L("Weitermachen", "Keep Going"), null), (L("Überspringen", "Skip"), skip))
{
    public Action? Closed { get; init; }
    public override void Close() { base.Close(); Closed?.Invoke(); }
}

/// <summary>Up to eight covers in a row that drift by, dark and slow, below the words of the page and cut off by the window. They rest when the window is not in front.</summary>
public sealed class Passing : Canvas
{
    private readonly List<Game> games; private readonly List<Border> all = [];
    private double at, pitch, high; private bool runs;
    public Passing(List<Game> games) { this.games = games; Opacity = 0.22; IsHitTestVisible = false; ClipToBounds = true; }
    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e) { base.OnAttachedToVisualTree(e); MainWindow.Now.Activated += Go; Go(); }
    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e) { base.OnDetachedFromVisualTree(e); MainWindow.Now.Activated -= Go; }
    private void Go(object? sender, EventArgs e) => Go();
    private void Go() { if (!runs && Clock.Moves && !Sheet.Slow) { runs = true; Clock.Run(Step); } }
    private bool Step(double dt) { if (Bounds.Width > 0) { at += 13 * dt; Place(); } return runs = Clock.Moves && !Sheet.Slow && this.IsAttachedToVisualTree() && MainWindow.Now.IsActive; }
    protected override Size ArrangeOverride(Size s)
    {
        var h = Math.Round(Math.Clamp(s.Height * 0.5, 240, 760));
        if (Math.Abs(h - high) > 1)
        {
            high = h; Children.Clear(); all.Clear();
            foreach (var g in games) { var c = Kit.Art(g, false, h * 2 / 3, h, 14); all.Add(c); Children.Add(c); }
            foreach (var c in all) c.Measure(Avalonia.Size.Infinity);
        }
        // As far apart that one that leaves on the left has room to come back on the right.
        pitch = Math.Max(h * 2 / 3 + 34, (s.Width + h * 2 / 3) / games.Count);
        Place();
        return base.ArrangeOverride(s);
    }
    private void Place()
    {
        double wide = high * 2 / 3, round = pitch * all.Count;
        for (var i = 0; i < all.Count; i++)
        {
            var x = ((i * pitch - at) % round + round + wide) % round - wide;
            all[i].RenderTransform = new TranslateTransform(x, Math.Max(Bounds.Height * 0.6, 454));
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
        body.Children.Add(Kit.Line(L("Zeit", "Time"), null, Kit.Choice<Pace>([(Pace.Any, L("Egal", "Any")), (Pace.Short, L("Kurz", "Short")), (Pace.Long, L("Ganzer Abend", "All evening"))], pace, v => { pace = v; Rank(); })));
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
        list = Picks.Tonight(Library.Now.Games.Where(g => g.Installed || g is { Store: Store.Steam, Owned: true }), facts ?? [], mood, pace, seed, DateTime.Now, Library.Now.StageOf); at = 0; Paint();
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
        var other = Kit.Button(L("Etwas anderes", "Something Else"), "dice", Look.Soft, () => { if (++at >= Math.Min(list.Count, 12)) { seed++; Rank(); } else Paint(); (buttons.Children.FirstOrDefault() as Tap)?.Sign()?.Tumble(); }, 13.5); other.Height = 38;
        var play = Kit.Button(g.Installed ? L("Spielen", "Play") : L("Zum Spiel", "Go to Game"), null, Look.White, () => { Close(); if (g.Installed) MainWindow.Now.Play(g); else MainWindow.Now.Open(g); }, 13); play.Height = 38;
        buttons.Children.Add(other); buttons.Children.Add(play); SetFirst(play);
        if (again) KeyCursor.Choose(other, false);
    }
}

/// <summary>A short text, e.g. the name of a collection.</summary>
public sealed class AskText : Dialog
{
    public AskText(string title, string hint, string ok, Action<string> done, string start = "") : this(title, hint, Kit.Field(hint, 18).With(f => f.Text = start), ok, done) { }
    private AskText(string title, string hint, TextBox field, string ok, Action<string> done) : base(title, new Border { Background = Kit.White(0.1), CornerRadius = new(12), Padding = new(14, 8), Child = field }, 420, (ok, () => { if (field.Text?.Trim() is { Length: > 0 } t) done(t); else MainWindow.Now.Show(new AskText(title, hint, ok, done)); }), (L("Abbrechen", "Cancel"), null))
    {
        field.MaxLength = 40;
        field.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; FirstTap?.Push(); } };
        field.AttachedToVisualTree += (_, _) => Avalonia.Threading.Dispatcher.UIThread.Post(() => field.Focus(), Avalonia.Threading.DispatcherPriority.Background);
    }
}

/// <summary>In which of the user's collections a game stands.</summary>
public sealed class Shelving : Dialog
{
    public Shelving(Game g) : this(g, Kit.Col(4)) { }
    private Shelving(Game g, StackPanel col) : base(L("Sammlungen", "Collections"), col, 380, (L("Fertig", "Done"), null)) => Fill(g, col);
    private static void Lift() => (MainWindow.Now.Page as GamePage)?.Case?.Lift();
    private static void Fill(Game g, StackPanel col)
    {
        col.Children.Clear();
        foreach (var c in Library.Now.Mine.Collections)
        {
            var mark = new Tick(17, c.Games.Contains(g.Id)) { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            var t = new Tap(new Panel { Children = { Kit.T(c.Name, 14.5, FontWeight.SemiBold), mark } }, Look.Bare, null) { Height = 42, Corner = 12, Inset = new(12, 0), Margin = new(-12, 0) };
            t.Press = () => { Library.Now.Shelve(c, g); mark.On = c.Games.Contains(g.Id); if (c.Games.Contains(g.Id)) Lift(); };
            col.Children.Add(t);
        }
        col.Children.Add(new Tap(Kit.Row(12, new Icon("plus", 17), Kit.T(L("Neue Sammlung …", "New Collection…"), 14.5, FontWeight.SemiBold)), Look.Bare, () => MainWindow.Now.Show(new AskText(L("Neue Sammlung", "New Collection"), L("Name", "Name"), L("Anlegen", "Create"), n => { Library.Now.Collect(n, g); Fill(g, col); Lift(); }))) { Height = 42, Corner = 12, Inset = new(12, 0), Margin = new(-12, 0) });
    }
}
