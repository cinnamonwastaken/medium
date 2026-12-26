using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Rendering;
using Avalonia.VisualTree;
using static Medium.Text;

namespace Medium;

/// <summary>What sticks on a case or a package while it is being decorated: the stickers, the handle of the chosen one and its tools. On the Mac: StickerSheet.swift.</summary>
internal sealed class StickerBoard : Canvas
{
    private readonly double wide, high; private readonly (int X, int Y)[] places; private readonly int size;
    private readonly Border handle;
    private readonly Tap front;
    private Stuck? chosen;
    /// <summary>Follows the arrow keys until Enter is pressed again.</summary>
    private bool carried;
    public readonly List<Tap> Tools = [];
    /// <summary>Another one is chosen, or there are more or fewer.</summary>
    public event Action? Changed;

    /// <summary>places: where the next ones go, as long as there is room.</summary>
    public StickerBoard(double wide, double high, (int X, int Y)[]? places = null, int size = 300)
    {
        (this.wide, this.high, this.size) = (wide, high, size); this.places = places ?? [(500, 620), (270, 780), (740, 780), (270, 420), (740, 420), (500, 240), (270, 160), (760, 160), (500, 880)];
        Width = wide; Height = high;
        handle = new Border { Width = 24, Height = 24, CornerRadius = new(12), Background = Brushes.White, IsVisible = false, ZIndex = 900, Cursor = new Cursor(StandardCursorType.Hand), Child = new Icon("arrow.clockwise", 13) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }, BoxShadow = BoxShadows.Parse("0 1 6 0 #66000000") };
        Avalonia.Controls.Documents.TextElement.SetForeground(handle, Brushes.Black); ToolTip.SetTip(handle, L("Größe und Drehung", "Size and rotation"));
        Children.Add(handle); Pull();
        Tools.Add(Tool("minus", L("Kleiner", "Smaller"), s => s with { Size = s.Size - 30 })); Tools.Add(Tool("plus", L("Größer", "Larger"), s => s with { Size = s.Size + 30 }));
        Tools.Add(Tool("arrow.counterclockwise", L("Nach links drehen", "Turn left"), s => s with { Turn = s.Turn - 10 })); Tools.Add(Tool("arrow.clockwise", L("Nach rechts drehen", "Turn right"), s => s with { Turn = s.Turn + 10 }));
        Tools.Add(front = Kit.IconButton("square.stack.3d.up", L("Nach vorn holen", "Bring to front"), () => { if (chosen is { } c) { Children.Remove(c); Children.Add(c); KeyCursor.Choose(front!, false); } }, Look.Bare));
        Tools.Add(Kit.IconButton("trash", L("Abziehen", "Peel off"), () => { if (chosen is { } c) { Children.Remove(c); Choose(null); } }, Look.Bare));
        AttachedToVisualTree += (_, _) => { KeyCursor.Changed -= Show; KeyCursor.Changed += Show; }; DetachedFromVisualTree += (_, _) => KeyCursor.Changed -= Show;
        Show();
    }

    private IEnumerable<Stuck> Placed => Children.OfType<Stuck>();
    public List<Sticker> Stickers => [.. Placed.Select(s => s.Now)];
    public string Hint => chosen is null ? Placed.Any() ? L("Klick auf einen Sticker, um ihn zu ändern.", "Click a sticker to change it.") : L("Klick auf einen Sticker, und er klebt.", "Click a sticker and it sticks.")
        : carried ? L("Die Pfeiltasten schieben ihn. Enter lässt ihn los.", "The arrow keys move it. Enter lets go.") : L("Zieh ihn, wohin du willst.", "Drag it wherever you like.");

    public void Set(IEnumerable<Sticker> all, bool falls) { foreach (var p in Placed.ToList()) Children.Remove(p); foreach (var s in all) Put(s, falls); Choose(null); }
    public void Clear() => Set([], false);
    public void Remove(string kind) { foreach (var s in Placed.Where(s => s.Now.Kind == kind).ToList()) Children.Remove(s); Choose(chosen?.Now.Kind == kind ? null : chosen); }
    /// <summary>Where there is room yet, a little askew, as by hand.</summary>
    public void Stick(string kind)
    {
        if (Placed.Count() >= Sticker.Most) return;
        var free = places.Where(p => !Placed.Any(s => Math.Sqrt(Math.Pow(s.Now.X - p.X, 2) + Math.Pow((s.Now.Y - p.Y) * high / wide, 2)) < 210)).Cast<(int X, int Y)?>().FirstOrDefault() ?? (Random.Shared.Next(220, 780), Random.Shared.Next(200, 800));
        Choose(Put(new(kind, free.X, free.Y, StickerBook.IsOwn(kind) ? size * 7 / 5 : size, Random.Shared.Next(-11, 12)), true));
    }

    private Stuck Put(Sticker s, bool falls)
    {
        var one = new Stuck(s, wide, high); one.Press = () => { if (carried && chosen == one) Choose(one); else Choose(one, true); };
        one.Taken += () => Choose(one); one.Moved += Follow;
        one.Steers = way =>
        {
            if (!carried || chosen != one) return false;
            var n = one.Now; const int by = 25; var down = (int)Math.Round(by * wide / high);
            one.Now = new(n.Kind, n.X + (way == Way.Left ? -by : way == Way.Right ? by : 0), n.Y + (way == Way.Up ? -down : way == Way.Down ? down : 0), n.Size, n.Turn);
            Follow(); return true;
        };
        Children.Add(one);
        if (falls) one.Fall();
        return one;
    }
    public void Choose(Stuck? s, bool byKeys = false) { chosen = s; carried = byKeys && s is not null; Show(); Follow(); }
    /// <summary>The chosen one is lifted a little: only its shadow tells.</summary>
    private void Show()
    {
        foreach (var s in Placed) s.Lift(s == chosen && carried ? 2 : s == chosen ? 1 : 0, KeyCursor.Active && KeyCursor.Current == s);
        foreach (var t in Tools) { var can = chosen is not null && (t != front || Placed.Count() > 1); t.Opacity = can ? 1 : 0.3; t.IsHitTestVisible = can; t.KeyStop = can; }
        Changed?.Invoke();
    }
    private void Follow()
    {
        handle.IsVisible = chosen is not null;
        if (chosen is null) return;
        var n = chosen.Now; double r = wide * n.Size / 2000 * 1.16, a = (n.Turn + 45) * Math.PI / 180;
        SetLeft(handle, wide * n.X / 1000 + Math.Cos(a) * r - 12); SetTop(handle, high * n.Y / 1000 + Math.Sin(a) * r - 12);
    }
    private void Change(Func<Sticker, Sticker> how) { if (chosen is { } c) { var n = how(c.Now); c.Now = new(n.Kind, n.X, n.Y, n.Size, n.Turn); Follow(); } }
    private Tap Tool(string icon, string name, Func<Sticker, Sticker> how) => Kit.IconButton(icon, name, () => Change(how), Look.Bare);

    /// <summary>The wheel makes the chosen one larger or smaller, with Shift it turns it. Asked before what lies around it would scroll.</summary>
    public void Wheel(Control around) => around.AddHandler(PointerWheelChangedEvent, (_, e) =>
    {
        if (chosen is null || !IsEffectivelyVisible || !new Rect(0, 0, wide, high).Contains(e.GetPosition(this))) return;
        var by = e.Delta.Y != 0 ? e.Delta.Y : e.Delta.X;
        Change(s => e.KeyModifiers.HasFlag(KeyModifiers.Shift) ? s with { Turn = s.Turn + (int)Math.Round(by * 5) } : s with { Size = s.Size + (int)Math.Round(by * 25) }); e.Handled = true;
    }, Avalonia.Interactivity.RoutingStrategies.Tunnel);

    /// <summary>The handle at the lower right: outwards makes it larger, around turns it.</summary>
    private void Pull()
    {
        (Sticker S, double Length, double Angle)? from = null;
        (double, double) Polar(PointerEventArgs e) { var p = e.GetPosition(this); var n = chosen!.Now; double x = p.X - wide * n.X / 1000, y = p.Y - high * n.Y / 1000; return (Math.Sqrt(x * x + y * y), Math.Atan2(y, x)); }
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
