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
public sealed class Sheet(Rect bounds, IReadOnlyList<Sheet.Item> items, bool solid = false) : ICustomDrawOperation
{
    public readonly record struct Item(SKImage Picture, SKMatrix Place, float Opacity = 1, SKRect Front = default, float Corner = 0, float Shade = 0, SKRect Part = default, float Glint = 0, float At = 0, bool Foil = false);
    /// <summary>The processor draws, not a graphics chip: then nothing may turn for ever.</summary>
    public static volatile bool Slow;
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
        var c = lease.SkCanvas; Slow = lease.GrContext is null;
        // The page's fade goes over the finished picture; covers that fade one by one would shine through each other. A case that travels stays solid.
        var seen = solid ? 1 : lease.CurrentOpacity;
        if (seen < 0.004) return;
        var fades = seen < 0.996;
        if (fades) { using var veil = new SKPaint { Color = SKColors.White.WithAlpha((byte)(255 * seen)) }; c.SaveLayer(veil); }
        foreach (var i in items)
        {
            c.Save();
            var m = i.Place; c.Concat(ref m);
            paint.Color = SKColors.White.WithAlpha((byte)(255 * Math.Clamp(i.Opacity, 0, 1)));
            if (i.Part.IsEmpty) c.DrawImage(i.Picture, 0, 0, paint); else c.DrawImage(i.Picture, i.Part, i.Part, paint);
            if (i.Shade > 0) using (var p = new SKPaint { Color = SKColors.Black.WithAlpha((byte)(255 * i.Shade)), IsAntialias = true }) c.DrawRoundRect(i.Front, i.Corner, i.Corner, p);
            if (i.Glint > 0.01f)   // a case that turns catches the light once
            {
                using var shape = new SKRoundRect(i.Front, i.Corner); c.ClipRoundRect(shape, SKClipOperation.Intersect, true);
                var band = i.Foil ? Cases.Lights.Value.Foil : Cases.Lights.Value.White;
                paint.Color = SKColors.White.WithAlpha((byte)(255 * Math.Min(i.Glint, 1)));
                c.DrawImage(band, SKRect.Create((1 + i.At) * 128, 0, 128, band.Height), i.Front, paint);
            }
            c.Restore();
        }
        if (fades) c.Restore();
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
    /// <summary>
    /// A case: first its reflection, without the part that the case in front hides (`from`, `to`: what is seen, in the same measure as `height`,
    /// from its middle), then itself. `at`, -1…1, is where the light runs that it catches while it turns.
    /// </summary>
    public static IEnumerable<Item> Case(SKImage p, SKMatrix place, double height, CaseDesign d, float shade = 0, double at = 0, double from = -1e6, double to = 1e6, double? glint = null)
    {
        var on = SKMatrix.Concat(place, Cover(p, height)); var k = p.Width / Cases.Width;   // pixels for the cover's height
        var strength = ShelfLook.Strength * (1 - 1.6f * shade); var u = k / (float)height;
        float middle = k * (Cases.Margin + 1 / 3f), half = k / 3, left = Math.Max(middle - half, middle + (float)Math.Max(from, -height) * u), right = Math.Min(middle + half, middle + (float)Math.Min(to, height) * u);
        if (strength > 0.01f && right - left > 0.5f)
            yield return new(p, SKMatrix.Concat(on, SKMatrix.CreateTranslation(0, k * (Cases.Margin + 1 + Cases.Gap - Cases.Below))), strength, Part: new SKRect(left, k * Cases.Below, right, p.Height));
        yield return new(p, on, 1, SKRect.Create(k * Cases.Margin, k * Cases.Margin, k * 2 / 3, k), Cases.Corner(d.Style) * k / 330, shade, new SKRect(0, 0, p.Width, k * (1 + 2 * Cases.Margin)),
            (float)(glint ?? (Clock.Moves ? Math.Sin(Math.PI * Math.Min(1, Math.Abs(at))) : 0)) * Cases.Glint(d), (float)at, d.Finish == CaseFinish.Foil);
    }
    /// <summary>How much of a cover's reflection the one in front leaves to be seen. Upright edges stay upright however the covers lean, so one cut is exact.</summary>
    public static (double From, double To) Seen(SKMatrix mine, SKMatrix front, bool frontIsLeft, double width, double inset)
    {
        var edge = frontIsLeft ? width / 2 - inset : -width / 2 + inset;
        var s = (front.ScaleX * edge + front.TransX) / (front.Persp0 * edge + 1);
        var x = (s - mine.TransX) / (mine.ScaleX - s * mine.Persp0);
        return frontIsLeft ? (x, 1e6) : (-1e6, x);
    }
    /// <summary>
    /// A disc on its way out of its case. `p`: 0 inside, 1 out; `reach`: how far its middle then lies from the case's, in case widths.
    /// It slides out with its shiny side up, swings wide enough to clear the case, turns over around its upright axis and settles with
    /// the picture in front; the same way back. `loop`, 0…1, is one whole turn more while the case flies to a page or home.
    /// </summary>
    public static IEnumerable<Item> Disc(SKImage print, SKMatrix place, double width, double reach, double p, double turn, double loop = 0, DiscStyle style = DiscStyle.Printed)
    {
        p = Math.Clamp(p, 0, 1);
        var (pose, angle) = Pose(width, reach, p, loop);
        var at = SKMatrix.Concat(place, pose);
        var (below, above) = Cases.Still(style);
        var size = width * DiscSize; var spin = turn + (1 - p) * 150;
        SKMatrix On(SKImage i, double side, double by) => SKMatrix.Concat(at, SKMatrix.Concat(SKMatrix.CreateRotationDegrees((float)by), new SKMatrix((float)(side / i.Width), 0, (float)(-side / 2), 0, (float)(side / i.Height), (float)(-side / 2), 0, 0, 1)));
        yield return new(below, On(below, size * Cases.DiscRoom, 0));
        if (Math.Cos(angle) < 0) { var shiny = Cases.Under(style); yield return new(shiny, On(shiny, size, spin * 0.35)); }
        else { yield return new(print, On(print, size, spin)); yield return new(above, On(above, size, 0)); }
        // Turning, it catches the light once.
        var glint = Math.Abs(Math.Sin(angle));
        if (glint > 0.02) yield return new(above, On(above, size, 40 * glint), (float)(0.9 * glint));
    }
    /// <summary>A disc's width, by its case's.</summary>
    private const double DiscSize = 0.94;
    private static double Ease(double x) { x = Math.Clamp(x, 0, 1); return x * x * (3 - 2 * x); }
    private static (SKMatrix Place, double Angle) Pose(double width, double reach, double p, double loop)
    {
        double swing = p >= 1 ? 0 : Math.Sin(Math.PI * p), round = loop is > 0 and < 1 ? Math.Sin(Math.PI * loop) : 0;
        var angle = Math.PI * (1 - Ease((p - 0.12) / 0.76)) + (round > 0 ? 2 * Math.PI * Ease(loop) : 0);
        return (Tilt((reach * Ease(p) + 0.36 * swing + 0.24 * round) * width, -0.045 * (swing + round) * width, 1 + 0.06 * (swing + round), angle, width * 3.6), angle);
    }
    /// <summary>How far right of its case's left edge a disc gets, `p` of its way out.</summary>
    internal static double Reaches(double width, double reach, double p)
    {
        var m = Pose(width, reach, p, 0).Place; var r = (float)(width * DiscSize / 2);
        return width / 2 + Enumerable.Range(0, 72).Max(k => m.MapPoint(new SKPoint(r * MathF.Cos(k * MathF.PI / 36), r * MathF.Sin(k * MathF.PI / 36))).X);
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
    private void Disc(Game g) => _ = Cases.LoadDisc(g).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(Wake));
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
    private double Pitch => CoverWidth * ShelfLook.Pitch;
    private Point Middle => new(Bounds.Width / 2, Top + CoverHeight / 2);
    public double Top { get; set; } = 96;
    public Game? Current => target < games.Count ? games[target] : null;
    public IReadOnlyList<Game> Games => games;
    public int Index => target;
    /// <summary>The covers are on their way, or a disc out of its case: whatever can wait should wait.</summary>
    public bool Moving => active && (held || flight is not null || gather is not null || whirl is not null || nod is not null || position != target || outside < 1 && (ready || outside > 0));
    /// <summary>Seconds since the covers set out: for their places after the opening, or once around their own axis.</summary>
    private double? gather, whirl, nod;
    private double nods;
    private const double Gathers = 0.5, Whirls = 1.75;
    /// <summary>After the opening the covers come in from both sides, those next to the middle first.</summary>
    public void Gather() { if (!Clock.Moves || games.Count == 0) return; gather = 0; Redraw(); Wake(); }
    /// <summary>All covers turn once around, from the middle outwards.</summary>
    public void Whirl() { if (!Clock.Moves || games.Count == 0) return; whirl = 0; Wake(); }
    /// <summary>A short nod of all covers, stronger the closer one is.</summary>
    public void Nod(int keys) { if (!Clock.Moves || games.Count == 0 || whirl is not null) return; nod = 0; nods = 0.05 + 0.035 * (keys - 2); Wake(); }
    internal static double GatherPart(double t, double d) => Math.Abs(d) < 0.5 ? 1 : 1 - Math.Pow(1 - Math.Clamp((t - 0.03 * Math.Min(Math.Abs(d) - 1, 5)) / 0.35, 0, 1), 3);
    internal static double WhirlPart(double t, double d) { var x = Math.Clamp((t - 0.3 - 0.07 * Math.Min(Math.Abs(d), 9)) / 0.8, 0, 1); return x * x * (3 - 2 * x); }

