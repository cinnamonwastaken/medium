using System.Collections.Concurrent;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform.Storage;
using Avalonia.Rendering;
using Avalonia.Threading;
using Avalonia.VisualTree;
using SkiaSharp;
using static Medium.Text;

namespace Medium;

/// <summary>
/// Puts stickers on one game's case: click one and it sticks, drag it where it belongs, pull its handle to turn it and make it larger.
/// The same parts as on the Mac (StickerSheet.swift).
/// </summary>
public sealed class StickerDialog : Dialog
{
    private const double High = 372, Wide = High * 2 / 3;
    private readonly Game game;
    private readonly CaseDesign design;
    private readonly Action<IReadOnlyList<Sticker>?> done;
    private readonly List<Sticker> begin;
    private readonly bool hadOwn;
    private readonly BareCase bare = new(High);
    private readonly Canvas board = new() { Width = Wide, Height = High };
    private readonly Border handle;
    private readonly StackPanel own = Kit.Row(6);
    private readonly TextBlock hint = Kit.T("", 13.5, FontWeight.Normal, 0.62, true), note = Kit.T("", 13, FontWeight.Normal, 0.75);
    private readonly List<Tap> tools = [];
    private readonly Tap front, peelAll;
    private Stuck? chosen;
    /// <summary>Follows the arrow keys until Enter is pressed again.</summary>
    private bool carried;

