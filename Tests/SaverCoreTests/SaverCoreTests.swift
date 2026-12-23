import Metal
import XCTest
@testable import SaverCore
@testable import LinkCore

final class SaverCoreTests: XCTestCase {
    let day = 86400.0, t0 = 1_760_000_000.0

    func feed(_ counts: [Int], extra: [FeedCommit] = []) -> Feed {
        let agents = ["Opus 5.5", "Fable 5.2", "Sonnet 5.5", ""]
        var c: [FeedCommit] = []
        for (p, n) in counts.enumerated() { for i in 0..<n {
            c.append(FeedCommit(sha: "p\(p)c\(i)", time: t0 + Double(i) * day / 3 + Double(p) * 60, project: p, agent: agents[(i + p) % 4], added: i * 37, removed: i))
        } }
        return Feed(projects: counts.indices.map { "project-\($0)" }, commits: (c + extra).sorted { $0.time < $1.time })
    }

    // MARK: Whose work is it

    func testModelNames() {
        func a(_ s: String) -> String { Attribution.agent(inMessage: s) }
        XCTAssertEqual(a("Fix\n\nCo-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>"), "Opus 4.7")
        XCTAssertEqual(a("Fix\n\nCo-authored-by: Claude Fable 5 <noreply@anthropic.com>\n"), "Fable 5")
        XCTAssertEqual(a("Fix\r\n\r\nCo-Authored-By: Claude Sonnet 5.5 <x>"), "Sonnet 5.5")
        XCTAssertEqual(a("Talk about Co-Authored-By: Claude Opus 5 in a sentence"), "")
        XCTAssertEqual(a("wiki: auto-commit"), "")
        XCTAssertEqual(a("Co-Authored-By: Claude Code <noreply@anthropic.com>"), "")
    }

    func testOwnership() {
        func own(_ n: String, _ e: String, _ l: String?) -> Bool { Attribution.isOwn(.init(name: n, email: e, login: l), owner: "me", ownerEmails: []) }
        XCTAssertTrue(own("Me", "me@x.com", "Me"))
        XCTAssertTrue(own("Claude", "noreply@anthropic.com", nil))
        XCTAssertTrue(own("Nightly check", "nightly@users.noreply.github.com", nil))
        XCTAssertTrue(own("dependabot[bot]", "49699333+dependabot[bot]@users.noreply.github.com", "dependabot[bot]"))
        XCTAssertFalse(own("Daniel", "223+Someone@users.noreply.github.com", "Someone"))
        XCTAssertFalse(own("Someone", "223+Someone@users.noreply.github.com", nil))
        XCTAssertFalse(own("Olivia", "o@elsewhere.com", nil))
    }

    // MARK: Read-only

    func testOnlyReadsFromGitHubAreAllowed() {
        func ask(_ url: String, _ method: String = "GET", _ query: String? = nil) -> Bool {
            var r = URLRequest(url: URL(string: url)!); r.httpMethod = method
            if let q = query { r.httpBody = try! JSONSerialization.data(withJSONObject: ["query": q]) }
            return ReadOnly.allows(r)
        }
        let g = "https://api.github.com"
        XCTAssertTrue(ask("\(g)/user/repos?page=2")); XCTAssertTrue(ask("\(g)/graphql", "POST", "\n query($o:String!){repository(owner:$o){id}}"))
        for m in ["POST", "PUT", "PATCH", "DELETE"] { XCTAssertFalse(ask("\(g)/repos/me/x", m), m) }
        XCTAssertFalse(ask("\(g)/graphql", "POST", "mutation{deleteRef(input:{refId:\"x\"}){clientMutationId}}"))
        XCTAssertFalse(ask("\(g)/graphql", "POST", "query a{viewer{id}} mutation b{x}")); XCTAssertFalse(ask("\(g)/graphql", "POST"))
        for u in ["http://api.github.com/user", "https://example.com/user", "https://api.github.com.example.com/user", "https://api.github.com:444/user", "https://a@api.github.com/user"] { XCTAssertFalse(ask(u), u) }
    }