    /// <summary>Behind another page or window nothing moves.</summary>
    public bool Active { get => active; set { active = value; if (value) Wake(); } }

    /// <summary>At rest only the disc turns. Then it and the front case are small drawings of their own: a step redraws them, not the whole window.</summary>
    private sealed class Part : Control
    {
        private readonly Func<(Rect Area, List<Sheet.Item> Items)?> what;
        public Part(Func<(Rect Area, List<Sheet.Item> Items)?> what) { this.what = what; IsHitTestVisible = false; ClipToBounds = false; }
        public override void Render(DrawingContext c) { if (what() is { } w) c.Custom(new Sheet(w.Area, w.Items)); }
    }
    private readonly Part spin, lid;
    private bool still;
    public CoverFlow() { ClipToBounds = false; spin = new(Spin); lid = new(Lid); VisualChildren.Add(spin); VisualChildren.Add(lid); }
    private bool Still => still && !away && !held && flight is null && gather is null && whirl is null && nod is null && position == target && outside == 1 && Current is { } g && discOf == g.Id && Cases.Disc(g) is not null;
    private SKMatrix Front => Sheet.Tilt(Middle.X + Room(0) * CoverWidth, Middle.Y, 1, 0, CoverHeight * 3.2);
    private (Rect, List<Sheet.Item>)? Spin()
    {
        if (!Still || Cases.Disc(Current!) is not { } print) return null;
        double w = CoverWidth, side = w * 0.94 * Cases.DiscRoom + 4, x = Middle.X + (Room(0) + 0.5) * w;
        return (new Rect(x - side / 2, Middle.Y - side / 2, side, side), [.. Sheet.Disc(print, Front, w, 0.5, 1, turn, style: CaseDesign.Of(Current!).Disc)]);
    }
    private (Rect, List<Sheet.Item>)? Lid()
    {
        if (!Still) return null;
        var h = CoverHeight; var p = Cases.Ready(Current!) ?? Cases.Preview(Current!) ?? Cases.Empty;
        return (new Rect(Middle.X + Room(0) * CoverWidth - (1 / 3.0 + Cases.Margin) * h, Middle.Y - (0.5 + Cases.Margin) * h, Cases.Width * h, (Cases.Margin + 1 + Cases.Gap + Cases.Reflection) * h).Inflate(2), [.. Sheet.Case(p, Front, h, CaseDesign.Of(Current!))]);
    }
    private void Redraw() { InvalidateVisual(); spin.InvalidateVisual(); lid.InvalidateVisual(); }

