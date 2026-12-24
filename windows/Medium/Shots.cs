#if DEBUG
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Input;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using Avalonia.VisualTree;

namespace Medium;

/// <summary>
/// Pictures of every page for checking, in debug builds only: `Medium --shots script.txt folder`. The window stays off
/// the screen. One command per line: size 1240 800 · place shop · game steam:620 · key Right 3 · press Settings ·
/// scroll 600 · wait 1500 · shot name.
/// </summary>
public static class Shots
{
    public static bool Wanted(string[] args) => args is ["--shots", _, _];
    public static int Run(string[] args)
    {
        Settings.Now.Minimize = false;
        var life = new ClassicDesktopStyleApplicationLifetime { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        Program.Build().SetupWithLifetime(life);
        life.Startup += (_, _) => Dispatcher.UIThread.Post(async () =>
        {
            try { await Play(System.IO.File.ReadAllLines(args[1]), args[2]); }
            catch (Exception e) { Console.Error.WriteLine(e); }
            life.Shutdown();
        });
        return life.Start([]);
    }

    private static async Task Play(string[] lines, string folder)
    {
        Directory.CreateDirectory(folder);
        var w = MainWindow.Now;
        w.SystemDecorations = SystemDecorations.None; w.ShowActivated = false; w.WindowStartupLocation = WindowStartupLocation.Manual; w.Position = new(-9000, 100);
        if (!w.IsVisible) w.Show();
        w.Position = new(-9000, 100);
        foreach (var line in lines.Select(l => l.Trim()).Where(l => l != "" && l[0] != '#'))
        {
            Console.Error.WriteLine($"{DateTime.Now:mm:ss.f} {line}");
            var p = line.Split(' ', 2); var rest = p.Length > 1 ? p[1] : "";
            switch (p[0])
            {
                case "size": { var s = rest.Split(' '); w.MinWidth = w.MinHeight = 100; w.Width = double.Parse(s[0]); w.Height = double.Parse(s[1]); break; }
                case "ready": w.SkipOpening(); await Library.Now.Refresh(true); break;
                case "place": w.Place(rest); break;
                case "game": w.Open(Library.Now[rest] ?? new Game { Id = rest, Name = "?", SteamId = int.Parse(rest.Split(':')[1]), Store = Store.Steam, Owned = false }); break;
                case "settings": w.Go(new SettingsPage(rest)); break;
                case "search": w.Go(new SearchPage()); w.UpdateLayout(); w.Page!.GetVisualDescendants().OfType<TextBox>().First().Text = rest; break;
                case "back": w.GoBack(); break;
                case "welcome": w.Show(new Welcome()); break;
                case "signin": w.Show(new SteamSignIn()); break;
                case "launch": ((Panel)w.Page!.GetVisualParent()!.GetVisualParent()!).Children.Add(new LaunchView(w.Page!.Subject!, _ => { })); break;
                case "big": w.SetBigPicture(true); w.WindowState = WindowState.Normal; break;
                case "scroll": w.Page!.GetVisualDescendants().OfType<Scroller>().First(s => !s.Sideways).Jump(double.Parse(rest)); break;
                case "key": { var s = rest.Split(' '); for (var n = s.Length > 1 ? int.Parse(s[1]) : 1; n > 0; n--) { w.Keys(w, new KeyEventArgs { Key = Enum.Parse<Key>(s[0]) }); await Task.Delay(60); } break; }
                case "press":
                {
                    var all = w.GetVisualDescendants().OfType<Tap>().Where(t => t.IsEffectivelyVisible).ToList();
                    var t = all.FirstOrDefault(t => Avalonia.Automation.AutomationProperties.GetName(t) == rest || t.GetVisualDescendants().OfType<TextBlock>().Any(b => b.Text == rest));
                    if (t is null) Console.Error.WriteLine($"nothing to press: {rest}"); else t.Press?.Invoke();
                    break;
                }
                // Checks of what only Windows has: its protected storage, the registry and starting programs.
                case "secret": Secrets.Write("check", "äß✓ secret"); Console.WriteLine($"secret: {Secrets.Read("check") == "äß✓ secret"}, readable in the file: {Directory.GetFiles(Paths.Home, "*check*").Any(f => System.Text.Encoding.UTF8.GetString(System.IO.File.ReadAllBytes(f)).Contains("secret"))}"); Secrets.Write("check", null); break;
                case "games": foreach (var g in Library.Now.Games) Console.WriteLine($"{g.Store} {g.Id} installed {g.Installed} {g.Minutes} min {g.Exe}"); break;
                case "play": Launcher.Now.Changed += () => Console.WriteLine($"{DateTime.Now:HH:mm:ss} running {Launcher.Now.Running?.Id ?? "nothing"} starting {Launcher.Now.Starting}"); w.Play(Library.Now[rest]!); break;
                case "flow": { Visual? v = w.Home.Flow; while (v is not null and not MainWindow) { Console.WriteLine($"{v.GetType().Name} {v.Bounds} visible {v.IsVisible} opacity {v.Opacity}"); v = v.GetVisualParent(); } Console.WriteLine($"{w.Home.Flow.Games.Count} games, {w.Home.Flow.CoverHeight} high"); break; }
                case "wait": await Task.Delay(int.Parse(rest)); break;
                case "set": { var s = rest.Split(' '); var f = typeof(Settings).GetProperty(s[0])!; f.SetValue(Settings.Now, f.PropertyType.IsEnum ? Enum.Parse(f.PropertyType, s[1]) : Convert.ChangeType(s[1], f.PropertyType, System.Globalization.CultureInfo.InvariantCulture)); if (s[0] == "Language") { Text.Use(s[1]); SteamShop.Forget(); Offers.Forget(); } Settings.Save(); break; }
                case "shot":
                {
                    w.UpdateLayout();
                    using var b = new RenderTargetBitmap(new PixelSize((int)w.Bounds.Width, (int)w.Bounds.Height));
                    b.Render(w); b.Save(Path.Combine(folder, rest + ".png"));
                    break;
                }
                default: Console.Error.WriteLine($"unknown: {line}"); break;
            }
        }
    }
}
#endif
