using Avalonia;
using Avalonia.Controls;
using Avalonia.Input.Platform;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using static Medium.Text;

namespace Medium;

/// <summary>A few words for a friend; then the disc goes into its sleeve and off as a link or a file (on the Mac: ParcelViews.swift).</summary>
public sealed class SendDialog : Dialog
{
    /// <summary>done: the page that made the gift goes with this one.</summary>
    public SendDialog(Parcel p, Action? done = null) : this(p, done, Kit.Col(20)) { }
    private SendDialog(Parcel p, Action? done, StackPanel all) : base(p.Kind switch
    {
        ParcelKind.Game => L("Spiel empfehlen", "Recommend a Game"), ParcelKind.List => L("Sammlung teilen", "Share Collection"), ParcelKind.Look => L("Look teilen", "Share Look"), _ => L("Hülle verschenken", "Gift a Case")
    }, all, 660)
    {
        var gift = p.Kind == ParcelKind.Gift; var copied = false;
        static (TextBox, Border) Box(string hint, int most, double high = 0)
        {
            var f = Kit.Field(hint, 15); f.MaxLength = most; f.TextWrapping = high > 0 ? TextWrapping.Wrap : TextWrapping.NoWrap; if (high > 0) { f.MinHeight = high; f.VerticalContentAlignment = VerticalAlignment.Top; }
            return (f, new Border { Background = Kit.White(0.1), CornerRadius = new(12), Padding = new(12, 6), Child = f });
        }
        var (note, noteBox) = Box(gift ? L("Alles Gute zum Geburtstag!", "Happy birthday!") : L("Das musst du spielen!", "You have to play this!"), Parcel.LongNote, 76);
        var (from, fromBox) = Box(L("Dein Name", "Your name"), Parcel.LongName); from.Text = Settings.Now.Taste.Name;
        var words = Kit.Col(18, Kit.Col(8, Kit.T(gift ? L("Deine Widmung", "Your dedication") : L("Deine Nachricht", "Your message"), 15, FontWeight.SemiBold), noteBox), Kit.Col(8, Kit.T(L("Von", "From"), 15, FontWeight.SemiBold), fromBox),
            p.Kind == ParcelKind.List && p.Games.Count > Parcel.MostGames ? Kit.T(L($"Es gehen die ersten {Parcel.MostGames} Spiele mit.", $"The first {Parcel.MostGames} games go along."), 13, FontWeight.Normal, 0.62, true) : null);
        words.VerticalAlignment = VerticalAlignment.Center;
        var mail = new DiscMail(p, 196) { Width = 236, Height = 288, Margin = new(0, 40, 0, -40), HorizontalAlignment = HorizontalAlignment.Left };
        var two = new Grid { ColumnDefinitions = new("270,*") }; Grid.SetColumn(words, 1); two.Children.Add(mail); two.Children.Add(words);
        all.Children.Add(Kit.T(p.Kind is ParcelKind.List or ParcelKind.Look ? p.Title : p.Games.FirstOrDefault()?.Name ?? "", 14, FontWeight.Normal, 0.62));
        all.Children.Add(two);
        string Still() => p.FitsLink ? L("Medium lädt nichts hoch: Alles steckt im Link.", "Medium uploads nothing: everything is in the link.") : L("Zu groß für einen Link. Als Datei passt es in jeden Chat.", "Too big for a link. As a file it fits any chat.");
        var say = Kit.T(Still(), 13, FontWeight.Normal, 0.62);
        say.VerticalAlignment = VerticalAlignment.Center;
        var below = Kit.Row(10, say.Margin(0, 0, 8, 0)); below.HorizontalAlignment = HorizontalAlignment.Right; all.Children.Add(below);
        Parcel Now() => p with { Note = note.Text ?? "", From = from.Text ?? "" };
        void Answer(string name, bool white, Action act) { var t = Kit.Button(name, null, white ? Look.White : Look.Soft, act, white ? 13 : 13.5).With(t => t.Height = 38); below.Children.Add(t); if (white) SetFirst(t); }
        void Paint()
        {
            while (below.Children.Count > 1) below.Children.RemoveAt(1);
            if (copied) { Answer(L("Fertig", "Done"), true, () => { Close(); done?.Invoke(); }); return; }
            Answer(L("Als Datei …", "As File…"), !p.FitsLink, Save); if (p.FitsLink) Answer(L("Link kopieren", "Copy Link"), true, Copy);
        }
        void Seal(string words) { copied = true; say.Text = words; mail.Close(true); Paint(); }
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
            try { await using (var to = await f.OpenWriteAsync()) { to.SetLength(0); await to.WriteAsync(System.Text.Encoding.UTF8.GetBytes(now.FileText)); } Seal(L("Gespeichert. Schick die Datei deinem Freund.", "Saved. Send the file to your friend.")); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { say.Text = L("Dort ließ sich nichts speichern.", "Could not save there."); }
        }
        Paint();
        foreach (var f in new[] { note, from }) f.TextChanged += (_, _) => { if (copied) { copied = false; say.Text = Still(); mail.Close(false); Paint(); } };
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
        return (Case(g, d, High, disc, p.Stickers ?? (p.Kind == ParcelKind.Game ? Sticker.Of(g) : null)), disc ? w * 0.94 : 0, w * (0.5 + Handover.PageSlide - 0.68));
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
