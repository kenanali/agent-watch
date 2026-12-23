import Foundation

/// What signs this Mac in to GitHub, kept in the Keychain through Apple's own `security` tool: the app's sign-in, or a read-only key.
public enum SavedKey {
    private static let name = "Agent Watch", passName = "Agent Watch sign-in"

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
    public static func read() -> String? { let r = security(["find-generic-password", "-s", name, "-w"]); return r.ok && !r.out.isEmpty ? r.out : nil }
    public static func remove() -> Bool { security(["delete-generic-password", "-s", name]).ok }
    /// The key goes in through standard input, so it never appears in the list of running programs.
    public static func save(_ key: String) -> Bool {
        guard key.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { return false }
        _ = security(["-i"], input: "add-generic-password -U -s \"\(name)\" -a key -w \(key)\n")
        return read() == key
    }

    public static var signedIn: Bool { pass() != nil }
    static func pass() -> SignIn.Pass? {
        let r = security(["find-generic-password", "-s", passName, "-w"])
        return Data(base64Encoded: r.out).flatMap { try? JSONDecoder().decode(SignIn.Pass.self, from: $0) }
    }
    static func save(_ p: SignIn.Pass) -> Bool {
        guard let d = try? JSONEncoder().encode(p) else { return false }
        _ = security(["-i"], input: "add-generic-password -U -s \"\(passName)\" -a sign-in -w \(d.base64EncodedString())\n")
        return pass() == p
    }
    @discardableResult public static func signOut() -> Bool { security(["delete-generic-password", "-s", passName]).ok }
}
