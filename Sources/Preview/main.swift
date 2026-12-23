import AppKit
import Metal
import QuartzCore
import SaverCore

// Preview: see the screensaver without installing it.
//   Preview                                   opens a window with your own projects
//   Preview demo                              opens a window with made-up projects. Put `demo` in front of
//                                             any command below to use the made-up projects there too
//   Preview shot OUT.png PHASE SECONDS W H    saves one picture. PHASE is now, rewind, replay,
//                                             or live (a made-up push, SECONDS after it is noticed)
//   Preview film FOLDER PHASE SECONDS W H N   saves N frames at 30 a second
//   Preview tour W H                          writes the page's film to standard output as raw 30-a-second video:
//                                             a live push, the rewind, and the replay at three times its speed
//   Preview speed W H                         measures time per frame
//   Preview memory W H                        runs two whole loops and prints the memory in use

func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }

func target(_ d: MTLDevice, _ w: Int, _ h: Int) -> MTLTexture {
    let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.output, width: w, height: h, mipmapped: false)
    t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
    return d.makeTexture(descriptor: t)!
}
func save(_ t: MTLTexture, _ path: String) {
    var px = [UInt8](repeating: 0, count: t.width * t.height * 4)
    t.getBytes(&px, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
    let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard let p = CGDataProvider(data: Data(px) as CFData),
          let img = CGImage(width: t.width, height: t.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: t.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: info), provider: p,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent),
          let d = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { fail("could not make the picture") }
    do { try d.write(to: URL(fileURLWithPath: path)) } catch { fail("\(error)") }
}
func phase(_ s: String) -> Show.Phase { s == "replay" ? .replay : s == "rewind" ? .rewind : .now }

let demo = CommandLine.arguments.dropFirst().first == "demo"
let args = Array(CommandLine.arguments.dropFirst(demo ? 2 : 1))
let feed = demo ? Demo.feed() : Store.loadFeed() ?? .empty
func renderer() -> Renderer { do { let r = try Renderer(feed: feed); r.status = demo ? nil : Store.read(LinkStatus.self, from: Store.statusURL); return r } catch { fail("\(error)") } }

switch args.first ?? "window" {
case "shot", "film":
    guard args.count >= 6, let sec = Float(args[3]), let w = Int(args[4]), let h = Int(args[5]) else { fail("see the top of Sources/Preview/main.swift") }
    let r = renderer(), t = target(r.device, w, h)
    if args[2] == "live", let last = feed.commits.last {
        r.show.jump(to: .now, 0)
        r.draw(to: t, dt: 8)
        var f = feed
        f.commits.append(FeedCommit(sha: "demo", time: last.time + 60, project: last.project, agent: "Opus 5.5", added: 142, removed: 17))
        r.show.update(feed: f)
        for _ in 0..<Int(sec * 30) { r.skip(1 / 30) }
    } else {
        r.skip(2); r.show.jump(to: phase(args[2]), sec)
    }
    if args[0] == "shot" {
        r.draw(to: t, dt: 0); save(t, args[1])
    } else {
        for i in 0..<(args.count > 6 ? Int(args[6]) ?? 90 : 90) { r.draw(to: t, dt: 1 / 30); save(t, "\(args[1])/f\(String(format: "%05d", i)).png") }
    }
case "tour":
    let w = args.count > 1 ? Int(args[1])! : 1920, h = args.count > 2 ? Int(args[2])! : 1080
    let r = renderer(), t = target(r.device, w, h); var px = [UInt8](repeating: 0, count: w * h * 4)
    func roll(_ seconds: Float, speed: Float = 1) {
        for _ in 0..<Int(seconds * 30) { autoreleasepool {
            r.draw(to: t, dt: speed / 30)
            t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0); FileHandle.standardOutput.write(Data(px))
        } }
    }
    r.skip(2); r.show.jump(to: .now, 0); roll(1.5)
    r.show.update(feed: Demo.feed(pushes: 3, on: feed)); roll(6)
    r.show.jump(to: .rewind, 0); roll(Show.rewind)
    roll((Wall.replayLength + 1) / 3, speed: 3); roll(2)
case "speed":
    let w = args.count > 1 ? Int(args[1])! : 2560, h = args.count > 2 ? Int(args[2])! : 1440
    let r = renderer(), t = target(r.device, w, h)
    for (p, s) in [(Show.Phase.now, Float(12)), (.rewind, 2), (.replay, 20), (.replay, 50)] {
        r.show.jump(to: p, s)
        for _ in 0..<10 { r.draw(to: t, dt: 1 / 60) }
        let a = CACurrentMediaTime(); var gpu = 0.0
        for _ in 0..<60 { r.draw(to: t, dt: 1 / 60); gpu += r.gpuSeconds }
        print(String(format: "%@ %.0f s: %.1f ms a frame, %.1f ms of it graphics", "\(p)", s, (CACurrentMediaTime() - a) / 60 * 1000, gpu / 60 * 1000))
    }
case "memory":
    let w = args.count > 1 ? Int(args[1])! : 2560, h = args.count > 2 ? Int(args[2])! : 1440
    let r = renderer(), t = target(r.device, w, h)
    func used() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(i.phys_footprint) / 1_000_000
    }
    for loop in 1...2 { for (p, s) in [(Show.Phase.now, Float(5)), (.rewind, 4), (.replay, 61), (.now, 10)] {
        r.show.jump(to: p, 0); var most = 0
        for i in 0..<Int(s * 60) { autoreleasepool { r.draw(to: t, dt: 1 / 60) }; if i % 30 == 0 { most = max(most, used()) } }
        print("loop \(loop) \(p): peak \(most) MB, end \(used()) MB")
    } }
default:
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 860), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    win.title = "GitHub Screensaver"
    let view = SaverSurface(frame: win.contentLayoutRect)
    if demo { view.demo = feed }
    win.contentView = view
    win.center(); win.makeKeyAndOrderFront(nil)
    view.start()
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in view.tick() }
    RunLoop.main.add(timer, forMode: .common)
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: win, queue: .main) { _ in app.terminate(nil) }
    app.activate(ignoringOtherApps: true)
    app.run()
}
