import CoreGraphics
import Foundation

/// The commits, in the order they land, and when each one lands in the replay.
public struct Wall {
    public struct Block: Equatable {
        public var sha: String, time: Double, project: Int, family: Family, lines: Int, arrive: Float
    }
    public static let replayLength: Float = 60

    public private(set) var names: [String]
    public private(set) var blocks: [Block] = []
    public private(set) var counts: [Int]                // commits per project
    public private(set) var totalLines: [Int] = []       // lines changed up to and including block i
    public private(set) var tally: [[Int]] = []          // commits per family up to and including block i
    public private(set) var seen: [Int] = []             // projects started up to and including block i

    public init(feed: Feed) {
        names = feed.projects
        counts = Array(repeating: 0, count: feed.projects.count)
        let good = feed.commits.filter { feed.projects.indices.contains($0.project) }.sorted { $0.time == $1.time ? $0.sha < $1.sha : $0.time < $1.time }
        var sum = 0, per = [0, 0, 0, 0], started = 0
        for (i, c) in good.enumerated() {
            blocks.append(Block(sha: c.sha, time: c.time, project: c.project, family: c.family, lines: c.lines, arrive: Wall.arrival(i, of: good.count)))
            if counts[c.project] == 0 { started += 1 }
            counts[c.project] += 1; sum += c.lines; per[c.family.rawValue] += 1
            totalLines.append(sum); tally.append(per); seen.append(started)
        }
    }

    /// Slow at first, so the early projects can be read, then quicker.
    static func arrival(_ i: Int, of n: Int) -> Float {
        replayLength * (-0.35 + (0.1225 + 2.6 * Float(i) / Float(max(1, n))).squareRoot()) / 1.3
    }
    /// How many blocks have landed at a moment of the replay.
    public func landed(at t: Float) -> Int {
        var lo = 0, hi = blocks.count
        while lo < hi { let m = (lo + hi) / 2; if blocks[m].arrive <= t { lo = m + 1 } else { hi = m } }
        return lo
    }

    /// Commits per week for the weeks that end today, at most 44 of them. Each block's week, or -1 when it is older.
    public func weeks(now: Double) -> (first: Double, count: Int, of: [Int]) {
        let week = 7 * 86400.0, end = max(now, blocks.last?.time ?? now)
        let n = min(44, max(12, Int((end - (blocks.first?.time ?? end)) / week) + 1)), first = end - Double(n) * week
        return (first, n, blocks.map { $0.time <= first ? -1 : min(n - 1, Int(($0.time - first) / week)) })
    }
}

/// Where every project's box sits, and how its blocks are packed. Kept through live pushes so nothing moves.
struct Board {
    struct Panel { var rect: CGRect, name: String, projects: Set<Int>, cell: CGFloat, cols: Int, rows: Int }
    static let most = 36                                  // smaller projects past this many share one box
    static let header: CGFloat = 24
    let area: CGRect
    private(set) var panels: [Panel] = []
    private(set) var panelOf: [Int] = []                  // project -> panel, or -1
    private let names: [String]

    init(wall: Wall, area: CGRect) {
        self.area = area; names = wall.names
        panelOf = Array(repeating: -1, count: names.count)
        let order = names.indices.filter { wall.counts[$0] > 0 }.sorted { wall.counts[$0] == wall.counts[$1] ? $0 < $1 : wall.counts[$0] > wall.counts[$1] }
        guard !order.isEmpty, area.width > 40, area.height > 40 else { return }
        var groups = order.prefix(order.count > Board.most ? Board.most - 1 : Board.most).map { [$0] }
        if order.count > groups.count { groups.append(Array(order.dropFirst(groups.count))) }
        let totals = groups.map { g in g.reduce(0) { $0 + wall.counts[$1] } }
        let boxes = Board.treemap(totals.map { pow(Double(max($0, 11)), 0.80) }, area)
        for (k, g) in groups.enumerated() {
            let r = boxes[k], w = max(4, r.width - 14), h = max(4, r.height - Board.header - 6)
            // Room for the next few pushes, so a live block never forces the boxes to move.
            let need = totals[k] + max(3, totals[k] / 25)
            var cell = min(20, (w * h / CGFloat(need)).squareRoot())
            while Int(w / cell) * Int(h / cell) < need { cell *= 0.995 }
            panels.append(Panel(rect: r, name: g.count > 1 ? "\(g.count) more projects" : names[g[0]], projects: Set(g), cell: cell, cols: Int(w / cell), rows: Int(h / cell)))
            for p in g { panelOf[p] = k }
        }
    }

    /// True while every commit of a newer wall still has a place in these boxes.
    func holds(_ wall: Wall) -> Bool {
        guard wall.names == names else { return false }
        var n = panels.map { _ in 0 }
        for (p, c) in wall.counts.enumerated() where c > 0 { if panelOf[p] < 0 { return false }; n[panelOf[p]] += c }
        return zip(panels, n).allSatisfy { $0.cols * $0.rows >= $1 }
    }

    /// Boxes whose areas match the weights, kept as square as possible. Largest at the top left.
    static func treemap(_ weights: [Double], _ r: CGRect) -> [CGRect] {
        var out: [CGRect] = [], rest = r, i = 0
        let k = Double(r.width * r.height) / weights.reduce(0, +), a = weights.map { $0 * k }
        while i < a.count {
            let side = Double(min(rest.width, rest.height)); var row: [Double] = [], worst = Double.infinity
            while i + row.count < a.count {
                let t = row + [a[i + row.count]], s = t.reduce(0, +), q = max(side * side * t.max()! / (s * s), s * s / (side * side * t.min()!))
                if q > worst { break }
                worst = q; row = t
            }
            let d = row.reduce(0, +) / side, across = rest.width >= rest.height; var o = 0.0
            for v in row {
                let l = v / d
                out.append(across ? CGRect(x: rest.minX, y: rest.minY + o, width: d, height: l) : CGRect(x: rest.minX + o, y: rest.minY, width: l, height: d)); o += l
            }
            if across { rest.origin.x += d; rest.size.width = max(0.001, rest.width - d) } else { rest.origin.y += d; rest.size.height = max(0.001, rest.height - d) }
            i += row.count
        }
        return out
    }
}
