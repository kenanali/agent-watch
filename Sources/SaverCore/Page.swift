import CoreGraphics

/// Where everything sits, in page units, for a screen of any size or shape. Upright and square screens stack the header,
/// ordinary ones split it in two, very wide ones in three. The commit boxes always take whatever room is left.
struct Page {
    var size: CGSize, unit: CGFloat                       // unit: pixels per page unit
    var brand = CGRect.zero, keys: [CGRect] = [], commits = CGRect.zero, projects = CGRect.zero, date = CGRect.zero, latest = CGRect.zero
    var ticker = CGRect.zero, map = CGRect.zero, bars = CGRect.zero, sign = CGRect.zero   // sign: the maker's mark, bottom right
    var headline: CGFloat = 50, second: CGFloat = 38      // height of the capitals

    init(width: Int, height: Int) {
        let aspect = CGFloat(width) / CGFloat(max(1, height))
        if aspect < 1.15 {                                // upright: everything stacks
            let W = max(720, 1000 * aspect), H = W / aspect
            size = CGSize(width: W, height: H); unit = CGFloat(width) / W
            brand = CGRect(x: 0, y: 0, width: W, height: 40)
            keys = (0..<4).map { CGRect(x: CGFloat($0) * W / 4, y: 40, width: W / 4, height: 36) }
            commits = CGRect(x: 0, y: 76, width: W, height: 88); projects = CGRect(x: 0, y: 164, width: W, height: 68)
            date = CGRect(x: 0, y: 232, width: W / 2, height: 84); latest = CGRect(x: W / 2, y: 232, width: W / 2, height: 84)
            ticker = CGRect(x: 0, y: 316, width: W, height: 32)
        } else {
            let wide = aspect > 2, H: CGFloat = wide ? 720 : 1280 / aspect, W = H * aspect
            size = CGSize(width: W, height: H); unit = CGFloat(width) / W
            let c = W / 5
            brand = CGRect(x: 0, y: 0, width: c, height: 40)
            keys = (1...4).map { CGRect(x: CGFloat($0) * c, y: 0, width: c, height: 40) }
            let split = wide ? max(820, W * 0.5) : 838
            commits = CGRect(x: 0, y: 40, width: split, height: 84); projects = CGRect(x: 0, y: 124, width: split, height: 68)
            if wide { let r = (W - split) / 2; date = CGRect(x: split, y: 40, width: r, height: 152); latest = CGRect(x: split + r, y: 40, width: r, height: 152) }
            else { date = CGRect(x: split, y: 40, width: W - split, height: 84); latest = CGRect(x: split, y: 124, width: W - split, height: 68) }
            ticker = CGRect(x: 0, y: 192, width: W, height: 32)
        }
        let barsHeight: CGFloat = 78, y0 = ticker.maxY + 12
        sign = CGRect(x: size.width - 24 - 104, y: size.height - barsHeight, width: 104, height: barsHeight - 4)
        bars = CGRect(x: 24, y: size.height - barsHeight, width: sign.minX - 18 - 24, height: barsHeight - 20)
        map = CGRect(x: 24, y: y0, width: size.width - 48, height: max(60, bars.minY - 18 - y0))
    }
}
