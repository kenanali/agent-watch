import AppKit
import Metal
import QuartzCore
import simd

public enum RenderError: Error { case noMetal, setup(String) }

/// Draws the page. Blocks live on the graphics card and move by themselves; only words and rules are laid out each frame.
public final class Renderer {
    public static let output = MTLPixelFormat.bgra8Unorm
    public let device: MTLDevice
    public let show: Show
    public var status: LinkStatus?
    public private(set) var gpuSeconds = 0.0

    private struct Frame { var size = SIMD2<Float>(), shift = SIMD2<Float>(); var clock: Float = 0, total: Float = 0, line: Float = 1, fade: Float = 1, lift: Float = 0, wave: Float = -1e6, swell: Float = 0, pad: Float = 0 }
    private struct Flat { var rect: SIMD4<Float>, colour: SIMD4<Float> }
    private struct Block { var at: SIMD4<Float>, look: SIMD4<Float> }
    private struct Text { var flat: Flat, texture: MTLTexture }

    private let queue: MTLCommandQueue, flatPipe: MTLRenderPipelineState, wordPipe: MTLRenderPipelineState, blockPipe: MTLRenderPipelineState
    private let slots = DispatchSemaphore(value: 3)
    private var type: TypeSetter?, page = Page(width: 16, height: 9), pixels = (0, 0)
    private(set) var board: Board?
    private var blocks: MTLBuffer?, blockCount = 0, sent = -1, lastPhase = Show.Phase.now
    private var flats: [Flat] = [], texts: [Text] = [], shift = SIMD2<Float>()
    private var time = 0.0                                    // seconds since the start, for the ticker
    private var weeks: (first: Double, count: Int, of: [Int]) = (0, 1, [])
    private var perPanel: [Int] = [], perWeek: [SIMD2<Int>] = [], peak = 1, counted = (-1, -1)

