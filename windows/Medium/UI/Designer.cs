using System.Collections.Concurrent;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Input.Platform;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using Avalonia.VisualTree;
using SkiaSharp;
using static Medium.Text;

namespace Medium;

/// <summary>A small case, or its disc, in a given design. Drawn once and kept, so a page that is built anew does not blink.</summary>
public sealed class Preview : Control
{
    private static readonly ConcurrentDictionary<string, SKImage> kept = new();
    private readonly bool disc;
    private readonly CaseDesign design;
    private SKImage? picture;
    public Preview(Game g, CaseDesign design, double height, bool disc = false)
    {
        this.disc = disc; this.design = design; Height = height; Width = disc ? height : height * 2 / 3; HorizontalAlignment = HorizontalAlignment.Center; IsHitTestVisible = false;
        var key = $"{design.Code} {g.Id} {g.Cover} {disc}";
        if (kept.TryGetValue(key, out picture)) return;
        _ = Task.Run(async () =>
        {
            var found = await Pictures.First(disc ? await Pictures.Hero(g) : await Pictures.Portrait(g), disc ? 500 : 300);
            using var art = found?.Picture;
            var made = disc ? Cases.Printed(art, art is not null && art.Width > art.Height * 2.2, design.Disc, design.Color) : Cases.Draw(art, false, g.Name, (int)(height * 1.6), design);
            if (kept.Count > 60) kept.Clear();
            if (art is not null) kept[key] = made;
            Dispatcher.UIThread.Post(() => { picture = made; InvalidateVisual(); });
        });
    }
    public override void Render(DrawingContext c)
    {
        if (picture is null) return;
        if (disc) { var s = (float)(Width / picture.Width); c.Custom(new Sheet(new(-20, -20, Width + 40, Height + 40), [new(picture, SKMatrix.CreateScale(s, s))])); return; }
        // Without its reflection: words stand right below.
        c.Custom(new Sheet(new(-20, -20, Width + 40, Height + 40), [.. Sheet.Case(picture, Sheet.Tilt(Width / 2, Height / 2, 1, 0, 1000), Height, design, 1, glint: 0).Select(i => i with { Shade = 0 })]));
    }
}

/// <summary>One case to look at: it leans towards the pointer and catches the light.</summary>
public sealed class DesignStage : Control
{
    private readonly double high;
    private SKImage? picture, print;
    private CaseDesign design = new();
    private Point at, aim;
    private bool runs;
    /// <summary>Stands straight: something is being moved on it.</summary>
    public bool Still { get; set { field = value; Lean(default); } }
    public DesignStage(double height) { high = height; Width = height * 2 / 3 * 1.36; Height = height + 48; HorizontalAlignment = HorizontalAlignment.Left; VerticalAlignment = VerticalAlignment.Top; }
    public void Show(SKImage p, SKImage? round, CaseDesign d) { (picture, print, design) = (p, round, d); InvalidateVisual(); }
    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        var p = e.GetPosition(this); Lean(new(Math.Clamp(p.X / (high * 2 / 3) * 2 - 1, -1, 1), Math.Clamp(p.Y / high * 2 - 1, -1, 1)));
    }
    protected override void OnPointerExited(PointerEventArgs e) { base.OnPointerExited(e); Lean(default); }
    private void Lean(Point to)
    {
        aim = Clock.Moves && !Still ? to : default;
        if (runs) return;
        runs = true;
        Clock.Run(dt =>
        {
            if (!this.IsAttachedToVisualTree()) return runs = false;
            at += (aim - at) * Math.Min(1, dt * 9);
            if (Math.Abs(aim.X - at.X) + Math.Abs(aim.Y - at.Y) < 0.002) { at = aim; runs = false; }
            InvalidateVisual();
            return runs;
        });
    }
    public override void Render(DrawingContext c)
    {
        c.FillRectangle(Brushes.Transparent, new(Bounds.Size));   // feels the pointer everywhere
        if (picture is null) return;
        var w = high * 2 / 3; var place = Sheet.Tilt(w / 2, high / 2, 1, at.X * 26 * Math.PI / 180, high * 3.2);
        var items = new List<Sheet.Item>();
        if (print is not null) items.AddRange(Sheet.Disc(print, Sheet.Tilt(w / 2, high / 2, 1, 0, high * 3.2), w, Handover.PageSlide, 1, 0, style: design.Disc));
        items.AddRange(Sheet.Case(picture, place, high, design, at: at.X * 0.75, glint: Math.Min(1, Math.Sqrt(at.X * at.X + at.Y * at.Y) * 1.6)));
        c.Custom(new Sheet(new(-60, -60, Width + 120, Height + 120), items));
    }
}

