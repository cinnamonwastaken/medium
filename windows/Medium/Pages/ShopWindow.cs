using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Medium.Text;

namespace Medium;

/// <summary>Steam's shop inside Medium: Steam's page as it is, and around it the game and how far the purchase is. Its twin on the Mac is `SteamShopSheet`.</summary>
public sealed class ShopWindow : Dialog
{
    /// <summary>Between the box and what is in it: page and cover are as round as the box minus this space, so the corners match.</summary>
    private const double Gap = 14;
    private readonly Game game; private readonly int app; private readonly bool had;
    private readonly ShopWeb? web;
    private readonly TextBlock host = Kit.T("", 14, FontWeight.Medium, 0.85), trouble = Kit.T("", 14, FontWeight.Normal, 0.85, true);
    private readonly StackPanel steps = Kit.Col(11), foot = Kit.Col(12);
    private readonly Icon padlock = new("lock.fill", 13);
    private readonly Panel frame = new();
    private readonly StackPanel wait;
    private readonly Tap back;
    private readonly DispatcherTimer watch = new() { Interval = TimeSpan.FromMilliseconds(120) };
    private ShopStep step = ShopStep.Shop, painted = (ShopStep)(-1);
    private bool sure, asking; private long asked;

    /// <summary>In Medium where Windows can show it, else in the browser.</summary>
    public static void Open(Game g)
    {
        if (g.SteamId is not { } id) return;
        if (ShopWeb.Available && ShopWeb.Clean()) MainWindow.Now.Show(new ShopWindow(g)); else Opener.Open(Page(id));
    }
    private static string Page(int id) => $"https://store.steampowered.com/app/{id}/?l={Text.Steam}";

