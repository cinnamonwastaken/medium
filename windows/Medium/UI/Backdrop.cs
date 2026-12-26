using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using SkiaSharp;

namespace Medium;

/// <summary>The chosen game's colours behind every page, and on top of them its wide picture on Home and on its own page.</summary>
public sealed class Backdrop : Panel
{
    private readonly Image[] soft = [New(Stretch.Fill), New(Stretch.Fill)], wide = [New(Stretch.UniformToFill), New(Stretch.UniformToFill)];
    private readonly Panel scene;
    private readonly Border dark = new() { IsHitTestVisible = false }, darker = new() { IsHitTestVisible = false, Background = Brushes.Black, Opacity = 0, ZIndex = 4 };
    private int side;
    private string shown = "";
    private double sceneNow;
    private static readonly Recently<Made> made = new(48 << 20);
    private sealed record Made(Bitmap Soft, Bitmap Wide, Color? Tint, bool Bare = false);
    /// <summary>The game's own colour, for pop-ups.</summary>
    public Color Tint { get; private set; } = Color.FromRgb(38, 36, 52);

    private static Image New(Stretch s) { var i = new Image { Stretch = s, Opacity = 0, HorizontalAlignment = s == Stretch.Fill ? Avalonia.Layout.HorizontalAlignment.Stretch : Avalonia.Layout.HorizontalAlignment.Center, VerticalAlignment = s == Stretch.Fill ? Avalonia.Layout.VerticalAlignment.Stretch : Avalonia.Layout.VerticalAlignment.Top }; RenderOptions.SetBitmapInterpolationMode(i, BitmapInterpolationMode.HighQuality); return i; }

    private static readonly LinearGradientBrush floor = Down((Colors.Black, 0), (Colors.Black, 0.35), (Color.FromArgb(0, 0, 0, 0), 1));
    public Backdrop()
    {
        IsHitTestVisible = false; ClipToBounds = true;
        Background = new SolidColorBrush(Color.FromRgb(16, 15, 22));
        scene = new Panel { Children = { wide[0], wide[1] }, Opacity = 0, OpacityMask = floor, VerticalAlignment = Avalonia.Layout.VerticalAlignment.Top };
        Children.Add(soft[0]); Children.Add(soft[1]); Children.Add(scene); Children.Add(dark); Children.Add(darker);
        dark.Background = Down((Color.FromArgb(150, 0, 0, 0), 0), (Color.FromArgb(40, 0, 0, 0), 0.22), (Color.FromArgb(70, 0, 0, 0), 0.6), (Color.FromArgb(130, 0, 0, 0), 1));
    }
    public static LinearGradientBrush Down(params (Color Color, double At)[] stops)
    {
        var b = new LinearGradientBrush { StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(0, 1, RelativeUnit.Relative) };
        foreach (var (c, at) in stops) b.GradientStops.Add(new(c, at));
        return b;
    }
    protected override Size ArrangeOverride(Size s) { scene.Height = own ? s.Height : Math.Max(s.Height * 0.82, 300); return base.ArrangeOverride(s); }

