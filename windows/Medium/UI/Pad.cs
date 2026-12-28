using System.Runtime.InteropServices;
using Avalonia.Threading;

namespace Medium;

public enum PadButton { A, B, X, Y, Left, Right, Menu, View }

/// <summary>Xbox controllers and everything that acts as one, through Windows' XInput. Only while Medium is in front.</summary>
public sealed partial class Pad
{
    [StructLayout(LayoutKind.Sequential)] private struct State { public uint Packet; public ushort Buttons; public byte LT, RT; public short LX, LY, RX, RY; }
    [LibraryImport("xinput1_4.dll", EntryPoint = "XInputGetState")] private static partial uint Get14(uint player, out State state);
    [LibraryImport("xinput9_1_0.dll", EntryPoint = "XInputGetState")] private static partial uint Get9(uint player, out State state);

    [StructLayout(LayoutKind.Sequential)] private struct Battery { public byte Kind, Level; }
    [LibraryImport("xinput1_4.dll", EntryPoint = "XInputGetBatteryInformation")] private static partial uint GetBattery(uint player, byte what, out Battery battery);
    private readonly DispatcherTimer power = new() { Interval = TimeSpan.FromMinutes(1) };
    private readonly bool[] told = new bool[4];
    /// <summary>Kind 2 and 3 are batteries, 1 is a cable; level 0 is empty, 1 low.</summary>
    public static bool IsLow(int kind, int level) => kind is 2 or 3 && level <= 1;
    /// <summary>Also while a game is in front: that is when it matters. Once for each controller until it has power again.</summary>
    private async void Batteries()
    {
        if (none || older || !Settings.Now.TellBattery) return;
        try
        {
            var low = await Task.Run(() => Enumerable.Range(0, 4).Select(n => GetBattery((uint)n, 0, out var b) == 0 && b.Kind != 0 ? IsLow(b.Kind, b.Level) : (bool?)null).ToArray());
            for (var n = 0; n < 4; n++)
            {
                if (low[n] is false) told[n] = false;
                if (low[n] is not true || told[n]) continue;
                told[n] = true;
                Notice.Send(Text.L("Controller fast leer", "Controller Battery Low"), Text.L("Lade ihn bald auf oder wechsle die Batterien.", "Charge it soon or change its batteries."), () => { });
            }
        }
        catch (Exception e) when (e is DllNotFoundException or EntryPointNotFoundException) { power.Stop(); }
    }

    public bool Connected { get; private set; }
    public event Action<PadButton>? Pressed;
    public event Action<Way>? Moved;
    public event Action<double>? Scrolled;
    public event Action? Changed;

    private readonly DispatcherTimer timer = new(DispatcherPriority.Input);
    private bool older, front = true;
    private uint player;
    private ushort before;
    private Way? held;
    private DateTime next;
    private static readonly (ushort Bit, PadButton Button)[] buttons = [(0x1000, PadButton.A), (0x2000, PadButton.B), (0x4000, PadButton.X), (0x8000, PadButton.Y), (0x0100, PadButton.Left), (0x0200, PadButton.Right), (0x0010, PadButton.Menu), (0x0020, PadButton.View)];

    public void Start()
    {
        none = !OperatingSystem.IsWindows();   // a phone works everywhere
        timer.Tick += (_, _) => Look();
        timer.Interval = TimeSpan.FromSeconds(1); timer.Start();
        if (!none) { power.Tick += (_, _) => Batteries(); power.Start(); }
    }
    /// <summary>While a game is in front its buttons are none of Medium's business.</summary>
    public void Front(bool yes) { front = yes; before = 0xFFFF; held = null; if (yes) timer.Start(); else timer.Stop(); }

    private bool Read(uint n, out State s)
    {
        s = default;
        if (none) return false;
        try { return (older ? Get9(n, out s) : Get14(n, out s)) == 0; }
        catch (Exception e) when (e is DllNotFoundException or EntryPointNotFoundException) { if (older) none = true; older = true; return false; }
    }
    private bool none, searching;

