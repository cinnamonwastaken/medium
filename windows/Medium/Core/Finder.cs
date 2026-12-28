using System.Globalization;
using System.Text;

namespace Medium;

/// <summary>How well a name fits what was typed; the smallest is the best.</summary>
public enum Fit { Exact, Prefix, WordPrefix, Initials, Contains, Fuzzy }

/// <summary>A name made ready for searching: case, accents, "ii" and "2", initials and small typing mistakes do not matter. The same rules in launcher/…/Model/Search.swift.</summary>
public sealed class SearchName
{
    private sealed record Word(string Text, string? Number)
    {
        public bool Same(Word o) => Text == o.Text || Number is not null && Number == o.Number;
        public bool Starts(Word o) => Same(o) || o.Text.StartsWith(Text, StringComparison.Ordinal);
    }
    private sealed record Spelling(List<Word> Words, string Joined, string Counted, HashSet<string> Initials);

    private readonly List<Spelling> spellings;
    public bool IsEmpty => spellings[0].Words.Count == 0;

    public SearchName(string name)
    {
        spellings = [Spell(name)];
        var plain = name.Normalize().ToLowerInvariant();
        var wide = plain.Replace("ä", "ae").Replace("ö", "oe").Replace("ü", "ue").Replace("&", " and ");
        if (wide != plain) spellings.Add(Spell(wide));
    }

    private static readonly string[] roman = ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii", "xiii", "xiv", "xv", "xvi", "xvii", "xviii", "xix", "xx"];
    private static readonly HashSet<string> small = ["of", "the", "and", "a", "der", "die", "das", "und"];