    private static let white = SIMD4<Float>(1, 1, 1, 1), black = SIMD4<Float>(0, 0, 0, 1)
    private static let quiet = SIMD4<Float>(0.66, 0.66, 0.66, 1), accent = SIMD4<Float>(207 / 255, 77 / 255, 23 / 255, 1)
    private static let agents = ["OPUS", "FABLE", "SONNET", "AUTOMATIC"]
    private let number: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); return f }()
    private let day: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "d MMM yyyy"; return f }()
    private let month: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM"; return f }()

    public init(feed: Feed) throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw RenderError.noMetal }
        device = d; queue = q; show = Show(feed: feed)
        let lib: MTLLibrary
        do { lib = try d.makeLibrary(source: shaderSource, options: nil) } catch { throw RenderError.setup("\(error)") }
        func pipe(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f)
            let c = p.colorAttachments[0]!; c.pixelFormat = Renderer.output; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try d.makeRenderPipelineState(descriptor: p)
        }
        flatPipe = try pipe("flatV", "flatF"); wordPipe = try pipe("flatV", "wordF"); blockPipe = try pipe("blockV", "blockF")
    }

    // MARK: words

    static func ago(_ s: Double) -> String {
        func say(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        if s < 5400 { return say(max(1, Int((s / 60).rounded())), "minute") }
        if s < 172_800 { return say(Int((s / 3600).rounded()), "hour") }
        return say(Int(s / 86400), "day")
    }
    /// Every way to break a name in two: after a hyphen or space, or before a dot.
    static func halves(_ s: String) -> [[String]] {
        s.indices.dropFirst().compactMap { i in
            let before = s[s.index(before: i)]
            return "- ".contains(before) || s[i] == "." ? [String(s[..<i]).trimmingCharacters(in: .whitespaces), String(s[i...])] : nil
        }
    }
    static func plural(_ n: Int, _ one: String, _ s: String) -> String { "\(s) \(one)\(n == 1 ? "" : "s")" }
    private func big(_ n: Int) -> String { number.string(from: NSNumber(value: n)) ?? "\(n)" }

    // MARK: drawing helpers, all in page units

    private func px(_ v: CGFloat) -> Float { Float((v * page.unit).rounded()) }
    private var hair: Float { max(1, px(1)) }
    private func fill(_ r: CGRect, _ c: SIMD4<Float> = Renderer.white) {
        let x = px(r.minX), y = px(r.minY); flats.append(Flat(rect: SIMD4(x + shift.x, y + shift.y, px(r.maxX) - x, px(r.maxY) - y), colour: c))
    }
    /// Lines that reach the edge run past it, so the slow drift never opens a gap.
    private func across(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat) {
        let a = x0 <= 0 ? -20 : px(x0), b = px(x1) + (x1 >= page.size.width ? 20 : hair); flats.append(Flat(rect: SIMD4(a + shift.x, px(y) + shift.y, b - a, hair), colour: Renderer.white))
    }
    private func down(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat) {
        let a = y0 <= 0 ? -20 : px(y0); flats.append(Flat(rect: SIMD4(px(x) + shift.x, a + shift.y, hair, px(y1) - a), colour: Renderer.white))
    }
    private func frame(_ r: CGRect) { across(r.minX, r.maxX, r.minY); across(r.minX, r.maxX, r.maxY); down(r.minX, r.minY, r.maxY); down(r.maxX, r.minY, r.maxY) }
    /// Sets a word with its left (0), middle (1) or right (2) at x and its baseline at y. Returns its width.
    @discardableResult private func word(_ s: String, _ x: CGFloat, _ y: CGFloat, _ st: TypeSetter.Style, align: Int = 0, fit: CGFloat = 0, _ c: SIMD4<Float> = Renderer.white, sliding: Bool = false) -> CGFloat {
        guard let type, !s.isEmpty else { return 0 }
        let st = fit > 0 ? type.fitted(s, st, fit) : st, w = type.width(s, st)
        guard let t = type.word(s, st) else { return w }
        let left = Float((x - (align == 0 ? 0 : align == 1 ? w / 2 : w)) * page.unit)
        texts.append(Text(flat: Flat(rect: SIMD4((sliding ? left : left.rounded()) + Float(t.dx) + shift.x, px(y) + Float(t.dy) + shift.y, Float(t.texture.width), Float(t.texture.height)), colour: c), texture: t.texture))
        return w
    }

    // MARK: blocks

    private func depth(_ lines: Int, _ cell: CGFloat) -> Float {
        let k = min(1, log10(CGFloat(lines) + 1) / 4), d = cell * (0.04 + 0.46 * k * k) * page.unit
        return d < 1.5 ? 0 : Float(d.rounded())
    }
    private func send() {
        let wall = show.wall
        if show.phase == .replay && lastPhase != .replay { board = nil }        // the page is empty, so boxes can be redrawn to fit
        lastPhase = show.phase
        if board?.area != page.map.insetBy(dx: 6, dy: 6) || !(board?.holds(wall) ?? false) { board = Board(wall: wall, area: page.map.insetBy(dx: 6, dy: 6)) }
        guard sent != show.generation || blocks == nil else { return }
        sent = show.generation; counted = (-1, -1); weeks = wall.weeks(now: Date().timeIntervalSince1970)
        var totals = [Int](repeating: 0, count: weeks.count); for w in weeks.of where w >= 0 { totals[w] += 1 }
        peak = max(1, totals.max() ?? 1)
        var items = board!.panels.map { _ in [Int]() }
        for (i, b) in wall.blocks.enumerated() where board!.panelOf[b.project] >= 0 { items[board!.panelOf[b.project]].append(i) }
        // The key in the header uses the same blocks. A cell of 0 keeps them out of the swell.
        var out = page.keys.enumerated().map { m, r in Block(at: SIMD4(px(r.minX + 18), px(r.midY - 4), px(12), 0), look: SIMD4(px(5), -1e9, Float(m), -1)) }
        for (k, p) in board!.panels.enumerated() {
            let side = max(1, px(p.cell * 0.66))
            for row in 0..<(items[k].count + p.cols - 1) / p.cols { for col in stride(from: p.cols - 1, through: 0, by: -1) {
                let n = row * p.cols + col; if n >= items[k].count { continue }
                let i = items[k][n], b = wall.blocks[i]
                out.append(Block(at: SIMD4(px(p.rect.minX + 7 + CGFloat(col) * p.cell), px(p.rect.minY + Board.header + (CGFloat(row) + 0.34) * p.cell), side, Float(p.cell * page.unit)),
                                 look: SIMD4(depth(b.lines, p.cell), show.isWaiting(i) ? 1e9 : b.arrive, Float(b.family.rawValue), show.landing[i] ?? -1)))
            } }
        }
        blockCount = out.count
        blocks = device.makeBuffer(bytes: out, length: out.count * MemoryLayout<Block>.stride, options: .storageModeShared)
    }
    private func count(_ shown: Int) {
        guard counted != (shown, sent), let board else { return }
        counted = (shown, sent)
        perPanel = board.panels.map { _ in 0 }; perWeek = Array(repeating: .zero, count: weeks.count)
        for (i, b) in show.wall.blocks.enumerated() {
            if show.phase == .now ? (show.landing[i] ?? -1) > show.total : i >= shown || show.isWaiting(i) { continue }
            if board.panelOf[b.project] >= 0 { perPanel[board.panelOf[b.project]] += 1 }
            if weeks.of[i] >= 0 { perWeek[weeks.of[i]][b.family == .other ? 1 : 0] += 1 }
        }
    }

    // MARK: the page

    private func layOut() {
        flats.removeAll(keepingCapacity: true); texts.removeAll(keepingCapacity: true)
        typealias S = TypeSetter.Style
        let wall = show.wall, W = page.size.width, note = S(cap: 7.5, weight: .medium, stretch: 1), now = Date()
        guard !wall.blocks.isEmpty else {
            word("NO GITHUB DATA YET", W / 2, page.size.height / 2, S(cap: 26), align: 1, fit: W - 80)
            word("RUN SCRIPTS/INSTALL.SH IN THE AGENT WATCH FOLDER", W / 2, page.size.height / 2 + 24, note, align: 1, fit: W - 80); return
        }
        let shown = show.shown, live = show.justLanded, last = live?.block ?? max(0, shown - 1), head = wall.blocks[last], resting = show.phase == .now
        count(shown)

        // Who did the work, and what each mark means.
        let stacked = page.keys[0].minY > 0, per = shown > 0 ? wall.tally[shown - 1] : [0, 0, 0, 0]
        across(0, W, page.keys[0].maxY); if stacked { across(0, W, page.brand.maxY) }
        word("AGENT WATCH", 24, 26.5, S(cap: 12, outline: 0.9), fit: page.brand.width - 48)
        for (m, r) in page.keys.enumerated() {
            if r.minX > 0 { down(r.minX, r.minY, r.maxY) }
            let cap: CGFloat = r.width < 220 ? 7 : 9, y = r.midY + 5 - (9 - cap) / 2
            let w = word(big(per[m]), r.maxX - 14, y, S(cap: cap), align: 2)
            word(Renderer.agents[m], r.minX + 44, y, S(cap: cap), fit: r.width - 44 - 14 - w - 8)
        }

        // The headline.
        let c = page.commits, p = page.projects, d = page.date, l = page.latest
        if d.minX > 0 { down(d.minX, d.minY, stacked ? d.maxY : l.maxY) }; across(c.minX, c.maxX, c.maxY); across(0, W, max(p.maxY, l.maxY)); if stacked { across(0, W, p.maxY) }
        word(Renderer.plural(shown, "commit", big(shown)).uppercased(), 22, c.maxY - 17, S(cap: page.headline), fit: c.width - 44)
        let projects = shown > 0 ? wall.seen[shown - 1] : 0
        word(Renderer.plural(projects, "project", big(projects)).uppercased(), 22, p.maxY - 15, S(cap: page.second, outline: 1.1), fit: p.width - 44)

        // The date. Very wide screens have a taller box, so the day is set larger.
        let tall = d.height > 100, room = d.width - 44, x = d.minX + 20
        let w = word(resting ? "TODAY" : show.phase == .rewind ? "REWIND" : "REPLAY", x, d.minY + 22, note); across(x + w + 14, tall || stacked ? d.maxX : W, d.minY + 18.5)
        let when = resting ? now : Date(timeIntervalSince1970: head.time)
        word(day.string(from: when).uppercased(), x, d.minY + (tall ? 92 : 57), S(cap: tall ? 34 : 25), fit: room)
        let silent = status.map { now.timeIntervalSince1970 - $0.lastCheck } ?? 0, sum = shown > 0 ? wall.totalLines[shown - 1] : 0
        // Say so when Agent Watch Link has missed two checks in a row.
        word(silent > Schedule.quiet && status!.lastCheck > 0 ? "NO ANSWER FROM GITHUB FOR \(Renderer.ago(silent).uppercased())" : Renderer.plural(sum, "line", big(sum)).uppercased() + " CHANGED", x, tall ? d.maxY - 16 : d.minY + 74, note, fit: room)

        // The white block always names the latest push.
        let edge = l.maxX >= W ? CGRect(x: l.minX, y: l.minY, width: l.width + 20, height: l.height) : l
        fill(edge)
        if shown > 0 {
            let big2 = l.height > 100, mid = l.minY + (big2 ? 92 : l.height / 2 - 1)
            word(wall.names[head.project].uppercased(), l.minX + 20, mid, S(cap: big2 ? 30 : 17), fit: l.width - 44, Renderer.black)
            word("\(live.map { $0.age < 60 } ?? false ? "JUST IN" : "LATEST PUSH"): \(Renderer.agents[head.family.rawValue]), \(Renderer.plural(head.lines, "line", big(head.lines)).uppercased())",
                 l.minX + 20, big2 ? l.maxY - 16 : mid + 20, S(cap: 7.5, weight: .semibold, stretch: 1), fit: l.width - 44, Renderer.black)
        }

        // The last pushes, running past like a news ticker.
        let t = page.ticker, tick = S(cap: 9.5); across(0, W, t.maxY)
        var lines: [String] = [], before = -1
        for (i, b) in wall.blocks.enumerated().reversed() where b.family != .other && b.project != before && !show.isWaiting(i) && (show.landing[i] ?? -1) <= show.total {
            lines.append("\(Renderer.agents[b.family.rawValue]) → \(wall.names[b.project].uppercased())"); before = b.project; if lines.count == 9 { break }
        }
        if let type, !lines.isEmpty {
            let widths = lines.map { type.width($0, tick) + 38 }, loop = widths.reduce(0, +)
            var x = 24 - CGFloat((time * 42).truncatingRemainder(dividingBy: Double(loop)))
            while x < W + 20 { for (s, w) in zip(lines, widths) {
                if x > -w - 20 && x < W + 20 {
                    word(s, x, t.minY + 21, tick, sliding: true)
                    flats.append(Flat(rect: SIMD4(Float((x + w - 22) * page.unit) + shift.x, px(t.minY + 14) + shift.y, px(5), px(5)), colour: Renderer.white))
                }
                x += w
            } }
        }

        // Every project a box.
        guard let board else { return }
        frame(page.map); frame(page.map.insetBy(dx: 6, dy: 6))
        let hot = resting ? (live.map { $0.age < 12 } ?? false ? board.panelOf[head.project] : -1) : show.phase == .replay && shown > 0 && show.clock < Wall.replayLength ? board.panelOf[head.project] : -1
        for (k, b) in board.panels.enumerated() {
            let r = b.rect, ink = k == hot ? Renderer.black : Renderer.white
            frame(r); if k == hot { fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 20)) }
            let tw = r.width > 74 ? word(big(perPanel[k]), r.maxX - 7, r.minY + 13, S(cap: 6.2, weight: .medium, stretch: 1), align: 2, ink) : 0
            // A long name in a small box breaks in two, where the longer half is shortest, instead of shrinking away.
            let name = b.name.uppercased(), room = r.width - (tw > 0 ? 18 : 12) - tw
            if let type, type.width(name, S(cap: 5.2)) > room, let two = Renderer.halves(name).min(by: { a, b in a.map { type.width($0, S(cap: 4.6)) }.max()! < b.map { type.width($0, S(cap: 4.6)) }.max()! }) {
                for (i, s) in two.enumerated() { word(s, r.minX + 7, r.minY + 9 + CGFloat(i) * 7.2, S(cap: 4.6), fit: room, ink) }
            } else { word(name, r.minX + 7, r.minY + 13, S(cap: 6.8), fit: room, ink) }
        }

        // Commits per week: solid for signed work, empty for automatic.
        let bars = page.bars, slot = bars.width / CGFloat(weeks.count), full = bars.height - 6; var before2 = -1
        across(0, W, bars.maxY)
        func tallness(_ n: Int) -> CGFloat { n == 0 ? 0 : max(2, pow(CGFloat(n) / CGFloat(peak), 0.55) * full) }
        for (i, n) in perWeek.enumerated() {
            let x = bars.minX + CGFloat(i) * slot, all = tallness(n[0] + n[1]), solid = min(all, tallness(n[0]))
            if all > 0 { frame(CGRect(x: x + 2, y: bars.maxY - all, width: slot - 4, height: all)) }
            if solid > 0 { fill(CGRect(x: x + 2, y: bars.maxY - solid, width: slot - 4, height: solid)) }
            let start = Date(timeIntervalSince1970: weeks.first + (Double(i) + 0.5) * 7 * 86400), mo = Calendar.current.component(.month, from: start)
            if mo != before2 { if x + 30 < page.sign.minX { word(month.string(from: start).uppercased(), x + 2, bars.maxY + 13, S(cap: 6.2)) }; before2 = mo }
        }

        // The maker's lockup in a box, standing on the same line as the bars. The last L's foot is the only colour on the page.
        let s = page.sign, k = 14 / Lockup.height, box = CGRect(x: s.minX, y: bars.maxY - 42, width: s.width, height: 42)
        let mx = box.midX - Lockup.width * k / 2, my = box.midY - (Lockup.height + Lockup.below * 0.4) * k / 2
        frame(box)
        for m in Lockup.mark { fill(CGRect(x: mx + m.rect.minX * k, y: my + m.rect.minY * k, width: m.rect.width * k, height: m.rect.height * k), m.accent ? Renderer.accent : Renderer.white) }
        word(Lockup.word, mx + Lockup.nameAt * k, my + Lockup.height * k, S(cap: Lockup.height * k))
        word("LITTLELEGION.AI", s.maxX, bars.maxY + 13, S(cap: 6.2, weight: .medium, stretch: 1), align: 2, fit: s.width, Renderer.quiet)
    }

    // MARK: frames

    /// Moves time on without drawing.
    public func skip(_ dt: Float) { show.advance(dt); time += Double(dt) }

    /// Draws one frame. With `present` the frame goes to the screen; without it the call waits until the picture is finished.
    public func draw(to target: MTLTexture, dt: Float, present: CAMetalDrawable? = nil) {
        skip(dt)
        if pixels != (target.width, target.height) {
            pixels = (target.width, target.height); page = Page(width: target.width, height: target.height)
            type = TypeSetter(device: device, scale: page.unit); board = nil; blocks = nil
        }
        // A slow drift of a few pixels, so no line sits in one spot all night.
        shift = SIMD2(px(CGFloat(sin(time / 41)) * 3), px(CGFloat(cos(time / 53)) * 3))
        if !show.wall.blocks.isEmpty { send() }
        layOut()

        var f = Frame(size: SIMD2(Float(target.width), Float(target.height)), shift: shift, clock: show.clock, total: show.total, line: hair)
        f.swell = Float(6.5 * page.unit); f.fade = Float(min(1, time / 0.8)); f.lift = show.phase == .replay ? 1 : 0
        if show.phase == .now {
            let turn = (Double(show.inPhase) - 3).truncatingRemainder(dividingBy: 14), reach = f.size.x + 0.8 * f.size.y, soft = f.size.x * 0.18 + f.size.y * 0.12
            if show.inPhase > 3, turn < 7 { f.wave = -soft + Float(turn / 7) * (reach + 2 * soft) }
        }
        slots.wait()
        let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let cmd = queue.makeCommandBuffer(), let e = cmd.makeRenderCommandEncoder(descriptor: pass) else { slots.signal(); return }
        let all = flats + texts.map(\.flat)
        e.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 1); e.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 1)
        if let b = all.isEmpty ? nil : device.makeBuffer(bytes: all, length: all.count * MemoryLayout<Flat>.stride, options: .storageModeShared) {
            e.setVertexBuffer(b, offset: 0, index: 0)
            if !flats.isEmpty { e.setRenderPipelineState(flatPipe); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: flats.count) }
            if let blocks, blockCount > 0, !show.wall.blocks.isEmpty {
                e.setRenderPipelineState(blockPipe); e.setVertexBuffer(blocks, offset: 0, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: blockCount)
                e.setVertexBuffer(b, offset: 0, index: 0)
            }
            e.setRenderPipelineState(wordPipe)
            for (i, t) in texts.enumerated() { e.setFragmentTexture(t.texture, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1, baseInstance: flats.count + i) }
        }
        e.endEncoding()
        if let present { cmd.present(present) }
        cmd.addCompletedHandler { [weak self, slots] c in self?.gpuSeconds = c.gpuEndTime - c.gpuStartTime; slots.signal() }
        cmd.commit()
        if present == nil { cmd.waitUntilCompleted() }
        type?.sweep()
    }
}
