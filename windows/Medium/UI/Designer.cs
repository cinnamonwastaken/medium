using System.Collections.Concurrent;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Input.Platform;
using Avalonia.Layout;
using Avalonia.Media;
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
        aim = Clock.Moves ? to : default;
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

/// <summary>Makes a case: for all games, or for one. The same parts as on the Mac (DesignView.swift).</summary>
public sealed class Designer : Dialog
{
    /// <summary>gift: it is made for a friend, nothing changes on this shelf. look: a saved look that is worked on.</summary>
    public Designer(Game? game, bool gift = false, LookTheme? look = null) : this(game, gift, look, Kit.Col(18), new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Spacing = 10 }) { }
    private readonly Game? game;
    private readonly Game shown;
    private readonly StackPanel parts = Kit.Col(17);
    private readonly DesignStage stage = new(300);
    private readonly TextBlock note = Kit.T("", 13, FontWeight.Normal, 0.62);
    private CaseDesign draft;
    /// <summary>Only of a single game.</summary>
    private IReadOnlyList<Sticker>? stickers;
    private int drawn;

    private readonly LookTheme? look;
    private Designer(Game? game, bool gift, LookTheme? look, StackPanel all, StackPanel below) : base(gift ? L("Hülle verschenken", "Gift a Case") : look is not null ? L("Look bearbeiten", "Edit Look") : game is null ? L("Hüllen gestalten", "Design Cases") : L("Hülle gestalten", "Design Case"), all, 860)
    {
        this.game = game; this.look = look; shown = game ?? MainWindow.Now.Home.Flow.Current ?? new Game { Id = "none", Name = "Medium" };
        draft = game is null ? CaseDesign.Common : CaseDesign.Of(game); stickers = game is null ? null : Sticker.Of(game);
        var two = new Grid { ColumnDefinitions = new("300,*") }; Grid.SetColumn(parts, 1); two.Children.Add(stage); two.Children.Add(parts);
        all.Children.Add(Kit.T(look?.Title ?? game?.Name ?? L("Für alle Spiele, die keine eigene haben.", "For all games without one of their own."), 14, FontWeight.Normal, 0.62));
        all.Children.Add(two); all.Children.Add(note); all.Children.Add(below);
        Tap Small(string name, string? icon, Action act) => Kit.Button(name, icon, Look.Soft, act, 13).With(t => t.Height = 38);
        below.Children.Add(Small(L("Überrasch mich", "Surprise Me"), "dice", () => Turn(draft.Surprise())));
        below.Children.Add(Small(L("Code kopieren", "Copy Code"), null, async () => { if (TopLevel.GetTopLevel(this)?.Clipboard is { } c) { await c.SetTextAsync(draft.Code); note.Text = L("Kopiert. Schick ihn jemandem mit Medium.", "Copied. Send it to someone with Medium."); } }));
        below.Children.Add(Small(L("Code einfügen", "Paste Code"), null, async () =>
        {
            var text = TopLevel.GetTopLevel(this)?.Clipboard is { } c ? await c.TryGetTextAsync() : null;
            if (CaseDesign.Read(text) is { } d) Turn(d); else note.Text = L("In der Zwischenablage ist kein Code für eine Hülle.", "There is no code for a case on the clipboard.");
        }));
        if (game is not null && !gift && (CaseDesign.HasOwn(game) || stickers is not null)) below.Children.Add(Small(L("Wie alle anderen", "Like All Others"), null, () => { stickers = null; Keep(null); }));
        var done = Kit.Button(gift ? L("Einpacken", "Wrap It") : L("Fertig", "Done"), null, Look.White, () => { if (gift) MainWindow.Now.Show(new SendDialog(new(ParcelKind.Gift) { Games = [Parcel.Of(shown)], Design = draft, Stickers = stickers }, Close)); else Keep(draft); }, 13).With(t => t.Height = 38); below.Children.Add(done); SetFirst(done);
        Fill(); _ = Draw();
    }
    private void Keep(CaseDesign? d)
    {
        Close(); if (game is not null) Sticker.Set(game, stickers); CaseDesign.Set(game, d); look?.Change();
        if (game is not null) (MainWindow.Now.Page as GamePage)?.Case?.Show(game);
    }
    private void Turn(CaseDesign d) { draft = d; note.Text = ""; Fill(); _ = Draw(); }

    private async Task Draw()
    {
        var mine = ++drawn; var d = draft; var disc = d.HasDisc && Settings.Now.ShelfDisc; var on = stickers;
        var (a, b) = await Task.Run(async () =>
        {
            var found = await Pictures.First(await Pictures.Portrait(shown), 600); using var art = found?.Picture;
            var wide = disc ? await Pictures.First(await Pictures.Hero(shown), 700) : null; using var face = wide?.Picture;
            return (Cases.Draw(art, false, shown.Name, 520, d, on), disc ? Cases.Printed(face, face is not null && face.Width > face.Height * 2.2, d.Disc, d.Color) : null);
        });
        if (mine == drawn) stage.Show(a, b, d);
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

        parts.Children.Add(Part(L("Hülle", "Case"), CaseDesign.Title(draft.Style), true, Enum.GetValues<CaseStyle>().Select(s => Pick(new Preview(shown, new(s), 72), CaseDesign.Title(s), s == draft.Style, 7, () => Turn(draft with { Style = s })))));
        // Whether the colour is seen anywhere.
        var rainbow = new ConicGradientBrush(); var hues = Cases.Rainbow; for (var i = 0; i < hues.Length; i++) rainbow.GradientStops.Add(new(Brush(hues[i]).Color, i / (hues.Length - 1.0)));
        parts.Children.Add(Part(L("Farbe", "Color"), draft.Color is null ? L("Vom Spiel", "From the game") : null, draft.Style != CaseStyle.Plain || draft.Spine || draft.Disc == DiscStyle.Colored,
            CaseDesign.Colors.Select(c => Pick(Dot(Brush(c), draft.Color == c, c is 0xF2F2F0 or 0xE9BD3C), $"#{c:X6}", draft.Color == c, 4, () => Turn(draft with { Color = c }), false)).Prepend(Pick(Dot(rainbow, draft.Color is null), L("Vom Spiel", "From the game"), draft.Color is null, 4, () => Turn(draft with { Color = null }), false))));
        parts.Children.Add(Kit.Line(L("Oberfläche", "Finish"), null, Kit.Choice<CaseFinish>([.. Enum.GetValues<CaseFinish>().Select(f => (f, CaseDesign.Title(f)))], draft.Finish, f => Turn(draft with { Finish = f }))).With(c => c.MinHeight = 36));
        Control choice = Kit.Row(2, [.. Enum.GetValues<CaseSticker>().Select(s =>
        {
            var icon = new Icon(CaseDesign.Look(s)?.Icon ?? "xmark", s == CaseSticker.None ? 16 : 21) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            Avalonia.Controls.Documents.TextElement.SetForeground(icon, CaseDesign.Look(s) is { } l ? Brush(l.Color, 0.2) : Brushes.White);
            return Pick(new Panel { Width = 26, Height = 26, Children = { icon } }, CaseDesign.Title(s), s == draft.Sticker, 4, () => Turn(draft with { Sticker = s }));
        })]);
        if (game is not null)
        {
            var n = stickers?.Count ?? (draft.Sticker == CaseSticker.None ? 0 : 1);
            choice = Kit.Button(n == 0 ? L("Aussuchen …", "Choose…") : L($"{n} auf der Hülle …", $"{n} on the case…"), null, Look.Soft, () => MainWindow.Now.Show(new StickerDialog(game, draft, stickers, s => { stickers = s; Fill(); _ = Draw(); })), 13);
        }
        parts.Children.Add(Kit.Line(L("Sticker", "Sticker"), null, choice).With(c => c.MinHeight = 36));
        Control Word(string title, bool on, bool can, Action<bool> set) => Kit.Row(6, Kit.T(title, 15, FontWeight.SemiBold), Kit.Switch(on, set)).With(r => { r.Opacity = can ? 1 : 0.4; r.IsHitTestVisible = can; });
        parts.Children.Add(Kit.Row(26, Word(L("Rücken mit Namen", "Spine with name"), draft.Spine, draft.Style != CaseStyle.Cartridge, on => Turn(draft with { Spine = on })), Word(L("Gebraucht", "Worn"), draft.Worn, true, on => Turn(draft with { Worn = on }))));
        parts.Children.Add(Part("Disc", CaseDesign.Title(draft.Disc), draft.HasDisc, Enum.GetValues<DiscStyle>().Select(s => Pick(new Preview(shown, new(Disc: s, Color: s == DiscStyle.Colored ? draft.Color : null), 52, true), CaseDesign.Title(s), s == draft.Disc, 7, () => Turn(draft with { Disc = s })))));
        if (before >= 0) Dispatcher.UIThread.Post(() => { if (parts.GetVisualDescendants().OfType<Tap>().ElementAtOrDefault(before) is { } same) KeyCursor.Choose(same, false); }, DispatcherPriority.Loaded);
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
            var one = Kit.Col(16, all.Count > 1 ? Kit.T($"Medium {n.Version}", 18, FontWeight.Bold) : null);
            foreach (var (icon, name, text) in n.Items)
            {
                var row = new Grid { ColumnDefinitions = new("40,*") };
                row.Children.Add(new Icon(icon, 22) { HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new(0, 2, 0, 0) });
                var words = Kit.Col(2, Kit.T(name, 15.5, FontWeight.SemiBold), Kit.T(text, 13.5, FontWeight.Normal, 0.68, true)); Grid.SetColumn(words, 1); row.Children.Add(words);
                one.Children.Add(row);
            }
            col.Children.Add(one);
        }
        return col;
    }
    /// <summary>Once, when a newer version runs than the one last read about.</summary>
    public static void Come()
    {
        var s = Settings.Now; var all = News.All;
        if (all.Count == 0 || s.SeenNews == all[0].Version) return;
        var fresh = News.Since(all, s.SeenNews); s.SeenNews = all[0].Version; Settings.Save(false);
        if (fresh.Count > 0) MainWindow.Now.Show(new NewsDialog(L($"Neu in Medium {fresh[0].Version}", $"New in Medium {fresh[0].Version}"), fresh));
    }
}