/// <summary>Makes a case over the whole window, for all games or for one: its parts on one side, its stickers on the other. The same as on the Mac (DesignView.swift).</summary>
public sealed class Designer : Dialog
{
    private const double High = 560, Wide = High * 2 / 3;
    private readonly Game? game;
    private Game shown;
    /// <summary>The picture on the front: null is the game's own art. `mine`: the last own one, so that one can go back and forth.</summary>
    private string? cover, mine;
    private readonly StackPanel front = Kit.Col(16);
    public enum Side { Front, Case, Stickers }
    private Side side;
    private readonly LookTheme? look;
    private readonly StackPanel parts = Kit.Col(17), own = Kit.Row(6), tray = Kit.Col(20), below = Kit.Row(10);
    private readonly Panel sides = new();
    private readonly DesignStage stage = new(High);
    private readonly StickerBoard board = new(Wide, High);
    private readonly TextBlock note = Kit.T("", 13, FontWeight.Normal, 0.62), hint = Kit.T("", 14, FontWeight.Normal, 0.62, true);
    private readonly CaseDesign first;
    private readonly List<Sticker> begin;
    /// <summary>hadOwn: these cases have stickers of their own already, not only what the design brings along.</summary>
    private readonly bool gift, hadOwn;
    private CaseDesign draft;
    private bool sticks => side == Side.Stickers;
    /// <summary>Games in the library can wear a picture of the user's.</summary>
    private bool HasFront => game is { Owned: true } && !gift && Library.Now[game.Id] is not null;
    private int drawn;

