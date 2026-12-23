import ScreenSaver
#if canImport(SaverCore)
import SaverCore
#endif

/// What macOS loads. All the drawing lives in SaverSurface.
@objc(GitHubScreensaverView)
public final class GitHubScreensaverView: ScreenSaverView {
    private var surface: SaverSurface!

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        surface = SaverSurface(frame: bounds)
        addSubview(surface)
        animationTimeInterval = 1 / 60
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenSaverEnded),
            name: NSNotification.Name("com.apple.screensaver.willstop"), object: nil)
    }
    public required init?(coder: NSCoder) { return nil }
    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    public override func startAnimation() { super.startAnimation(); surface.start() }
    public override func stopAnimation() { super.stopAnimation(); surface.release() }
    public override func animateOneFrame() { if window != nil { surface.tick() } }
    public override var hasConfigureSheet: Bool { false }
    public override var configureSheet: NSWindow? { nil }

    /// Recent macOS versions often skip stopAnimation, which would leave the graphics running behind the desktop.
    @objc private func screenSaverEnded() { surface.release() }
}