    func testSignInCanOnlyAskForASignIn() {
        func ask(_ url: String, _ body: [String: String], _ method: String = "POST", header: Bool = false) -> Bool {
            var r = URLRequest(url: URL(string: url)!); r.httpMethod = method; r.httpBody = try! JSONSerialization.data(withJSONObject: body)
            if header { r.setValue("Bearer x", forHTTPHeaderField: "Authorization") }
            return ReadOnly.allowsSignIn(r)
        }
        let a = "https://github.com/login/device/code", b = "https://github.com/login/oauth/access_token"
        XCTAssertTrue(ask(a, ["client_id": "x"])); XCTAssertTrue(ask(b, ["client_id": "x", "refresh_token": "y", "grant_type": "refresh_token"]))
        XCTAssertFalse(ask(a, ["client_id": "x", "commits": "z"])); XCTAssertFalse(ask(a, ["client_id": "x"], header: true)); XCTAssertFalse(ask(a, ["client_id": "x"], "PUT"))
        for u in ["https://github.com/login", "https://github.com/login/device/code?a=b", "http://github.com/login/device/code", "https://example.com/login/device/code"] { XCTAssertFalse(ask(u, ["client_id": "x"]), u) }
        XCTAssertFalse(ReadOnly.allows(URLRequest(url: URL(string: a)!)))
    }

    func testPassesRunOutEarlyEnoughToRenew() {
        let p = SignIn.pass(["access_token": "a", "refresh_token": "r", "expires_in": 28800.0], now: 1000)!
        XCTAssertFalse(p.stale(2000)); XCTAssertTrue(p.stale(29_600)); XCTAssertEqual(p.refresh, "r")
        XCTAssertNil(SignIn.pass(["error": "authorization_pending"])); XCTAssertFalse(SignIn.pass(["access_token": "a"])!.stale(1e12))
    }