    /// <summary>gift: it is made for a friend, nothing changes on this shelf. look: a saved look that is worked on. side: what comes first.</summary>
    public Designer(Game? game, bool gift = false, LookTheme? look = null, Side side = Side.Case, bool searches = false) : base(null, new Panel())
    {
        this.game = game; this.look = look; this.gift = gift; cover = mine = game?.Cover; this.side = side == Side.Front && !HasFront ? Side.Case : side; shown = game ?? MainWindow.Now.Home.Flow.Current ?? new Game { Id = "none", Name = "Medium" };
        draft = first = game is null ? CaseDesign.Common : CaseDesign.Of(game);
        var on = game is not null ? Sticker.On(game) : Settings.Now.CommonStickers is { } all ? Sticker.Read(all) : null;
        hadOwn = gift || (game is null ? on is not null : Sticker.Of(game) is not null); begin = [.. on ?? (Sticker.From(draft.Sticker) is { } s ? [s] : [])];

        Children.Clear();
        var c = MainWindow.Now.Tint; Color Mix(double k) => Color.FromRgb((byte)(c.R * k + 14), (byte)(c.G * k + 13), (byte)(c.B * k + 18));
        Background = new LinearGradientBrush { StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(1, 1, RelativeUnit.Relative), GradientStops = { new(Mix(0.62), 0), new(Mix(0.3), 1) } };
        var head = Kit.Col(2, Kit.Title(gift ? L("Hülle verschenken", "Gift a Case") : look is not null ? L("Look bearbeiten", "Edit Look") : game is null ? L("Hüllen gestalten", "Design Cases") : L("Hülle gestalten", "Design Case"), 24),
            Kit.T(look?.Title ?? game?.Name ?? L("Für alle Spiele, die keine eigene haben.", "For all games without one of their own."), 14, FontWeight.Normal, 0.62));
        // As large as the window lets it be, its reflection above the buttons.
        stage.PointerPressed += (_, e) => { board.Choose(null); e.Handled = true; };
        board.HorizontalAlignment = HorizontalAlignment.Left; board.VerticalAlignment = VerticalAlignment.Top;
        var case_ = new Viewbox { Stretch = Stretch.Uniform, Child = new Panel { Width = Wide * 1.44, Height = High + 90, Children = { stage, board } }, MaxHeight = 860 };
        var choice = Kit.Choice<Side>([.. HasFront ? new[] { (Side.Front, "Front") } : [], (Side.Case, L("Hülle", "Case")), (Side.Stickers, L("Sticker", "Stickers"))], this.side, Turn); turns = choice; choice.HorizontalAlignment = HorizontalAlignment.Left;
        sides.Children.Add(front); sides.Children.Add(parts); sides.Children.Add(tray);
        var scroll = new Scroller(new Border { Padding = new(14, 4, 14, 14), Child = sides }) { Margin = new(-14, 18, -14, 0) };
        var right = new Grid { RowDefinitions = new("Auto,*"), MaxHeight = 560, Children = { choice, scroll } }; Grid.SetRow(scroll, 1);
        var middle = new Grid { ColumnDefinitions = new("*,40,480"), Children = { case_, right } }; Grid.SetColumn(right, 2);
        var foot = new Grid { Height = 40, ColumnDefinitions = new("*,Auto") };
        var end = Kit.Row(10); Grid.SetColumn(end, 1); foot.Children.Add(below); foot.Children.Add(end);
        var page = new Grid { RowDefinitions = new("Auto,*,Auto"), Margin = new(40, 34, 40, 26), Children = { head, middle, foot } }; middle.Margin = new(0, 14, 0, 8); Grid.SetRow(middle, 1); Grid.SetRow(foot, 2);
        Children.Add(page);

        var sorts = new WrapPanel { Margin = new(-5, 0, 0, 0), Width = 9 * 53 + 5, HorizontalAlignment = HorizontalAlignment.Left };
        foreach (var k in StickerBook.All) sorts.Children.Add(StickerFaces.Tile(k.Id, 50, () => Stick(k.Id)).With(t => t.Margin = new(0, 0, 3, 6)));
        tray.Children.Add(sorts);
        tray.Children.Add(Kit.Col(6, Kit.T(L("Eigene Bilder", "Your Pictures"), 15, FontWeight.SemiBold), new Scroller(new Border { Padding = new(0, 4), Child = own }, true)));
        tray.Children.Add(Kit.Col(6, Kit.Row(2, [.. board.Tools]).Margin(-10, 0), hint));

        end.Children.Add(Small(L("Abbrechen", "Cancel"), null, Close));
        if (game is not null && !gift && (CaseDesign.HasOwn(game) || Sticker.Of(game) is not null)) end.Children.Insert(0, Small(L("Wie alle anderen", "Like All Others"), null, () => Keep(null, null)));
        var done = Kit.Button(gift ? L("Einpacken", "Wrap It") : L("Fertig", "Done"), null, Look.White, () =>
        {
            board.Choose(null);
            if (gift) MainWindow.Now.Show(new SendDialog(new(ParcelKind.Gift) { Games = [Parcel.Of(shown)], Design = draft, Stickers = board.Stickers }, Leave)); else Keep(draft, hadOwn || !board.Stickers.SequenceEqual(begin) ? board.Stickers : null);
        }, 13).With(t => t.Height = 38); end.Children.Add(done); SetFirst(done);

        Loses = () => draft == first && cover == game?.Cover && board.Stickers.SequenceEqual(begin) ? null : (L("Änderungen verwerfen?", "Discard your changes?"), L("Deine Hülle bleibt dann, wie sie war.", "Your case then stays the way it was."));
        board.Changed += Say; board.Set(begin, false); board.Wheel(this); FillOwn(); Turn(this.side);
        asked.Text = shown.Name; asked.KeyDown += (_, e) => { if (e.Key == Avalonia.Input.Key.Enter) { e.Handled = true; Seek(); } };
        if (searches && HasFront) Dispatcher.UIThread.Post(Seek, DispatcherPriority.Background);
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, (_, e) => { e.DragEffects = e.DataTransfer.Contains(DataFormat.File) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; });
        AddHandler(DragDrop.DropEvent, (_, e) => { e.Handled = true; foreach (var f in (e.DataTransfer.TryGetFiles() ?? []).Take(6)) if (f.TryGetLocalPath() is { } path) { if (this.side == Side.Front) { Wear(path); break; } Take(path); } });
    }
    private readonly Border turns;
    /// <summary>It covers the window: there is nothing beside it.</summary>
    protected override void Beside() { }
    private static Tap Small(string name, string? icon, Action act) => Kit.Button(name, icon, Look.Soft, act, 13).With(t => t.Height = 38);

    /// <summary>From the case to its stickers and back.</summary>
    private void Turn(Side to)
    {
        side = to; front.IsVisible = to == Side.Front; parts.IsVisible = to == Side.Case; tray.IsVisible = board.IsVisible = stage.Still = sticks; note.Text = ""; board.Choose(null);
        Foot(); if (to == Side.Front) Fronts(); if (to == Side.Case) Fill(); _ = Draw();
    }
    private void Foot()
    {
        below.Children.Clear();
        if (sticks) { if (board.Stickers.Count > 0) below.Children.Add(Small(L("Alle abziehen", "Peel All Off"), null, board.Clear)); }
        else if (side == Side.Case)
        {
            below.Children.Add(Small(L("Überrasch mich", "Surprise Me"), "dice", () => Bring(draft.Surprise())));
            below.Children.Add(Small(L("Code kopieren", "Copy Code"), null, async () => { if (TopLevel.GetTopLevel(this)?.Clipboard is { } c) { await c.SetTextAsync(draft.Code); note.Text = L("Kopiert. Schick ihn jemandem mit Medium.", "Copied. Send it to someone with Medium."); } }));
            below.Children.Add(Small(L("Code einfügen", "Paste Code"), null, async () =>
            {
                var text = TopLevel.GetTopLevel(this)?.Clipboard is { } c ? await c.TryGetTextAsync() : null;
                if (CaseDesign.Read(text) is { } d) Bring(d); else note.Text = L("In der Zwischenablage ist kein Code für eine Hülle.", "There is no code for a case on the clipboard.");
            }));
        }
        note.VerticalAlignment = VerticalAlignment.Center; below.Children.Add(note);
    }
    private void Say()
    {
        hint.Text = board.Hint;
        if (sticks && below.Children.OfType<Tap>().Any() != board.Stickers.Count > 0) Foot();
    }
    private void Stick(string kind)
    {
        if (board.Stickers.Count >= Sticker.Most) { note.Text = L($"Mehr als {Sticker.Most} Sticker passen nicht auf eine Hülle.", $"No more than {Sticker.Most} stickers fit on a case."); return; }
        note.Text = ""; board.Stick(kind);
    }
    private void Keep(CaseDesign? d, IReadOnlyList<Sticker>? on)
    {
        Leave();
        if (game is null) { Settings.Now.CommonStickers = on is null ? null : Sticker.Text(on); CaseDesign.Set(null, d); }
        else { Sticker.Set(game, on); if (d != first) CaseDesign.Set(game, d); if (cover != game.Cover) Pick.Cover(game, cover); }
        look?.Change();
        if (game is not null) (MainWindow.Now.Page as GamePage)?.Case?.Show(Library.Now[game.Id] ?? game);
    }
    private void Change(CaseDesign d) { draft = d; note.Text = ""; Fill(); _ = Draw(); }
    /// <summary>A design brings one sticker along: it only goes on where nothing sticks yet.</summary>
    private void Bring(CaseDesign d)
    {
        if (board.Stickers.Count == 0 && Sticker.From(d.Sticker) is { } s) board.Set([s], false);
        Change(d with { Sticker = first.Sticker });
    }

    // Its front

    private void Fronts()
    {
        front.Children.Clear();
        const double high = 148;
        Tap One(string name, bool on, Game? g, Action act)
        {
            Control what = g is null
                ? new Border { Width = high * 2 / 3, Height = high, CornerRadius = new(12), Background = Kit.White(0.1), Child = Kit.Col(10, new Icon("plus", 26) { HorizontalAlignment = HorizontalAlignment.Center }, Kit.T(L("Bild wählen", "Choose"), 13.5, FontWeight.Medium).With(t => t.HorizontalAlignment = HorizontalAlignment.Center)).With(c => c.VerticalAlignment = VerticalAlignment.Center) }
                : new Preview(g, draft, high);
            what.Opacity = on || g is null ? 1 : 0.6; what.HorizontalAlignment = HorizontalAlignment.Center;
            var t = new Tap(Kit.Col(10, what, Kit.T(name, 14, on ? FontWeight.SemiBold : FontWeight.Normal, on ? 1 : 0.62).With(x => x.HorizontalAlignment = HorizontalAlignment.Center)), Look.Bare, act) { Corner = 12, Inset = new(10), KeepsColors = true };
            Avalonia.Automation.AutomationProperties.SetName(t, name);
            return t;
        }
        async void Choose() { if (await Pick.File(L("Bild für die Hülle", "Picture for the case"), L("Bilder", "Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp") is { } path) Wear(path); }
        void Take(string? path) { cover = path; Mark(); shown = shown with { Cover = path }; note.Text = ""; Fronts(); _ = Draw(); }
        front.Children.Add(Kit.Row(8, One(L("Vom Spiel", "From the game"), cover is null, shown with { Cover = null }, () => Take(null)),
            One(L("Eigenes Bild", "Your own picture"), cover is not null, mine is null ? null : shown with { Cover = mine }, () => { if (mine is null) Choose(); else Take(mine); })).Margin(-10, 0, 0, 0));
        front.Children.Add(Kit.Button(mine is null ? L("Bild auswählen …", "Choose Picture…") : L("Anderes Bild auswählen …", "Choose Another Picture…"), "photo", Look.Soft, Choose, 13.5) is var pick ? Kit.Row(14, pick, Kit.T(L("Oder zieh eins hierher.", "Or drag one here."), 14, FontWeight.Normal, 0.62).With(t => t.VerticalAlignment = VerticalAlignment.Center)) : null!);
        (net.Parent as Panel)?.Children.Remove(net); front.Children.Add(net);
        if (net.Children.Count == 0) Net();
    }

    // Pictures of the same game from Steam and Wikipedia, also for games of other stores

    private readonly StackPanel net = Kit.Col(12), hits = Kit.Row(6);
    private readonly TextBox asked = Kit.Field(L("Name des Spiels", "Name of the game"), 14);
    private readonly TextBlock found = Kit.T(L("Medium fragt Steam und Wikipedia nach diesem Namen, sonst nichts.", "Medium asks Steam and Wikipedia for this name, nothing else."), 14, FontWeight.Normal, 0.62, true);
    private readonly Dictionary<FoundCover, Tap> faces = [];
    private string? chosen;
    private int seeks;
    private void Net()
    {
        asked.FontWeight = FontWeight.Normal; asked.Padding = new(12, 0);
        var box = new Border { CornerRadius = new(10), Height = 36, Background = Kit.White(0.08), Child = asked };
        asked.GotFocus += (_, _) => box.Background = Kit.White(0.17); asked.LostFocus += (_, _) => box.Background = Kit.White(0.08);
        var go = Kit.Button(L("Suchen", "Search"), "magnifyingglass", Look.Soft, Seek, 13.5); Grid.SetColumn(go, 2);
        var row = new Grid { ColumnDefinitions = new("*,10,Auto"), Children = { box, go } };
        hits.Transitions = [new Avalonia.Animation.DoubleTransition { Property = OpacityProperty, Duration = TimeSpan.FromMilliseconds(180) }];
        net.Children.Add(Kit.T(L("Online suchen", "Search Online"), 15, FontWeight.SemiBold)); net.Children.Add(row);
        net.Children.Add(new Panel { Height = 168, Children = { found, new Scroller(new Border { Padding = new(0, 4), Child = hits }, true).With(s => s.Margin = new(-6, 0, 0, 0)) } });
    }
    private static string Nothing => L("Nichts gefunden. Versuch es mit einem kürzeren Namen.", "Nothing found. Try a shorter name.");
    private async void Seek()
    {
        var turn = ++seeks; var name = asked.Text ?? "";
        if (string.IsNullOrWhiteSpace(name)) return;
        hits.Opacity = 0.45; if (hits.Children.Count == 0) found.Text = L("Suche läuft …", "Searching…");
        var (all, answered) = await CoverSearch.Find(name);
        if (turn != seeks || TopLevel.GetTopLevel(this) is null) return;
        hits.Children.Clear(); faces.Clear(); hits.Opacity = 1;
        found.Text = all.Count > 0 ? "" : answered ? Nothing : L("Gerade kommt keine Antwort. Bist du online?", "No answer right now. Are you online?");
        foreach (var f in all) { var t = Face(f); faces[f] = t; hits.Children.Add(t); }
        // One after another, the closest first: Wikipedia does not like many questions at once.
        foreach (var f in all)
        {
            var file = Path.Combine(Path.GetTempPath(), $"medium-cover-{Convert.ToHexStringLower(System.Security.Cryptography.SHA1.HashData(System.Text.Encoding.UTF8.GetBytes(f.Id)))[..16]}.jpg");
            var made = await Task.Run(async () =>
            {
                try
                {
                    using var b = await CoverSearch.Picture(f); if (b is null) return null;
                    using var image = SKImage.FromBitmap(b); using var data = image.Encode(SKEncodedImageFormat.Jpeg, 90); System.IO.File.WriteAllBytes(file, data.ToArray());
                    using var small = b.Resize(new SKImageInfo(160, 160 * b.Height / b.Width), SKFilterQuality.High); return Pictures.ToAvalonia(small);
                }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("cover search", e.Message); return null; }
            });
            if (turn != seeks || TopLevel.GetTopLevel(this) is null) return;
            if (made is null) { hits.Children.Remove(faces[f]); faces.Remove(f); if (hits.Children.Count == 0) found.Text = Nothing; continue; }
            var tap = faces[f]; var face = (Image)((Panel)((Border)((StackPanel)tap.Content).Children[0]).Child!).Children[0]; face.Source = made; face.Opacity = 1;
            tap.Press = () => { Wear(file); chosen = f.Id; Mark(); }; tap.KeyStop = true;
        }
    }
    private Tap Face(FoundCover f)
    {
        var face = new Image { Width = 80, Height = 120, Stretch = Stretch.UniformToFill, Opacity = 0, Transitions = [new Avalonia.Animation.DoubleTransition { Property = OpacityProperty, Duration = TimeSpan.FromMilliseconds(220) }] };
        var tick = new Border { Width = 22, Height = 22, CornerRadius = new(11), Background = Brushes.White, Margin = new(0, 0, 6, 6), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom, IsVisible = false, [Avalonia.Controls.Documents.TextElement.ForegroundProperty] = Brushes.Black, Child = new Icon("checkmark", 12) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } };
        var what = new Border { Width = 80, Height = 120, CornerRadius = new(9), ClipToBounds = true, Background = Kit.White(0.08), Child = new Panel { Children = { face, tick } } };
        var t = new Tap(Kit.Col(6, what, Kit.T(f.Source, 12, FontWeight.Normal, 0.62)), Look.Bare, null) { Corner = 12, Inset = new(6), KeepsColors = true, KeyStop = false };
        Avalonia.Automation.AutomationProperties.SetName(t, $"{f.Title}, {f.Source}"); ToolTip.SetTip(t, $"{f.Title} · {f.Source}");
        return t;
    }
    /// <summary>The tick stands on the picture that the case wears.</summary>
    private void Mark()
    {
        foreach (var (f, t) in faces) ((Panel)((Border)((StackPanel)t.Content).Children[0]).Child!).Children[1].IsVisible = chosen == f.Id && cover is not null && cover == mine;
    }

    internal async void Wear(string path)
    {
        chosen = null; Mark();
        if (!HasFront) return;
        bool fits; try { fits = await Task.Run(() => { using var c = SKCodec.Create(path); return c is not null; }); } catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { fits = false; }
        if (!fits) { note.Text = L("Das Bild konnte nicht gelesen werden.", "The picture could not be read."); return; }
        cover = mine = path; Mark(); shown = shown with { Cover = path }; note.Text = ""; Fronts(); _ = Draw();
    }

    private async Task Draw()
    {
        var turn = ++drawn; var d = draft; var disc = d.HasDisc && Settings.Now.ShelfDisc; var on = sticks ? [] : board.Stickers;
        var (a, b) = await Task.Run(async () =>
        {
            var found = await Pictures.First(await Pictures.Portrait(shown), 900); using var art = found?.Picture;
            var wide = disc ? await Pictures.First(await Pictures.Hero(shown), 700) : null; using var face = wide?.Picture;
            return (Cases.Draw(art, false, shown.Name, 960, d, on), disc ? Cases.Printed(face, face is not null && face.Width > face.Height * 2.2, d.Disc, d.Color) : null);
        });
        if (turn == drawn) stage.Show(a, b, d);
    }

    private void Fill()
    {
        var before = KeyCursor.Current is { } now && parts.IsVisualAncestorOf(now) ? parts.GetVisualDescendants().OfType<Tap>().ToList().IndexOf(now) : -1;
        parts.Children.Clear();
        Tap Pick(Control what, string name, bool on, double inset, Action act, bool dims = true)
        {
            what.Opacity = on || !dims ? 1 : 0.6; what.RenderTransformOrigin = RelativePoint.Center; what.RenderTransform = new ScaleTransform(on ? 1.05 : 0.93, on ? 1.05 : 0.93);
            var t = new Tap(what, Look.Bare, act) { Corner = 10, Inset = new(inset), KeepsColors = true };
            Avalonia.Automation.AutomationProperties.SetName(t, name); ToolTip.SetTip(t, name);
            return t;
        }
        Control Part(string title, string? value, bool on, IEnumerable<Tap> all)
        {
            var row = Kit.Row(2, [.. all]); row.Margin = new(-6, 0, 0, 0);
            return Kit.Col(4, Kit.Row(8, Kit.T(title, 15, FontWeight.SemiBold), value is null ? null : Kit.T(value, 14, FontWeight.Normal, 0.62)), row).With(p => { p.Opacity = on ? 1 : 0.4; p.IsHitTestVisible = on; });
        }
        static Control Dot(IBrush b, bool on, bool light = false) => new Panel { Width = 24, Height = 24, Children = { new Border { Background = b, CornerRadius = new(12) }, new Border { Width = 8, Height = 8, CornerRadius = new(4), Background = light ? Brushes.Black : Brushes.White, IsVisible = on, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } } };
        static SolidColorBrush Brush(uint c, double white = 0) { byte M(uint v) => (byte)((v & 255) * (1 - white) + 255 * white); return new(Color.FromRgb(M(c >> 16), M(c >> 8), M(c))); }

        parts.Children.Add(Part(L("Hülle", "Case"), CaseDesign.Title(draft.Style), true, Enum.GetValues<CaseStyle>().Select(s => Pick(new Preview(shown, new(s), 72), CaseDesign.Title(s), s == draft.Style, 7, () => Change(draft with { Style = s })))));
        // Whether the colour is seen anywhere.
        var rainbow = new ConicGradientBrush(); var hues = Cases.Rainbow; for (var i = 0; i < hues.Length; i++) rainbow.GradientStops.Add(new(Brush(hues[i]).Color, i / (hues.Length - 1.0)));
        parts.Children.Add(Part(L("Farbe", "Color"), draft.Color is null ? L("Vom Spiel", "From the game") : null, draft.Style != CaseStyle.Plain || draft.Spine || draft.Disc == DiscStyle.Colored,
            CaseDesign.Colors.Select(c => Pick(Dot(Brush(c), draft.Color == c, c is 0xF2F2F0 or 0xE9BD3C), $"#{c:X6}", draft.Color == c, 4, () => Change(draft with { Color = c }), false)).Prepend(Pick(Dot(rainbow, draft.Color is null), L("Vom Spiel", "From the game"), draft.Color is null, 4, () => Change(draft with { Color = null }), false))));
        parts.Children.Add(Kit.Line(L("Oberfläche", "Finish"), null, Kit.Choice<CaseFinish>([.. Enum.GetValues<CaseFinish>().Select(f => (f, CaseDesign.Title(f)))], draft.Finish, f => Change(draft with { Finish = f }))).With(c => c.MinHeight = 36));
        Control Word(string title, bool on, bool can, Action<bool> set) => Kit.Row(6, Kit.T(title, 15, FontWeight.SemiBold), Kit.Switch(on, set)).With(r => { r.Opacity = can ? 1 : 0.4; r.IsHitTestVisible = can; });
        parts.Children.Add(Kit.Row(26, Word(L("Rücken mit Namen", "Spine with name"), draft.Spine, draft.Style != CaseStyle.Cartridge, on => Change(draft with { Spine = on })), Word(L("Gebraucht", "Worn"), draft.Worn, true, on => Change(draft with { Worn = on }))));
        parts.Children.Add(Part("Disc", CaseDesign.Title(draft.Disc), draft.HasDisc, Enum.GetValues<DiscStyle>().Select(s => Pick(new Preview(shown, new(Disc: s, Color: s == DiscStyle.Colored ? draft.Color : null), 52, true), CaseDesign.Title(s), s == draft.Disc, 7, () => Change(draft with { Disc = s })))));
        if (before >= 0) Dispatcher.UIThread.Post(() => { if (parts.GetVisualDescendants().OfType<Tap>().ElementAtOrDefault(before) is { } same) KeyCursor.Choose(same, false); }, DispatcherPriority.Loaded);
    }

    // What there is to stick on

    private void FillOwn()
    {
        own.Children.Clear();
        var add = new Tap(new Icon("plus", 20) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }, Look.Soft, async () =>
        {
            if (await Pick.File(L("Eigenes Bild", "Your own picture"), L("Bilder", "Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp", "*.gif", "*.bmp") is { } path) Take(path);
        }) { Width = 50, Height = 50, Corner = 12 };
        ToolTip.SetTip(add, L("Eigenes Bild …", "Your Own Picture…")); Avalonia.Automation.AutomationProperties.SetName(add, L("Eigenes Bild …", "Your Own Picture…"));
        own.Children.Add(add);
        var all = StickerBook.Own();
        if (all.Count == 0) own.Children.Add(Kit.T(L("Wähle ein Bild, oder zieh es hierher.", "Choose a picture, or drag it here."), 14, FontWeight.Normal, 0.62).With(t => { t.VerticalAlignment = VerticalAlignment.Center; t.Margin = new(8, 0, 0, 0); }));
        foreach (var kind in all)
        {
            var tile = StickerFaces.Tile(kind, 50, () => Stick(kind)); tile.Margin = default;
            void Away() => MainWindow.Now.Show(new Dialog(L("Dieses Bild wegwerfen?", "Throw this picture away?"), Kit.T(L("Es verschwindet auch von den Hüllen, auf denen es klebt. Dein eigenes Bild bleibt, wo es ist.", "It also comes off the cases it sticks to. Your original picture stays where it is."), 14, FontWeight.Normal, 0.75, true),
                (L("Wegwerfen", "Throw Away"), () =>
                {
                    board.Remove(kind);
                    StickerBook.Remove(kind); Sticker.Peel(kind); StickerFaces.Forget(); FillOwn();
                }), (L("Abbrechen", "Cancel"), null)));
            var cross = new Tap(new Icon("xmark", 9) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }, Look.Bare, Away) { Width = 18, Height = 18, Corner = 9, KeyStop = false, Background = Brushes.Transparent, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top };
            var dark = new Border { Background = new SolidColorBrush(Color.FromArgb(200, 0, 0, 0)), CornerRadius = new(9), Child = cross, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Opacity = 0, Transitions = [new Avalonia.Animation.DoubleTransition { Property = OpacityProperty, Duration = TimeSpan.FromMilliseconds(140) }] };
            ToolTip.SetTip(cross, L("Wegwerfen …", "Throw Away…")); Avalonia.Automation.AutomationProperties.SetName(cross, L("Wegwerfen …", "Throw Away…"));
            var both = new Panel { Background = Brushes.Transparent, Children = { tile, dark } };
            both.PointerEntered += (_, _) => dark.Opacity = 1; both.PointerExited += (_, _) => dark.Opacity = 0;
            own.Children.Add(both);
        }
    }
    private async void Take(string path)
    {
        try { var kind = await Task.Run(() => StickerBook.Add(path)); FillOwn(); if (!sticks) { Turn(Side.Stickers); foreach (var t in ((Panel)turns.Child!).Children.OfType<Tap>()) t.On = t == ((Panel)turns.Child!).Children[^1]; } Stick(kind); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException) { note.Text = L("Das Bild konnte nicht gelesen werden.", "The picture could not be read."); }
    }
}

