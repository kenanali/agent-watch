import AppKit
import SaverCore

/// Puts the screensaver and Agent Watch Link in place, and takes them away again. Everything stays inside the person's own user folder.
enum Setup {
    static let label = "ai.littlelegion.agent-watch.link"
    private static let fm = FileManager.default
    private static var library: URL { Store.home.appendingPathComponent("Library") }
    static var saver: URL { library.appendingPathComponent("Screen Savers/Agent Watch.saver") }
    private static var agent: URL { library.appendingPathComponent("LaunchAgents/\(label).plist") }
    private static var link: URL { Store.folder.appendingPathComponent("bin/AgentWatchLink") }
    static var isOn: Bool { fm.fileExists(atPath: saver.path) && fm.fileExists(atPath: agent.path) }

    struct Failed: Error, CustomStringConvertible { let description: String }

    @discardableResult private static func launchctl(_ args: String...) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }

    static func turnOn() throws {
        let inside = Bundle.main.bundleURL.appendingPathComponent("Contents")
        let newSaver = inside.appendingPathComponent("PlugIns/Agent Watch.saver"), newLink = inside.appendingPathComponent("Helpers/AgentWatchLink")
        guard fm.fileExists(atPath: newSaver.path), fm.fileExists(atPath: newLink.path) else { throw Failed(description: "Part of the app is missing. Download it again.") }
        for f in [saver, agent, link] { try fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Store.folder.path)
        if !fm.fileExists(atPath: Store.configURL.path) { try Store.write(SaverConfig(), to: Store.configURL) }

        launchctl("bootout", "gui/\(getuid())/\(label)")
        try Data(contentsOf: newLink).write(to: link, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: link.path)
        let job: [String: Any] = ["Label": label, "ProgramArguments": [link.path, "run"], "RunAtLoad": true, "KeepAlive": true, "ProcessType": "Background",
                                  "StandardOutPath": Store.folder.appendingPathComponent("link.log").path, "StandardErrorPath": Store.folder.appendingPathComponent("link.log").path]
        try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: agent, options: .atomic)
        if fm.fileExists(atPath: saver.path) { try fm.removeItem(at: saver) }
        try fm.copyItem(at: newSaver, to: saver)
        try? fm.removeItem(at: Store.statusURL)                      // so the first check happens now
        // macOS needs a moment to let go of the old one before the same name can start again.
        for _ in 0..<6 { if launchctl("bootstrap", "gui/\(getuid())", agent.path) { return }; Thread.sleep(forTimeInterval: 1) }
        throw Failed(description: "The background check would not start. Restart your Mac and press Turn it on again.")
    }

    static func removeEverything() {
        launchctl("bootout", "gui/\(getuid())/\(label)")
        for f in [agent, saver, Store.folder] { try? fm.removeItem(at: f) }
    }
}
