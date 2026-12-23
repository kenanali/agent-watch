import Foundation

/// Runs the loop: Now, Rewind, Replay, Now. Also decides when live commits land.
public final class Show {
    public enum Phase: Equatable { case now, rewind, replay }

    public static let firstNow: Float = 20, now: Float = 60, rewind: Float = 4

    public private(set) var wall: Wall
    public private(set) var phase: Phase = .now
    public private(set) var inPhase: Float = 0       // seconds into the phase; replay time during the replay
    public private(set) var total: Float = 0         // seconds since the screensaver started
    public private(set) var landing: [Int: Float] = [:]   // block index -> `total` when a live commit lands
    public private(set) var generation = 0           // changes when block data must be sent to the graphics card again
    public private(set) var newest: [Int] = []       // blocks from the latest live push
    private var holdFor = Show.firstNow
    private var waiting: [Int] = []
    private var rushing = false

    public init(feed: Feed) { wall = Wall(feed: feed) }

    public func jump(to p: Phase, _ t: Float) { phase = p; inPhase = t; landing = [:]; holdFor = Show.now; generation += 1 }

    /// Takes a new feed. Commits not seen before are treated as live pushes.
    public func update(feed: Feed) {
        let known = Set(wall.blocks.map(\.sha)), started = wall.blocks.isEmpty
        let oldLanding = Dictionary(landing.map { (wall.blocks[$0.key].sha, $0.value) }, uniquingKeysWith: { a, _ in a })
        let oldWaiting = Set(waiting.map { wall.blocks[$0].sha })
        wall = Wall(feed: feed)
        generation += 1
        landing = [:]; waiting = []; newest = []
        let fresh = wall.blocks.indices.filter { !known.contains(wall.blocks[$0].sha) }
        for (i, b) in wall.blocks.enumerated() {
            if let t = oldLanding[b.sha] { landing[i] = t }
            if oldWaiting.contains(b.sha) { waiting.append(i) }
        }
        // A first load, or a large backlog, is history and not a push.
        if !started, !fresh.isEmpty, fresh.count <= 400 { waiting += fresh; newest = fresh }
        guard !waiting.isEmpty else { return }
        if phase == .now { land() } else { rushing = true }
    }

    private func land() {
        let step = min(0.5, 12 / Float(max(waiting.count, 1)))
        for (k, i) in waiting.sorted().enumerated() { landing[i] = total + 1 + Float(k) * step }
        waiting = []; rushing = false
        holdFor = max(holdFor, inPhase + 40)      // stay long enough to see it land
        generation += 1
    }

    public func advance(_ dt: Float) {
        total += dt
        guard !wall.blocks.isEmpty else { return }
        inPhase += dt
        switch phase {
        case .now:
            if inPhase >= holdFor { phase = .rewind; inPhase = 0; landing = [:]; generation += 1 }
        case .rewind:
            if inPhase >= Show.rewind { phase = .replay; inPhase = 0; generation += 1 }
        case .replay:
            // A push during the replay fast-forwards to today so the new block can land.
            if rushing { inPhase += max(0, min(dt * 33, (Wall.replayLength - inPhase) * dt * 1.2)) }
            if inPhase >= Wall.replayLength + 1 {
                phase = .now; inPhase = 0; holdFor = Show.now; generation += 1
                if !waiting.isEmpty { land() }
            }
        }
    }

    /// Replay time. Far in the future when everything has landed; runs backwards during the rewind.
    public var clock: Float {
        switch phase {
        case .now: return 1_000_000
        case .rewind: let k = min(1, inPhase / Show.rewind); return Wall.replayLength * (1 - k * k * (3 - 2 * k)) - 0.001
        case .replay: return inPhase
        }
    }
    /// How many commits are on screen right now, leaving out live ones that have not landed yet.
    public var shown: Int {
        guard phase == .now else {
            // Commits still waiting to be announced stay hidden until the replay is over.
            return min(wall.landed(at: clock), wall.blocks.count - waiting.count)
        }
        return wall.blocks.count - landing.values.filter { $0 > total }.count
    }
    /// The live block that landed last, and how long ago.
    public var justLanded: (block: Int, age: Float)? {
        guard phase == .now, let l = landing.filter({ $0.value <= total }).max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return nil }
        return (l.key, total - l.value)
    }
    func isWaiting(_ i: Int) -> Bool { waiting.contains(i) }
}
