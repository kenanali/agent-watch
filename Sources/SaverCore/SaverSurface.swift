import AppKit
import Metal
import QuartzCore

/// The view that draws. The screensaver and the preview window both use it.
public final class SaverSurface: NSView {
    private let metal = CAMetalLayer()
    private var renderer: Renderer?
    private var problem: String?
    private var last: CFTimeInterval = 0
    private var nextLook: CFTimeInterval = 0
    private var stamp = ""
    /// Shows made-up projects, with a new push every few seconds, instead of the saved history.
    public var demo: Feed?
    private var born = CACurrentMediaTime()
    private var pushes: Int { max(0, Int((CACurrentMediaTime() - born - 4) / 9)) }
    private func currentStamp() -> String { demo == nil ? Store.stamp() : "\(pushes)" }
    private func currentFeed() -> Feed? { demo.map { Demo.feed(pushes: pushes, on: $0) } ?? Store.loadFeed() }
    private func currentStatus() -> LinkStatus? { demo == nil ? Store.read(LinkStatus.self, from: Store.statusURL) : nil }
    public private(set) var running = false
    public private(set) var frames = 0

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        metal.pixelFormat = Renderer.output
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = true
        metal.framebufferOnly = true
        metal.maximumDrawableCount = 3
        layer?.addSublayer(metal)
        autoresizingMask = [.width, .height]
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    public func start() {
        guard !running else { return }
        running = true; last = 0
        if renderer == nil {
            stamp = currentStamp()
            do {
                let r = try Renderer(feed: currentFeed() ?? .empty)
                // A second screen starts with the replay, so the two do not show the same picture.
                if let s = window?.screen, s.frame.origin != .zero { r.show.jump(to: .replay, 0) }
                r.status = currentStatus()
                metal.device = r.device
                renderer = r
            } catch { problem = "\(error)"; NSLog("GitHub Screensaver: %@", problem!) }
        }
    }

    public func stop() { running = false }
    /// Frees the graphics memory. macOS can keep old screensaver views alive long after they leave the screen.
    public func release() { running = false; renderer = nil }

    public func tick() {
        guard running, let r = renderer, bounds.width > 1, bounds.height > 1 else { return }
        let now = CACurrentMediaTime()
        // Pick up new commits and settings within two seconds of GitHub Link saving them.
        if now > nextLook {
            nextLook = now + 2
            let s = currentStamp()
            if s != stamp, let feed = currentFeed() { stamp = s; r.show.update(feed: feed) }
            r.status = currentStatus() ?? r.status
        }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if metal.drawableSize != size || metal.frame != bounds {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            metal.frame = bounds; metal.contentsScale = scale; metal.drawableSize = size
            CATransaction.commit()
        }
        guard let d = metal.nextDrawable() else { return }
        let dt = last == 0 ? 1 / 60 : min(0.1, now - last)
        last = now; frames += 1
        r.draw(to: d.texture, dt: Float(dt), present: d)
    }
}
