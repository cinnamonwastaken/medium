using Avalonia.Platform.Storage;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input.Platform;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using static Medium.Text;

namespace Medium;

/// <summary>A few words for a friend, the package the way you like it; then the disc goes off as a link or a file (on the Mac: ParcelViews.swift).</summary>
public sealed class SendDialog : Dialog
{
    /// <summary>done: the page that made the gift goes with this one.</summary>
    public SendDialog(Parcel p, Action? done = null) : this(p, done, Kit.Col(20)) { }
    private SendDialog(Parcel p, Action? done, StackPanel all) : base(p.Kind switch
    {
        ParcelKind.Game => L("Spiel empfehlen", "Recommend a Game"), ParcelKind.List => L("Sammlung teilen", "Share Collection"), ParcelKind.Look => L("Look teilen", "Share Look"), _ => L("Hülle verschenken", "Gift a Case")
    }, all, 864)
    {
        const double side = 316;
        bool gift = p.Kind == ParcelKind.Gift, copied = false, decorates = false; var paper = p.Wrapping ?? p.Proposal;
        static (TextBox, Border) Box(string hint, int most, double high = 0)
        {
            var f = Kit.Field(hint, 15); f.MaxLength = most; f.TextWrapping = high > 0 ? TextWrapping.Wrap : TextWrapping.NoWrap; if (high > 0) { f.MinHeight = high; f.VerticalContentAlignment = VerticalAlignment.Top; }
            return (f, new Border { Background = Kit.White(0.1), CornerRadius = new(12), Padding = new(12, 6), Child = f });
        }
        var (note, noteBox) = Box(gift ? L("Alles Gute zum Geburtstag!", "Happy birthday!") : L("Das musst du spielen!", "You have to play this!"), Parcel.LongNote, 76);
        var (from, fromBox) = Box(L("Dein Name", "Your name"), Parcel.LongName); note.Text = p.Note; from.Text = p.From != "" ? p.From : Settings.Now.Taste.Name;
        var how = Kit.T("", 14, FontWeight.Normal, 0.62, true);
        var decorate = Kit.Button(L("Paket gestalten", "Decorate Package"), "wand.and.stars", Look.Soft, () => { }, 13.5).With(t => t.Height = 38);
        var words = Kit.Col(18, Kit.Col(8, Kit.T(gift ? L("Deine Widmung", "Your dedication") : L("Deine Nachricht", "Your message"), 15, FontWeight.SemiBold), noteBox), Kit.Col(8, Kit.T(L("Von", "From"), 15, FontWeight.SemiBold), fromBox),
            decorate, how,
            p.Kind == ParcelKind.List && p.Games.Count > Parcel.MostGames ? Kit.T(L($"Es gehen die ersten {Parcel.MostGames} Spiele mit.", $"The first {Parcel.MostGames} games go along."), 13, FontWeight.Normal, 0.62, true) : null);
        words.VerticalAlignment = VerticalAlignment.Center;

        // The package, with its stickers on it. The corners first: the disc stays in sight.
        var mail = new DiscMail(paper, side) { Width = side, Height = side, Background = Brushes.Transparent };
        var board = new StickerBoard(side, side, [(155, 835), (850, 820), (860, 330), (130, 560), (500, 895), (140, 330), (870, 580), (330, 880), (680, 890)], 200);
        var pack = new Panel { Width = side, Height = side, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center, Children = { mail, board }, RenderTransformOrigin = RelativePoint.Center };
        mail.PointerPressed += (_, e) => { board.Choose(null); e.Handled = true; };
        board.Set(paper.Stickers, false); board.Wheel(this);
        var decoration = Kit.Col(14); decoration.IsVisible = false; decoration.VerticalAlignment = VerticalAlignment.Center;
        var tray = new WrapPanel { Width = 9 * 46, Margin = new(-4, 0, 0, 0), HorizontalAlignment = HorizontalAlignment.Left }; foreach (var k in StickerBook.All) tray.Children.Add(StickerFaces.Tile(k.Id, 42, () => board.Stick(k.Id)));
        var colors = Kit.Row(2).Margin(-5, 0); var patterns = Kit.Row(2).Margin(-5, 0); var ribbon = new Panel();
        decoration.Children.Add(Kit.Col(6, Kit.T(L("Sticker", "Stickers"), 15, FontWeight.SemiBold), tray, Kit.Row(2, [.. board.Tools]).Margin(-10, 0)));
        decoration.Children.Add(Kit.Col(4, Kit.T(L("Papier", "Paper"), 15, FontWeight.SemiBold), colors, patterns));
        decoration.Children.Add(Kit.Row(12, Kit.T(L("Schleife", "Ribbon"), 15, FontWeight.SemiBold), ribbon));

        var right = new Panel { MinHeight = 372, Children = { words, decoration } };
        var two = new Grid { ColumnDefinitions = new("356,*") }; Grid.SetColumn(right, 1); two.Children.Add(pack); two.Children.Add(right);
        all.Children.Add(Kit.T(p.Kind is ParcelKind.List or ParcelKind.Look ? p.Title : p.Games.FirstOrDefault()?.Name ?? "", 14, FontWeight.Normal, 0.62));
        all.Children.Add(two);
        var say = Kit.T("", 13, FontWeight.Normal, 0.62); say.VerticalAlignment = VerticalAlignment.Center;
        var below = Kit.Row(10); below.HorizontalAlignment = HorizontalAlignment.Right; all.Children.Add(below);

        Parcel Now() => p with { Note = note.Text ?? "", From = from.Text ?? "", Wrapping = paper with { Stickers = board.Stickers } };
        void Answer(string name, bool white, Action act, string? icon = null) { var t = Kit.Button(name, icon, white ? Look.White : Look.Soft, act, white ? 13 : 13.5).With(t => t.Height = 38); below.Children.Add(t); if (white) SetFirst(t); }
        void Paint()
        {
            var fits = Now().FitsLink; below.Children.Clear();
            how.Text = fits ? L("Schick den Link in einem Chat. Ein Klick darauf, und dein Freund packt die Disc in Medium aus.", "Send the link in a chat. One click on it, and your friend unwraps the disc in Medium.") : L("Schick die Datei in einem Chat. Ein Doppelklick darauf, und dein Freund packt die Disc in Medium aus.", "Send the file in a chat. A double-click on it, and your friend unwraps the disc in Medium.");
            if (decorates)
            {
                Answer(L("Überrasch mich", "Surprise Me"), false, () => { var w = Wrapping.Surprise(); board.Set(w.Stickers, true); Change(w); }, "dice");
                Answer(L("Alle abziehen", "Peel All Off"), false, board.Clear); Answer(L("Fertig", "Done"), true, () => Turn(false)); return;
            }
            if (!copied) say.Text = fits ? "" : L("Zu groß für einen Link. Als Datei passt es in jeden Chat.", "Too big for a link. As a file it fits any chat.");
            below.Children.Add(say.Margin(0, 0, 8, 0));
            if (copied) { Answer(L("Fertig", "Done"), true, () => { Leave(); done?.Invoke(); }); return; }
            Answer(L("Als Datei …", "As File…"), !fits, Save); if (fits) Answer(L("Link kopieren", "Copy Link"), true, Copy);
        }
        void Turn(bool on)
        {
            decorates = on; copied = false; board.Choose(null); words.IsVisible = !on; decoration.IsVisible = on; if (on) Fill(); Paint(); (on ? decoration : words).Appear(0.25, 0);
        }
        void Change(Wrapping w) { paper = w; mail.Wrap(w); Fill(); }
        // What the arrow keys stood on is there again after a choice.
        void Fill()
        {
            int At(Panel row) => KeyCursor.Current is { } now ? row.Children.IndexOf(now) : -1; var (c, q) = (At(colors), At(patterns));
            Tap Pick(Control what, string name, bool on, double inset, Action act)
            {
                what.RenderTransformOrigin = RelativePoint.Center; what.RenderTransform = new ScaleTransform(on ? 1.08 : 0.92, on ? 1.08 : 0.92);
                var t = new Tap(what, Look.Bare, act) { Corner = 10, Inset = new(inset), KeepsColors = true }; Avalonia.Automation.AutomationProperties.SetName(t, name); ToolTip.SetTip(t, name); return t;
            }
            static Border Dot(bool on, bool black) => new() { Width = 8, Height = 8, CornerRadius = new(4), Background = black ? Brushes.Black : Brushes.White, IsVisible = on, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            colors.Children.Clear(); patterns.Children.Clear();
            foreach (var one in Wrapping.Colors.Contains(paper.Color) ? Wrapping.Colors : [.. Wrapping.Colors, paper.Color])
                colors.Children.Add(Pick(new Panel { Width = 24, Height = 24, Children = { new Border { CornerRadius = new(12), Background = new SolidColorBrush(Color.FromUInt32(0xFF000000 | one)) }, Dot(one == paper.Color, one is 0xF2F2F0 or 0xE9BD3C) } }, $"#{one:X6}", one == paper.Color, 5, () => Change(paper with { Color = one })));
            foreach (var one in Enum.GetValues<PaperPattern>())
                patterns.Children.Add(Pick(new Panel { Width = 38, Height = 38, Children = { new Image { Source = DiscMail.Swatch(paper with { Pattern = one }), Width = 38, Height = 38 }, Dot(one == paper.Pattern, paper.IsLight) } }, Wrapping.Title(one), one == paper.Pattern, 5, () => Change(paper with { Pattern = one })));
            if (ribbon.Tag is not bool was || was != paper.Bow) { ribbon.Tag = paper.Bow; ribbon.Children.Clear(); ribbon.Children.Add(Kit.Switch(paper.Bow, on => { ribbon.Tag = on; Change(paper with { Bow = on }); })); }
            if (c >= 0 && colors.Children.ElementAtOrDefault(c) is Tap a) KeyCursor.Choose(a, false); if (q >= 0 && patterns.Children.ElementAtOrDefault(q) is Tap b) KeyCursor.Choose(b, false);
        }
        void Seal(string text)
        {
            copied = true; say.Text = text; board.Choose(null); Now().Wrapping!.Keep(); Paint();
            // A small hop: it is on its way.
            if (Clock.Moves) Clock.Glide(0.5, t => { var up = Math.Sin(Math.Min(1, t) * Math.PI); pack.RenderTransform = new TransformGroup { Children = { new ScaleTransform(1 + 0.05 * up, 1 + 0.05 * up), new TranslateTransform(0, -10 * up) } }; }, () => pack.RenderTransform = null);
        }
        async void Copy()
        {
            if (TopLevel.GetTopLevel(this)?.Clipboard is not { } c) return;
            await c.SetTextAsync(Now().Message);
            Seal(L("Kopiert. Füge den Link jetzt in einem Chat ein.", "Copied. Now paste the link into a chat."));
        }
        async void Save()
        {
            var now = Now();
            if (await Pick.Place(now.FileName, "Medium Disc", ".medium") is not { } f) return;
            var bytes = System.Text.Encoding.UTF8.GetBytes(now.FileText);
            try
            {
                // Beside the old file first, where there is a path: a write that fails leaves the old one whole.
                if (f.TryGetLocalPath() is { } path) { if (!Paths.Save(path, bytes)) throw new IOException(); }
                else { await using var to = await f.OpenWriteAsync(); await Paths.Overwrite(to, bytes); }
                Seal(L("Gespeichert. Schick die Datei deinem Freund.", "Saved. Send the file to your friend."));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { say.Text = L("Dort ließ sich nichts speichern.", "Could not save there."); }
        }
        Loses = () => copied ? null : (L("Teilen abbrechen?", "Stop sharing?"), L("Dein Paket geht verloren.", "Your package will be lost."));
        decorate.Press = () => Turn(true); Paint();
        foreach (var f in new[] { note, from }) f.TextChanged += (_, _) => { copied = false; Paint(); };
    }
}

/// <summary>Paste what a friend sent.</summary>
public sealed class OpenDialog : Dialog
{
    /// <summary>wrong: something came by a link or a file, and it could not be read.</summary>
    public OpenDialog(string? wrong = null) : this(wrong, Kit.Col(16)) { }
    public static string Words(bool broken) => broken ? L("Der Link oder die Datei ist nicht vollständig.", "The link or file is not complete.") : L("Darin steckt nichts von Medium.", "There is nothing from Medium in it.");
    private OpenDialog(string? wrong, StackPanel all) : base(L("Von einem Freund", "From a Friend"), all, 460)
    {
        var field = Kit.Field(L("Link hier einfügen", "Paste the link here"), 15);
        var note = Kit.T(wrong ?? "", 13, FontWeight.Normal, 0.75, true); note.IsVisible = wrong is not null;
        all.Children.Add(Kit.T(L("Klick auf den Link in eurem Chat, oder füge ihn hier ein.", "Click the link in your chat, or paste it here."), 14, FontWeight.Normal, 0.62));
        all.Children.Add(new Border { Background = Kit.White(0.1), CornerRadius = new(12), Padding = new(12, 6), Child = field }); all.Children.Add(note);
        void Try(string? text)
        {
            if (Parcel.Read(text, out var broken) is { } p) { Close(); MainWindow.Now.Show(new ParcelDialog(p)); return; }
            note.IsVisible = true; note.Text = Words(broken);
        }
        field.AcceptsReturn = true; field.MaxHeight = 90;   // a message has more than one line
        field.TextChanged += (_, _) => { if (!string.IsNullOrWhiteSpace(field.Text)) Try(field.Text); };
        var paste = Kit.Button(L("Einfügen", "Paste"), null, Look.White, async () => Try(TopLevel.GetTopLevel(this)?.Clipboard is { } c ? await c.TryGetTextAsync() : null), 13).With(t => t.Height = 38);
        var below = Kit.Row(10, Kit.Button(L("Abbrechen", "Cancel"), null, Look.Soft, Close, 13.5).With(t => t.Height = 38), paste); below.HorizontalAlignment = HorizontalAlignment.Right;
        all.Children.Add(below); SetFirst(paste);
        field.AttachedToVisualTree += (_, _) => Avalonia.Threading.Dispatcher.UIThread.Post(() => field.Focus(), Avalonia.Threading.DispatcherPriority.Background);
    }
}

/// <summary>What a friend sent, to look at and to take.</summary>
public sealed class ParcelDialog : Dialog
{
    public ParcelDialog(Parcel p) : this(p, Kit.Col(20)) { }
    private readonly StackPanel below = Kit.Row(10);
    private ParcelDialog(Parcel p, StackPanel all) : base(p.Kind == ParcelKind.Gift ? L("Ein Geschenk für dich", "A gift for you") : L("Eine Disc für dich", "A disc for you"), all, 620)
    {
        var what = p.Kind switch
        {
            ParcelKind.Game => L("Eine Empfehlung", "A recommendation"), ParcelKind.List => p.Games.Count == 1 ? L("1 Spiel", "1 game") : L($"{p.Games.Count} Spiele", $"{p.Games.Count} games"),
            ParcelKind.Look => L("Ein Look für dein Medium", "A look for your Medium"), _ => L("Nur für dein Regal gemacht", "Made just for your shelf")
        };
        all.Children.Add(Kit.T(p.From == "" ? what : L($"{what}, von {p.From}", $"{what}, from {p.From}"), 14, FontWeight.Normal, 0.62));
        below.HorizontalAlignment = HorizontalAlignment.Right;
        var lib = Library.Now; var w = MainWindow.Now; var wishes = false;
        var (inside, size, x) = ParcelPicture.Of(p);
        var mail = new DiscMail(p, inside, size, x) { Width = 480, Height = 296, Background = Brushes.Transparent }; all.Children.Add(mail);
        // Its place is kept, so the page does not grow while the disc comes out.
        var words = Kit.Col(14); words.HorizontalAlignment = HorizontalAlignment.Center; words.Opacity = 0; words.IsHitTestVisible = false;
        void Quiet(string text) => words.Children.Add(Kit.T(text, 14, FontWeight.Normal, 0.62).With(t => t.HorizontalAlignment = HorizontalAlignment.Center));
        if (p.Note != "") words.Children.Add(Kit.T(Text.German ? $"„{p.Note}“" : $"“{p.Note}”", 18, FontWeight.SemiBold, 1, true).With(t => t.TextAlignment = TextAlignment.Center));
        if (p.Kind == ParcelKind.Game && Parcel.Mine(p.Games[0]) is not null) Quiet(L("Das hast du schon.", "You already have it."));
        if (p.Kind == ParcelKind.List)
        {
            var mine = p.Games.Count(i => Parcel.Mine(i) is not null);
            Quiet(mine == p.Games.Count ? L("Du hast alle davon.", "You have all of them.") : mine == 0 ? L("Du hast noch keines davon.", "You have none of them yet.") : L($"Du hast {mine} davon.", $"You have {mine} of them."));
            if (p.Games.Any(i => i.Id is not null && Parcel.Mine(i) is null)) words.Children.Add(Kit.Row(12, Kit.Switch(false, on => wishes = on), Kit.T(L("Die anderen auf die Wunschliste", "Others on the wishlist"), 14, FontWeight.SemiBold).With(t => t.VerticalAlignment = VerticalAlignment.Center)));
        }
        if (words.Children.Count > 0) all.Children.Add(words);
        void Unwrap() { if (mail.IsOpen) return; below.Opacity = 0; below.IsHitTestVisible = false; mail.Open(Shown); }
        mail.PointerPressed += (_, e) => { if (!mail.IsOpen) { e.Handled = true; Unwrap(); } };
        // Nothing gives away what it is before the disc has turned over.
        void Shown()
        {
            if (Heading is not null) Heading.Text = p.Kind switch { ParcelKind.Game => p.Games[0].Name, ParcelKind.List => p.Title, ParcelKind.Look => p.Title == "" ? L("Ein neuer Look", "A new look") : p.Title, _ => L($"Eine Hülle für {p.Games[0].Name}", $"A case for {p.Games[0].Name}") };
            words.IsHitTestVisible = below.IsHitTestVisible = true; below.Children.Clear(); Answers();
            if (Clock.Moves) Clock.Glide(0.45, t => words.Opacity = below.Opacity = t); else words.Opacity = below.Opacity = 1;
        }
        Answer(L("Auspacken", "Unwrap"), true, Unwrap);
        all.Children.Add(below);

        void Answers()
        {
            if (p.Kind == ParcelKind.Gift)
            {
                var mine = Parcel.Mine(p.Games[0]); var game = Parcel.Game(p.Games[0]);
                void Keep() { if (game.Id == "none") return; if (p.Stickers is { } on) Sticker.Set(game, on); CaseDesign.Set(game, p.Design); }
                if (mine is not null) { Go(L("Ins Regal stellen", "Put It on the Shelf"), true, () => { Keep(); w.Open(mine); }); return; }
                below.Children.Add(Kit.T(L("Die Hülle wartet, bis du das Spiel hast.", "The case waits until you have the game."), 13, FontWeight.Normal, 0.62).With(t => { t.VerticalAlignment = VerticalAlignment.Center; t.Margin = new(0, 0, 8, 0); }));
                if (game.SteamId is { } id && !lib.IsWished(id)) Go(L("Auf die Wunschliste", "Add to Wishlist"), false, () => { Keep(); lib.Wish(id); });
                Go(L("Behalten", "Keep"), true, Keep);
            }
            else if (p.Kind == ParcelKind.Game)
            {
                var i = p.Games[0]; var mine = Parcel.Mine(i); var wished = i.Id is { } id && lib.IsWished(id);
                if (mine is not null || i.Id is not null) Go(L("Ansehen", "Take a Look"), mine is not null || wished, () => w.Open(Parcel.Game(i)));
                if (mine is null && !wished && i.Id is { } wish) Go(L("Auf die Wunschliste", "Add to Wishlist"), true, () => { lib.Wish(wish); w.Place("wishes"); });
                if (mine is null && i.Id is null) Go(L("Fertig", "Done"), true, () => { });
            }
            else if (p.Kind == ParcelKind.List) Go(L("Sammlung anlegen", "Create Collection"), true, () => { var name = lib.Take(p, wishes); w.Go(LibraryPage.At(name)); });
            else
            {
                LookTheme Save() => LookTheme.Add(p.Title == "" ? L("Neuer Look", "New look") : p.Title, p.Design!, p.Shelf ?? ShelfLook.Now);
                Go(L("Nur speichern", "Only Save"), false, () => { Save(); if (w.Page is SettingsPage) w.Renew(); });
                Go(L("Look benutzen", "Use Look"), true, () => { Save().Use(); if (w.Page is SettingsPage) w.Renew(); });
            }
        }
    }
    private void Answer(string name, bool white, Action act)
    {
        var t = Kit.Button(name, null, white ? Look.White : Look.Soft, act, white ? 13 : 13.5).With(t => t.Height = 38);
        below.Children.Add(t); if (white) SetFirst(t);
    }
    /// <summary>Closes the page and does it.</summary>
    private void Go(string name, bool white, Action act) => Answer(name, white, () => { Close(); act(); });
}

/// <summary>What the disc brought, as a picture, and the disc's place beside it from the picture's middle (0: it has none).</summary>
public static class ParcelPicture
{
    private const double High = 250;
    public static (Control Picture, double Size, double X) Of(Parcel p)
    {
        if (p.Kind == ParcelKind.List)
        {
            // A fan: the first game stands in front.
            var some = p.Games.Take(5).ToList(); var step = some.Count > 1 ? Math.Min(150.0 / (some.Count - 1), 52) : 0; var fan = new Panel { Width = 380, Height = 250 };
            for (var n = some.Count - 1; n >= 0; n--)
            {
                var at = n - (some.Count - 1) / 2.0; var art = Kit.Art(Parcel.Game(some[n]), false, 140, 210, 12);
                fan.Children.Add(new Border { Child = art, Width = 140, Height = 210, CornerRadius = new(12), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, BoxShadow = new(new BoxShadow { Blur = 18, OffsetY = 5, Color = Color.FromArgb(90, 0, 0, 0) }),
                    RenderTransformOrigin = new(0.5, 1, RelativeUnit.Relative), RenderTransform = new TransformGroup { Children = { new RotateTransform(at * 5), new TranslateTransform(at * step, 0) } } });
            }
            return (fan, 0, 0);
        }
        var g = p.Games.Count > 0 ? Parcel.Game(p.Games[0]) : MainWindow.Now.Home.Flow.Current ?? new Game { Id = "none", Name = "Medium" };
        var d = p.Design ?? CaseDesign.Of(g); var disc = (p.Shelf?.Disc ?? Settings.Now.ShelfDisc) && d.HasDisc; const double w = High * 2 / 3;
        return (Case(g, d, High, disc, p.Stickers ?? (p.Kind == ParcelKind.Game ? Sticker.On(g) : null)), disc ? w * 0.94 : 0, w * (0.5 + Handover.PageSlide - 0.68));
    }
    public static DesignStage Case(Game g, CaseDesign d, double high, bool disc, IReadOnlyList<Sticker>? stickers = null)
    {
        var stage = new DesignStage(high) { VerticalAlignment = VerticalAlignment.Center }; stage.Height = high;
        _ = Fill();
        return stage;
        async Task Fill()
        {
            var (a, b) = await Task.Run(async () =>
            {
                var found = await Pictures.First(await Pictures.Portrait(g), 600); using var art = found?.Picture; var round = disc && d.HasDisc;
                var wide = round ? await Pictures.First(await Pictures.Hero(g), 700) : null; using var face = wide?.Picture;
                return (Cases.Draw(art, false, g.Name, 520, d, stickers), round ? Cases.Printed(face, face is not null && face.Width > face.Height * 2.2, d.Disc, d.Color) : null);
            });
            stage.Show(a, b, d);
        }
    }
}
