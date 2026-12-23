import Foundation

/// The safety rule. Every request to GitHub passes through here before it is sent, and anything that is not a read is refused.
public enum ReadOnly {
    public static let host = "api.github.com"

    public static func allows(_ r: URLRequest) -> Bool {
        guard let u = r.url, u.scheme == "https", u.host == host, u.port == nil, u.user == nil else { return false }
        switch r.httpMethod ?? "GET" {
        case "GET": return true
        case "POST":
            // GitHub's query service takes its questions by POST. Only a plain query may pass; a mutation is what changes things.
            guard u.path == "/graphql", let b = r.httpBody, let j = try? JSONSerialization.jsonObject(with: b) as? [String: Any], let q = j["query"] as? String else { return false }
            return q.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("query") && q.range(of: #"\b(mutation|subscription)\b"#, options: .regularExpression) == nil
        default: return false
        }
    }
}