    private static string Fold(string s)
    {
        var b = new StringBuilder();
        foreach (var c in s.Normalize(NormalizationForm.FormKD).ToLowerInvariant())
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark)
                b.Append(c switch { 'ß' => "ss", 'ø' => "o", 'æ' => "ae", 'œ' => "oe", 'ł' => "l", 'đ' => "d", 'ı' => "i", _ => c.ToString() });
        return b.ToString();
    }
    private static Spelling Spell(string s)
    {
        var texts = new List<string>();
        foreach (var chunk in Fold(s).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
        {
            var clean = new string([.. chunk.Where(c => !"'’‘`´".Contains(c)).Select(c => char.IsLetterOrDigit(c) ? c : ' ')]);
            var parts = clean.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            // "S.T.A.L.K.E.R." is one word.
            if (parts.Length > 1 && chunk.Contains('.') && parts.All(p => p.Length == 1)) texts.Add(string.Concat(parts)); else texts.AddRange(parts);
        }
        var words = texts.ConvertAll(t => new Word(t, t.All(char.IsDigit) ? t : Array.IndexOf(roman, t) is >= 0 and var n ? $"{n + 1}" : null));
        var first = new HashSet<string>();
        void Initials(List<Word> w)
        {
            if (w.Count < 2) return;
            first.Add(string.Concat(w.Select(x => x.Number is null ? x.Text[..1] : x.Text)));
            first.Add(string.Concat(w.Select(x => x.Number ?? x.Text[..1])));
        }
        Initials(words); Initials(words.FindAll(w => !small.Contains(w.Text)));
        return new(words, string.Concat(texts), string.Concat(words.Select(w => w.Number ?? w.Text)), first);
    }

    /// <summary>How well `name` fits this text, null when it does not.</summary>
    public Fit? In(SearchName name)
    {
        if (IsEmpty) return null;
        Fit? best = null;
        foreach (var q in spellings) foreach (var n in name.spellings) if (Rank(q, n) is { } r && (best is null || r < best)) best = r;
        return best;
    }
    private static Fit? Rank(Spelling q, Spelling n)
    {
        if (q.Words.Count == 0) return null;
        if (q.Joined == n.Joined || q.Counted == n.Counted) return Fit.Exact;
        // The first words in order, the last one perhaps unfinished …
        var k = q.Words.Count - 1;
        if (k < n.Words.Count && Enumerable.Range(0, k).All(i => q.Words[i].Same(n.Words[i])) && q.Words[k].Starts(n.Words[k])) return Fit.Prefix;
        // … or written together: "left4dead".
        string joined = "", counted = "";
        foreach (var w in n.Words) { joined += w.Text; counted += w.Number ?? w.Text; if (joined == q.Joined || counted == q.Counted) return Fit.Prefix; }
        // Every typed word begins another word of the name, in any order; the longest first.
        var free = new List<Word>(n.Words);
        if (q.Words.OrderByDescending(w => w.Text.Length).All(w =>
        {
            var i = free.FindIndex(w.Same); if (i < 0) i = free.FindIndex(w.Starts);
            if (i >= 0) free.RemoveAt(i);
            return i >= 0;
        })) return Fit.WordPrefix;
        if (Initial(q.Joined, n) || Initial(q.Counted, n)) return Fit.Initials;
        var worst = Fit.WordPrefix;
        foreach (var w in q.Words)
        {
            if (Rank(w, n) is not { } r) return q.Joined.Length > 2 && n.Joined.Contains(q.Joined, StringComparison.Ordinal) ? Fit.Contains : null;
            if (r > worst) worst = r;
        }
        return worst;
    }
    private static bool Initial(string s, Spelling n) => s.Length > 1 && n.Initials.Any(i => i.StartsWith(s, StringComparison.Ordinal) || s.Length > 2 && i.Contains(s, StringComparison.Ordinal));
    private static Fit? Rank(Word w, Spelling n)
    {
        if (n.Words.Any(w.Starts)) return Fit.WordPrefix;
        if (Initial(w.Text, n)) return Fit.Initials;
        // A single Latin letter is in nearly every name; a single Chinese one is a word.
        if ((w.Text.Length > 1 || w.Text[0] > 127) && n.Words.Any(x => x.Text.Contains(w.Text, StringComparison.Ordinal))) return Fit.Contains;
        if (w.Text.Length < 5 || w.Text.Any(char.IsDigit)) return null;
        var allowed = w.Text.Length > 7 ? 2 : 1;
        return n.Words.Any(x => Typos(w.Text, x.Text, allowed)) || Typos(w.Text, n.Joined, allowed) ? Fit.Fuzzy : null;
    }
    /// <summary>`typed` is `name`, or its beginning, but for a few wrong, missing, extra or swapped letters.</summary>
    public static bool Typos(string typed, string name, int allowed)
    {
        if (name.Length < typed.Length - allowed) return false;
        var n = name.Length > typed.Length + allowed ? name[..(typed.Length + allowed)] : name;
        int[] before = [], row = [.. Enumerable.Range(0, n.Length + 1)];
        for (var i = 1; i <= typed.Length; i++)
        {
            var next = new int[n.Length + 1]; next[0] = i;
            for (var j = 1; j <= n.Length; j++)
            {
                var d = Math.Min(Math.Min(row[j] + 1, next[j - 1] + 1), row[j - 1] + (typed[i - 1] == n[j - 1] ? 0 : 1));
                if (i > 1 && j > 1 && typed[i - 1] == n[j - 2] && typed[i - 2] == n[j - 1]) d = Math.Min(d, before[j - 2] + 1);
                next[j] = d;
            }
            if (next.All(d => d > allowed)) return false;
            before = row; row = next;
        }
        return row.Any(d => d <= allowed);
    }

    /// <summary>Best first, then what is installed, then what was played last.</summary>
    public static List<Game> Find(string typed, IEnumerable<Game> games)
    {
        var t = new SearchName(typed);
        var hits = games.Select(g => (Game: g, Fit: t.In(new(g.Name)))).Where(h => h.Fit is not null).ToList();
        // Guesses at typing mistakes only help while nothing really fits.
        if (hits.Exists(h => h.Fit <= Fit.WordPrefix)) hits.RemoveAll(h => h.Fit == Fit.Fuzzy);
        return [.. hits.OrderBy(h => h.Fit).ThenByDescending(h => h.Game.Installed).ThenByDescending(h => h.Game.LastPlayed ?? DateTime.MinValue).ThenBy(h => h.Game.Name, StringComparer.CurrentCultureIgnoreCase).Select(h => h.Game)];
    }
}