    public StickerDialog(Game game, CaseDesign design, IReadOnlyList<Sticker>? stickers, Action<IReadOnlyList<Sticker>?> done)
        : this(game, design, stickers, done, Kit.Col(18), new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Spacing = 10 }) { }
    private StickerDialog(Game game, CaseDesign design, IReadOnlyList<Sticker>? stickers, Action<IReadOnlyList<Sticker>?> done, StackPanel all, StackPanel below) : base(L("Sticker aufkleben", "Add Stickers"), all, 864)
    {
        this.game = game; this.design = design with { Sticker = CaseSticker.None }; this.done = done;
        hadOwn = stickers is not null; begin = [.. stickers ?? (Sticker.From(design.Sticker) is { } s ? [s] : [])];

        handle = new Border { Width = 24, Height = 24, CornerRadius = new(12), Background = Brushes.White, IsVisible = false, ZIndex = 900, Cursor = new Cursor(StandardCursorType.Hand), Child = new Icon("arrow.clockwise", 13) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }, BoxShadow = BoxShadows.Parse("0 1 6 0 #66000000") };
        Avalonia.Controls.Documents.TextElement.SetForeground(handle, Brushes.Black); ToolTip.SetTip(handle, L("Größe und Drehung", "Size and rotation"));
        board.Children.Add(handle); Pull();
        var stage = new Panel { Width = Wide, Height = High, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new(4, 0, 0, 0), Children = { bare, board } };
        bare.PointerPressed += (_, e) => { Choose(null); e.Handled = true; };

        var tray = new WrapPanel { Margin = new(-5, 0, 0, 0) };
        foreach (var k in StickerBook.All) tray.Children.Add(Tile(k.Id));
        var pictures = new Scroller(new Border { Padding = new(0, 4), Child = own }, true);
        tools.Add(Tool("minus", L("Kleiner", "Smaller"), s => s with { Size = s.Size - 30 })); tools.Add(Tool("plus", L("Größer", "Larger"), s => s with { Size = s.Size + 30 }));
        tools.Add(Tool("arrow.counterclockwise", L("Nach links drehen", "Turn left"), s => s with { Turn = s.Turn - 10 })); tools.Add(Tool("arrow.clockwise", L("Nach rechts drehen", "Turn right"), s => s with { Turn = s.Turn + 10 }));
        tools.Add(front = Kit.IconButton("square.stack.3d.up", L("Nach vorn holen", "Bring to front"), () => { if (chosen is { } c) { board.Children.Remove(c); board.Children.Add(c); KeyCursor.Choose(front, false); } }, Look.Bare));
        tools.Add(Kit.IconButton("trash", L("Abziehen", "Peel off"), () => { if (chosen is { } c) { board.Children.Remove(c); Choose(null); } }, Look.Bare));
        var line = Kit.Row(2, [.. tools, hint.With(h => { h.VerticalAlignment = VerticalAlignment.Center; h.Margin = new(12, 0, 0, 0); h.MaxWidth = 250; })]); line.Margin = new(-10, 0, 0, 0);
        var right = new Grid { RowDefinitions = new("Auto,Auto,*,Auto") };
        void Stand(Control c, int row) { Grid.SetRow(c, row); right.Children.Add(c); }
        Stand(tray, 0); Stand(Kit.Col(6, Kit.T(L("Eigene Bilder", "Your Pictures"), 15, FontWeight.SemiBold), pictures).With(p => p.Margin = new(0, 18, 0, 0)), 1); Stand(line, 3);
        var two = new Grid { ColumnDefinitions = new("294,*") }; Grid.SetColumn(right, 1); two.Children.Add(stage); two.Children.Add(right);
        all.Children.Add(Kit.T(game.Name, 14, FontWeight.Normal, 0.62)); all.Children.Add(two); all.Children.Add(below);

        note.VerticalAlignment = VerticalAlignment.Center; note.Margin = new(0, 0, 8, 0); below.Children.Add(note);
        below.Children.Add(peelAll = Kit.Button(L("Alle abziehen", "Peel All Off"), null, Look.Soft, () => { foreach (var p in Placed.ToList()) board.Children.Remove(p); Choose(null); }, 13).With(t => t.Height = 38));
        var ready = Kit.Button(L("Fertig", "Done"), null, Look.White, Finish, 13).With(t => t.Height = 38); below.Children.Add(ready); SetFirst(ready);

        foreach (var one in begin) Put(one, false);
        Choose(null); FillOwn(); _ = Draw();
        KeyCursor.Changed += Look_; DetachedFromVisualTree += (_, _) => KeyCursor.Changed -= Look_;
        // The wheel makes the chosen one larger or smaller, with Shift it turns it. Asked before what lies around it would scroll.
        AddHandler(PointerWheelChangedEvent, (_, e) =>
        {
            if (chosen is null || !new Rect(0, 0, Wide, High).Contains(e.GetPosition(board))) return;
            var by = e.Delta.Y != 0 ? e.Delta.Y : e.Delta.X;
            Change(s => e.KeyModifiers.HasFlag(KeyModifiers.Shift) ? s with { Turn = s.Turn + (int)Math.Round(by * 5) } : s with { Size = s.Size + (int)Math.Round(by * 25) }); e.Handled = true;
        }, Avalonia.Interactivity.RoutingStrategies.Tunnel);
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, (_, e) => { e.DragEffects = e.DataTransfer.Contains(DataFormat.File) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; });
        AddHandler(DragDrop.DropEvent, (_, e) => { e.Handled = true; foreach (var f in (e.DataTransfer.TryGetFiles() ?? []).Take(6)) if (f.TryGetLocalPath() is { } path) Take(path); });
    }

    private IEnumerable<Stuck> Placed => board.Children.OfType<Stuck>();
    private void Finish()
    {
        var now = Placed.Select(s => s.Now).ToList();
        Close(); done(!hadOwn && now.SequenceEqual(begin) ? null : now);
    }
    private async Task Draw()
    {
        bare.Show(await Task.Run(async () =>
        {
            var found = await Pictures.First(await Pictures.Portrait(game), 600); using var art = found?.Picture;
            return Cases.Draw(art, false, game.Name, 640, design);
        }), design);
    }

    // The case

    private Stuck Put(Sticker s, bool falls)
    {
        var one = new Stuck(s, Wide, High); one.Press = () => { if (carried && chosen == one) Choose(one); else Choose(one, true); };
        one.Taken += () => Choose(one); one.Moved += Follow;
        one.Steers = way =>
        {
            if (!carried || chosen != one) return false;
            var n = one.Now; const int by = 25;
            one.Now = new(n.Kind, n.X + (way == Way.Left ? -by : way == Way.Right ? by : 0), n.Y + (way == Way.Up ? -by * 2 / 3 : way == Way.Down ? by * 2 / 3 : 0), n.Size, n.Turn);
            Follow(); return true;
        };
        board.Children.Add(one);
        if (falls) one.Fall();
        return one;
    }
    private void Choose(Stuck? s, bool byKeys = false) { chosen = s; carried = byKeys && s is not null; Look_(); Follow(); }
    /// <summary>The chosen one is lifted a little: only its shadow tells.</summary>
    private void Look_()
    {
        foreach (var s in Placed) s.Lift(s == chosen && carried ? 2 : s == chosen ? 1 : 0, KeyCursor.Active && KeyCursor.Current == s);
        foreach (var t in tools) { var can = chosen is not null && (t != front || Placed.Count() > 1); t.Opacity = can ? 1 : 0.3; t.IsHitTestVisible = can; t.KeyStop = can; }
        peelAll.Opacity = Placed.Any() ? 1 : 0; peelAll.IsHitTestVisible = peelAll.KeyStop = Placed.Any();
        hint.Text = chosen is null ? Placed.Any() ? L("Klick auf einen Sticker auf der Hülle, um ihn zu ändern.", "Click a sticker on the case to change it.") : L("Klick auf einen Sticker, und er klebt auf der Hülle.", "Click a sticker and it sticks to the case.")
            : carried ? L("Die Pfeiltasten schieben ihn. Enter lässt ihn los.", "The arrow keys move it. Enter lets go.") : L("Zieh ihn, wohin du willst.", "Drag it wherever you like.");
    }
    private void Follow()
    {
        handle.IsVisible = chosen is not null;
        if (chosen is null) return;
        var n = chosen.Now; double r = Wide * n.Size / 2000 * 1.16, a = (n.Turn + 45) * Math.PI / 180;
        Canvas.SetLeft(handle, Wide * n.X / 1000 + Math.Cos(a) * r - 12); Canvas.SetTop(handle, High * n.Y / 1000 + Math.Sin(a) * r - 12);
    }
    private void Change(Func<Sticker, Sticker> how) { if (chosen is { } c) { var n = how(c.Now); c.Now = new(n.Kind, n.X, n.Y, n.Size, n.Turn); Follow(); } }
    private Tap Tool(string icon, string name, Func<Sticker, Sticker> how) => Kit.IconButton(icon, name, () => Change(how), Look.Bare);

    /// <summary>The handle at the lower right: outwards makes it larger, around turns it.</summary>
    private void Pull()
    {
        (Sticker S, double Length, double Angle)? from = null;
        (double, double) Polar(PointerEventArgs e) { var p = e.GetPosition(board); var n = chosen!.Now; double x = p.X - Wide * n.X / 1000, y = p.Y - High * n.Y / 1000; return (Math.Sqrt(x * x + y * y), Math.Atan2(y, x)); }
        handle.PointerPressed += (_, e) => { if (chosen is null) return; var (l, a) = Polar(e); from = (chosen.Now, Math.Max(12, l), a); e.Pointer.Capture(handle); e.Handled = true; };
        handle.PointerMoved += (_, e) =>
        {
            if (from is not { } f || chosen is null) return;
            var (l, a) = Polar(e); var turn = f.S.Turn + (int)Math.Round((a - f.Angle) * 180 / Math.PI);
            if (Math.Abs(turn % 90) < 4) turn -= turn % 90;   // straight is easy to hit
            Change(_ => f.S with { Size = (int)(f.S.Size * l / f.Length), Turn = turn });
        };
        handle.PointerReleased += (_, e) => { from = null; e.Pointer.Capture(null); }; handle.PointerCaptureLost += (_, _) => from = null;
    }

    private void Stick(string kind)
    {
        if (Placed.Count() >= Sticker.Most) { note.Text = L($"Mehr als {Sticker.Most} Sticker passen nicht auf eine Hülle.", $"No more than {Sticker.Most} stickers fit on a case."); return; }
        // Where there is room yet, a little askew, as by hand.
        (int X, int Y)[] places = [(500, 620), (270, 780), (740, 780), (270, 420), (740, 420), (500, 240), (270, 160), (760, 160), (500, 880)];
        var free = places.Where(p => !Placed.Any(s => Math.Sqrt(Math.Pow(s.Now.X - p.X, 2) + Math.Pow((s.Now.Y - p.Y) * 1.5, 2)) < 210)).Cast<(int X, int Y)?>().FirstOrDefault() ?? (Random.Shared.Next(220, 780), Random.Shared.Next(200, 800));
        note.Text = ""; Choose(Put(new(kind, free.X, free.Y, StickerBook.IsOwn(kind) ? 420 : 300, Random.Shared.Next(-11, 12)), true));
    }

    // What there is

    private Tap Tile(string kind)
    {
        var t = new Tap(new Image { Source = Face(kind, 138), Width = 46, Height = 46 }, Look.Bare, () => Stick(kind)) { Width = 50, Height = 50, Corner = 12, Inset = new(2), Margin = new(0, 0, 6, 6), KeepsColors = true };
        var name = StickerBook.Title(kind); ToolTip.SetTip(t, name); ToolTip.SetShowDelay(t, 600); Avalonia.Automation.AutomationProperties.SetName(t, name);
        return t;
    }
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
            var tile = Tile(kind); tile.Margin = default;
            void Away() => MainWindow.Now.Show(new Dialog(L("Dieses Bild wegwerfen?", "Throw this picture away?"), Kit.T(L("Es verschwindet auch von den Hüllen, auf denen es klebt. Dein eigenes Bild bleibt, wo es ist.", "It also comes off the cases it sticks to. Your original picture stays where it is."), 14, FontWeight.Normal, 0.75, true),
                (L("Wegwerfen", "Throw Away"), () =>
                {
                    foreach (var s in Placed.Where(s => s.Now.Kind == kind).ToList()) board.Children.Remove(s);
                    if (chosen?.Now.Kind == kind) chosen = null;
                    StickerBook.Remove(kind); Sticker.Peel(kind); faces.Clear(); Choose(chosen); FillOwn();
                }), (L("Abbrechen", "Cancel"), null)));
            var cross = new Tap(new Icon("xmark", 9) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }, Look.Bare, Away) { Width = 18, Height = 18, Corner = 9, KeyStop = false, Background = Brushes.Transparent, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top };
            var dark = new Border { Background = new SolidColorBrush(Color.FromArgb(200, 0, 0, 0)), CornerRadius = new(9), Child = cross, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, IsVisible = false };
            ToolTip.SetTip(cross, L("Wegwerfen …", "Throw Away…")); Avalonia.Automation.AutomationProperties.SetName(cross, L("Wegwerfen …", "Throw Away…"));
            var both = new Panel { Background = Brushes.Transparent, Children = { tile, dark } };
            both.PointerEntered += (_, _) => dark.IsVisible = true; both.PointerExited += (_, _) => dark.IsVisible = false;
            own.Children.Add(both);
        }
    }
    private async void Take(string path)
    {
        try { var kind = await Task.Run(() => StickerBook.Add(path)); FillOwn(); Stick(kind); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException) { note.Text = L("Das Bild konnte nicht gelesen werden.", "The picture could not be read."); }
    }

    private static readonly ConcurrentDictionary<(string, int), Bitmap?> faces = new();
    /// <summary>In the size it is shown in: made that much smaller at once, a picture gets rough edges.</summary>
    internal static Bitmap? Face(string kind, int side) => faces.GetOrAdd((kind, side), k =>
    {
        if (StickerBook.Picture(k.Item1) is not { } p) return null;
        using var s = SKSurface.Create(new SKImageInfo(k.Item2, k.Item2, SKColorType.Rgba8888, SKAlphaType.Premul));
        using var paint = new SKPaint { FilterQuality = SKFilterQuality.High, IsAntialias = true }; s.Canvas.Clear(); s.Canvas.DrawImage(p, new SKRect(0, 0, k.Item2, k.Item2), paint);
        using var i = s.Snapshot(); using var d = i.Encode(SKEncodedImageFormat.Png, 100); return new Bitmap(new MemoryStream(d.ToArray()));
    });

    /// <summary>The case without stickers, straight from the front.</summary>
    private sealed class BareCase : Control
    {
        private readonly double high; private SKImage? picture; private CaseDesign design = new();
        public BareCase(double high) { this.high = high; Width = high * 2 / 3; Height = high; }
        public void Show(SKImage p, CaseDesign d) { (picture, design) = (p, d); InvalidateVisual(); }
        public override void Render(DrawingContext c)
        {
            c.FillRectangle(Brushes.Transparent, new(Bounds.Size));
            if (picture is not null) c.Custom(new Sheet(new(-40, -40, Width + 80, Height + 80), [.. Sheet.Case(picture, Sheet.Tilt(Width / 2, high / 2, 1, 0, 1000), high, design, 1, glint: 0).Select(i => i with { Shade = 0 })]));
        }
    }
}

