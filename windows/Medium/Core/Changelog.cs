using System.Reflection;
using System.Text.Json;
using static Medium.Text;

namespace Medium;

/// <summary>What is new, from changelog.json: the one list both editions, the updates and GitHub use. The build stops when the version being built is not in it.</summary>
public sealed record News(string Version, IReadOnlyList<(string Icon, string Title, string Text, bool Reported)> Items)
{
    public static List<News> Read(Stream s)
    {
        using var d = JsonDocument.Parse(s);
        var all = new List<News>();
        foreach (var v in d.RootElement.GetProperty("versions").EnumerateArray())
        {
            var items = v.GetProperty("items").EnumerateArray().Where(i => !i.TryGetProperty("only", out var o) || o.GetString() == "windows").Select(i =>
            {
                string Word(int n) => L(i.GetProperty("de")[n].GetString()!, i.GetProperty("en")[n].GetString()!);
                return (i.GetProperty("icon").GetString()!, Word(0), Word(1), i.TryGetProperty("reported", out var r) && r.GetBoolean());   // somebody's report led to it
            }).ToList();
            if (items.Count > 0) all.Add(new(v.GetProperty("version").GetString()!, items));
        }
        return all;
    }
    public static List<News> All { get { using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("changelog.json"); return s is null ? [] : Read(s); } }
    /// <summary>What came after the version somebody last read about. Unknown: only the newest.</summary>
    public static List<News> Since(List<News> all, string seen) => seen == "" ? [.. all.Take(1)] : [.. all.TakeWhile(n => Updates.Newer(n.Version, seen))];
}
