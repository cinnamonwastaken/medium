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
        if (!last.SequenceEqual(order)) return false;
        last.Clear(); return true;
    }
    public void Forget() => last.Clear();
}
