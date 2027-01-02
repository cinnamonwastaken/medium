using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>The soft panels of the settings and their rows. The Mac's SettingsViews.swift has the same ones. Everything in a panel ends at the same right edge.</summary>
public static class Panels
{
    public const double Gap = 6, Inset = 14, Height = 46, Corner = 20;
    /// <summary>While the settings are built: explanations wait for the mouse or the keys and show in one line at the bottom, not under every row.</summary>
    public static bool Quiet;
    /// <summary>What stands open in the settings, by its title: many a choice builds the page anew.</summary>
    public static readonly HashSet<string> Open = [];
    /// <summary>The explanation of the row that was lit last.</summary>
    public static event Action<string>? Said;

    public static Control Card(string? title, params Control?[] rows)
    {
        var box = new Border { Background = Kit.White(0.075), CornerRadius = new(Corner), Padding = new(Gap), Child = Kit.Col(0, rows) };
        return title is null ? box : Kit.Col(9, Kit.T(title, 14, FontWeight.SemiBold, 0.66).With(t => { t.HorizontalAlignment = HorizontalAlignment.Left; t.Margin = new(Gap + Inset, 0, 0, 0); }), box);
    }
    /// <summary>Something other than a row, in line with the rows' words.</summary>
    public static T In<T>(T c, double above = 12, double below = 12) where T : Control { c.Margin = new(Inset, above, Inset, below); return c; }
    /// <summary>Words outside a panel, in line with the ones inside.</summary>
    public static T Out<T>(T c) where T : Control { c.Margin = new(Gap + Inset, 0); return c; }

    private static TwoSides Row(string title, TextBlock? state, string? detail, Control right, Func<Control, Control>? around)
    {
        state ??= detail is null || Quiet ? null : Kit.T(detail, 13, FontWeight.Normal, 0.66, true);
        var row = (TwoSides)Kit.LineOf(title, state, right, around, detail ?? state?.Text);
        row.MinHeight = Height; if (row.Children[0] is Layoutable words) words.Margin = new(0, state is null ? 0 : 9, 24, state is null ? 0 : 9);
        return row;
    }
    private static TextBlock? State(string? s) => s is null ? null : Kit.T(s, 13, FontWeight.Normal, 0.66, true);
    /// <summary>A row that only tells something, or holds a control of its own. `state` is worth seeing at once, `detail` explains.</summary>
    public static Control Info(string title, string? state = null, Control? right = null, string? detail = null, TextBlock? changing = null, Func<Control, Control>? around = null) =>
        Row(title, changing ?? State(state), detail, right ?? new Panel(), around).With(r => r.Margin = new(Inset, 0));

    private static Tap Press(TwoSides row, string? detail, Action act)
    {
        var t = new Tap(row, Look.Bare, act) { Corner = Corner - Gap, Inset = new(Inset, 0) };
        if (Quiet) t.LitChanged += () => { if (t.Lit) Said?.Invoke(detail ?? ""); };
        return t;
    }
    /// <summary>A word to press at the end of a row that has something else to it too.</summary>
    public static Tap Word(string name, Action act) => new(Kit.T(name, 14, FontWeight.SemiBold, 0.85), Look.Bare, act) { Height = 32, Corner = 10, Inset = new(10, 0), Margin = new(0, 0, -10, 0) };
    private static Control Arrow(double turned = 0) => new Icon("chevron.right", 15) { Opacity = 0.62, Margin = new(0, 0, -4, 0), RenderTransformOrigin = RelativePoint.Center, RenderTransform = new RotateTransform(turned) };
    private static TextBlock Value(string s) => Kit.T(s, 14.5, FontWeight.Medium, 0.66);

    /// <summary>Leads somewhere or does something: the whole row is the button.</summary>
    public static Tap Link(string title, string value, Action act, string? detail = null, string? state = null, TextBlock? changing = null) =>
        Press(Row(title, changing ?? State(state), detail, Kit.Row(8, Value(value.TrimEnd('…', ' ')), Arrow()), null), detail, act);

    public static Tap Toggle(string title, bool on, Action<bool> change, string? detail = null, string? state = null)
    {
        var knob = new Border { Width = 19, Height = 19, CornerRadius = new(10), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center, Margin = new(3, 0) };
        var track = new Border { Width = 42, Height = 25, CornerRadius = new(13), Child = knob };
        const double far = 17; double x = on ? far : 0;
        void Paint(double p) { knob.RenderTransform = new TranslateTransform(p, 0); track.Background = Kit.White(0.18 + 0.82 * p / far); knob.Background = p > far / 2 ? Brushes.Black : Brushes.White; }
        Paint(x);
        Tap t = null!;
        void Name() => Avalonia.Automation.AutomationProperties.SetName(t, $"{title}, {(on ? L("An", "On") : L("Aus", "Off"))}");
        t = Press(Row(title, State(state), detail, track, null), detail, () => { on = !on; double from = x, to = on ? far : 0; Clock.Glide(0.2, k => { x = from + (to - from) * k; Paint(x); }); Name(); change(on); });
        t.KeepsColors = true; Name();
        return t;
    }

    /// <summary>A row that opens what belongs to it right below.</summary>
    public static StackPanel Fold(string title, string value, Func<Control> inside, string? detail = null, bool starts = false) => Fold(title, Value(value), inside, detail, starts);
    /// <summary>`value` belongs to the caller, who changes its words.</summary>
    public static StackPanel Fold(string title, TextBlock value, Func<Control> inside, string? detail, bool starts = false)
    {
        var place = new Panel { IsVisible = false }; var arrow = Arrow(); var open = false; var all = new StackPanel(); var keeps = Quiet;
        void Turn(bool on, bool moves)
        {
            open = on; if (keeps && moves) { if (on) Open.Add(title); else Open.Remove(title); }
            if (on && place.Children.Count == 0) place.Children.Add(inside());
            place.IsVisible = on; var turn = (RotateTransform)arrow.RenderTransform!;
            if (moves) { Clock.Glide(0.2, t => turn.Angle = on ? 90 * t : 90 * (1 - t)); if (on) place.Appear(0.25, -6); } else turn.Angle = on ? 90 : 0;
        }
        all.Children.Add(Press(Row(title, null, detail, Kit.Row(8, value, arrow), null), detail, () => Turn(!open, true))); all.Children.Add(place);
        if (starts || keeps && Open.Contains(title)) Turn(true, false);
        return all;
    }

    /// <summary>One of a few: the row shows what is chosen, a press opens the choices below it.</summary>
    public static StackPanel Choice<V>(string title, IReadOnlyList<(V Value, string Name)> all, V now, Action<V> choose, string? detail = null)
    {
        var value = Value(all.FirstOrDefault(a => Equals(a.Value, now)).Name ?? "");
        return Fold(title, value, () =>
        {
            var row = new Avalonia.Controls.Primitives.UniformGrid { Rows = 1 };
            foreach (var (v, name) in all)
            {
                var t = new Tap(Kit.T(name, 13.5, FontWeight.SemiBold).With(x => x.HorizontalAlignment = HorizontalAlignment.Center), Look.Bare, null) { Height = 34, Corner = 9, Inset = new(4, 0), On = Equals(v, now) };
                t.Press = () => { foreach (var o in row.Children.OfType<Tap>()) o.On = o == t; now = v; value.Text = name; choose(v); };
                row.Children.Add(t);
            }
            return new Border { Background = Kit.White(0.07), CornerRadius = new(12), Padding = new(3), Child = row, Margin = new(Inset, 2, Inset, 12) };
        }, detail);
    }
}
