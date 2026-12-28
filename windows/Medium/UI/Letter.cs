using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>How Medium is made and why, in its developer's own words: a page of the introduction, once after an update for everybody who had Medium before,
/// and under Settings → Privacy. The same words stand in the Mac's LetterView.swift and, in short, at the top of README.md.</summary>
public static class Letter
{
    public static string Title => L("Das solltest du über Medium wissen", "What you should know about Medium");
    private const string Project = "https://github.com/cinnamonwastaken/medium";

    /// <summary>Four short parts, two beside each other where there is room.</summary>
    public static StackPanel Page()
    {
        static Control Part(string icon, string title, Control? more, params string[] words)
        {
            var c = Kit.Col(8, Kit.T(title, 18.5, FontWeight.Bold)); foreach (var w in words) c.Children.Add(Kit.T(w, 14.5, FontWeight.Normal, 0.85, true).With(x => x.LineHeight = 21));
            if (more is not null) c.Children.Add(more.Margin(0, 6, 0, 0));
            var g = new Grid { ColumnDefinitions = new("44,*"), Width = 420, Margin = new(0, 0, 28, 26), VerticalAlignment = VerticalAlignment.Top };
            g.Children.Add(new Icon(icon, 27) { VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Left }); Grid.SetColumn(c, 1); g.Children.Add(c);
            return g;
        }
        var people = Kit.Row(10, Kit.Button(L("Die Menschen dahinter", "The People Behind It"), null, Look.Soft, () => MainWindow.Now.Show(new Dialog(null, Thanks(), 640, (L("Fertig", "Done"), null))), 13.5));
        var parts = new WrapPanel
        {
            Children =
            {
                Part("sparkles", L("Mit KI gemacht", "Made with AI"), null,
                    L("Allein hätte ich diesen ganzen Code nicht schreiben können. Das macht Claude, eine KI von Anthropic. Von mir kommen die Ideen, ich teste, was dabei entsteht, und entscheide, was in Medium landet.", "I couldn’t have written all this code on my own. Claude, an AI by Anthropic, writes it. I bring the ideas, test what comes out and decide what ends up in Medium.")),
                Part("person", L("Wenn das nichts für dich ist", "If that’s not for you"), null,
                    L("Über KI denkt jeder anders, und das ist in Ordnung. Wenn du keinen Code von einer KI nutzen möchtest, musst du Medium nicht verwenden. Mir ist nur wichtig, dass du es vorher weißt.", "People see AI differently, and that’s okay. If you don’t want to use AI-written code, you’re welcome not to use Medium. I just want you to know before you start.")),
                Part("hammer", L("Noch immer ein Hobby", "Still a hobby"), null,
                    L("Die meisten Spiele, die ich spielen wollte, liefen nur auf Windows. So fing es an. Medium ist kostenlos und noch eine Beta, und jedes Feedback macht es besser.", "Most games I wanted to play only ran on Windows. That’s how it started. Medium is free and still a beta, and every bit of feedback makes it better.")),
                Part("heart", L("Danke", "Thank you"), people,
                    L("An alle hinter Wine, DXMT, DXVK, FEX und den vielen anderen offenen Projekten, die in Medium stecken.", "To everyone behind Wine, DXMT, DXVK, FEX and the many other open projects inside Medium."))
            }
        };
        var page = Kit.Col(4, parts, Kit.T(L("Vom Entwickler von Medium", "From the developer of Medium"), 13.5, FontWeight.SemiBold, 0.62),
            Kit.T(L("Der Code ist öffentlich auf GitHub. Medium gehört nicht zu Anthropic und wird nicht von Anthropic unterstützt.", "The code is public on GitHub. Medium is not affiliated with or endorsed by Anthropic."), 13, FontWeight.Normal, 0.62, true));
        page.MaxWidth = 900; page.HorizontalAlignment = HorizontalAlignment.Left;
        page.AttachedToVisualTree += (_, _) => { if (!Settings.Now.LetterRead) { Settings.Now.LetterRead = true; Settings.Save(false); } };
        return page;
    }