    public void Show(List<Game> list, string? choose = null)
    {
        var keep = choose ?? Current?.Id;
        games = list;
        var i = keep is null ? 0 : list.FindIndex(g => g.Id == keep);
        // There at once: nobody wants to watch the library fly past at every start.
        if (i < 0 || i != target || choose is not null) { target = Math.Clamp(i, 0, Math.Max(list.Count - 1, 0)); position = target; velocity = 0; outside = 0; discOf = null; }
        told = -1; Tell(); Load(); Wake(); Redraw();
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
    public void Fit(double height, double top) { CoverHeight = height; Top = top; Redraw(); }

    private void Load()
    {
        if (games.Count == 0) return;
        var reach = (int)(Bounds.Width / 2 / Pitch) + 2;
        for (var d = 0; d <= reach; d++)
            foreach (var i in d == 0 ? new[] { target } : [target + d, target - d])
                if (i >= 0 && i < games.Count && Cases.Wanting(games[i])) _ = Cases.Load(games[i]).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(() => { Redraw(); }));
        if (Interlocked.Exchange(ref previewing, 1) == 0) _ = Previews();
    }
    private int previewing;
    /// <summary>Small versions of every cover, from the chosen one outwards: no case is empty when many fly past.</summary>
    private async Task Previews()
    {
        await Task.Delay(1200);
        var list = games;
        foreach (var g in list.Select((g, i) => (g, Math.Abs(i - target))).OrderBy(x => x.Item2).Take(Cases.Previews).Select(x => x.g).ToList()) { if (list != games) break; await Cases.Load(g, true); }
        previewing = 0;
    }

