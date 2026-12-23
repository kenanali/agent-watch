import Foundation

/// Decides whose work a commit is. Pure functions, so every rule has a test.
public enum Attribution {
    public struct Author {
        public var name: String, email: String, login: String?
        public init(name: String, email: String, login: String?) {
            self.name = name; self.email = email; self.login = login
        }
    }

    private static let model = try! NSRegularExpression(
        pattern: #"^co-authored-by:\s*claude\s+(opus|fable|sonnet|haiku)\s+(\d+(?:\.\d+)?)"#,
        options: [.caseInsensitive, .anchorsMatchLines])

    /// "Opus 5.5" from the commit's Co-Authored-By line, or "" when no model is named.
    public static func agent(inMessage message: String) -> String {
        let r = NSRange(message.startIndex..., in: message)
        guard let m = model.firstMatch(in: message, range: r),
              let f = Range(m.range(at: 1), in: message),
              let v = Range(m.range(at: 2), in: message) else { return "" }
        return message[f].lowercased().capitalized + " " + message[v]
    }

    /// False for commits other people made, such as the history of an open-source project copied into a repo.
    public static func isOwn(_ a: Author, owner: String, ownerEmails: Set<String>) -> Bool {
        let email = a.email.lowercased()
        if let l = a.login?.lowercased() {
            return l == owner.lowercased() || l == "claude" || l.hasSuffix("[bot]") || email.hasSuffix("@anthropic.com")
        }
        if email.isEmpty || ownerEmails.contains(email) || email.hasSuffix("@anthropic.com") { return true }
        if a.name.hasSuffix("[bot]") || email.contains("[bot]@") { return true }
        // Scheduled jobs sign as "job@users.noreply.github.com" with no numeric account id in front.
        return email.hasSuffix("@users.noreply.github.com") && !email.contains("+")
    }
}
