using System.Text;

namespace Medium;

/// <summary>Reader for Valve's text KeyValues (.vdf, .acf). Keys ignore case; the last of two equal keys counts.</summary>
public sealed class Vdf
{
    public string? Value { get; private init; }
    public Dictionary<string, Vdf> Items { get; } = new(StringComparer.OrdinalIgnoreCase);
    public Vdf? this[string key] => Items.GetValueOrDefault(key);
    public Vdf? At(params string[] way) { Vdf? n = this; foreach (var k in way) n = n?[k]; return n; }
    public long Number(string key) => long.TryParse(this[key]?.Value, out var n) ? n : 0;

    public static Vdf Parse(string text)
    {
        var at = 0;
        return Object(text, ref at, 0);
    }

    private static Vdf Object(string s, ref int at, int depth)
    {
        var o = new Vdf();
        while (Token(s, ref at) is { } key)
        {
            if (key.Kind == '}') break;
            if (key.Kind == '{') continue;
            if (Token(s, ref at) is not { } next || next.Kind == '}') break;
            if (next.Kind != '{') { o.Items[key.Text] = new Vdf { Value = next.Text }; continue; }
            if (depth > 60) break;   // damaged files must not exhaust the stack
            o.Items[key.Text] = Object(s, ref at, depth + 1);
        }
        return o;
    }

    private static (char Kind, string Text)? Token(string s, ref int i)
    {
        while (i < s.Length)
        {
            var c = s[i];
            if (char.IsWhiteSpace(c) || c == '\uFEFF') { i++; continue; }
            if (c == '/' && i + 1 < s.Length && s[i + 1] == '/') { while (i < s.Length && s[i] != '\n') i++; continue; }
            if (c is '{' or '}') { i++; return (c, ""); }
            var b = new StringBuilder();
            if (c != '"')
            {
                while (i < s.Length && !char.IsWhiteSpace(s[i]) && s[i] is not ('{' or '}' or '"')) b.Append(s[i++]);
                return ('s', b.ToString());
            }
            for (i++; i < s.Length && s[i] != '"'; i++)
            {
                if (s[i] == '\\' && i + 1 < s.Length)
                {
                    i++;
                    b.Append(s[i] switch { 'n' => '\n', 't' => '\t', var x => x });
                }
                else b.Append(s[i]);
            }
            i++;
            return ('s', b.ToString());
        }
        return null;
    }
}