    /// <summary>Back in front: what was given back while a game ran is fetched again.</summary>
    public void Again() { Load(); Wake(); }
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
        var near = !held && gather is null && whirl is null && Math.Abs(position - target) < 0.03 && Math.Abs(velocity) < 0.4;
        if (near && Current is { } g && CaseDesign.ShowsDisc(g))
        {
            if (discOf != g.Id && outside < 0.02) { discOf = g.Id; ready = false; wait = 0.16; Disc(g); }
            if (ready && discOf == g.Id && Cases.Disc(g) is null) { ready = false; Disc(g); }   // given back while a game ran
            if (discOf == g.Id && !ready && (wait -= dt) <= 0 && Cases.Disc(g) is not null) ready = true;
        }
        else if (flight is null) ready = false;
        var goal = ready && (near || flight is not null) && discOf == Current?.Id ? 1.0 : 0;
        // Out it takes its time. Back it turns over where it can be seen, and hurries when many covers fly past.
        Clock.Spring(ref outside, ref outVelocity, goal, goal == 1 ? 5.2 : whirl is not null || Math.Abs(position - target) > 1.6 ? 17 : 9, dt);
        if (Math.Abs(outside - goal) < 0.001 && Math.Abs(outVelocity) < 0.01) { outside = goal; outVelocity = 0; }
        if (goal == 0 && outside == 0 && discOf != Current?.Id) discOf = null;
        if (!Clock.Moves) { position = target; velocity = 0; outside = goal; flight = gather = whirl = nod = null; }
        if (gather is { } g1) gather = g1 + dt >= Gathers ? null : g1 + dt;
        if (nod is { } n1) nod = n1 + dt >= 0.5 ? null : n1 + dt;
        if (whirl is { } w1) whirl = w1 + dt >= Whirls ? null : w1 + dt;
        if (flight is { } f) flight = f + dt / 0.72 >= 1 ? null : f + dt / 0.72;
        if (outside > 0.9 && Clock.Moves && !Sheet.Slow) turn = (turn - 40 * ShelfLook.Pace * dt) % 360;
        var rest = !held && position == target && outside == goal && flight is null && gather is null && whirl is null && nod is null;
        if (rest && goal == 1 && still) spin.InvalidateVisual(); else { still = rest && goal == 1; Redraw(); }
        // The disc keeps turning, but only for somebody who looks.
        if (rest && (goal == 0 && (Current is null || !CaseDesign.ShowsDisc(Current) || wait <= 0 && discOf == Current.Id && Cases.Disc(Current) is null) || goal == 1 && (!Clock.Moves || ShelfLook.Pace == 0 || !WindowActive || Sheet.Slow))) { running = false; return false; }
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
            var place = Sheet.Tilt(Middle.X + d * Pitch + 0.62 * t * CoverWidth, Middle.Y, 1 - 0.16 * Math.Abs(t), t * ShelfLook.Degrees * Math.PI / 180, CoverHeight * 3.2);
            items.AddRange(Sheet.Case(Cases.Empty, place, CoverHeight, CaseDesign.Common, 0.1f + 0.22f * Math.Abs(d), glint: 0));
        }
        context.Custom(new Sheet(new Rect(-Bounds.Width, -400, Bounds.Width * 3, Bounds.Height + 900), items));
    }

    public override void Render(DrawingContext context)
    {
        context.FillRectangle(Brushes.Transparent, new Rect(Bounds.Size));
        if (Bounds.Width < 10) return;
        if (games.Count == 0) { if (Library.Now.Loaded) Blank(context); return; }
        double h = CoverHeight, w = CoverWidth, air = Air;
        var host = discOf is null ? -1 : games.FindIndex(g => g.Id == discOf);   // the disc belongs to its case, also when another game is chosen
        var items = new List<Sheet.Item>(); Dictionary<int, int> stands = []; Dictionary<int, SKMatrix> places = [];
        var reach = (int)((Bounds.Width / 2 + w) / Pitch) + 1;
        int middle = (int)Math.Round(position), first = Math.Max(middle - reach, 0), end = Math.Min(middle + reach, games.Count - 1);
        foreach (var i in Enumerable.Range(first, Math.Max(0, end - first + 1)).OrderByDescending(i => i == target && air > 0 ? -1 : Math.Abs(i - position)))
        {
            if (away && i == target) continue;
            double d = i - position, t = Math.Clamp(d, -1, 1), scale = 1 - 0.16 * Math.Abs(t), angle = t * ShelfLook.Degrees * Math.PI / 180;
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
            if (gather is { } on) x += Math.Sign(d) * (1 - GatherPart(on, d)) * Bounds.Width * 0.5;
            if (nod is { } shake) angle += nods * Math.Sin(shake / 0.5 * 3 * Math.PI) * (1 - shake / 0.5);
            if (whirl is { } off) angle += 2 * Math.PI * WhirlPart(off, d);
            var design = CaseDesign.Of(games[i]);
            var back = Math.Cos(angle) < 0;   // a case shows its blank back
            var place = Sheet.Tilt(x, y, scale, angle, h * 3.2);
            if (i == host && outside > 0 && whirl is null or < 0.3 && Cases.Disc(games[i]) is { } print)
                items.AddRange(Sheet.Disc(print, place, w, 0.5 - (0.5 - Handover.PageSlide) * air, outside, turn, i == target ? flight ?? 0 : 0, design.Disc));
            var picture = back ? Cases.Empty : Cases.Ready(games[i]) ?? Cases.Preview(games[i]) ?? Cases.Empty;
            stands[i] = items.Count; places[i] = place;
            items.AddRange(Sheet.Case(picture, place, h, design, (float)Math.Min(Math.Abs(d), 5) * 0.07f, whirl is null && gather is null ? t : 0));
        }
        // Only now all of them stand: a cover cuts the reflections that lie behind it.
        if (whirl is null && ShelfLook.Strength > 0)
            foreach (var (i, place) in places)
            {
                var d = i - position; var n = d > 0 ? i - 1 : i + 1;
                if (Math.Abs(d) <= 0.5 || !places.TryGetValue(n, out var before) || items[stands[i]].Shade > 0) continue;   // its case stands there: it has no reflection
                var (from, to) = Sheet.Seen(place, before, d > 0, w, Cases.Corner(CaseDesign.Of(games[n]).Style) * h / 330 * 0.4);
                var it = items[stands[i]]; var u = it.Picture.Width / Cases.Width / (float)h; var half = it.Picture.Width / 2f;
                float left = Math.Max(it.Part.Left, half + (float)Math.Max(from, -h) * u), right = Math.Min(it.Part.Right, half + (float)Math.Min(to, h) * u);
                items[stands[i]] = right - left > 0.5f ? it with { Part = new(left, it.Part.Top, right, it.Part.Bottom) } : it with { Opacity = 0 };
            }
        context.Custom(new Sheet(new Rect(-Bounds.Width, -400, Bounds.Width * 3, Bounds.Height + 900), items, flight is not null));
    }

    // MARK: To a page and back

    /// <summary>Hands the chosen case to the page that opens; null while it is not standing still.</summary>
    public Handover? Give(Game g)
    {
        if (!Clock.Moves || Current?.Id != g.Id || Math.Abs(position - target) > 0.03 || flight is not null || TopLevel.GetTopLevel(this) is not { } top) return null;
        if (this.TranslatePoint(new(Middle.X + Room(0) * outside * CoverWidth, Middle.Y), top) is not { } c || c.Y < 0) return null;
        away = true; Redraw();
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
        Wake(); Redraw();
    }

    // MARK: Mouse, touch and trackpad

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (e.GetCurrentPoint(this).Properties.IsRightButtonPressed && press is null && At(e.GetPosition(this)) is { } under) { e.Handled = true; GameMenu.Show(games[under]); return; }
        if (games.Count == 0 || !e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) return;
        press = last = e.GetPosition(this); lastTime = e.Timestamp; dragging = false; e.Pointer.Capture(this); e.Handled = true;
    }
    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        if (press is not { } start || games.Count == 0) return;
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
    protected override void OnPointerCaptureLost(PointerCaptureLostEventArgs e) { base.OnPointerCaptureLost(e); press = null; if (dragging) { dragging = false; Go(target); } }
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
            var half = CoverWidth / 2 * (1 - 0.16 * Math.Abs(t)) * Math.Cos(t * ShelfLook.Degrees * Math.PI / 180);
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
    private bool running, given;
    public bool WindowActive { get; set; } = true;
    public CaseView(Game g, double height, Handover? from)
    {
        game = g; this.from = from; Height = height; Width = height * 2 / 3; ClipToBounds = false;
        IsHitTestVisible = false;   // its drawing reaches far beyond itself: it took every click meant for the buttons beside it
        if (from is not null) { way = 0; turn = from.Turn; if (from.DiscOut) slide = 1; }
        Fetch();
    }
    private void Fetch()
    {
        _ = Cases.Load(game).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(InvalidateVisual));
        if (CaseDesign.ShowsDisc(game)) _ = Cases.LoadDisc(game).ContinueWith(_ => Avalonia.Threading.Dispatcher.UIThread.Post(Wake));
    }
    /// <summary>The same game with news, e.g. a picture the user has just chosen.</summary>
    public void Show(Game g) { var fetch = Cases.Key(g) != Cases.Key(game) || Cases.Wanting(g) || CaseDesign.ShowsDisc(g) && Cases.Disc(g) is null; game = g; if (fetch) { Fetch(); InvalidateVisual(); } }
    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e) { base.OnAttachedToVisualTree(e); Wake(); }
    public void Wake() { if (running || !this.IsAttachedToVisualTree()) return; running = true; Clock.Run(Tick); }
    private bool Tick(double dt)
    {
        if (!this.IsAttachedToVisualTree()) { running = false; return false; }
        if (!Clock.Moves) { way = 1; slide = Cases.Disc(game) is null || !CaseDesign.ShowsDisc(game) ? 0 : 1; }
        way = Math.Min(1, way + dt / 0.62); lift = Clock.Moves ? Math.Min(1, lift + dt / 0.5) : 1;
        var goal = Cases.Disc(game) is not null && CaseDesign.ShowsDisc(game) && (way > 0.75 || slide > 0) ? 1 : 0;
        Clock.Spring(ref slide, ref slideVelocity, goal, 5.2, dt);
        if (Math.Abs(slide - goal) < 0.001) slide = goal;
        if (slide > 0.9 && Clock.Moves && !Sheet.Slow) turn = (turn - 40 * ShelfLook.Pace * dt) % 360;
        InvalidateVisual();
        if (way >= 1 && lift >= 1 && slide == goal && (goal == 0 || !Clock.Moves || ShelfLook.Pace == 0 || !WindowActive || Sheet.Slow)) { running = false; return false; }
        return true;
    }
    private double lift = 1;
    /// <summary>Put on a list: the case rises a little and settles once.</summary>
    public void Lift() { if (!Clock.Moves) return; lift = 0; Wake(); }
    /// <summary>The case leaves with what is returned: here it is no longer drawn, or there would be two.</summary>
    public Handover? Give()
    {
        if (!Clock.Moves || TopLevel.GetTopLevel(this) is not { } top || this.TranslatePoint(default, top) is not { } p || p.Y <= -Height * 0.8) return null;
        given = true; InvalidateVisual();
        return new(game.Id, new Rect(p, Bounds.Size), slide > 0.9, turn);
    }

    /// <summary>What was handed over for a start is back.</summary>
    public void Return() { given = false; InvalidateVisual(); Wake(); }

    public override void Render(DrawingContext context)
    {
        if (given) return;
        double h = Height, w = Width, x = w / 2, y = h / 2, s = 1, reach = Handover.PageSlide;
        if (from is not null && way < 1 && TopLevel.GetTopLevel(this) is { } top && top.TranslatePoint(from.Front.Center, this) is { } c)
        {
            var left = Math.Pow(1 - way, 3);
            x += (c.X - x) * left; y += (c.Y - y) * left; s = 1 + (from.Front.Height / h - 1) * left; reach += (0.5 - reach) * left;
        }
        if (lift < 1) { var up = Math.Pow(Math.Sin(Math.PI * Math.Pow(lift, 0.8)), 2); y -= 0.035 * h * up; s *= 1 + 0.02 * up; }
        var place = Sheet.Tilt(x, y, s, 0, h * 3.2);
        var items = new List<Sheet.Item>();
        if (slide > 0 && Cases.Disc(game) is { } print) items.AddRange(Sheet.Disc(print, place, w, reach, slide, turn, from is { DiscOut: true } && way < 1 ? way : 0, CaseDesign.Of(game).Disc));
        var picture = Cases.Ready(game) ?? Cases.Preview(game) ?? Cases.Empty;
        items.AddRange(Sheet.Case(picture, place, h, CaseDesign.Of(game)));
        // Standing still it says how small it is: only that part of the window is drawn again.
        context.Custom(new Sheet(way < 1 ? new Rect(-3000, -2000, 7000, 5000) : new Rect(-0.15 * h, -0.15 * h, w * 1.6 + 0.3 * h, h * 1.5), items, from is not null && way < 1));
    }
}