/// <summary>What is new. Comes by itself once after an update, and from Settings with every version.</summary>
public sealed class NewsDialog : Dialog
{
    public NewsDialog(string title, IReadOnlyList<News> all) : base(title, List(all), 540, (L("Fertig", "Done"), null)) { }
    private static StackPanel List(IReadOnlyList<News> all)
    {
        var col = Kit.Col(30);
        foreach (var n in all)
        {
            var one = Rows(n.Items, 16); if (all.Count > 1) one.Children.Insert(0, Kit.T($"Medium {n.Version}", 18, FontWeight.Bold));
            col.Children.Add(one);
        }
        return col;
    }
    /// <summary>An icon, a title and its words, one below the other.</summary>
    internal static StackPanel Rows(IEnumerable<(string Icon, string Title, string Text, bool Reported)> items, double gap)
    {
        var one = Kit.Col(gap);
        foreach (var (icon, name, text, thanks) in items)
        {
            var row = new Grid { ColumnDefinitions = new("40,*") };
            row.Children.Add(new Icon(icon, 22) { HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new(0, 2, 0, 0) });
            var words = Kit.Col(2, Kit.T(name, 15.5, FontWeight.SemiBold), Kit.T(text, 13.5, FontWeight.Normal, 0.68, true)); if (thanks) words.Children.Add(Kit.Row(8, new Icon("heart", 15), Kit.T(L("Danke an alle, die das gemeldet haben.", "Thanks to everyone who reported this."), 13, FontWeight.SemiBold)).Margin(0, 5, 0, 0));
            Grid.SetColumn(words, 1); row.Children.Add(words);
            one.Children.Add(row);
        }
        return one;
    }
    /// <summary>Once, when a newer version runs than the one last read about.</summary>
    public static void Come()
    {
        var s = Settings.Now; var all = News.All;
        // Who had Medium before the letter was in it reads that first.
        if (!s.LetterRead && all.Count > 0 && s.SeenNews != all[0].Version) { s.LetterRead = true; MainWindow.Now.Show(new LetterDialog(Come)); return; }
        if (all.Count == 0 || s.SeenNews == all[0].Version) return;
        var fresh = News.Since(all, s.SeenNews); s.SeenNews = all[0].Version; Settings.Save(false);
        if (fresh.Count > 0) MainWindow.Now.Show(new NewsDialog(L($"Neu in Medium {fresh[0].Version}", $"New in Medium {fresh[0].Version}"), fresh));
    }
}