    public ShopWindow(Game g, string? made = null) : base(null, new Panel())
    {
        (game, app) = (g, g.SteamId ?? 0); had = Library.Now.Steam(app) is { Owned: true };
        Children.Clear();
        Border? box = null;
        var c = MainWindow.Now.Tint;
        Color Mix(double k) => Color.FromRgb((byte)(c.R * k + 14), (byte)(c.G * k + 13), (byte)(c.B * k + 18));

        var side = new DockPanel { Width = 190, LastChildFill = false, Margin = new(0, 0, 20, 0) };
        void Down(Control what, Dock where) { DockPanel.SetDock(what, where); side.Children.Add(what); }
        Down(foot.Margin(6, 0, 0, 6), Dock.Bottom);
        Down(Kit.Col(0, Kit.Art(g, false, 190, 285, ShopWeb.Corner), Kit.T(g.Name, 19, FontWeight.Bold, 1, true, 3).Margin(6, 16, 0, 18), steps.Margin(6)), Dock.Top);

        back = Kit.IconButton("chevron.left", L("Zurück", "Back"), () => web?.Back(), Look.Bare, 34);
        var again = Kit.IconButton("arrow.clockwise", L("Neu laden", "Reload"), () => web?.Again(), Look.Bare, 34);
        padlock.VerticalAlignment = host.VerticalAlignment = VerticalAlignment.Center;
        var left = Kit.Row(8, back, again, padlock, host); left.VerticalAlignment = VerticalAlignment.Center;
        var outside = Kit.IconButton("globe", L("Im Browser öffnen", "Open in Browser"), () => { if (step != ShopStep.Payment) Close(); Opener.Open(Page(app)); }, Look.Bare, 34);
        var close = Kit.Button(L("Schließen", "Close"), null, Look.Soft, Close, 14).With(t => t.Height = 36);
        Tap larger = null!, smaller = null!;
        void Fit(double w, double h)
        {
            // The window's own buttons stay free above it.
            box!.Width = Settings.Now.ShopFills ? Math.Max(320, w - 16) : Math.Min(1360, Math.Max(320, w - 48)); box.Height = Settings.Now.ShopFills ? Math.Max(240, h - 48) : Math.Min(940, Math.Max(240, h - 80)); side.IsVisible = w > 860;
            larger.IsVisible = !Settings.Now.ShopFills; smaller.IsVisible = Settings.Now.ShopFills;
        }
        void Fill(bool yes) { Settings.Now.ShopFills = yes; Settings.Save(false); Fit(Bounds.Width, Bounds.Height); }
        larger = Kit.IconButton("arrow.up.left.and.arrow.down.right", L("So groß wie Medium", "As Large as Medium"), () => Fill(true), Look.Bare, 34);
        smaller = Kit.IconButton("arrow.down.right.and.arrow.up.left", L("Kleiner", "Smaller"), () => Fill(false), Look.Bare, 34);
        var right = Kit.Row(8, outside, larger, smaller, close); right.HorizontalAlignment = HorizontalAlignment.Right;
        SetFirst(close);
        var bar = new Panel { Height = 36, Margin = new(0, 0, 0, 12), Children = { left, right } };

        trouble.IsVisible = false; trouble.HorizontalAlignment = HorizontalAlignment.Center; trouble.VerticalAlignment = VerticalAlignment.Center;
        frame.Children.Add(trouble);
        wait = Kit.Col(14, Kit.T(L("Die Seite wird geladen …", "The page is loading…"), 15, FontWeight.Medium, 0.7)); wait.HorizontalAlignment = HorizontalAlignment.Center; wait.VerticalAlignment = VerticalAlignment.Center;
        frame.Children.Add(wait);
        var main = new DockPanel { Children = { bar, new Border { CornerRadius = new(ShopWeb.Corner), ClipToBounds = true, Background = new SolidColorBrush(Color.FromRgb(27, 40, 56)), Child = frame } } }; DockPanel.SetDock(bar, Dock.Top);
        var all = new DockPanel { Children = { side, main } }; DockPanel.SetDock(side, Dock.Left);
        box = new Border
        {
            CornerRadius = new(ShopWeb.Corner + Gap), Padding = new(Gap), Child = all, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Margin = new(0, 32, 0, 0),
            Background = new LinearGradientBrush { StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(1, 1, RelativeUnit.Relative), GradientStops = { new(Mix(0.62), 0), new(Mix(0.3), 1) } },
            BoxShadow = new BoxShadows(new BoxShadow { Blur = 60, OffsetY = 20, Color = Color.FromArgb(140, 0, 0, 0) })
        };
        box.PointerPressed += (_, e) => e.Handled = true;
        SizeChanged += (_, e) => Fit(e.NewSize.Width, e.NewSize.Height);
        Children.Add(box);

        if (made is null)
        {
            web = new ShopWeb(Page(app)) { IsVisible = false };
            web.Changed += Paint; web.Leaves += Close;
            frame.Children.Add(web);
        }
        else { step = ShopSteps.At(made, ShopStep.Cart); if (made == "done") step = ShopStep.Done; host.Text = made == "done" ? "checkout.steampowered.com" : new Uri(made).Host; }   // for pictures, without an engine
        var opened = Environment.TickCount64;
        watch.Tick += (_, _) =>
        {
            // Above Medium's own drawing lies only what nothing of Medium's covers.
            web?.Shown(!web.Failed && Environment.TickCount64 - opened > 260 && MainWindow.Now.Front == this);
            if (step == ShopStep.Payment && !had && !asking && Environment.TickCount64 - asked > 15_000) _ = Ask();
        };
        AttachedToVisualTree += (_, _) => { if (made is null) watch.Start(); };
        DetachedFromVisualTree += (_, _) => watch.Stop();
        Paint();
    }

