import Foundation
import Testing
@testable import Medium

/// Discord's side of the socket, for one Medium at a time.
private final class Stand: @unchecked Sendable {
    let path = "/tmp/medium-discord-\(UUID().uuidString.prefix(8))"
    private let server: Int32
    private var client: Int32 = -1
    private var data = Data()

    init() {
        server = socket(AF_UNIX, SOCK_STREAM, 0)
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        listen(server, 1)
    }
    deinit { close(server); if client >= 0 { close(client) }; unlink(path) }

    private func wait(_ f: Int32) -> Bool { var p = pollfd(fd: f, events: Int16(POLLIN), revents: 0); return poll(&p, 1, 5000) == 1 }
    func take() -> Bool { guard wait(server) else { return false }; client = accept(server, nil, nil); return client >= 0 }
    /// nil: the line was closed, or nothing came.
    func next() -> (code: Discord.Code, body: [String: Any])? {
        while true {
            if let m = Discord.unpack(&data) { return (m.code, (try? JSONSerialization.jsonObject(with: m.body) as? [String: Any]) ?? [:]) }
            var b = [UInt8](repeating: 0, count: 4096)
            guard wait(client) else { return nil }
            let n = read(client, &b, b.count)
            guard n > 0 else { return nil }
            data.append(contentsOf: b.prefix(n))
        }
    }
    func say(_ c: Discord.Code, _ s: String) { let d = Discord.pack(c, Data(s.utf8)); _ = d.withUnsafeBytes { write(client, $0.baseAddress, d.count) } }
}

@Suite struct DiscordTests {
    @Test func messagesKeepTheirForm() {
        var d = Discord.pack(.frame, Data("{}".utf8))
        #expect([UInt8](d) == [1, 0, 0, 0, 2, 0, 0, 0, 0x7B, 0x7D])
        var part = Data(d.prefix(9))
        #expect(Discord.unpack(&part) == nil && part.count == 9)
        d += Discord.pack(.ping, Data())
        #expect(Discord.unpack(&d)?.code == .frame); #expect(Discord.unpack(&d)?.code == .ping); #expect(d.isEmpty)
        var wrong = Data([9, 0, 0, 0, 0, 0, 0, 0]); #expect(Discord.unpack(&wrong)?.code == .close)
        var large = Data([1, 0, 0, 0, 255, 255, 255, 127]); #expect(Discord.unpack(&large)?.code == .close)
        #expect(Discord.line(String(repeating: "a", count: 200)).count == 128 && Discord.line("N").count == 2 && Discord.line("Celeste") == "Celeste")
    }

    @Test func showsTheGameAndTakesItAwayAgain() async {
        let s = Stand(), line = DiscordLine(app: "42", places: { [s.path] }, again: 0.2)
        line.show(.init(name: "Celeste", since: Date(timeIntervalSince1970: 1_700_000_000), picture: "https://example.com/a.jpg"))
        #expect(s.take())
        let hello = s.next()
        #expect(hello?.code == .hello && hello?.body["client_id"] as? String == "42" && hello?.body["v"] as? Int == 1)
        s.say(.frame, #"{"cmd":"DISPATCH","evt":"READY"}"#)
        let m = s.next()?.body, args = m?["args"] as? [String: Any], a = args?["activity"] as? [String: Any]
        #expect(m?["cmd"] as? String == "SET_ACTIVITY" && args?["pid"] as? Int == Int(getpid()))
        #expect(a?["details"] as? String == "Celeste" && (a?["timestamps"] as? [String: Any])?["start"] as? Int == 1_700_000_000_000)
        #expect((a?["assets"] as? [String: Any])?["large_image"] as? String == "https://example.com/a.jpg")
        // Nothing else goes along.
        #expect(Set(a?.keys.map { $0 } ?? []) == ["type", "status_display_type", "details", "timestamps", "instance", "assets"])
        s.say(.ping, #"{"n":1}"#)
        #expect(s.next()?.code == .pong)
        line.show(.init(name: "Hades", since: .now, picture: nil))
        #expect(((s.next()?.body["args"] as? [String: Any])?["activity"] as? [String: Any])?["details"] as? String == "Hades")
        line.show(nil)
        #expect(s.next() == nil)   // the line is closed: Discord takes the status away
    }

    @Test func aNoIsANo() async {
        let s = Stand(), line = DiscordLine(app: "42", places: { [s.path] }, again: 0.1)
        line.show(.init(name: "Celeste", since: .now, picture: nil))
        #expect(s.take() && s.next()?.code == .hello)
        s.say(.close, #"{"code":4000,"message":"Invalid Client ID"}"#)
        #expect(s.next() == nil)
        try? await Task.sleep(for: .milliseconds(400))
        line.end()
    }
}
