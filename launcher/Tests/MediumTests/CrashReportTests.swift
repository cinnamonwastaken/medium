import Testing
@testable import Medium

@Test func reportsNameNobody() {
    for (from, to) in [
        (#"Could not find file 'C:\Users\Ann\it's.txt'."#, "Could not find file <text>."),
        ("open failed: /Users/ann/My Game/save.dat", "open failed: <path>"),
        ("GET https://example.com/a?id=5 failed", "GET <link> failed"),
        ("mail ann@example.com, id 76561198000000000", "mail <address> id <number>"),
        ("Index 7 out of range", "Index 7 out of range"), ("Ann was here", "<name> was here"),
    ] { #expect(CrashReports.clean(from, names: ["ann"]) == to) }
    #expect(CrashReports.clean(nil) == nil)
}
