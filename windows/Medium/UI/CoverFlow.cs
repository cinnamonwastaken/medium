using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Avalonia.Platform;
using Avalonia.Rendering.SceneGraph;
using Avalonia.Skia;
using Avalonia.VisualTree;
using SkiaSharp;

namespace Medium;

/// <summary>A list of finished pictures and where they stand: one frame, drawn by the graphics chip.</summary>
public sealed class Sheet(Rect bounds, IReadOnlyList<Sheet.Item> items) : ICustomDrawOperation
{
    public readonly record struct Item(SKImage Picture, SKMatrix Place, float Opacity = 1, SKRoundRect? ShadeOver = null, float Shade = 0);
    private static readonly SKPaint paint = new() { FilterQuality = SKFilterQuality.Medium, IsAntialias = true };
    public Rect Bounds => bounds;
    public bool HitTest(Point p) => bounds.Contains(p);
    public bool Equals(ICustomDrawOperation? other) => ReferenceEquals(this, other);
    public void Dispose() { }
    public void Render(ImmediateDrawingContext context)
    {
#if DEBUG
        var start = System.Diagnostics.Stopwatch.GetTimestamp();
        try { Draw(context); } finally { Shots.Frame(start); }
    }
    private void Draw(ImmediateDrawingContext context)
    {
#endif
        if (context.TryGetFeature<ISkiaSharpApiLeaseFeature>() is not { } feature) return;
        using var lease = feature.Lease();
        var c = lease.SkCanvas;
        foreach (var i in items)
        {
            c.Save();
            var m = i.Place; c.Concat(ref m);
            paint.Color = SKColors.White.WithAlpha((byte)(255 * Math.Clamp(i.Opacity, 0, 1)));
            c.DrawImage(i.Picture, 0, 0, paint);
            if (i.ShadeOver is not null && i.Shade > 0) using (var p = new SKPaint { Color = SKColors.Black.WithAlpha((byte)(255 * i.Shade)), IsAntialias = true }) c.DrawRoundRect(i.ShadeOver, p);
            c.Restore();
        }
    }

    /// <summary>A flat picture, turned around its upright axis by an angle, seen from `depth` away.</summary>
    public static SKMatrix Tilt(double x, double y, double scale, double angle, double depth)
    {
        var (sin, cos) = Math.SinCos(angle);
        var p = -scale * sin / depth;
        return new SKMatrix((float)(scale * cos + x * p), 0, (float)x, (float)(y * p), (float)scale, (float)y, (float)p, 0, 1);
    }
    /// <summary>The case's picture around the middle of its front, for a cover this high.</summary>
    public static SKMatrix Cover(SKImage i, double height)
    {
        var s = (float)(height * Cases.Width / i.Width);
        return new SKMatrix(s, 0, (float)(-(Cases.Margin + 1 / 3.0) * height), 0, s, (float)(-(Cases.Margin + 0.5) * height), 0, 0, 1);
    }
    public static IEnumerable<Item> Disc(SKImage print, SKMatrix place, double size, double turn)
    {
        var (below, above) = Cases.Still(Settings.Now.Disc);
        SKMatrix On(SKImage i, double side, double angle) => SKMatrix.Concat(place, SKMatrix.Concat(SKMatrix.CreateRotationDegrees((float)angle), new SKMatrix((float)(side / i.Width), 0, (float)(-side / 2), 0, (float)(side / i.Height), (float)(-side / 2), 0, 0, 1)));
        yield return new(below, On(below, size * Cases.DiscRoom, 0));
        yield return new(print, On(print, size, turn));
        yield return new(above, On(above, size, 0));
    }
}

/// <summary>A case on its way between the covers and a game's page: one thing that travels, never two that fade.</summary>
public sealed record Handover(string Game, Rect Front, bool DiscOut, double Turn)
{
    /// <summary>How far the disc looks out of its case on a page, in case widths.</summary>
    public const double PageSlide = 0.41;
}

/// <summary>
/// The covers. Order, tilt and place of each follow from its distance to the middle, so they cannot disagree.
/// The numbers are those of the Mac version (CoverStage.swift).
/// </summary>
public sealed class CoverFlow : Control
{
    public Action<Game>? Open { get; set; }
    public Action<Game>? Chose { get; set; }
    private List<Game> games = [];
    private double position, velocity, outside, outVelocity, turn;
    private int target;
    private bool held, dragging, running, away, ready, active = true;
    private string? discOf;
    private double wait;
    private double? flight;
    private Handover? incoming;
    private Point? press;
    private Point last;
    private ulong lastTime;
    private int told = -1;

