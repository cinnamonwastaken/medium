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
    private readonly StickerBoard board = new(Wide, High);
    private readonly StackPanel own = Kit.Row(6);
    private readonly TextBlock hint = Kit.T("", 13.5, FontWeight.Normal, 0.62, true), note = Kit.T("", 13, FontWeight.Normal, 0.75);
    private readonly Tap peelAll;

    public StickerDialog(Game game, CaseDesign design, IReadOnlyList<Sticker>? stickers, Action<IReadOnlyList<Sticker>?> done)
        : this(game, design, stickers, done, Kit.Col(18), new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Spacing = 10 }) { }
    private StickerDialog(Game game, CaseDesign design, IReadOnlyList<Sticker>? stickers, Action<IReadOnlyList<Sticker>?> done, StackPanel all, StackPanel below) : base(L("Sticker aufkleben", "Add Stickers"), all, 864)
    {
        this.game = game; this.design = design with { Sticker = CaseSticker.None }; this.done = done;
        hadOwn = stickers is not null; begin = [.. stickers ?? (Sticker.From(design.Sticker) is { } s ? [s] : [])];

        var stage = new Panel { Width = Wide, Height = High, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new(4, 0, 0, 0), Children = { bare, board } };
        bare.PointerPressed += (_, e) => { board.Choose(null); e.Handled = true; };

        var tray = new WrapPanel { Margin = new(-5, 0, 0, 0) };
        foreach (var k in StickerBook.All) tray.Children.Add(Tile(k.Id));
        var pictures = new Scroller(new Border { Padding = new(0, 4), Child = own }, true);
        var line = Kit.Row(2, [.. board.Tools, hint.With(h => { h.VerticalAlignment = VerticalAlignment.Center; h.Margin = new(12, 0, 0, 0); h.MaxWidth = 250; })]); line.Margin = new(-10, 0, 0, 0);
        var right = new Grid { RowDefinitions = new("Auto,Auto,*,Auto") };
        void Stand(Control c, int row) { Grid.SetRow(c, row); right.Children.Add(c); }
        Stand(tray, 0); Stand(Kit.Col(6, Kit.T(L("Eigene Bilder", "Your Pictures"), 15, FontWeight.SemiBold), pictures).With(p => p.Margin = new(0, 18, 0, 0)), 1); Stand(line, 3);
        var two = new Grid { ColumnDefinitions = new("294,*") }; Grid.SetColumn(right, 1); two.Children.Add(stage); two.Children.Add(right);
        all.Children.Add(Kit.T(game.Name, 14, FontWeight.Normal, 0.62)); all.Children.Add(two); all.Children.Add(below);

        note.VerticalAlignment = VerticalAlignment.Center; note.Margin = new(0, 0, 8, 0); below.Children.Add(note);
        below.Children.Add(peelAll = Kit.Button(L("Alle abziehen", "Peel All Off"), null, Look.Soft, board.Clear, 13).With(t => t.Height = 38));
        var ready = Kit.Button(L("Fertig", "Done"), null, Look.White, Finish, 13).With(t => t.Height = 38); below.Children.Add(ready); SetFirst(ready);

        board.Changed += Say; board.Set(begin, false); FillOwn(); _ = Draw(); board.Wheel(this);
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, (_, e) => { e.DragEffects = e.DataTransfer.Contains(DataFormat.File) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; });
        AddHandler(DragDrop.DropEvent, (_, e) => { e.Handled = true; foreach (var f in (e.DataTransfer.TryGetFiles() ?? []).Take(6)) if (f.TryGetLocalPath() is { } path) Take(path); });
    }

    private void Finish()
    {
        var now = board.Stickers;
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

    private void Say()
    {
        var any = board.Stickers.Count > 0; peelAll.Opacity = any ? 1 : 0; peelAll.IsHitTestVisible = peelAll.KeyStop = any; hint.Text = board.Hint;
    }
    private void Stick(string kind)
    {
        if (board.Stickers.Count >= Sticker.Most) { note.Text = L($"Mehr als {Sticker.Most} Sticker passen nicht auf eine Hülle.", $"No more than {Sticker.Most} stickers fit on a case."); return; }
        note.Text = ""; board.Stick(kind);
    }

    // What there is

    private Tap Tile(string kind) => Tile(kind, 50, () => Stick(kind));
    internal static Tap Tile(string kind, double side, Action press)
    {
        var t = new Tap(new Image { Source = Face(kind, 138), Width = side - 4, Height = side - 4 }, Look.Bare, press) { Width = side, Height = side, Corner = 12, Inset = new(2), Margin = new(0, 0, side < 50 ? 4 : 6, side < 50 ? 2 : 6), KeepsColors = true };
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
                    board.Remove(kind);
                    StickerBook.Remove(kind); Sticker.Peel(kind); faces.Clear(); FillOwn();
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
