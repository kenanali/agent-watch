import AppKit
import SwiftUI
import SaverCore
import LinkCore

/// Says where things stand and moves them on. The window only shows what this holds.
@MainActor final class Desk: ObservableObject {
    @Published var signedIn = false
    @Published var on = false
    @Published var chosen = true
    @Published var busy = false
    @Published var code: String?
    @Published var trouble: String?
    @Published var state = ""
    @Published var projects: [String] = []
    @Published var hidden: Set<String> = []
    private var waiting: Task<Void, Never>?

    init() { look() }

    func look() {
        signedIn = SavedKey.signedIn; on = Setup.isOn
        projects = (Store.read(Feed.self, from: Store.feedURL)?.projects ?? []).sorted { $0.lowercased() < $1.lowercased() }
        hidden = Set((Store.read(SaverConfig.self, from: Store.configURL)?.hide ?? []).map { $0.lowercased() })
        guard on else { state = ""; return }
        guard let s = Store.read(LinkStatus.self, from: Store.statusURL) else { state = "Reading your history from GitHub."; return }
        let commits = Store.read(Feed.self, from: Store.feedURL)?.commits.count ?? 0
        state = s.ok ? "\(commits.formatted()) commits in \(projects.count) projects. Checked \(Date(timeIntervalSince1970: s.lastCheck).formatted(date: .abbreviated, time: .shortened))." : s.note
    }

    func signIn() {
        trouble = nil; busy = true; waiting?.cancel()
        waiting = Task {
            do {
                let c = try await SignIn.begin(); code = c.show; busy = false
                try await SignIn.finish(c); code = nil; look(); await seeChosen(); NSApp.activate(ignoringOtherApps: true)
                if on { turnOn() }
            } catch is CancellationError {} catch { say(error) }
            code = nil; busy = false
        }
    }
    func cancel() { waiting?.cancel(); code = nil; busy = false }
    func openGitHub() {
        guard let c = code else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c, forType: .string); NSWorkspace.shared.open(SignIn.codePage)
    }
    func seeChosen() async { if let c = try? await GitHub().hasChosen() { chosen = c } }
    func back() { look(); if signedIn && !chosen { Task { await seeChosen() } } }

    func turnOn() {
        trouble = nil; busy = true
        Task.detached {
            do { try Setup.turnOn(); await self.done(nil) } catch { await self.done(error) }
        }
    }
    private func done(_ e: Error?) { busy = false; look(); if let e { say(e) } }
    private func say(_ e: Error) { trouble = (e as? CustomStringConvertible).map(\.description) ?? e.localizedDescription; if e is URLError { trouble = "Could not reach GitHub. Check your connection and try again." } }

    func show(_ p: String, _ yes: Bool) {
        var c = Store.read(SaverConfig.self, from: Store.configURL) ?? SaverConfig()
        c.hide.removeAll { $0.lowercased() == p.lowercased() }; if !yes { c.hide.append(p) }
        do { try Store.write(c, to: Store.configURL) } catch { say(error) }
        look()
    }
    func signOut() { SavedKey.signOut(); look(); NSWorkspace.shared.open(SignIn.signedInAppsPage) }
    func remove() { cancel(); Setup.removeEverything(); SavedKey.signOut(); SavedKey.remove(); chosen = true; look() }
    func openSettings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension")!) }
}

/// The screensaver itself, running on made-up projects until there are real ones.
struct Picture: NSViewRepresentable {
    let real: Bool
    final class Holder: NSView {
        let surface = SaverSurface(frame: .zero); private var timer: Timer?
        func begin(real: Bool) {
            surface.demo = real ? nil : Demo.feed(); surface.frame = bounds; surface.autoresizingMask = [.width, .height]; addSubview(surface); surface.start()
            timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.surface.tick() }; RunLoop.main.add(timer!, forMode: .common)
        }
        func end() { timer?.invalidate(); surface.release() }
    }
    func makeNSView(context: Context) -> Holder { let h = Holder(); h.begin(real: real); return h }
    func updateNSView(_ v: Holder, context: Context) {}
    static func dismantleNSView(_ v: Holder, coordinator: ()) { v.end() }
}

struct Press: ButtonStyle {
    var quiet = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .heavy).width(.expanded)).padding(.horizontal, 18).padding(.vertical, 11)
            .foregroundStyle(quiet ? .white : .black).background(quiet ? Color.black : .white).overlay(Rectangle().stroke(.white, lineWidth: 1))
            .opacity(enabled ? (c.isPressed ? 0.7 : 1) : 0.4).contentShape(Rectangle())
    }
}