/// <summary>One that sticks on the case, to be moved.</summary>
internal sealed class Stuck : Tap, ICustomHitTest
{
    private readonly double wide, high;
    private readonly Image face;
    private readonly DropShadowEffect shadow = new() { Color = Colors.Black };
    private Sticker now;
    private double scale = 1;
    private (Point At, Sticker S)? from;
    /// <summary>The mouse has it, and it was moved.</summary>
    public event Action? Taken, Moved;

    public Stuck(Sticker s, double wide, double high) : this(s, wide, high, new Image()) { }
    private Stuck(Sticker s, double wide, double high, Image face) : base(face, Look.Picture, null)
    {
        this.wide = wide; this.high = high; this.face = face;
        face.Source = StickerDialog.Face(s.Kind, 384); face.RenderTransformOrigin = RelativePoint.Center; face.Effect = shadow; RenderOptions.SetBitmapInterpolationMode(face, BitmapInterpolationMode.HighQuality);
        Avalonia.Automation.AutomationProperties.SetName(this, StickerBook.Title(s.Kind));
        Now = s; Lift(0, false);
    }
    public Sticker Now
    {
        get => now;
        set
        {
            now = value; var d = wide * now.Size / 1000;
            Width = Height = face.Width = face.Height = d; Canvas.SetLeft(this, wide * now.X / 1000 - d / 2); Canvas.SetTop(this, high * now.Y / 1000 - d / 2);
            Turned();
        }
    }
    private double pop = 1;
    private void Turned() => face.RenderTransform = new MatrixTransform(Matrix.CreateScale(scale * pop, scale * pop) * Matrix.CreateRotation(now.Turn * Math.PI / 180));
    /// <summary>0 lies flat, 1 is chosen, 2 is in the hand. keys: the arrow keys stand on it.</summary>
    public void Lift(int how, bool keys)
    {
        if (from is not null) how = 2;
        shadow.OffsetX = 0; shadow.OffsetY = how switch { 0 => 1.5, 1 => 4, _ => 9 }; shadow.BlurRadius = how switch { 0 => 4, 1 => 12, _ => 22 }; shadow.Opacity = how == 0 ? 0.45 : 0.6;
        var to = how == 2 ? 1.07 : keys ? 1.12 : 1;
        if (Math.Abs(to - scale) < 0.001) return;
        var was = scale; Clock.Glide(0.15, t => { scale = was + (to - was) * t; Turned(); });
    }
    /// <summary>Comes down onto the case.</summary>
    public void Fall() => Clock.Glide(0.32, t => { pop = 1.7 - 0.7 * t; Opacity = Math.Min(1, t * 1.6); Turned(); });

    public bool HitTest(Point p) { double r = Width / 2, x = p.X - r, y = p.Y - r; return x * x + y * y <= r * r; }
    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed || Parent is not Visual board) return;
        from = (e.GetPosition(board), now); e.Pointer.Capture(this); e.Handled = true; Taken?.Invoke();
    }
    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        if (from is not { } f || Parent is not Visual board) return;
        var p = e.GetPosition(board); Now = new(now.Kind, f.S.X + (int)((p.X - f.At.X) / wide * 1000), f.S.Y + (int)((p.Y - f.At.Y) / high * 1000), now.Size, now.Turn); Moved?.Invoke();
    }
    protected override void OnPointerReleased(PointerReleasedEventArgs e) { if (from is null) return; e.Pointer.Capture(null); e.Handled = true; Let(); }
    protected override void OnPointerCaptureLost(PointerCaptureLostEventArgs e) { base.OnPointerCaptureLost(e); Let(); }
    private void Let() { if (from is null) return; from = null; Lift(1, false); }
}
