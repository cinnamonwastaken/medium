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

/// <summary>Medium's stickers and the user's own pictures, as small pictures to pick from.</summary>
internal static class StickerFaces
{
    internal static Tap Tile(string kind, double side, Action press)
    {
        var t = new Tap(new Image { Source = Face(kind, 138), Width = side - 4, Height = side - 4 }, Look.Bare, press) { Width = side, Height = side, Corner = 12, Inset = new(2), Margin = new(0, 0, side < 50 ? 4 : 6, side < 50 ? 2 : 6), KeepsColors = true };
        var name = StickerBook.Title(kind); ToolTip.SetTip(t, name); ToolTip.SetShowDelay(t, 600); Avalonia.Automation.AutomationProperties.SetName(t, name);
        return t;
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
    public static void Forget() => faces.Clear();
}
