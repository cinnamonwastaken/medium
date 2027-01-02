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
    /// <summary>When the covers were drawn, and for how long: written on the drawing thread, read by `bench`.</summary>
    private static readonly System.Collections.Concurrent.ConcurrentQueue<(long At, long Took)> frames = new();
    public static void Frame(long start) => frames.Enqueue((start, System.Diagnostics.Stopwatch.GetTimestamp() - start));
    private static async Task Bench(string name, Func<Task> act)
    {
        frames.Clear();
        var cpu = Environment.CpuUsage.TotalTime;
        var watch = System.Diagnostics.Stopwatch.StartNew();
        await act();
        var seconds = watch.Elapsed.TotalSeconds; var used = (Environment.CpuUsage.TotalTime - cpu).TotalSeconds;
        var all = frames.ToArray();
        double Ms(long t) => t * 1000.0 / System.Diagnostics.Stopwatch.Frequency;
        var gaps = all.Zip(all.Skip(1), (a, b) => Ms(b.At - a.At)).Order().ToArray();
        if (gaps.Length < 2) { Console.WriteLine(FormattableString.Invariant($"{name}: {all.Length} frames in {seconds:0.0} s, cpu {used / seconds:P0}")); return; }
        double At(double p) => gaps[(int)((gaps.Length - 1) * p)];
        Console.WriteLine(FormattableString.Invariant($"{name}: {all.Length / seconds:0.0} fps, gap median {At(0.5):0.0} p95 {At(0.95):0.0} p99 {At(0.99):0.0} worst {gaps[^1]:0.0} ms, over 20 ms {gaps.Count(g => g > 20)} of {gaps.Length}, draw median {Ms(all.Select(f => f.Took).Order().ElementAt(all.Length / 2)):0.00} ms, cpu {used / seconds:P0}"));
    }

    private static readonly List<double> beats = [];
    private static readonly System.Diagnostics.Stopwatch since = new();
    public static void Beat() => beats.Add(since.Elapsed.TotalMilliseconds);
    /// <summary>One change of pages: how long until its first picture, and the longest pauses between those after it.</summary>
    private static async Task Swap(string name, Action act)
    {
        await Task.Delay(700); var (made, spent, swept) = (System.Runtime.JitInfo.GetCompiledMethodCount(), System.Runtime.JitInfo.GetCompilationTime(), GC.CollectionCount(0)); beats.Clear(); since.Restart(); act(); var built = since.Elapsed.TotalMilliseconds;
        await Task.Delay(750);
        var gaps = beats.Zip(beats.Skip(1), (a, b) => b - a).ToArray();
        Console.WriteLine(FormattableString.Invariant($"{name}: page built in {built:0} ms, {beats.Count} beats, first at {beats.FirstOrDefault():0} ms, longest {string.Join(" ", gaps.OrderDescending().Take(4).Select(g => g.ToString("0")))} ms (the first at beat {Array.IndexOf(gaps, gaps.DefaultIfEmpty().Max()) + 1}); compiled {System.Runtime.JitInfo.GetCompiledMethodCount() - made} methods in {(System.Runtime.JitInfo.GetCompilationTime() - spent).TotalMilliseconds:0} ms, swept {GC.CollectionCount(0) - swept}; start {string.Join(" ", gaps.Take(9).Select(g => g.ToString("0")))}"));
    }

    /// <summary>What Steam's account answers in a picture: `answers folder` reads QueryFiles.json and so on from there.</summary>
    public static Func<string, System.Text.Json.Nodes.JsonNode?>? Answer { get; private set; }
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
                case "size": { var s = rest.Split(' '); w.WindowState = WindowState.Normal; w.MinWidth = w.MinHeight = 100; w.Width = double.Parse(s[0]); w.Height = double.Parse(s[1]); break; }
                case "ready": w.SkipOpening(); await Library.Now.Refresh(true); break;
                case "place": w.Place(rest); break;
                case "game": w.Open(Library.Now[rest] ?? new Game { Id = rest, Name = "?", SteamId = int.Parse(rest.Split(':')[1]), Store = Store.Steam, Owned = false }); break;
                case "settings": w.Go(new SettingsPage(rest)); break;
                case "search": w.Go(new SearchPage()); w.UpdateLayout(); w.Page!.GetVisualDescendants().OfType<TextBox>().First().Text = rest; break;
                case "back": w.GoBack(); break;
                case "welcome": w.Introduce(); if (rest != "") w.GetVisualDescendants().OfType<Introduction>().First().At(rest); break;
                case "tonight": w.Show(new Tonight()); break;
                // The word's ways in and what follows it: hold, opening Turn, burst turn 9 90, endopening, burst leave 6 60.
                case "opening": w.ShowOpening(Enum.Parse<OpeningStyle>(rest)).Word.Come(); break;
                case "endopening": Settings.Now.Introduced = rest != "first"; w.EndOpening(); break;
                case "lives": w.Home.Lives(); break;
                case "guard": await Guarded(w); break;
                // Does a click in the middle of a control reach it? What lies above it would take it.
                case "hit":
                {
                    var t = w.GetVisualDescendants().OfType<Control>().Where(t => t.IsEffectivelyVisible).FirstOrDefault(t => Avalonia.Automation.AutomationProperties.GetName(t) == rest || t is Tap && t.GetVisualDescendants().OfType<TextBlock>().Any(b => b.Text == rest));
                    var top = t?.TranslatePoint(new(t.Bounds.Width / 2, t.Bounds.Height / 2), w) is { } at ? w.InputHitTest(at) as Visual : null;
                    if (top is not null && t is not null && top != t && !t.IsVisualAncestorOf(top)) for (Visual? v = t; v is not null; v = v.GetVisualParent()) Console.WriteLine($"   {v.GetType().Name} {v.Bounds} hit {(v as InputElement)?.IsHitTestVisible} {(v as InputElement)?.IsEffectivelyEnabled}");
                    Console.WriteLine($"hit {rest}: {(t is null ? "NOT THERE" : top is not null && (top == t || t.IsVisualAncestorOf(top)) ? "ok" : $"WRONG, {top?.GetType().Name} takes it")}");
                    break;
                }
                // Pictures of one movement, all on one sheet: hold, then what starts it, then burst name 9 60 (every 60 ms).
                case "hold": Clock.Held = 0; break;
                case "burst":
                {
                    var s = rest.Split(' '); var many = int.Parse(s[1]);
                    const int across = 3, wide = 640; var high = (int)(wide * w.Bounds.Height / w.Bounds.Width);
                    using var sheet = new RenderTargetBitmap(new PixelSize(wide * across, high * ((many + across - 1) / across)));
                    using (var all = sheet.CreateDrawingContext())
                        for (var n = 0; n < many; n++)
                        {
                            Clock.Held = n == 0 ? 0.001 : int.Parse(s[2]) / 1000.0;
                            for (var wait = 0; wait < 60 && Clock.Held > 0; wait++) await Task.Delay(16);
                            await Task.Delay(40);
                            using var b = new RenderTargetBitmap(new PixelSize((int)w.Bounds.Width, (int)w.Bounds.Height)); b.Render(w);
                            all.DrawImage(b, new Rect(b.Size), new Rect(n % across * wide, n / across * high, wide, high));
                        }
                    sheet.Save(Path.Combine(folder, s[0] + ".png")); Clock.Held = null;
                    break;
                }
                // Every change of pages with its frames.
                case "turns":
                    foreach (var name in new[] { "library", "home", "shop", "wishes", "library", "home", "shop", "home" }) await Swap("to " + name, () => w.Place(name));
                    await Swap("to settings", () => w.Go(new SettingsPage())); await Swap("back", () => w.GoBack());
                    await Swap("to a game", () => w.Open(w.Home.Flow.Current!)); await Swap("back home", () => w.GoBack());
                    await Swap("to it again", () => w.Open(w.Home.Flow.Current!)); await Swap("back home", () => w.GoBack());
                    break;
                case "denied": w.Denied(w.Page!.Subject!, Launcher.DeniedWords); break;
                case "signin": w.Show(new SteamSignIn()); break;
                // The pairing code as text, so that a phone without a camera can take it; and what a phone changes.
                case "pair": PhoneLink.Now.Start(); w.Show(new PhonePairing()); System.IO.File.WriteAllText(rest, PhoneLink.Now.Offer); break;
                case "send": w.Show(new SendDialog(Parcel.Read(rest, out _)!)); break;
                case "parcel": w.Show(new ParcelDialog(Parcel.Read(rest, out _)!)); break;
                case "open": w.Show(new OpenDialog()); break;
                case "friends":
                {
                    var now = DateTimeOffset.Now.ToUnixTimeSeconds(); string[] names = ["Mia", "Jonas", "Ayumi", "Ben", "Clara", "Dario", "Elif", "Finn", "Greta", "Henrik von der Langen Straße", "Ida", "Jack"];
                    FriendsPage.Pretend([.. names.Select((n, i) => new SteamAccount.Friend($"{i + 1}", n, i < 3 ? 0 : i < 5 ? 1 : i < 6 ? 2 : 3, null, i < 3 ? new[] { "Hades", "Stardew Valley", "Portal 2" }[i] : null, i < 3 ? new[] { 1145360, 413150, 620 }[i] : null, now - i * i * 9000))]);
                    FriendDialog.Pretend("1", new(42, [.. Library.Now.Games.Where(g => g.SteamId is not null).Take(12).Select((g, i) => new SteamAccount.Played(g.SteamId!.Value, g.Name, 9000 - i * 700, i < 5 ? 600 - i * 90 : 0))]));
                    foreach (var g in Library.Now.Games.Where(g => g.SteamId is not null).Take(1)) if (await SteamShop.Achievements(g.SteamId!.Value) is { } them) FriendDialog.Pretend("1", g.SteamId!.Value, them);
                    w.Place("friends"); break;
                }
                case "friend": w.Show(new FriendDialog(new(rest, "Mia", 0, null, "Hades", 1145360, 0))); break;
                case "arrive": w.Arrive(rest); break;
                case "setup":   // the installer's window: setup <state> <old version or -> <name>
                {
                    var s = rest.Split(' ');
                    var x = new SetupWindow(s[1] == "-" ? null : s[1]) { ShowActivated = false, WindowStartupLocation = WindowStartupLocation.Manual, Position = new(-9000, 100) };
                    x.Show(); x.Turn(Enum.Parse<SetupWindow.State>(s[0]), 0.62); await Task.Delay(900); Console.WriteLine($"window {x.Bounds} {x.Width} {x.ClientSize}"); if (x.Bounds.Width < 1) { x.Measure(new(x.Width, x.Height)); x.Arrange(new(0, 0, x.Width, x.Height)); } x.UpdateLayout();
                    using (var b = new RenderTargetBitmap(new PixelSize((int)x.Width * 2, (int)x.Height * 2), new Vector(192, 192))) { b.Render(x); b.Save(Path.Combine(folder, s[2] + ".png")); }
                    x.Close(); Clock.Window = w; break;
                }
                case "install": w.Show(new InstallOffer()); break;
                case "problem": w.Show(new ProblemDialog(rest == "medium" ? null : w.Page?.Subject)); break;
                case "trouble": w.Show(new TroubleOffer(new Draft("A game ended right away", w.Page?.Subject, new() { ["kind"] = "problem", ["app"] = w.Page?.Subject?.Name ?? "", ["store"] = "Steam", ["code"] = "0xC0000005", ["gpu"] = "NVIDIA GeForce RTX 3060 Ti", ["driver"] = "32.0.15.7283", ["cpu"] = "AMD Ryzen 5 5600X" }, [], []).Full())); break;
                case "letter": w.Show(new LetterDialog(rest == "first" ? NewsDialog.Come : null)); break;
                case "people": w.Show(new Dialog(null, Letter.Thanks(), 640, ("Done", null))); break;
                case "news": Settings.Now.LetterRead = true; Settings.Now.SeenNews = rest; NewsDialog.Come(); break;
                case "answers": Settings.Now.SteamId ??= "1"; if (Settings.Now.SteamId == "") Settings.Now.SteamId = "1"; Answer = m => System.IO.File.Exists($"{rest}/{m.Split('/')[^1]}.json") ? Json.Parse(System.IO.File.ReadAllBytes($"{rest}/{m.Split('/')[^1]}.json")) : null; break;
                case "workshop": w.Show(new WorkshopDialog(w.Page!.Subject!, rest == "" ? null : Workshop.Parse(Answer!("QueryFiles")).Items[int.Parse(rest)])); break;
                case "engine": Console.WriteLine($"engine: {ShopWeb.Available}"); System.IO.File.WriteAllText(rest, ShopWeb.Available.ToString()); break;
                case "down": foreach (var v in w.GetVisualDescendants().OfType<Scroller>().Where(x => x.InCard)) v.Offset = v.Offset.WithY(double.Parse(rest)); break;
                case "buy": w.Show(new ShopWindow(w.Page!.Subject!, rest)); break;
                case "almost": w.Go(new AlmostPage()); break;
                case "recap":   // recap steam:620 [new]: the card after a round, with made-up achievements if asked for
                {
                    var s = rest.Split(' '); var at = DateTime.Now;
                    List<Achievement> got = s.Length > 1 ? [.. new[] { "Lunacy", "Still Alive", "Pit Boss", "Party of Three", "Schrödinger’s Catch" }.Select(n => new Achievement(n, "A made-up description of how it was earned.", null, 20, true, at))] : [];
                    w.Show(new RecapCard(Library.Now[s[0]]!, new Recap(s[0], at.AddMinutes(-83), at, TimeSpan.FromMinutes(83)) { Achievements = got })); break;
                }
                case "stagemenu": StageChoice.Show(w.Page!.Subject!); break;
                case "menu": GameMenu.Show(w.Page!.Subject!); break;
                case "reports": w.Show(new ReportQuestion()); break;
                case "face": w.Show(new Designer(Library.Now[rest]!, side: Designer.Side.Front)); break;
                case "notice": Console.WriteLine($"notice: {Notice.Tell([.. (await SteamShop.Items([.. rest.Split(' ').Select(int.Parse)]) ?? [])])}"); break;
                case "wear": (w.Front as Designer)?.Wear(rest); break;
                case "gift": w.Show(new Designer(Library.Now[rest]!, true)); break;
                case "launch": w.ShowLaunch(w.Page!.Subject!); break;
                case "big": w.KeepWindow = true; w.SetBigPicture(true); w.WindowState = WindowState.Normal; break;
                case "scroll": w.Page!.GetVisualDescendants().OfType<Scroller>().First(s => !s.Sideways).Jump(double.Parse(rest)); break;
                // drag x y x y: with a mouse made here, on whatever lies there.
                case "hover":   // the mouse goes there, as a real one: x y, and how long to wait
                {
                    var n = rest.Split(' ').Select(double.Parse).ToArray(); Point a = new(n[0], n[1]); if (w.InputHitTest(a) is not InputElement t) { Console.WriteLine($"hover {rest}: nothing there"); break; }
                    KeyCursor.Mouse(); t.RaiseEvent(new PointerEventArgs(InputElement.PointerMovedEvent, t, new Pointer(79, PointerType.Mouse, true), w, a, 9000, new(RawInputModifiers.None, PointerUpdateKind.Other), KeyModifiers.None));
                    await Task.Delay(n.Length > 2 ? (int)n[2] : 1000); Console.WriteLine($"hover {rest}: arrows {w.Home.ArrowsShown}"); break;
                }
                case "drag":
                {
                    var n = rest.Split(' ').Select(double.Parse).ToArray(); var mouse = new Pointer(79, PointerType.Mouse, true); Point a = new(n[0], n[1]), b = new(n[2], n[3]); ulong at = 9000;
                    if (w.InputHitTest(a) is not InputElement t) break;
                    KeyCursor.Mouse();
                    t.RaiseEvent(new PointerPressedEventArgs(t, mouse, w, a, at, new(RawInputModifiers.LeftMouseButton, PointerUpdateKind.LeftButtonPressed), KeyModifiers.None, 1)); t = mouse.Captured as InputElement ?? t;
                    for (var i = 1; i <= 8 && a != b; i++) { t.RaiseEvent(new PointerEventArgs(InputElement.PointerMovedEvent, t, mouse, w, a + (b - a) * (i / 8.0), at += 16, new(RawInputModifiers.LeftMouseButton, PointerUpdateKind.Other), KeyModifiers.None)); await Task.Delay(16); }
                    t.RaiseEvent(new PointerReleasedEventArgs(t, mouse, w, b, at + 20, new(RawInputModifiers.None, PointerUpdateKind.LeftButtonReleased), KeyModifiers.None, MouseButton.Left)); break;
                }
                case "sticker": Console.WriteLine($"sticker: {StickerBook.Add(rest)}"); break;
                case "type": { var box = (w.Front as Visual ?? w.Page!).GetVisualDescendants().OfType<TextBox>().First(); box.Focus(); box.Text = rest; break; }
                case "stickers": Console.WriteLine($"stickers: {string.Join(" | ", Settings.Now.Stickers.Select(p => p.Key + " " + p.Value))}"); break;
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
                case "own": Console.WriteLine($"own: {Library.Now.Add(rest).Id}"); break;
                case "playown": Launcher.Now.Changed += () => Console.WriteLine($"{DateTime.Now:HH:mm:ss} running {Launcher.Now.Running?.Id ?? "nothing"} starting {Launcher.Now.Starting}"); w.Play(Library.Now.Games.First(g => g.Store == Store.Own)); break;
                case "play": Launcher.Now.Changed += () => Console.WriteLine($"{DateTime.Now:HH:mm:ss} running {Launcher.Now.Running?.Id ?? "nothing"} starting {Launcher.Now.Starting}"); w.Play(Library.Now[rest]!); break;
                case "flow": { Visual? v = w.Home.Flow; while (v is not null and not MainWindow) { Console.WriteLine($"{v.GetType().Name} {v.Bounds} visible {v.IsVisible} opacity {v.Opacity}"); v = v.GetVisualParent(); } Console.WriteLine($"{w.Home.Flow.Games.Count} games, {w.Home.Flow.CoverHeight} high"); break; }
                // Frame times of the covers in a real window: onscreen, wait 6000, bench.
                case "onscreen": w.SystemDecorations = SystemDecorations.Full; w.Position = new(0, 0); w.WindowState = WindowState.Maximized; w.Activate(); break;
                case "bench":
                {
                    var flow = w.Home.Flow;
                    Console.WriteLine($"window {w.ClientSize}, scaling {w.RenderScaling}, {flow.Games.Count} games, active {w.IsActive}");
                    async Task Steps(int by, int times, int pause) { for (var n = 0; n < times; n++) { flow.Step(by); await Task.Delay(pause); } }
                    await Bench("first look", async () => { await Steps(1, 12, 110); await Steps(-1, 12, 110); });
                    await Bench("fast", async () => { await Steps(1, 12, 110); await Steps(-1, 12, 110); });
                    await Bench("one by one", async () => { await Steps(1, 4, 800); await Steps(-1, 4, 800); });
                    await Task.Delay(1800);
                    await Bench("resting", () => Task.Delay(3000));
                    break;
                }
                // Drags the covers with a made-up mouse and lets go over the left ones: that must never lead back.
                case "swipe":
                {
                    var flow = w.Home.Flow; var mouse = new Pointer(77, PointerType.Mouse, true);
                    PointerPointProperties Held(bool down) => new(down ? RawInputModifiers.LeftMouseButton : RawInputModifiers.None, down ? PointerUpdateKind.LeftButtonPressed : PointerUpdateKind.LeftButtonReleased);
                    Point P(double x) => flow.TranslatePoint(new(x, flow.Top + flow.CoverHeight / 2), w)!.Value;
                    int Where() => flow.Games.ToList().IndexOf(flow.Current!);
                    var before = Where(); var page = w.Page; double from = w.ClientSize.Width * 0.62, to = w.ClientSize.Width * 0.2; ulong at = 1000;
                    flow.RaiseEvent(new PointerPressedEventArgs(flow, mouse, w, P(from), at, Held(true), KeyModifiers.None));
                    for (var n = 1; n <= 20; n++) { at += 13; flow.RaiseEvent(new PointerEventArgs(InputElement.PointerMovedEvent, flow, mouse, w, P(from + (to - from) * n / 20), at, Held(true), KeyModifiers.None)); await Task.Delay(13); }
                    var held = Where();
                    flow.RaiseEvent(new PointerReleasedEventArgs(flow, mouse, w, P(to), at + 5, Held(false), KeyModifiers.None, MouseButton.Left));
                    Console.WriteLine($"swipe: from {before}, under the hand {held}, after letting go {Where()}, same page {w.Page == page}: {(Where() >= held && held > before && w.Page == page ? "ok" : "WRONG")}");
                    await Task.Delay(900);
                    before = Where();
                    flow.RaiseEvent(new PointerWheelEventArgs(flow, mouse, w, P(from), at += 2000, Held(false), KeyModifiers.None, new Vector(0, 1)));
                    Console.WriteLine($"wheel: {before} to {Where()}: {(Where() == before - 1 ? "ok" : "WRONG")}");
                    break;
                }
                case "minimize": w.WindowState = WindowState.Minimized; break;
                case "front": w.ComeForward(); break;
                case "picture": w.SetBigPicture(rest == "on"); break;
                case "state": Console.WriteLine($"{rest}: {w.WindowState}"); break;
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

    /// <summary>The introduction with made-up clicks and keys, sent the way Windows sends them: nothing may turn a page by accident.</summary>
    private static async Task Guarded(MainWindow w)
    {
        var mouse = new Pointer(78, PointerType.Mouse, true); ulong at = 5000;
        Introduction Intro() => w.GetVisualDescendants().OfType<Introduction>().Last();
        bool Open() => w.GetVisualDescendants().OfType<Introduction>().Any(i => i.IsHitTestVisible);
        void Click(Point p, int clicks)
        {
            if (w.InputHitTest(p) is not InputElement t) return;
            t.RaiseEvent(new PointerPressedEventArgs(t, mouse, w, p, at += 60, new(RawInputModifiers.LeftMouseButton, PointerUpdateKind.LeftButtonPressed), KeyModifiers.None, clicks));
            t.RaiseEvent(new PointerReleasedEventArgs(t, mouse, w, p, at += 60, new(RawInputModifiers.None, PointerUpdateKind.LeftButtonReleased), KeyModifiers.None, MouseButton.Left));
        }
        Point Where(string text)
        {
            var t = w.Front!.GetVisualDescendants().OfType<Tap>().Last(t => t.IsEffectivelyVisible && t.IsEffectivelyEnabled && t.GetVisualDescendants().OfType<TextBlock>().Any(b => b.Text == text));
            return t.TranslatePoint(new(t.Bounds.Width / 2, t.Bounds.Height / 2), w)!.Value;
        }
        InputElement Focus() => w.FocusManager?.GetFocusedElement() as InputElement ?? w;
        void Down(Key k) { var t = Focus(); t.RaiseEvent(new KeyEventArgs { RoutedEvent = InputElement.KeyDownEvent, Key = k, Source = t }); }
        void Up(Key k) { var t = Focus(); t.RaiseEvent(new KeyEventArgs { RoutedEvent = InputElement.KeyUpEvent, Key = k, Source = t }); }
        void Say(string what, bool good) => Console.WriteLine($"guard, {what}: {(good ? "ok" : "WRONG")}, page {Intro().Page}");
        async Task Fresh() { w.SkipOpening(); w.Introduce(); await Task.Delay(1100); }
        async Task Hold(Key k) { for (var n = 0; n < 60; n++) { Down(k); await Task.Delay(33); } Up(k); }
        async Task Press(Key k) { Down(k); Up(k); await Task.Delay(300); }
        string next = Text.L("Weiter", "Continue"), not = Text.L("Jetzt nicht", "Not Now");
        Settings.Now.Taste = new();

        // The two answers about reports: kept at once, and the page goes on. Looked dead once, in the introduction seen again.
        foreach (var all in new[] { true, false, true, false })
        {
            await Fresh(); Intro().At("Reports"); await Task.Delay(700); var here = Intro().Page;
            var b = Where(all ? Text.L("Alles erlauben", "Allow All") : Text.L("Nicht erlauben", "Don’t Allow")); Click(b, 1);
            var kept = Settings.Now.ReportsAnswered && Settings.Now.ReportMore == all && Settings.Now is var o && (o.CrashReports == true) == all && o.ReportProblems == all && o.ReportSpeed == all && o.ReportNames == all && o.ReportNumbered == all;
            await Task.Delay(1000); Say($"{(all ? "Allow All" : "Don't Allow")} is kept and goes on", kept && Intro().Page == here + 1);
        }

        await Fresh(); var p = Where(next); Click(p, 1); Click(p, 2); await Task.Delay(700); Say("a double click turns one page", Intro().Page == 1);
        Click(Where(not), 1); await Task.Delay(300); Click(p, 1); await Task.Delay(500); Say("a second click too soon does nothing", Intro().Page == 2);
        await Task.Delay(500); Click(p, 2); await Task.Delay(300); Say("a click that began elsewhere does nothing", Intro().Page == 2);
        Click(Where(not), 1); await Task.Delay(900); var one = Where(Text.L("Mit Freunden", "With friends")); Click(one, 1); Click(one, 2); await Task.Delay(480); Click(one, 2); await Task.Delay(900); Say("a double click on an answer turns one page", Intro().Page == 4);

        await Fresh(); w.GetVisualDescendants().OfType<TextBox>().Last().Focus(); await Hold(Key.Enter); Say("Enter held for two seconds in the name turns one page", Intro().Page == 1);
        await Task.Delay(700); await Hold(Key.Enter); Say("and one more from a question", Intro().Page == 2);

        await Fresh(); Click(new(w.Bounds.Width - 30, w.Bounds.Height / 2), 1); Click(new(30, w.Bounds.Height - 40), 1); await Task.Delay(300); Say("clicks beside do nothing", Open() && w.Front is Introduction && Intro().Page == 0);
        await Press(Key.Escape); Say("Esc asks", Open() && w.Front is SkipQuestion);
        await Press(Key.Enter); Say("Enter keeps going", Open() && w.Front is Introduction && Intro().Page == 0);
        await Hold(Key.Escape); Say("Esc held asks once", Open() && w.Front is SkipQuestion);
        await Press(Key.Escape); Say("Esc again keeps going", Open() && w.Front is Introduction);
        p = Where(Text.L("Alles überspringen", "Skip Everything")); Click(p, 1); Click(p, 2); await Task.Delay(300); Say("a double click on skipping everything still asks", Open() && w.Front is SkipQuestion);
        Click(new(20, w.Bounds.Height / 2), 1); await Task.Delay(300); Say("a click beside the question keeps going", Open() && w.Front is Introduction);
        var t0 = DateTime.UtcNow; w.Pad.Take(0, 0, 0, 0, t0); w.Pad.Take(0x2000, 0, 0, 0, t0); w.Pad.Take(0, 0, 0, 0, t0); await Task.Delay(300); Say("a controller's B asks", Open() && w.Front is SkipQuestion);
        for (var n = 0; n < 30; n++) { w.Pad.Take(0x1000, 0, 0, 0, t0); await Task.Delay(33); }
        w.Pad.Take(0, 0, 0, 0, t0); Say("A held only keeps going", Open() && w.Front is Introduction && Intro().Page == 0);
        await Press(Key.Escape); Click(Where(Text.L("Überspringen", "Skip")), 1); await Task.Delay(400); Console.WriteLine($"guard, Skip ends it: {(!Open() && Settings.Now.Introduced ? "ok" : "WRONG")}");
    }
}
#endif
