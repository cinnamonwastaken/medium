import Foundation

/// Minimal reader for Valve's text KeyValues format (.vdf, .acf).
/// Nested objects become `.object`, everything else `.string`. Keys are lower-cased.
indirect enum VDF: Equatable {
    case string(String)
    case object([(String, VDF)])

    static func == (a: VDF, b: VDF) -> Bool {
        switch (a, b) {
        case let (.string(x), .string(y)): x == y
        case let (.object(x), .object(y)): x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: false
        }
    }

    subscript(key: String) -> VDF? {
        guard case .object(let pairs) = self else { return nil }
        return pairs.first { $0.0 == key.lowercased() }?.1
    }
    var string: String? { if case .string(let s) = self { s } else { nil } }
    var pairs: [(String, VDF)] { if case .object(let p) = self { p } else { [] } }

    static func parse(_ text: String) -> VDF {
        var tokens = tokenize(text)[...]
        return .object(parseObject(&tokens))
    }

    private static func parseObject(_ t: inout ArraySlice<String?>) -> [(String, VDF)] {
        var out: [(String, VDF)] = []
        while let tok = t.popFirst() {
            guard let key = tok else { break }            // nil == "}"
            guard let next = t.first else { break }
            if next == "{" { t.removeFirst(); out.append((key.lowercased(), .object(parseObject(&t)))) }
            else { t.removeFirst(); out.append((key.lowercased(), .string(next ?? ""))) }
        }
        return out
    }

    /// Strings and "{" as String, "}" as nil.
    private static func tokenize(_ s: String) -> [String?] {
        var out: [String?] = []
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "{" { out.append("{"); i = s.index(after: i) }
            else if c == "}" { out.append(nil); i = s.index(after: i) }
            else if c == "/" && s[s.index(after: i)...].hasPrefix("/") {
                i = s[i...].firstIndex(of: "\n") ?? s.endIndex
            } else if c == "\"" {
                var j = s.index(after: i); var str = ""
                while j < s.endIndex && s[j] != "\"" {
                    if s[j] == "\\", s.index(after: j) < s.endIndex { j = s.index(after: j) }
                    str.append(s[j]); j = s.index(after: j)
                }
                out.append(str); i = j < s.endIndex ? s.index(after: j) : j
            } else if c.isWhitespace { i = s.index(after: i) }
            else {
                var j = i; var str = ""
                while j < s.endIndex && !s[j].isWhitespace && s[j] != "{" && s[j] != "}" { str.append(s[j]); j = s.index(after: j) }
                out.append(str); i = j
            }
        }
        return out
    }
}