    /// <summary>The people behind the parts Medium stands on; the same names as in the Mac's SpecialThanks, everything in full in CREDITS.md.</summary>
    public static StackPanel Thanks(bool title = true)
    {
        var thanks = Kit.Col(11);
        foreach (var (what, who) in new[] {
                (L("Windows-Spiele", "Windows games"), L("Wine und seine Autoren, Wine Staging, Ken Thomases, Gcenx", "Wine and its authors, Wine Staging, Ken Thomases, Gcenx")),
                (L("Grafik", "Graphics"), L("Feifan He (DXMT), Philip Rebohle, Joshua Ashton und Robin Kertels (DXVK), Hans-Kristian Arntzen (vkd3d-proton), Erik Faye-Lund und Mike Blumenkrantz (Zink)", "Feifan He (DXMT), Philip Rebohle, Joshua Ashton and Robin Kertels (DXVK), Hans-Kristian Arntzen (vkd3d-proton), Erik Faye-Lund and Mike Blumenkrantz (Zink)")),
                (L("Prozessor", "Processor"), L("Ryan Houdek und alle, die an FEX-Emu mitwirken", "Ryan Houdek and the FEX-Emu contributors")),
                (L("Aussehen und Ton", "Look and sound"), L("Mathieu Triay (Schrift), Phosphor Icons, Jesús Lastra", "Mathieu Triay (typeface), Phosphor Icons, Jesús Lastra")),
                (L("Werkzeuge", "Tools"), L("Martin Storsjö (llvm-mingw), FreeType, Avalonia, SkiaSharp, .NET, QRCoder, Kotlin, Jetpack Compose", "Martin Storsjö (llvm-mingw), FreeType, Avalonia, SkiaSharp, .NET, QRCoder, Kotlin, Jetpack Compose")),
                (L("Forschung", "Research"), L("Daniil Efimenko, notpop, Alexander Theißen, Nefarius, SteamDatabase, SteamRE, Josef Nemec, Vadko", "Daniil Efimenko, notpop, Alexander Theißen, Nefarius, SteamDatabase, SteamRE, Josef Nemec, Vadko")) })
        {
            var row = new Grid { ColumnDefinitions = new("164,*") }; var names = Kit.T(who, 14.5, FontWeight.Normal, 0.92, true); Grid.SetColumn(names, 1);
            var kind = Kit.T(what, 14.5, FontWeight.Normal, 0.62); kind.VerticalAlignment = VerticalAlignment.Top; kind.Margin = new(0, 3, 0, 0); row.Children.Add(kind); row.Children.Add(names); thanks.Children.Add(row);
        }
        return Kit.Col(16, title ? Kit.Title(L("Besonderer Dank", "Special thanks"), 24) : null, Kit.T(L("Medium steht auf der Arbeit von Menschen, die ihre verschenken. Ohne sie gäbe es Medium nicht.", "Medium stands on the work of people who give theirs away. Without them, there would be no Medium."), 15.5, FontWeight.Normal, 0.92, true), thanks,
            Kit.T(L("Und alle, die mit ihnen an diesen Projekten gearbeitet haben.", "And everyone who worked on these projects with them."), 14.5, FontWeight.Normal, 0.62, true),
            Kit.Row(10, Kit.Button(L("Mitwirkende und Lizenzen", "Credits and Licenses"), null, Look.Soft, () => Opener.Open(Project + "/blob/main/CREDITS.md"), 13)));
    }
}

public sealed class LetterDialog(Action? then = null) : Dialog(then is null ? L("Wie Medium entsteht", "How Medium is made") : Letter.Title, Letter.Page(), 964, (then is null ? L("Fertig", "Done") : L("Weiter", "Continue"), null))
{
    public override void Close() { base.Close(); then?.Invoke(); }
}