struct Page: View {
    @ObservedObject var desk: Desk
    @State private var asking = false
    @State private var choosing = false

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 26, weight: .black).width(.expanded)).accessibilityAddTraits(.isHeader) }
    private func words(_ s: String) -> some View { Text(s).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true) }

    var body: some View {
        VStack(spacing: 0) {
            Picture(real: desk.on && !desk.projects.isEmpty).id(desk.on && !desk.projects.isEmpty).frame(height: 405)
                .accessibilityLabel("The screensaver, running")
            Rectangle().fill(.white).frame(height: 1)
            VStack(alignment: .leading, spacing: 12) {
                step
                if let t = desk.trouble { Text(t).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 6).foregroundStyle(.black).background(.white) }
            }.frame(maxWidth: .infinity, minHeight: 175, alignment: .topLeading).padding(24)
        }
        .frame(width: 720).background(.black).foregroundStyle(.white).preferredColorScheme(.dark)
        .confirmationDialog("Remove the screensaver, everything it saved and your sign-in?", isPresented: $asking) { Button("Remove everything", role: .destructive) { desk.remove() } }
        .sheet(isPresented: $choosing) { hiding }
    }

    @ViewBuilder private var step: some View {
        if let c = desk.code {
            title("Type this on GitHub")
            Text(c).font(.system(size: 40, weight: .black).width(.expanded)).textSelection(.enabled).accessibilityLabel("Code \(c)")
            HStack { Button("COPY IT AND OPEN GITHUB") { desk.openGitHub() }.buttonStyle(Press()); Button("CANCEL") { desk.cancel() }.buttonStyle(Press(quiet: true)) }
        } else if !desk.signedIn && !desk.on {
            title("Sign in to GitHub")
            words("The app can only read, and only the projects you choose. GitHub blocks it from changing anything. Your history stays on this Mac.")
            Button("SIGN IN") { desk.signIn() }.buttonStyle(Press()).disabled(desk.busy)
        } else if desk.signedIn && !desk.chosen {
            title("Choose your projects")
            words("Pick all your repositories on GitHub, or only some. Then come back to this window.")
            Button("CHOOSE ON GITHUB") { NSWorkspace.shared.open(SignIn.choosePage) }.buttonStyle(Press())
        } else if !desk.on {
            title("You’re signed in")
            words("This puts the screensaver on your Mac and checks GitHub for new commits every six hours.")
            HStack { Button("TURN IT ON") { desk.turnOn() }.buttonStyle(Press()); Button("SIGN OUT") { desk.signOut() }.buttonStyle(Press(quiet: true)) }.disabled(desk.busy)
        } else {
            title("It’s on")
            words(desk.state + " Choose Agent Watch in System Settings, under Screen Saver.")
            HStack {
                Button("OPEN SETTINGS") { desk.openSettings() }.buttonStyle(Press())
                Button("HIDE PROJECTS") { desk.look(); choosing = true }.buttonStyle(Press(quiet: true)).disabled(desk.projects.isEmpty)
                if desk.signedIn { Button("SIGN OUT") { desk.signOut() }.buttonStyle(Press(quiet: true)) } else { Button("SIGN IN") { desk.signIn() }.buttonStyle(Press(quiet: true)).disabled(desk.busy) }
                Button("REMOVE") { asking = true }.buttonStyle(Press(quiet: true))
            }
        }
    }

    private var hiding: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Show on screen")
            ScrollView { VStack(alignment: .leading, spacing: 8) { ForEach(desk.projects, id: \.self) { p in
                Toggle(p, isOn: Binding(get: { !desk.hidden.contains(p.lowercased()) }, set: { desk.show(p, $0) })).font(.system(size: 14))
            } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 300)
            Button("DONE") { choosing = false }.buttonStyle(Press()).keyboardShortcut(.defaultAction)
        }.padding(24).frame(width: 420).background(.black).foregroundStyle(.white).preferredColorScheme(.dark)
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let desk = Desk(); var window: NSWindow!, timer: Timer?
    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu(); menu.addItem(item); item.submenu = sub
        sub.addItem(withTitle: "Hide Agent Watch", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        sub.addItem(withTitle: "Quit Agent Watch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); NSApp.mainMenu = menu
        window = NSWindow(contentViewController: NSHostingController(rootView: Page(desk: desk)))
        window.title = "Agent Watch"; window.styleMask = [.titled, .closable, .miniaturizable]; window.appearance = NSAppearance(named: .darkAqua); window.backgroundColor = .black
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [desk] _ in Task { @MainActor in if desk.on { desk.look() } } }
        Task { if desk.signedIn { await desk.seeChosen() } }
    }
    func applicationDidBecomeActive(_ n: Notification) { desk.back() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared, d = Delegate(); app.delegate = d; app.setActivationPolicy(.regular)
    withExtendedLifetime(d) { app.run() }
}