    private readonly bool[] on = new bool[5];
    private DateTime probe;
    private State phone;
    /// <summary>What a phone holds down, after the four of Windows; null: it is no controller any more. Only without the driver, else Windows shows the phone as one of its own.</summary>
    public void Phone(PadState? s)
    {
        if (s is { } p) phone = new() { Buttons = p.Buttons, LT = p.LT, RT = p.RT, LX = p.LX, LY = p.LY, RX = p.RX, RY = p.RY };
        if (on[4] == s is not null && s is null) return;
        on[4] = s is not null;
        if (front) Look();   // at once: a short press must not fall between two looks
    }
    /// <summary>Of several controllers the one in somebody's hands counts.</summary>
    public static int? Choose(bool[] on, bool[] busy, int now)
    {
        if (now >= 0 && now < on.Length && on[now] && busy[now]) return now;
        for (var n = 0; n < on.Length; n++) if (on[n] && busy[n]) return n;
        if (now >= 0 && now < on.Length && on[now]) return now;
        for (var n = 0; n < on.Length; n++) if (on[n]) return n;
        return null;
    }
    private static bool Busy(State s) => s.Buttons != 0 || Math.Abs((int)s.LX) > 12000 || Math.Abs((int)s.LY) > 12000 || Math.Abs((int)s.RY) > 12000;

    private void Look()
    {
        if (!front) return;
        Probe();
        var states = new State[5]; var busy = new bool[5];
        states[4] = phone; busy[4] = on[4] && Busy(phone);
        for (uint n = 0; n < 4; n++) if (on[n]) { on[n] = Read(n, out states[n]); busy[n] = on[n] && Busy(states[n]); }
        var hit = Choose(on, busy, (int)player); var found = hit is not null;
        var pace = found ? TimeSpan.FromMilliseconds(16) : TimeSpan.FromSeconds(1);
        if (timer.Interval != pace) timer.Interval = pace;
        if (hit is { } h && h != (int)player) { player = (uint)h; if (before != 0xFFFF) before = 0; held = null; }
        if (found != Connected)
        {
            Connected = found; before = 0xFFFF;   // a button held while plugging in is no press
            Changed?.Invoke();
        }
        if (found) { var s = states[player]; Take(s.Buttons, s.LX, s.LY, s.RY, DateTime.UtcNow); }
    }
    /// <summary>Asking for a controller that is not there is slow in Windows: beside the window's thread, every few seconds.</summary>
    private async void Probe()
    {
        if (searching || none || DateTime.UtcNow < probe) return;
        searching = true;
        var absent = Enumerable.Range(0, 4).Where(n => !on[n]).ToList();
        try { foreach (var n in await Task.Run(() => absent.Where(n => Read((uint)n, out _)).ToList())) on[n] = true; }
        finally { probe = DateTime.UtcNow.AddSeconds(3); searching = false; }
    }

    private Way? stick, let;
    private DateTime letAt;
    /// <summary>Where the stick points. It has to come back further than it went to count again, a slanted push keeps its
    /// direction, and springing back past the middle is no push the other way.</summary>
    private Way? Stick(int x, int y, DateTime time)
    {
        int across = Math.Abs(x), along = Math.Abs(y);
        if (Math.Max(across, along) <= (stick is null ? 16000 : 10000))
        {
            if (stick is not null) { let = stick; letAt = time; }
            return stick = null;
        }
        var sideways = stick switch { Way.Left or Way.Right => along <= across * 1.3, Way.Up or Way.Down => across > along * 1.3, _ => across > along };
        var way = sideways ? x > 0 ? Way.Right : Way.Left : y > 0 ? Way.Up : Way.Down;
        if (Against(stick, way)) { let = stick; letAt = time; return stick = null; }
        if (stick is null && time - letAt < TimeSpan.FromMilliseconds(80) && Against(let, way)) return null;
        return stick = way;
    }
    private static bool Against(Way? a, Way b) => (a, b) is (Way.Left, Way.Right) or (Way.Right, Way.Left) or (Way.Up, Way.Down) or (Way.Down, Way.Up);
    /// <summary>One look at the controller; also what the tests feed.</summary>
    public void Take(ushort now, short x, short y, short scroll, DateTime time)
    {
        var was = before; before = now;   // first: a page that fails must not see the same press again and again
        foreach (var (bit, b) in buttons) if ((now & bit) != 0 && (was & bit) == 0) Pressed?.Invoke(b);
        Way? way = (now & 1) != 0 ? Way.Up : (now & 2) != 0 ? Way.Down : (now & 4) != 0 ? Way.Left : (now & 8) != 0 ? Way.Right : null;
        var pushed = Stick(x, y, time);
        way ??= pushed;
        if (way is null) held = null;
        else if (way != held) { held = way; next = time.AddMilliseconds(380); Moved?.Invoke(way.Value); }
        else if (time >= next) { next = time.AddMilliseconds(105); Moved?.Invoke(way.Value); }
        if (Math.Abs((int)scroll) > 9000) Scrolled?.Invoke(-scroll / 32768.0);
    }
}
