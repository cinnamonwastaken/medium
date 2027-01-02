namespace Medium;

/// <summary>What a round brought, shown once when Medium is in front again. The same rules stand in
/// launcher/Sources/Medium/Model/Recap.swift.</summary>
public sealed record Recap(string Game, DateTime Start, DateTime Ended, TimeSpan Played)
{
    public static readonly TimeSpan Shortest = TimeSpan.FromMinutes(5), Oldest = TimeSpan.FromHours(12);
    public List<Achievement> Achievements { get; init; } = [];
    public bool Small => Achievements.Count == 0;
    public bool Stale(DateTime now) => now - Ended > Oldest;

    /// <summary>A game ran long enough and did not crash. Windows' codes for crashes are negative; a game that Steam started tells none.</summary>
    public static bool Due(TimeSpan ran, int? code) => ran >= Shortest && code is not < 0;

    /// <summary>Newest first. Steam tells the time in whole seconds.</summary>
    public static List<Achievement> Unlocked(IEnumerable<Achievement> list, DateTime start)
    {
        var from = start.AddTicks(-(start.Ticks % TimeSpan.TicksPerSecond));
        return [.. list.Where(a => a.Unlocked && a.When >= from).OrderByDescending(a => a.When)];
    }
}
