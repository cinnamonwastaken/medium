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
        if (!OperatingSystem.IsWindows()) return;
        timer.Tick += (_, _) => Look();
        timer.Interval = TimeSpan.FromSeconds(1); timer.Start();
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

    private async void Look()
    {
        if (!front || searching) return;
        State s = default;
        var found = Connected && Read(player, out s);
        if (!found)
        {
            // Asking for a controller that is not there is slow in Windows: not on the window's thread.
            searching = true;
            var hit = await Task.Run(() => { for (uint n = 0; n < 4; n++) if (Read(n, out var x)) return ((uint, State)?)(n, x); return null; });
            searching = false;
            if (!front) return;
            if (hit is { } h) { (player, s) = h; found = true; }
        }
        var pace = found ? TimeSpan.FromMilliseconds(16) : TimeSpan.FromSeconds(2);
        if (timer.Interval != pace) timer.Interval = pace;
        if (found != Connected)
        {
            Connected = found; before = 0xFFFF;   // a button held while plugging in is no press
            Changed?.Invoke();
        }
        if (found) Take(s.Buttons, s.LX, s.LY, s.RY, DateTime.UtcNow);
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
        foreach (var (bit, b) in buttons) if ((now & bit) != 0 && (before & bit) == 0) Pressed?.Invoke(b);
        before = now;
        Way? way = (now & 1) != 0 ? Way.Up : (now & 2) != 0 ? Way.Down : (now & 4) != 0 ? Way.Left : (now & 8) != 0 ? Way.Right : null;
        var pushed = Stick(x, y, time);
        way ??= pushed;
        if (way is null) held = null;
        else if (way != held) { held = way; next = time.AddMilliseconds(380); Moved?.Invoke(way.Value); }
        else if (time >= next) { next = time.AddMilliseconds(105); Moved?.Invoke(way.Value); }
        if (Math.Abs((int)scroll) > 9000) Scrolled?.Invoke(-scroll / 32768.0);
    }
}