    public double CoverHeight { get; private set; } = 420;
    private double CoverWidth => CoverHeight * 2 / 3;
    private double Pitch => CoverWidth * 0.42;
    private Point Middle => new(Bounds.Width / 2, Top + CoverHeight / 2);
    public double Top { get; set; } = 96;
    public Game? Current => target < games.Count ? games[target] : null;
    public IReadOnlyList<Game> Games => games;

    /// <summary>Behind another page or window nothing moves.</summary>
    public bool Active { get => active; set { active = value; if (value) Wake(); } }

    public CoverFlow() => ClipToBounds = false;

    public void Show(List<Game> list, string? choose = null)
    {
        var keep = choose ?? Current?.Id;
        games = list;
        var i = keep is null ? 0 : list.FindIndex(g => g.Id == keep);
        // There at once: nobody wants to watch the library fly past at every start.
        if (i < 0 || i != target || choose is not null) { target = Math.Clamp(i, 0, Math.Max(list.Count - 1, 0)); position = target; velocity = 0; outside = 0; discOf = null; }
        told = -1; Tell(); Load(); Wake(); InvalidateVisual();
    }
    public bool Step(int by)
    {
        var to = Math.Clamp(target + by, 0, Math.Max(games.Count - 1, 0));
        if (to == target) return false;
        Go(to); return true;
    }
    public void Go(int to)
    {
        target = to; held = false;
        if (!Clock.Moves) { position = to; velocity = 0; }
        Tell(); Load(); Wake();
    }
    private void Tell() { if (told == target || Current is not { } g) return; told = target; Chose?.Invoke(g); }

    protected override Size ArrangeOverride(Size size) { Load(); return base.ArrangeOverride(size); }
    public void Fit(double height, double top) { CoverHeight = height; Top = top; InvalidateVisual(); }

