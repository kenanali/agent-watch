import Foundation
import SaverCore

/// Signing in with a short code. GitHub shows a page, the person types the code there, and GitHub hands back a sign-in
/// that can only read what they chose. No password and no secret is ever in this program.
public enum SignIn {
    /// Public by design: it names the app on GitHub and unlocks nothing by itself.
    public static let clientID = ""
    public static let slug = "agent-watch"
    public static var choosePage: URL { page("apps/\(slug)/installations/new") }
    public static var codePage: URL { page("login/device") }
    public static var signedInAppsPage: URL { page("settings/apps/authorizations") }
    private static func page(_ path: String) -> URL { URL(string: "https://github.com/" + path)! }

    public struct Code { public let show: String; let device: String; let every: Double; let ends: Date }
    public struct Pass: Codable, Equatable {
        var access: String, refresh: String?, ends: Double?
        /// A pass lasts eight hours. Renew it a little early.
        func stale(_ now: Double) -> Bool { ends.map { $0 - now < 300 } ?? false }
    }
    public enum Trouble: Error, CustomStringConvertible, Equatable {
        case notReady, refused, tooLate, over, answer(String)
        public var description: String {
            switch self {
            case .notReady: return "Sign-in is not set up in this build."
            case .refused: return "You said no on GitHub. Press Sign in to try again."
            case .tooLate: return "The code ran out. Press Sign in for a new one."
            case .over: return "Your sign-in has ended. Sign in again."
            case .answer(let s): return "GitHub answered: \(s)"
            }
        }
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: StayOnGitHub(), delegateQueue: nil)

    private static func ask(_ path: String, _ fields: [String: String]) async throws -> [String: Any] {
        guard !clientID.isEmpty else { throw Trouble.notReady }
        var r = URLRequest(url: page(path)); r.httpMethod = "POST"; r.timeoutInterval = 30
        r.setValue("application/json", forHTTPHeaderField: "Accept"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: fields.merging(["client_id": clientID]) { a, _ in a })
        guard ReadOnly.allowsSignIn(r) else { throw LinkError.refused(path) }
        let (d, _) = try await session.data(for: r)
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Trouble.answer("something unreadable") }
        return j
    }

    public static func begin() async throws -> Code {
        let j = try await ask("login/device/code", [:])
        guard let show = j["user_code"] as? String, let dev = j["device_code"] as? String else { throw Trouble.answer(j["error"] as? String ?? "no code") }
        return Code(show: show, device: dev, every: (j["interval"] as? Double) ?? 5, ends: Date().addingTimeInterval((j["expires_in"] as? Double) ?? 900))
    }

    /// Waits until the person has typed the code on GitHub, then saves the sign-in in the Keychain.
    public static func finish(_ c: Code) async throws {
        var wait = c.every
        while Date() < c.ends {
            try await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            let j = try await ask("login/oauth/access_token", ["device_code": c.device, "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
            if let p = pass(j) { guard SavedKey.save(p) else { throw Trouble.answer("the Keychain did not accept the sign-in") }; return }
            switch j["error"] as? String {
            case "authorization_pending": continue
            case "slow_down": wait = (j["interval"] as? Double) ?? wait + 5
            case "access_denied": throw Trouble.refused
            case "expired_token": throw Trouble.tooLate
            case let e: throw Trouble.answer(e ?? "nothing useful")
            }
        }
        throw Trouble.tooLate
    }

    /// The saved sign-in, renewed first when it is about to run out. Each renewal replaces the last, so only Agent Watch Link does this.
    static func current() async throws -> String? {
        guard let p = SavedKey.pass() else { return nil }
        guard p.stale(Date().timeIntervalSince1970) else { return p.access }
        guard let old = p.refresh else { throw Trouble.over }
        let j = try await ask("login/oauth/access_token", ["refresh_token": old, "grant_type": "refresh_token"])
        guard let fresh = pass(j) else { throw (j["error"] as? String) == "bad_refresh_token" ? Trouble.over : Trouble.answer(j["error"] as? String ?? "no renewal") }
        guard SavedKey.save(fresh) else { throw Trouble.answer("the Keychain did not accept the sign-in") }
        return fresh.access
    }

    static func pass(_ j: [String: Any], now: Double = Date().timeIntervalSince1970) -> Pass? {
        guard let a = j["access_token"] as? String else { return nil }
        return Pass(access: a, refresh: j["refresh_token"] as? String, ends: (j["expires_in"] as? Double).map { now + $0 })
    }
}
