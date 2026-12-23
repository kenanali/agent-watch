import Foundation

/// Made-up projects and commits, so anyone can see the screensaver before signing in. Nothing here comes from a real account.
public enum Demo {
    static let projects: [(name: String, share: Double, from: Double)] = [
        ("sourdough-os", 9, 0), ("cat-radar", 7, 0.04), ("moon-base", 14, 0.1), ("toast-timer", 3, 0.14), ("tiny-synth", 8, 0.22), ("plant-parent", 5, 0.3),
        ("bird-radio", 6, 0.36), ("sock-finder", 2, 0.42), ("puddle-maps", 7, 0.48), ("nap-scheduler", 4, 0.55), ("fridge-oracle", 6, 0.6), ("slow-mail", 3, 0.68),
        ("noodle-club", 5, 0.74), ("pocket-zoo", 4, 0.8), ("rain-check", 2, 0.88), ("lamp-choir", 5, 0.86),
    ]
    private static let agents = ["Opus 5.6", "Fable 5.2", "Sonnet 5.6", ""]

    /// The same numbers every time, so the pictures can be made again.
    private struct Dice { var s: UInt64; mutating func roll() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double((s >> 33) & 0xFFFFFF) / Double(0x1000000) } }

    public static func feed(now: Double = Date().timeIntervalSince1970, commits n: Int = 2100) -> Feed {
        var d = Dice(s: 11), out: [FeedCommit] = []
        let span = 300.0 * 86400
        while out.count < n {
            // Work arrives in bursts on one project at a time, and more of it later on.
            let at = pow(d.roll(), 0.6), open = projects.indices.filter { projects[$0].from <= at }, total = open.reduce(0) { $0 + projects[$1].share }
            var pick = d.roll() * total, p = open[0]
            for i in open { p = i; pick -= projects[i].share; if pick <= 0 { break } }
            let m = d.roll(), lead = m < 0.5 ? 0 : m < 0.7 ? 1 : m < 0.84 ? 2 : 3
            for k in 0..<(1 + Int(d.roll() * 9)) where out.count < n {
                let lines = Int(pow(10, 0.4 + d.roll() * 2.9)), kept = 0.55 + d.roll() * 0.4
                let t = min(now - 1200, now - span * (1 - at) + Double(k) * (600 + d.roll() * 2400))
                out.append(FeedCommit(sha: "demo\(out.count)", time: t, project: p, agent: agents[d.roll() < 0.85 ? lead : Int(d.roll() * 4)], added: Int(Double(lines) * kept), removed: Int(Double(lines) * (1 - kept))))
            }
        }
        out.sort { $0.time < $1.time }
        return Feed(projects: projects.map(\.name), commits: out)
    }

    /// The demo history plus `pushes` new commits, one of each kind in turn.
    public static func feed(pushes: Int, on base: Feed) -> Feed {
        var f = base; let from = base.commits.last?.time ?? 0
        for i in 0..<pushes {
            f.commits.append(FeedCommit(sha: "push\(i)", time: from + Double(i + 1) * 60, project: (2 + i * 5) % projects.count, agent: agents[i % 3], added: 60 + (i * 137) % 900, removed: (i * 53) % 200))
        }
        return f
    }
}
