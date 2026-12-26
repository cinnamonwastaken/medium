namespace Medium;

/// <summary>How the word "Medium" comes in at the start.</summary>
public enum OpeningStyle { Changing, Focus, Turn, Rise, Fade }

/// <summary>The numbers behind the word's three ways in, and which of them comes next.</summary>
public static class Openings
{
    private static readonly OpeningStyle[] round = [OpeningStyle.Focus, OpeningStyle.Turn, OpeningStyle.Rise];
    /// <summary>"Changing" takes another one at each start; without movement it is always the short fade.</summary>
    public static OpeningStyle Next(OpeningStyle wish, OpeningStyle last, bool moves) =>
        !moves ? OpeningStyle.Fade : wish != OpeningStyle.Changing ? wish : round[(Array.IndexOf(round, last) + 1) % round.Length];

    /// <summary>Seconds between two letters, and what one of them takes.</summary>
    public static (double Apart, double Takes) Pace(OpeningStyle s) => s switch
    {
        OpeningStyle.Focus => (0.055, 0.7), OpeningStyle.Turn => (0.06, 0.55), OpeningStyle.Rise => (0.05, 0.75), _ => (0, 0.35)
    };
    /// <summary>How far letter `i` is, `t` seconds after the first one set out: 0 not there yet, 1 in its place.</summary>
    public static double Part(OpeningStyle s, double t, int i)
    {
        var (apart, takes) = Pace(s); var x = Math.Clamp((t - i * apart) / takes, 0, 1);
        return s == OpeningStyle.Rise ? Spring(x * takes) : 1 - Math.Pow(1 - x, 3);
    }
    /// <summary>A soft spring that goes past its goal by one and a half percent and no more.</summary>
    private static double Spring(double t)
    {
        const double w = 11, z = 0.8;
        var d = w * Math.Sqrt(1 - z * z);
        return t <= 0 ? 0 : 1 - Math.Exp(-z * w * t) * (Math.Cos(d * t) + z * w / d * Math.Sin(d * t));
    }
    public static double Whole(OpeningStyle s, int letters) { var (apart, takes) = Pace(s); return (letters - 1) * apart + takes; }
}

/// <summary>
/// Keeps a page from being passed by accident. A press counts as "next" only when the page has stood for a moment, and the
/// second click of a double click never counts. Keys that are held down do not get here: the window drops their repeats.
/// </summary>
public sealed class StepGuard
{
    public const double Rest = 0.6;
    private double shown = double.NegativeInfinity;
    private bool own;
    /// <summary>A new page; `now` may lie ahead while the page is still coming in.</summary>
    public void Shown(double now) { shown = now; own = false; }
    /// <summary>false: this click is the rest of a double click that began before the page was there.</summary>
    public bool Click(int clicks) { if (clicks > 1 && !own) return false; own = true; return true; }
    public bool Next(double now, int clicks = 1) => clicks < 2 && now - shown >= Rest;
}

public enum CodeKey { Up, Down, Left, Right, A, B, Other }
/// <summary>Watches the last ten keys for one old order of them.</summary>
public sealed class OldCode
{
    private static readonly CodeKey[] order = [CodeKey.Up, CodeKey.Up, CodeKey.Down, CodeKey.Down, CodeKey.Left, CodeKey.Right, CodeKey.Left, CodeKey.Right, CodeKey.B, CodeKey.A];
    private readonly List<CodeKey> last = [];
    /// <summary>true: that was the last one.</summary>
    public bool Take(CodeKey k)
    {
        last.Add(k); if (last.Count > order.Length) last.RemoveAt(0);
        if (Matched < order.Length) return false;
        last.Clear(); return true;
    }
    /// <summary>How many keys of the order have been pressed.</summary>
    public int Matched { get { for (var n = last.Count; n > 0; n--) if (last.Skip(last.Count - n).SequenceEqual(order.Take(n))) return n; return 0; } }
    public void Forget() => last.Clear();
}

/// <summary>Three clicks, each soon after the last.</summary>
public sealed class QuickTaps
{
    public const int Needed = 3; public const double Pause = 1.2;
    private double last = double.NegativeInfinity;
    public int Count { get; private set; }
    public bool Tap(double now)
    {
        Count = now - last <= Pause ? Count + 1 : 1; last = now;
        if (Count < Needed) return false;
        Count = 0; return true;
    }
}

/// <summary>A disc on a good bearing: a push adds to its speed, air and bearing take it away again. The Mac's DiscSpin (Playful.swift).</summary>
public sealed class DiscSpin(double perMinute = 0)
{
    /// <summary>Both in turns, clockwise.</summary>
    public double Angle { get; private set; }
    public double Speed { get; private set; } = perMinute / 60;
    public double PerMinute => Math.Abs(Speed) * 60;
    public bool Rests => Speed == 0;
    /// <summary>Like on the drives of old.</summary>
    public static readonly (double PerMinute, string Name)[] Steps = [(60, "1x"), (240, "4x"), (600, "16x"), (1200, "52x")];
    public string? Step => Steps.LastOrDefault(s => PerMinute >= s.PerMinute).Name;
    public bool TooFast => PerMinute >= Steps[^1].PerMinute;

    /// <summary>held: a finger rests on it.</summary>
    public void Advance(double dt, bool held = false)
    {
        if (Speed == 0 || dt <= 0) return;
        double tau = held ? 0.35 : 7, decay = Math.Exp(-dt / tau);
        Angle += Speed * tau * (1 - decay); Speed *= decay;
        Speed -= Math.Min(Math.Abs(Speed), 0.03 * dt) * (Speed < 0 ? -1 : 1);   // the bearing: it does come to rest
        if (Math.Abs(Speed) < 0.01) Speed = 0;
    }
    /// <summary>The finger went `turns` around the middle in `dt` seconds. A slow disc follows it (true: it has been moved already), a faster one gets a push.</summary>
    public bool Push(double turns, double dt)
    {
        if (turns == 0) return false;
        var finger = Math.Clamp(turns / Math.Max(dt, 0.004), -8, 8); bool follows;
        if (Speed * finger > 0 && Math.Abs(Speed) >= Math.Abs(finger)) { Speed += turns * 2; follows = false; }   // on top
        else if (Speed * finger < 0 && Math.Abs(Speed) > 0.5) { Speed += turns * 4; follows = false; }           // against it
        else { Speed = Speed * 0.4 + finger * 0.6; Angle += turns; follows = true; }
        Speed = Math.Clamp(Speed, -25, 25);
        return follows;
    }
    /// <summary>Without inertia (less motion): only where the finger takes it.</summary>
    public void Turn(double turns) { Angle += turns; Speed = 0; }
    /// <summary>The way around the middle between two angles in radians, in turns; the short way round.</summary>
    public static double Way(double a, double b) { var d = (b - a) / (2 * Math.PI); return d - Math.Round(d); }
}