    private void Load()
    {
        if (games.Count == 0) return;
        var reach = (int)(Bounds.Width / 2 / Pitch) + 2;
        for (var d = 0; d <= reach; d++)
            foreach (var i in d == 0 ? new[] { target } : [target + d, target - d])
                if (i >= 0 && i < games.Count && Cases.Wanting(games[i])) _ = Cases.Load(games[i]).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(() => { InvalidateVisual(); }));
        if (Interlocked.Exchange(ref previewing, 1) == 0) _ = Previews();
    }
    private int previewing;
    /// <summary>Small versions of every cover, from the chosen one outwards: no case is empty when many fly past.</summary>
    private async Task Previews()
    {
        await Task.Delay(1200);
        var list = games;
        foreach (var g in list.Select((g, i) => (g, Math.Abs(i - target))).OrderBy(x => x.Item2).Select(x => x.g).ToList()) { if (list != games) break; await Cases.Load(g, true); }
        previewing = 0;
    }

    public void Wake()
    {
        if (running || !active || !Clock.Moves && position == target && outside >= 1) return;
        running = true;
        Clock.Run(Tick);
    }

    private bool Tick(double dt)
    {
        if (!active || !IsEffectivelyVisible) { running = false; return false; }
        if (!held)
        {
            Clock.Spring(ref position, ref velocity, target, 11, dt);
            if (Math.Abs(position - target) < 0.001 && Math.Abs(velocity) < 0.02) { position = target; velocity = 0; }
        }
        var near = !held && Math.Abs(position - target) < 0.03 && Math.Abs(velocity) < 0.4;
        if (near && Current is { } g && Settings.Now.Case != CaseStyle.Cartridge)
        {
            if (discOf != g.Id && outside < 0.02) { discOf = g.Id; ready = false; wait = 0.16; _ = Cases.LoadDisc(g); }
            if (discOf == g.Id && !ready && (wait -= dt) <= 0 && Cases.Disc(g) is not null) ready = true;
        }
        else if (flight is null) ready = false;
        var goal = ready && (near || flight is not null) && discOf == Current?.Id ? 1.0 : 0;
        Clock.Spring(ref outside, ref outVelocity, goal, goal == 1 ? 7.5 : 16, dt);
        if (Math.Abs(outside - goal) < 0.001 && Math.Abs(outVelocity) < 0.01) { outside = goal; outVelocity = 0; }
        if (goal == 0 && outside == 0 && discOf != Current?.Id) discOf = null;
        if (!Clock.Moves) { position = target; velocity = 0; outside = goal; flight = null; }
        if (flight is { } f) flight = f + dt / 0.72 >= 1 ? null : f + dt / 0.72;
        if (outside > 0.9 && Clock.Moves) turn = (turn - 40 * dt) % 360;
        InvalidateVisual();
        var rest = !held && position == target && outside == goal && flight is null;
        // The disc keeps turning, but only for somebody who looks.
        if (rest && (goal == 0 && (Current is null || Settings.Now.Case == CaseStyle.Cartridge) || goal == 1 && (!Clock.Moves || !WindowActive))) { running = false; return false; }
        return true;
    }
    public bool WindowActive { get; set; } = true;

    /// <summary>What the covers move aside for the disc, by their distance to the middle.</summary>
    private static double Room(double t) => -0.22 + 0.42 * Math.Max(0, t);
    private double Air => flight is not { } f ? 0 : Math.Pow(1 - (0.6 * f + 0.4 * f * f * (3 - 2 * f)), 3);

    /// <summary>Without games: three blank cases, waiting.</summary>
    private void Blank(DrawingContext context)
    {
        var items = new List<Sheet.Item>();
        foreach (var d in new[] { -2, 2, -1, 1, 0 })
        {
            double t = Math.Clamp(d, -1, 1);
            var place = Sheet.Tilt(Middle.X + d * Pitch + 0.62 * t * CoverWidth, Middle.Y, 1 - 0.16 * Math.Abs(t), t * 52 * Math.PI / 180, CoverHeight * 3.2);
            var k = (float)(Cases.Empty.Width / Cases.Width);
            var front = new SKRoundRect(SKRect.Create(k * (float)Cases.Margin, k * (float)Cases.Margin, k * 2 / 3, k), Cases.Corner(Settings.Now.Case) * k / 330);
            items.Add(new(Cases.Empty, SKMatrix.Concat(place, Sheet.Cover(Cases.Empty, CoverHeight)), 1, front, 0.1f + 0.22f * Math.Abs(d)));
        }
        context.Custom(new Sheet(new Rect(-Bounds.Width, -400, Bounds.Width * 3, Bounds.Height + 900), items));
    }

    public override void Render(DrawingContext context)
    {
        context.FillRectangle(Brushes.Transparent, new Rect(Bounds.Size));
        if (Bounds.Width < 10) return;
        if (games.Count == 0) { if (Library.Now.Loaded) Blank(context); return; }
        double h = CoverHeight, w = CoverWidth, air = Air;
        var items = new List<Sheet.Item>();
        var reach = (int)((Bounds.Width / 2 + w) / Pitch) + 1;
        int middle = (int)Math.Round(position), first = Math.Max(middle - reach, 0), end = Math.Min(middle + reach, games.Count - 1);
        foreach (var i in Enumerable.Range(first, Math.Max(0, end - first + 1)).OrderByDescending(i => i == target && air > 0 ? -1 : Math.Abs(i - position)))
        {
            if (away && i == target) continue;
            double d = i - position, t = Math.Clamp(d, -1, 1), scale = 1 - 0.16 * Math.Abs(t), angle = Clock.Moves || held ? t * 52 * Math.PI / 180 : t * 40 * Math.PI / 180;
            double x = Middle.X + d * Pitch + (0.62 * t + Room(t) * outside) * w, y = Middle.Y;
            if (air > 0)
            {
                if (i == target && incoming is { } from)
                {
                    var c = from.Front.Center; var s = from.Front.Height / h;
                    x += (c.X - x) * air; y += (c.Y - y) * air; scale = 1 + (s - 1) * air; angle = 0;
                }
                else x += Math.Sign(d) * air * Bounds.Width * 0.5;   // the others come in from the sides
            }
            var place = Sheet.Tilt(x, y, scale, angle, h * 3.2);
            if (i == target && discOf == games[i].Id && outside > 0 && Cases.Disc(games[i]) is { } print)
            {
                // Fixed to its case: it tilts with it and slides in its plane, so inside it is covered completely.
                var slide = (0.5 - (0.5 - Handover.PageSlide) * air) * outside * w;
                items.AddRange(Sheet.Disc(print, SKMatrix.Concat(place, SKMatrix.CreateTranslation((float)slide, 0)), w * 0.94, turn + (1 - outside) * 150));
            }
            var picture = Cases.Ready(games[i]) ?? Cases.Preview(games[i]) ?? Cases.Empty;
            var k = (float)picture.Width / (float)Cases.Width;   // pixels for a cover's height
            var front = new SKRoundRect(SKRect.Create(k * Cases.Margin, k * Cases.Margin, k * 2 / 3, k), Cases.Corner(Settings.Now.Case) * k / 330);
            items.Add(new(picture, SKMatrix.Concat(place, Sheet.Cover(picture, h)), 1, front, (float)Math.Min(Math.Abs(d), 5) * 0.07f));
        }
        context.Custom(new Sheet(new Rect(-Bounds.Width, -400, Bounds.Width * 3, Bounds.Height + 900), items));
    }

    // MARK: To a page and back

    /// <summary>Hands the chosen case to the page that opens; null while it is not standing still.</summary>
    public Handover? Give(Game g)
    {
        if (!Clock.Moves || Current?.Id != g.Id || Math.Abs(position - target) > 0.03 || flight is not null || TopLevel.GetTopLevel(this) is not { } top) return null;
        if (this.TranslatePoint(new(Middle.X + Room(0) * outside * CoverWidth, Middle.Y), top) is not { } c || c.Y < 0) return null;
        away = true; InvalidateVisual();
        return new(g.Id, new Rect(c.X - CoverWidth / 2, c.Y - CoverHeight / 2, CoverWidth, CoverHeight), outside > 0.9, turn);
    }
    /// <summary>The page has closed: its case, if it hands it over, flies back here.</summary>
    public void Take(Handover? h)
    {
        away = false; flight = null;
        if (h is not null && Clock.Moves && Current?.Id == h.Game && TopLevel.GetTopLevel(this) is { } top && top.TranslatePoint(h.Front.Position, this) is { } p)
        {
            incoming = h with { Front = new Rect(p, h.Front.Size) }; flight = 0;
            position = target; velocity = 0; turn = h.Turn;
            if (h.DiscOut) { discOf = h.Game; ready = true; outside = 1; outVelocity = 0; }
        }
        Wake(); InvalidateVisual();
    }

    // MARK: Mouse, touch and trackpad

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) return;
        press = last = e.GetPosition(this); lastTime = e.Timestamp; dragging = false; e.Pointer.Capture(this); e.Handled = true;
    }
    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        if (press is not { } start) return;
        var p = e.GetPosition(this);
        if (!dragging && Math.Abs(p.X - start.X) < 6) return;
        if (!dragging) { dragging = held = true; velocity = 0; Wake(); }
        var by = -(p.X - last.X) / Pitch;
        if (position <= 0 && by < 0 || position >= games.Count - 1 && by > 0) by *= 0.3;   // the ends give a little
        position = Math.Clamp(position + by, -0.6, games.Count - 0.4);
        velocity = velocity * 0.35 + by / Math.Max((e.Timestamp - lastTime) / 1000.0, 0.004) * 0.65;
        last = p; lastTime = e.Timestamp;
        var near = Math.Clamp((int)Math.Round(position), 0, games.Count - 1);
        if (near != target) { target = near; Tell(); Load(); }
    }
    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (press is null) return;
        // Letting go of the pointer reports a lost capture at once: by then the drag must be over, or it would end as a click.
        var pulled = dragging;
        dragging = false; press = null; e.Pointer.Capture(null); e.Handled = true;
        if (pulled)
        {
            if (e.Timestamp - lastTime > 80) velocity = 0;
            velocity = Math.Clamp(velocity, -60, 60);
            Go(Math.Clamp((int)Math.Round(position + velocity * 0.25), 0, games.Count - 1));
            return;
        }
        if (At(e.GetPosition(this)) is not { } i) return;
        if (i == target) Open?.Invoke(games[i]); else Go(i);
    }
    protected override void OnPointerCaptureLost(PointerCaptureLostEventArgs e) { base.OnPointerCaptureLost(e); if (dragging) { dragging = false; press = null; Go(target); } }
    private double wheel;
    private ulong wheelTime;
    /// <summary>One notch, one game. A touchpad sends parts of a notch: they add up.</summary>
    public void Wheel(PointerWheelEventArgs e)
    {
        e.Handled = true;
        if (dragging) return;
        var by = Math.Abs(e.Delta.X) > Math.Abs(e.Delta.Y) ? e.Delta.X : e.Delta.Y;
        if (e.Timestamp - wheelTime > 300 || by * wheel < 0) wheel = 0;
        wheelTime = e.Timestamp; wheel += by;
        var steps = (int)Math.Truncate(wheel + Math.Sign(wheel) * 0.001);
        if (steps == 0) return;
        wheel -= steps; Step(-steps);
    }
    /// <summary>Front to back: the first cover under the pointer.</summary>
    public int? At(Point p)
    {
        if (Math.Abs(p.Y - Middle.Y) > CoverHeight / 2) return null;
        foreach (var i in Enumerable.Range(0, games.Count).Where(i => Math.Abs(i - position) < 30).OrderBy(i => Math.Abs(i - position)))
        {
            double d = i - position, t = Math.Clamp(d, -1, 1), x = Middle.X + d * Pitch + (0.62 * t + Room(t) * outside) * CoverWidth;
            var half = CoverWidth / 2 * (1 - 0.16 * Math.Abs(t)) * Math.Cos(t * 52 * Math.PI / 180);
            if (Math.Abs(p.X - x) < half || i == target && outside > 0.5 && p.X > x && p.X < x + CoverWidth * 0.97) return i;
        }
        return null;
    }
}

