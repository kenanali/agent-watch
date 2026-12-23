import CoreGraphics

/// The Little Legion lockup: two Ls from four rectangles, then the name. Shapes come from the brand's own file, where the mark is 46 by 32.
enum Lockup {
    static let word = "\u{1}lockup"                       // the name the type setter knows it by
    static let height: CGFloat = 32, below: CGFloat = 9.4, width: CGFloat = 311.1, nameAt: CGFloat = 62.6
    static let mark: [(rect: CGRect, accent: Bool)] = [
        (CGRect(x: 0, y: 0, width: 11, height: 32), false), (CGRect(x: 0, y: 21, width: 21, height: 11), false),
        (CGRect(x: 25, y: 0, width: 11, height: 32), false), (CGRect(x: 25, y: 21, width: 21, height: 11), true)]
    private static let letters: [(x: CGFloat, d: String)] = [
        (0.000, "M532 0V127H197V670H54V0Z"),
        (25.218, "M193 548V670H50V548ZM193 0V490H50V0Z"),
        (35.916, "M244 -10C319 -10 369 25 390 52L349 169C334 142 307 117 276 117C248 117 228 131 228 171V381H364V490H228V623L85 548V490H12V381H85V145C85 54 136 -10 244 -10Z"),
        (54.257, "M244 -10C319 -10 369 25 390 52L349 169C334 142 307 117 276 117C248 117 228 131 228 171V381H364V490H228V623L85 548V490H12V381H85V145C85 54 136 -10 244 -10Z"),
        (72.597, "M193 0V670H50V0Z"),
        (83.296, "M279 -10C389 -10 455 38 492 91L405 178C387 136 350 106 281 106C217 106 171 139 162 208H496C499 219 501 247 501 268C501 396 423 500 267 500C123 500 28 396 28 245C28 94 123 -10 279 -10ZM268 390C332 390 367 355 372 290H162C169 356 207 390 268 390Z"),
        (116.060, "M532 0V127H197V670H54V0Z"),
        (141.278, "M279 -10C389 -10 455 38 492 91L405 178C387 136 350 106 281 106C217 106 171 139 162 208H496C499 219 501 247 501 268C501 396 423 500 267 500C123 500 28 396 28 245C28 94 123 -10 279 -10ZM268 390C332 390 367 355 372 290H162C169 356 207 390 268 390Z"),
        (165.875, "M266 142C394 142 481 215 481 321C481 383 451 433 401 465L496 564L369 607L347 489C322 496 295 500 266 500C138 500 52 427 52 321C52 258 82 207 133 176C86 150 42 109 42 59C42 16 74 -6 115 -15C56 -22 7 -46 7 -93C7 -151 86 -196 237 -196C432 -196 521 -120 521 -28C521 44 472 89 363 89H191C152 89 140 102 140 125C140 139 146 154 153 165C185 150 223 142 266 142ZM266 238C221 238 185 266 185 321C185 376 221 404 266 404C312 404 347 376 347 321C347 266 312 238 266 238ZM249 -96C157 -96 122 -77 122 -45C122 -33 129 -23 135 -16H342C380 -16 398 -23 398 -45C398 -77 348 -96 249 -96Z"),
        (190.233, "M193 548V670H50V548ZM193 0V490H50V0Z"),
        (200.931, "M270 -10C423 -10 520 95 520 245C520 394 423 500 270 500C121 500 25 394 25 245C25 95 121 -10 270 -10ZM272 106C212 106 170 145 170 245C170 346 212 384 272 384C333 384 375 346 375 245C375 145 333 106 272 106Z"),
        (226.293, "M193 0V271C193 351 215 389 283 389C348 389 364 352 364 292V0H507V342C507 443 450 500 357 500C256 500 209 428 193 348V490H50V0Z")]

    /// The name's outline with capitals `cap` high, with y up.
    static func name(cap: CGFloat) -> CGPath {
        let out = CGMutablePath(), k = cap / height
        for l in letters { out.addPath(outline(l.d), transform: CGAffineTransform(a: 0.047761 * k, b: 0, c: 0, d: 0.047761 * k, tx: l.x * k, ty: 0)) }
        return out
    }
    /// Reads the few path commands the brand file uses, all of them absolute: M L H V C Z.
    private static func outline(_ d: String) -> CGPath {
        let p = CGMutablePath(); var at = CGPoint.zero, i = d.startIndex
        while i < d.endIndex {
            let c = d[i], end = d[d.index(after: i)...].firstIndex { $0.isLetter } ?? d.endIndex
            let n = d[d.index(after: i)..<end].split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }; i = end
            switch c {
            case "M": at = CGPoint(x: n[0], y: n[1]); p.move(to: at); for k in stride(from: 2, to: n.count, by: 2) { at = CGPoint(x: n[k], y: n[k + 1]); p.addLine(to: at) }
            case "L": for k in stride(from: 0, to: n.count, by: 2) { at = CGPoint(x: n[k], y: n[k + 1]); p.addLine(to: at) }
            case "H": at.x = n[0]; p.addLine(to: at)
            case "V": at.y = n[0]; p.addLine(to: at)
            case "C": for k in stride(from: 0, to: n.count, by: 6) { at = CGPoint(x: n[k + 4], y: n[k + 5]); p.addCurve(to: at, control1: CGPoint(x: n[k], y: n[k + 1]), control2: CGPoint(x: n[k + 2], y: n[k + 3])) }
            default: p.closeSubpath()
            }
        }
        return p
    }
}
