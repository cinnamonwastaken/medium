using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Platform;
using Avalonia.Rendering.SceneGraph;
using Avalonia.Skia;

namespace Medium;

/// <summary>Gives back what the graphics chip has not drawn for a while. It has to happen while something is drawn, so this is one invisible point.
/// By itself Skia keeps everything up to its limit, also the pictures of pages left long ago.</summary>
public sealed class Sweeper : Control
{
    private const long Unused = 12_000;   // milliseconds
    private bool wanted;
    public Sweeper() { Width = Height = 1; IsHitTestVisible = false; HorizontalAlignment = Avalonia.Layout.HorizontalAlignment.Left; VerticalAlignment = Avalonia.Layout.VerticalAlignment.Top; }
    public void Sweep() { wanted = true; InvalidateVisual(); }
    public override void Render(DrawingContext context) { if (!wanted) return; wanted = false; context.Custom(new Point()); }

    private sealed class Point : ICustomDrawOperation
    {
        private bool done;
        public Rect Bounds => new(0, 0, 1, 1);
        public bool HitTest(Avalonia.Point p) => false;
        public bool Equals(ICustomDrawOperation? other) => ReferenceEquals(this, other);
        public void Dispose() { }
        public void Render(ImmediateDrawingContext context)
        {
            if (done || context.TryGetFeature<ISkiaSharpApiLeaseFeature>() is not { } feature) return;
            done = true;
            using var lease = feature.Lease();
            lease.GrContext?.PurgeUnusedResources(Unused);
        }
    }
}
