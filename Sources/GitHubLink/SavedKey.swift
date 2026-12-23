import Foundation

/// An optional read-only GitHub key, kept in the Mac's Keychain through Apple's own `security` tool.
enum SavedKey {
    private static let name = "GitHub Screensaver"

    private static func security(_ args: [String], input: String? = nil) -> (ok: Bool, out: String) {
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security"); p.arguments = args
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = inp
        guard (try? p.run()) != nil else { return (false, "") }
        if let i = input { inp.fileHandleForWriting.write(Data(i.utf8)) }
        try? inp.fileHandleForWriting.close()
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
    static func read() -> String? { let r = security(["find-generic-password", "-s", name, "-w"]); return r.ok && !r.out.isEmpty ? r.out : nil }
    static func remove() -> Bool { security(["delete-generic-password", "-s", name]).ok }
    /// The key goes in through standard input, so it never appears in the list of running programs.
    static func save(_ key: String) -> Bool {
        guard key.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { return false }
        _ = security(["-i"], input: "add-generic-password -U -s \"\(name)\" -a key -w \(key)\n")
        return read() == key
    }
}