/// <summary>One case with its disc, standing on a game's page.</summary>
public sealed class CaseView : Control
{
    private Game game;
    private Handover? from;
    private double way = 1, slide, slideVelocity, turn;
    private bool running;
    public bool WindowActive { get; set; } = true;
    public CaseView(Game g, double height, Handover? from)
    {
        game = g; this.from = from; Height = height; Width = height * 2 / 3; ClipToBounds = false;
        if (from is not null) { way = 0; turn = from.Turn; if (from.DiscOut) slide = 1; }
        Fetch();
    }
    private void Fetch()
    {
        _ = Cases.Load(game).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(InvalidateVisual));
        if (Settings.Now.Case != CaseStyle.Cartridge) _ = Cases.LoadDisc(game).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(Wake));
    }
    /// <summary>The same game with news, e.g. a picture the user has just chosen.</summary>
    public void Show(Game g) { var other = Cases.Key(g) != Cases.Key(game); game = g; if (other) { Fetch(); InvalidateVisual(); } }
    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e) { base.OnAttachedToVisualTree(e); Wake(); }
    public void Wake() { if (running || !this.IsAttachedToVisualTree()) return; running = true; Clock.Run(Tick); }
    private bool Tick(double dt)
    {
        if (!this.IsAttachedToVisualTree()) { running = false; return false; }
        if (!Clock.Moves) { way = 1; slide = Cases.Disc(game) is null ? 0 : 1; }
        way = Math.Min(1, way + dt / 0.62);
        var goal = Cases.Disc(game) is not null && Settings.Now.Case != CaseStyle.Cartridge && (way > 0.75 || slide > 0) ? 1 : 0;
        Clock.Spring(ref slide, ref slideVelocity, goal, 7.5, dt);
        if (Math.Abs(slide - goal) < 0.001) slide = goal;
        if (slide > 0.9 && Clock.Moves) turn = (turn - 40 * dt) % 360;
        InvalidateVisual();
        if (way >= 1 && slide == goal && (goal == 0 || !Clock.Moves || !WindowActive)) { running = false; return false; }
        return true;
    }
    public Handover? Give() => TopLevel.GetTopLevel(this) is { } top && this.TranslatePoint(default, top) is { } p && p.Y > -Height * 0.8 ? new(game.Id, new Rect(p, Bounds.Size), slide > 0.9, turn) : null;

    public override void Render(DrawingContext context)
    {
        double h = Height, w = Width, x = w / 2, y = h / 2, s = 1, reach = Handover.PageSlide;
        if (from is not null && way < 1 && TopLevel.GetTopLevel(this) is { } top && top.TranslatePoint(from.Front.Center, this) is { } c)
        {
            var left = Math.Pow(1 - way, 3);
            x += (c.X - x) * left; y += (c.Y - y) * left; s = 1 + (from.Front.Height / h - 1) * left; reach += (0.5 - reach) * left;
        }
        var place = Sheet.Tilt(x, y, s, 0, h * 3.2);
        var items = new List<Sheet.Item>();
        if (slide > 0 && Cases.Disc(game) is { } print) items.AddRange(Sheet.Disc(print, SKMatrix.Concat(place, SKMatrix.CreateTranslation((float)(reach * slide * w), 0)), w * 0.94, turn + (1 - slide) * 150));
        var picture = Cases.Ready(game) ?? Cases.Preview(game) ?? Cases.Empty;
        items.Add(new(picture, SKMatrix.Concat(place, Sheet.Cover(picture, h))));
        context.Custom(new Sheet(new Rect(-3000, -2000, 7000, 5000), items));
    }
}