    /// Reads the source itself: GitHub is the only place on the web the program names, and two lines do all the sending: one asks, one signs in.
    func testSourceNamesNoOtherAddress() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var sends: [String] = []
        for case let f as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)! where f.pathExtension == "swift" {
            let s = try String(contentsOf: f, encoding: .utf8), name = f.lastPathComponent
            for part in s.components(separatedBy: "://").dropFirst() {
                XCTAssertTrue(part.hasPrefix("api.github.com/") || part.hasPrefix("github.com/") && ["SignIn.swift", "ReadOnly.swift"].contains(name), "\(name): \(part.prefix(40))")
            }
            sends += Array(repeating: name, count: s.components(separatedBy: "session.data(").count - 1)
            for other in ["NWConnection", "uploadTask", "downloadTask", "dataTask", "CFStream", "URLSession.shared", "WKWebView"] { XCTAssertFalse(s.contains(other), "\(name) uses \(other)") }
        }
        XCTAssertEqual(sends.sorted(), ["GitHub.swift", "SignIn.swift"])
    }

    func testChecksEverySixHoursAndNotOnEveryRestart() {
        XCTAssertEqual(Schedule.every, 21_600)
        XCTAssertEqual(Schedule.first(after: nil, now: 100_000), 100_000)
        XCTAssertEqual(Schedule.first(after: LinkStatus(lastCheck: 90_000, ok: true, note: ""), now: 100_000), 111_600)
        XCTAssertEqual(Schedule.first(after: LinkStatus(lastCheck: 90_000, ok: false, note: ""), now: 100_000), 100_000)
        XCTAssertEqual(Schedule.first(after: LinkStatus(lastCheck: 10_000, ok: true, note: ""), now: 100_000), 100_000)
        XCTAssertEqual(Schedule.first(after: LinkStatus(lastCheck: 900_000, ok: true, note: ""), now: 100_000), 100_000)
    }

    // MARK: Building the feed

    func testFeedCountsSharedCommitsOnceAndDropsOthers() {
        func c(_ s: String, _ t: Double, own: Bool = true) -> LinkState.Commit { .init(sha: s, time: t, agent: "", added: 1, removed: 0, own: own) }
        var s = LinkState()
        s.repos["1"] = .init(name: "first", pushedAt: "", commits: [c("a", 1), c("b", 2)])
        s.repos["2"] = .init(name: "copy", pushedAt: "", commits: [c("a", 1), c("b", 2), c("d", 4)])
        s.repos["3"] = .init(name: "others", pushedAt: "", commits: [c("x", 0, own: false)])
        s.repos["4"] = .init(name: "empty", pushedAt: "", commits: [])
        let f = s.feed()
        XCTAssertEqual(f.commits.map(\.sha), ["a", "b", "d"])
        XCTAssertEqual(f.projects, ["first", "copy"])
        XCTAssertEqual(f.commits.map(\.project), [0, 0, 1])
    }

    func testConfigHidesAndRenames() throws {
        let c = try JSONDecoder().decode(SaverConfig.self, from: Data(#"{"hide":["PROJECT-0"],"rename":{"project-1":"Client A"}}"#.utf8))
        let f = c.apply(to: feed([2, 3, 1]))
        XCTAssertEqual(f.projects, ["Client A", "project-2"])
        XCTAssertEqual(f.commits.count, 4)
        XCTAssertTrue(f.commits.allSatisfy { f.projects.indices.contains($0.project) })
        XCTAssertEqual(try JSONDecoder().decode(SaverConfig.self, from: Data("{}".utf8)), SaverConfig())
    }

    // MARK: The wall

    func newCommit(_ sha: String = "live", project: Int = 0) -> FeedCommit { FeedCommit(sha: sha, time: t0 + 400 * day, project: project, agent: "Opus 5.5", added: 120, removed: 4) }

    func testEveryCommitIsOneBlockInOrder() {
        let f = feed([40, 300, 1, 7]), w = Wall(feed: f)
        XCTAssertEqual(w.blocks.count, 348); XCTAssertEqual(w.counts, [40, 300, 1, 7])
        XCTAssertEqual(w.blocks.map(\.arrive), w.blocks.map(\.arrive).sorted())
        XCTAssertEqual(w.blocks[0].arrive, 0, accuracy: 0.001); XCTAssertLessThanOrEqual(w.blocks.last!.arrive, Wall.replayLength)
        XCTAssertEqual(w.totalLines.last, f.commits.reduce(0) { $0 + $1.lines })
        XCTAssertEqual(w.tally.last!.reduce(0, +), 348); XCTAssertEqual(w.seen.last, 4)
        XCTAssertEqual(w.landed(at: -1), 0); XCTAssertEqual(w.landed(at: 1e6), 348)
    }

    func testWeeksEndTodayAndCountEachRecentCommitOnce() {
        let w = Wall(feed: feed([600])), now = t0 + 200 * day, k = w.weeks(now: now)
        XCTAssertEqual(k.count, 29); XCTAssertTrue(k.of.allSatisfy { (-1..<k.count).contains($0) })
        XCTAssertEqual(k.of.filter { $0 >= 0 }.count, 600)
        let long = w.weeks(now: t0 + 500 * day)
        XCTAssertEqual(long.count, 44); XCTAssertTrue(long.of.contains(-1))
    }

    func testBoxesFillTheAreaAndNeverOverlap() {
        let w = Wall(feed: feed([900, 540, 270, 190, 130, 100, 85, 30, 28, 25, 20, 16, 13, 8, 7, 7, 6, 4, 3, 2, 1, 1]))
        for area in [CGRect(x: 30, y: 200, width: 1220, height: 380), CGRect(x: 30, y: 360, width: 660, height: 800), CGRect(x: 30, y: 230, width: 2500, height: 380)] {
            let p = Board(wall: w, area: area).panels
            XCTAssertEqual(p.count, 22)
            XCTAssertEqual(p.reduce(0) { $0 + $1.rect.width * $1.rect.height }, area.width * area.height, accuracy: 5)
            for i in p.indices {
                XCTAssertTrue(area.insetBy(dx: -0.1, dy: -0.1).contains(p[i].rect)); XCTAssertGreaterThanOrEqual(p[i].cols * p[i].rows, w.counts[p[i].projects.first!])
                XCTAssertLessThanOrEqual(CGFloat(p[i].cols) * p[i].cell, p[i].rect.width - 13.9)
                for j in p.indices where j > i { let o = p[i].rect.intersection(p[j].rect); XCTAssertTrue(o.isNull || min(o.width, o.height) < 0.01) }
            }
        }
    }

    func testManyProjectsShareTheLastBox() {
        let w = Wall(feed: feed((0..<60).map { 61 - $0 })), b = Board(wall: w, area: CGRect(x: 0, y: 0, width: 1200, height: 380))
        XCTAssertEqual(b.panels.count, Board.most); XCTAssertEqual(b.panels.last!.name, "25 more projects")
        XCTAssertTrue(b.panelOf.allSatisfy { $0 >= 0 }); XCTAssertTrue(b.holds(w))
    }

    func testLivePushesKeepTheBoxesUntilTheyAreFull() {
        let area = CGRect(x: 0, y: 0, width: 1200, height: 380), b = Board(wall: Wall(feed: feed([30, 12])), area: area)
        XCTAssertTrue(b.holds(Wall(feed: feed([30, 12], extra: [newCommit()]))))
        XCTAssertFalse(b.holds(Wall(feed: feed([3000, 12]))))
        XCTAssertFalse(b.holds(Wall(feed: feed([30, 12, 1]))), "a new project needs a new box")
    }

    func testEmptyAndTinyHistories() {
        XCTAssertTrue(Wall(feed: .empty).blocks.isEmpty); XCTAssertTrue(Board(wall: Wall(feed: .empty), area: CGRect(x: 0, y: 0, width: 900, height: 300)).panels.isEmpty)
        XCTAssertEqual(Wall(feed: feed([1])).blocks.count, 1)
        let bad = Feed(projects: ["a"], commits: [FeedCommit(sha: "x", time: 1, project: 5, agent: "", added: 0, removed: 0)])
        XCTAssertTrue(Wall(feed: bad).blocks.isEmpty)
        let same = Feed(projects: ["a"], commits: (0..<5).map { FeedCommit(sha: "\($0)", time: 9, project: 0, agent: "Opus 5", added: 0, removed: 0) })
        XCTAssertTrue(Wall(feed: same).blocks.allSatisfy { $0.arrive.isFinite })
    }

    // MARK: Screen shapes

    func testPageFitsEveryShape() {
        for (w, h) in [(1920, 1080), (5120, 2160), (3780, 6720), (5120, 1440), (1024, 768), (1000, 1000), (1179, 2556), (600, 3000), (296, 184), (1512, 982), (7680, 1080)] {
            let p = Page(width: w, height: h), whole = CGRect(origin: .zero, size: p.size).insetBy(dx: -0.01, dy: -0.01)
            XCTAssertEqual(p.size.height * p.unit, CGFloat(h), accuracy: 1, "\(w)x\(h)")
            let all = p.keys + [p.brand, p.commits, p.projects, p.date, p.latest, p.ticker, p.map, p.bars, p.sign]
            for (i, a) in all.enumerated() {
                XCTAssertTrue(whole.contains(a), "\(w)x\(h) box \(i)")
                for b in all.dropFirst(i + 1) { let o = a.intersection(b); XCTAssertTrue(o.isNull || min(o.width, o.height) < 0.01, "\(w)x\(h) overlap") }
            }
            XCTAssertGreaterThan(p.map.height, p.size.height * 0.25, "\(w)x\(h)")
        }
    }

    // MARK: The loop and live pushes

    func testLoopOrder() {
        let s = Show(feed: feed([30])); var seen: [Show.Phase] = [s.phase]
        for _ in 0..<(30 * 147) { s.advance(1 / 30); if s.phase != seen.last { seen.append(s.phase) } }
        XCTAssertEqual(seen, [.now, .rewind, .replay, .now, .rewind])
    }

    func testRewindEmptiesAndReplayFills() {
        let s = Show(feed: feed([30])); XCTAssertEqual(s.shown, 30)
        s.jump(to: .rewind, Show.rewind - 0.001); XCTAssertLessThanOrEqual(s.shown, 1)
        s.jump(to: .replay, 0); XCTAssertEqual(s.shown, 1)
        s.jump(to: .replay, Wall.replayLength); XCTAssertEqual(s.shown, 30)
    }

    func testLiveCommitLands() {
        let s = Show(feed: feed([30, 12])); s.advance(3); let g = s.generation
        s.update(feed: feed([30, 12], extra: [newCommit()]))
        XCTAssertEqual(s.newest.map { s.wall.blocks[$0].sha }, ["live"]); XCTAssertEqual(s.landing.count, 1); XCTAssertNotEqual(s.generation, g)
        XCTAssertEqual(s.shown, 42); XCTAssertNil(s.justLanded)
        s.advance(1.5)
        XCTAssertEqual(s.shown, 43); XCTAssertEqual(s.wall.blocks[s.justLanded!.block].sha, "live")
    }

    func testLiveCommitDuringReplayRushesToToday() {
        let s = Show(feed: feed([30])); s.jump(to: .replay, 10)
        s.update(feed: feed([30], extra: [newCommit()]))
        var waited: Float = 0
        while s.phase == .replay && waited < 60 { XCTAssertLessThanOrEqual(s.shown, 30); s.advance(1 / 60); waited += 1 / 60 }
        XCTAssertLessThan(waited, 10); XCTAssertEqual(s.landing.count, 1)
        s.advance(1.5); XCTAssertEqual(s.shown, 31)
    }

    func testSecondPushKeepsTheFirstOneLanding() {
        let s = Show(feed: feed([30])); s.advance(1)
        s.update(feed: feed([30], extra: [newCommit("one")])); let first = s.landing.values.first!
        s.advance(0.5)
        s.update(feed: feed([30], extra: [newCommit("one"), newCommit("two")]))
        XCTAssertEqual(s.landing.count, 2); XCTAssertTrue(s.landing.values.contains(first))
    }

    func testSettingsChangeDuringReplayKeepsAWaitingPush() {
        let s = Show(feed: feed([30, 5])); s.jump(to: .replay, 10)
        let f = feed([30, 5], extra: [newCommit()]); s.update(feed: f)
        s.update(feed: SaverConfig(rename: ["project-1": "x"]).apply(to: f))
        for _ in 0..<1200 where s.phase == .replay { s.advance(1 / 60) }
        XCTAssertEqual(s.phase, .now)
        XCTAssertEqual(s.landing.count, 1)
    }

    func testFirstLoadIsNotALivePush() {
        let s = Show(feed: .empty); s.advance(1)
        s.update(feed: feed([30]))
        XCTAssertTrue(s.landing.isEmpty); XCTAssertTrue(s.newest.isEmpty)
        s.advance(1); XCTAssertEqual(s.phase, .now)
    }

    func testWords() {
        XCTAssertEqual(Renderer.plural(1, "commit", "1"), "1 commit"); XCTAssertEqual(Renderer.plural(0, "commit", "0"), "0 commits")
        XCTAssertEqual(Renderer.ago(301), "5 minutes"); XCTAssertEqual(Renderer.ago(60 * 100), "2 hours"); XCTAssertEqual(Renderer.ago(86400 * 3), "3 days")
        XCTAssertEqual(Renderer.halves("A-B-C"), [["A-", "B-C"], ["A-B-", "C"]]); XCTAssertEqual(Renderer.halves("KENAN.COM"), [["KENAN", ".COM"]]); XCTAssertEqual(Renderer.halves("MOON"), [])
    }

    func testDemoIsMadeUpAndRepeatable() {
        let a = Demo.feed(now: 1_800_000_000), b = Demo.feed(now: 1_800_000_000)
        XCTAssertEqual(a, b); XCTAssertEqual(a.commits.count, 2100); XCTAssertEqual(a.commits, a.commits.sorted { $0.time < $1.time })
        XCTAssertLessThan(a.commits.last!.time, 1_800_000_000); XCTAssertEqual(Set(a.commits.map(\.family)), Set(Family.allCases)); XCTAssertEqual(Set(a.commits.map(\.project)).count, a.projects.count)
        XCTAssertEqual(Demo.feed(pushes: 3, on: a).commits.count, 2103)
    }

    // MARK: Drawing

    func testRendersEverySizeAndPhase() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no graphics here")
        for f in [Feed.empty, feed([1]), feed([200, 30, 4]), feed(Array(repeating: 3, count: 80))] {
            let r = try Renderer(feed: f)
            // One renderer goes through every size, as when a display is turned or resized.
            for (w, h) in [(1920, 1080), (1080, 1920), (296, 184), (2560, 1080), (900, 900), (400, 1800), (3840, 600), (40, 30)] {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.output, width: w, height: h, mipmapped: false)
                d.usage = .renderTarget; d.storageMode = .shared
                let t = r.device.makeTexture(descriptor: d)!
                for (p, at) in [(Show.Phase.now, Float(30)), (.rewind, 2), (.rewind, Show.rewind), (.replay, 0), (.replay, 30)] {
                    r.show.jump(to: p, at); for _ in 0..<10 { r.draw(to: t, dt: 1 / 20) }
                }
                var px = [UInt8](repeating: 0, count: w * h * 4)
                t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
let brightest = px.withUnsafeBufferPointer { b in stride(from: 0, to: b.count, by: 4).reduce(UInt8(0)) { max($0, b[$1]) } }
                if w > 100 { XCTAssertGreaterThan(brightest, 100, "blank picture at \(w)x\(h)") }      // the smallest size only has to survive
            }
        }
    }
}
