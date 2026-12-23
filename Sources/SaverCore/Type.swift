import AppKit
import CoreText
import Metal

/// The wide sans every word is set in. Each string is drawn once at its exact size, then kept on the graphics card.
final class TypeSetter {
    struct Style: Hashable {
        var cap: CGFloat, weight: NSFont.Weight = .black, stretch: CGFloat = 1.12, outline: CGFloat = 0
        static func == (a: Style, b: Style) -> Bool { a.cap == b.cap && a.weight == b.weight && a.stretch == b.stretch && a.outline == b.outline }
        func hash(into h: inout Hasher) { h.combine(cap); h.combine(weight.rawValue); h.combine(stretch); h.combine(outline) }
    }
    struct Word { var texture: MTLTexture, dx: Int, dy: Int }    // dx, dy: from the left edge and baseline to the picture's corner, in pixels
    private struct Key: Hashable { var s: String, style: Style }
    private struct Slot { var word: Word, used: Int }

    private let device: MTLDevice, scale: CGFloat
    private var words: [Key: Slot] = [:], widths: [Key: CGFloat] = [:], fonts: [CGFloat: NSFont] = [:], turn = 0

    init(device: MTLDevice, scale: CGFloat) { self.device = device; self.scale = scale }

    private func font(_ w: NSFont.Weight) -> NSFont {
        if let f = fonts[w.rawValue] { return f }
        let base = NSFont.systemFont(ofSize: 100, weight: w, width: .expanded)
        let even: [[NSFontDescriptor.FeatureKey: Int]] = [[.typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector]]
        let f = NSFont(descriptor: base.fontDescriptor.addingAttributes([.featureSettings: even]), size: 100) ?? base
        fonts[w.rawValue] = f; return f
    }
    /// The outline of a string with capitals `cap` high, starting at 0, with y up.
    private func path(_ s: String, _ st: Style) -> CGPath {
        if s == Lockup.word { return Lockup.name(cap: st.cap) }
        let f = font(st.weight), k = st.cap / f.capHeight, out = CGMutablePath()
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .kern: st.weight == .black ? -2.0 : 1.0]))
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let rf = (CTRunGetAttributes(run) as! [NSAttributedString.Key: Any])[.font] as! CTFont, n = CTRunGetGlyphCount(run)
            var g = [CGGlyph](repeating: 0, count: n), q = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &q)
            for i in 0..<n { if let p = CTFontCreatePathForGlyph(rf, g[i], nil) { out.addPath(st.outline > 0 ? p.normalized() : p, transform: CGAffineTransform(a: k * st.stretch, b: 0, c: 0, d: k, tx: q[i].x * k * st.stretch, ty: 0)) } }
        }
        return out
    }
    func width(_ s: String, _ st: Style) -> CGFloat {
        let key = Key(s: s, style: st); if let w = widths[key] { return w }
        if widths.count > 6000 { widths.removeAll() }
        let b = path(s, st).boundingBoxOfPath, w = b.isNull ? 0 : b.width
        widths[key] = w; return w
    }
    /// The style, made smaller if the string would be wider than `room`.
    func fitted(_ s: String, _ st: Style, _ room: CGFloat) -> Style {
        let w = width(s, st); if w <= room || room <= 0 { return st }
        var t = st; t.cap = (st.cap * room / w * 100).rounded(.down) / 100; return t
    }
    func word(_ s: String, _ st: Style) -> Word? {
        let key = Key(s: s, style: st)
        if var hit = words[key] { hit.used = turn; words[key] = hit; return hit.word }
        var t = CGAffineTransform(scaleX: scale, y: scale)
        guard st.cap * scale >= 2.6, let p = path(s, st).copy(using: &t) else { return nil }      // too small to read: leave it out
        let b = p.boundingBoxOfPath; if b.isNull || b.isEmpty { return nil }
        let line = st.outline * scale, pad = line / 2 + 1, x0 = -pad, y0 = floor(b.minY - pad), y1 = ceil(b.maxY + pad)
        let w = Int(ceil(b.width + 2 * pad)) + 1, h = Int(y1 - y0)
        guard w > 0, h > 0, w <= 16384, h <= 16384, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.translateBy(x: ceil(pad) - b.minX, y: -y0); c.addPath(p)
        if line > 0 { c.setStrokeColor(gray: 1, alpha: 1); c.setLineWidth(line); c.setLineJoin(.miter); c.strokePath() } else { c.setFillColor(gray: 1, alpha: 1); c.fillPath() }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: d), let px = c.data else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: c.bytesPerRow)
        let made = Word(texture: tex, dx: Int(floor(x0)), dy: -Int(y1))
        words[key] = Slot(word: made, used: turn); return made
    }
    /// Call once a frame. Drops words that have not been on screen for a while, such as old counter values.
    func sweep() { turn += 1; if turn % 10 == 0 { words = words.filter { turn - $0.value.used < 20 } } }
}