    private void Paint()
    {
        if (web is not null)
        {
            var before = step; step = web.Over ? ShopSteps.Above(web.Address, step) : ShopSteps.At(web.Address, step); if (before != step) asked = Environment.TickCount64;
            host.Text = Uri.TryCreate(web.Address, UriKind.Absolute, out var u) ? u.Host : "";
            trouble.Text = L("Die Seite konnte nicht geladen werden.\nOben rechts öffnest du sie im Browser.", "The page could not be loaded.\nThe button at the top right opens it in your browser."); trouble.TextAlignment = TextAlignment.Center; trouble.IsVisible = web.Failed; wait.IsVisible = !web.Failed && !web.Ready;
        }
        padlock.IsVisible = host.Text != ""; back.IsEnabled = web?.CanGoBack == true; back.Opacity = back.IsEnabled ? 1 : 0.35;
        if (painted == step) return;
        painted = step;
        steps.Children.Clear();
        foreach (var s in Enum.GetValues<ShopStep>())
        {
            var mark = new Panel { Width = 16 }; if (s < step || step == ShopStep.Done) mark.Children.Add(new Icon("checkmark", 14));
            steps.Children.Add(Kit.Row(9, mark, Kit.T(s.Title(), 15, s == step ? FontWeight.Bold : FontWeight.Medium)).With(r => r.Opacity = s == step ? 1 : s < step ? 0.7 : 0.42));
        }
        foot.Children.Clear();
        if (step == ShopStep.Done)
        {
            foot.Children.Add(Kit.T(L("Das Spiel gehört jetzt dir.", "The game is yours now."), 14, FontWeight.Medium, 1, true));
            foot.Children.Add(Kit.Button(L("Installieren", "Install"), "tray.and.arrow.down", Look.White, () => { sure = true; Close(); Launcher.Install(Library.Now.Steam(app) ?? game); }, 15).With(t => t.HorizontalAlignment = HorizontalAlignment.Left));
        }
        else
        {
            foot.Children.Add(Kit.T(L("Du kaufst direkt bei Steam.\nMedium sieht keine Details.", "You buy directly from Steam.\nMedium sees no details."), 13, FontWeight.Normal, 0.62, true));
            foot.Children.Add(Kit.Button(L("Wie funktioniert der Kauf?", "How Does Buying Work?"), "questionmark.circle", Look.Bare, () => MainWindow.Now.Show(new HelpDialog()), 13).With(t => { t.Inset = new(6, 0); t.Margin = new(-6, -6, 0, -8); }));
        }
    }

    /// <summary>While somebody pays, Medium asks Steam now and then whether the game is theirs. The page itself is never read.</summary>
    private async Task Ask()
    {
        asking = true;
        try
        {
            if (await SteamAccount.Owned() is not { } all || !all.Exists(g => g.SteamId == app) || step != ShopStep.Payment) return;
            await Library.Now.Refresh(true);
            step = ShopStep.Done; Paint();
        }
        finally { asking = false; asked = Environment.TickCount64; }
    }

    /// <summary>A click beside it is no way out of a purchase.</summary>
    protected override void Beside() { }
    internal override (string Title, string Text)? Lost => step == ShopStep.Payment && !sure ? (L("Beim Bezahlen schließen?", "Close while paying?"), L("Ist die Zahlung gerade unterwegs, geht sie vielleicht nicht durch.", "If the payment is on its way right now, it may not go through.")) : null;
    public override void Close()
    {
        if (step == ShopStep.Payment && !sure)
        {
            if (MainWindow.Now.Front != this) return;
            web?.Shown(false);
            MainWindow.Now.Show(new Dialog(L("Beim Bezahlen schließen?", "Close while paying?"), Kit.T(L("Ist die Zahlung gerade unterwegs, geht sie vielleicht nicht durch.", "If the payment is on its way right now, it may not go through."), 14.5, FontWeight.Normal, 0.8, true),
                (L("Weiter bezahlen", "Keep Paying"), null), (L("Schließen", "Close"), () => { sure = true; Close(); })));
            return;
        }
        watch.Stop(); web?.Shown(false); web?.End();
        base.Close();
        if (web is not null) _ = Library.Now.Refresh(true);   // what was bought shows up at once
    }
}

/// <summary>What the question mark in the shop window opens; the same stands under Settings → Help.</summary>
public sealed class HelpDialog : Dialog
{
    public HelpDialog() : base(L("Wie funktioniert der Kauf?", "How Does Buying Work?"), new Scroller(Kit.Col(26, Kit.T(L("Auch unter Einstellungen → Medium → Hilfe.", "Also under Settings → Medium → Help."), 13.5, FontWeight.Normal, 0.62, true), Words(Help.Buying), Words(Help.Account))) { InCard = true, MaxHeight = 460 }, 580d, (L("Fertig", "Done"), null)) { }

    /// <summary>Who sells is the one answer nobody should have to look for: it stands open.</summary>
    public static Control Words(Help.Part p) => Panels.Card(p.Title, [.. p.Answers.Select(a => (Control)Panels.Fold(a.Ask, "", () => Panels.In(Kit.T(a.Say, 14.5, FontWeight.Normal, 0.82, true).With(t => { t.LineHeight = 21; t.MaxWidth = 620; t.HorizontalAlignment = HorizontalAlignment.Left; }), 0, 14), starts: a == Help.All.First().Answers[0]))]);
}