    /// <summary>`strength`: how clearly the picture itself shows, 0 for colours only.</summary>
    public async void Show(Game? g, double strength)
    {
        var style = Settings.Now.Backdrop;
        // The user's own picture fills the window, but only where few words stand; behind the others its colours are left.
        if (own != (style == BackdropStyle.Own)) { own = !own; scene.OpacityMask = own ? null : floor; InvalidateArrange(); }
        var light = Settings.Now.BackdropLight;
        dark.Opacity = light == BackdropLight.Bright ? 0.6 : 1; darker.Opacity = light == BackdropLight.Dark && style != BackdropStyle.Black ? 0.4 : own ? 0.12 : 0;
        strength = style == BackdropStyle.Picture ? strength : own && MainWindow.Now.Page is HomePage ? 1 : 0;
        if (Math.Abs(strength - sceneNow) > 0.01) { double from = scene.Opacity, to = strength; sceneNow = strength; Clock.Glide(0.35, t => scene.Opacity = from + (to - from) * t); }
        if (style == BackdropStyle.Black) { fade++; fading = false; waiting = null; foreach (var i in soft) i.Opacity = 0; foreach (var i in wide) i.Opacity = 0; shown = ""; return; }
        if (own) { await Own(); return; }
        if (g is null)
        {
            if (soft.All(i => i.Opacity < 0.01)) { using var calm = Plain(new SKColor(92, 74, 150)); soft[side].Source = Pictures.ToAvalonia(calm); soft[side].Opacity = 1; }
            return;
        }
        var key = $"{style} {g.SteamId} {g.Id} {g.Cover}";
        if (key == shown) return;
        shown = key;
        if (made[key] is not { } m)
        {
            // Games that only fly past need no picture.
            await Task.Delay(120);
            if (key != shown) return;
            m = await Task.Run(async () =>
            {
                if (await Pictures.First(await Pictures.Hero(g).ConfigureAwait(false), 1600).ConfigureAwait(false) is not { } found)
                {
                    // Without a picture the game gets calm colours of its own, not those of the game before.
                    using var calm = Plain(SKColor.FromHsv(Math.Abs(g.Name.Aggregate(7, (h, c) => unchecked(h * 31 + c)) % 360), 46, 60));
                    using var none = new SKBitmap(new SKImageInfo(2, 2, SKColorType.Bgra8888, SKAlphaType.Premul)); none.Erase(SKColors.Transparent);
                    return new Made(Pictures.ToAvalonia(calm), Pictures.ToAvalonia(none), null, true);
                }
                using var art = found.Picture;
                using var blurred = Cases.Blurred(art);
                var tint = Cases.Tint(art);
                using var plain = style == BackdropStyle.Colors ? Plain(tint ?? new SKColor(70, 70, 82)) : null;
                return new Made(Pictures.ToAvalonia(plain ?? blurred), Pictures.ToAvalonia(art), tint is { } t ? Color.FromRgb(t.Red, t.Green, t.Blue) : null);
            });
            // Perhaps only the net was away: next time it is looked for again.
            if (!m.Bare) made.Add(key, m, 4L * m.Wide.PixelSize.Width * m.Wide.PixelSize.Height);
        }
        if (key != shown) return;   // the user has moved on
        Tint = m.Tint ?? Color.FromRgb(58, 58, 68);
        if (fading) waiting = m; else Fade(m);
    }
    private bool own;
    private async Task Own()
    {
        var file = Settings.Now.OwnBackdrop; var key = "own " + file;
        if (key == shown) return;
        shown = key;
        if (made[key] is not { } m)
        {
            try
            {
                m = await Task.Run(() =>
                {
                    using var art = SKBitmap.Decode(file) ?? throw new IOException(file); using var blurred = Cases.Blurred(art);
                    var t = Cases.Tint(art);
                    return new Made(Pictures.ToAvalonia(blurred), Pictures.ToAvalonia(art), t is { } c ? Color.FromRgb(c.Red, c.Green, c.Blue) : null);
                });
            }
            catch (Exception e) when (e is IOException or ArgumentException or UnauthorizedAccessException) { Log.Write("backdrop", e.Message); return; }
            made.Add(key, m, 4L * m.Wide.PixelSize.Width * m.Wide.PixelSize.Height);
        }
        if (key != shown) return;
        Tint = m.Tint ?? Color.FromRgb(58, 58, 68);
        if (fading) waiting = m; else Fade(m);
    }
    private int fade;
    private bool fading;
    private Made? waiting;
    /// <summary>A fade always ends before the next begins, only faster if one waits: cut short, the dark ground would show.</summary>
    private void Fade(Made m)
    {
        side = 1 - side;
        Image a = soft[side], b = soft[1 - side], c = wide[side], d = wide[1 - side];
        a.Opacity = c.Opacity = 0;
        a.Source = m.Soft; c.Source = m.Wide;
        // The new one comes in above the old one, so nothing dark shows in between.
        a.ZIndex = 1; b.ZIndex = 0; c.ZIndex = 1; d.ZIndex = 0; scene.ZIndex = 2; dark.ZIndex = 3;
        var mine = ++fade; double t = 0;
        fading = true;
        if (!Step(0)) return;
        Clock.Run(Step);
        bool Step(double dt)
        {
            if (mine != fade) return false;
            t = Clock.Moves ? Math.Min(1, t + dt / (waiting is null ? 0.55 : 0.18)) : 1;
            a.Opacity = c.Opacity = 1 - Math.Pow(1 - t, 3);
            if (t < 1) return true;
            b.Opacity = d.Opacity = 0; fading = false;
            if (waiting is { } next) { waiting = null; Fade(next); }
            return false;
        }
    }
    private static SKBitmap Plain(SKColor tint)
    {
        var b = new SKBitmap(new SKImageInfo(32, 20, SKColorType.Bgra8888, SKAlphaType.Premul));
        using var c = new SKCanvas(b);
        tint.ToHsv(out var h, out var s, out _);
        using var p = new SKPaint { Shader = SKShader.CreateLinearGradient(new(0, 0), new(32, 20), [SKColor.FromHsv(h, s, 42), SKColor.FromHsv((h + 28) % 360, s * 0.9f, 20)], SKShaderTileMode.Clamp) };
        c.DrawRect(0, 0, 32, 20, p);
        return b;
    }
    public void Again() { shown = ""; }
    public static void Forget() => made.Clear();
}
