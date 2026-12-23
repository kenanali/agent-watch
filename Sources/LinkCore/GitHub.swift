import Foundation
import SaverCore

public enum LinkError: Error, CustomStringConvertible {
    case refused(String), noToken(String), unauthorized, rateLimited(TimeInterval), http(Int, String), graphql(String)
    public var description: String {
        switch self {
        case .refused(let s): return "blocked a request that was not a read: \(s)"
        case .noToken(let s): return "not signed in: \(s)"
        case .unauthorized: return "GitHub refused the sign-in"
        case .rateLimited(let s): return "GitHub asked us to wait \(Int(s)) s"
        case .http(let c, let w): return "GitHub answered \(c) for \(w)"
        case .graphql(let s): return "GitHub query error: \(s)"
        }
    }
}

public struct Repo { public let id: Int, name: String, fullName: String, pushedAt: String, fork: Bool }
public struct RawCommit { public let sha: String, time: Double, message: String, author: Attribution.Author, added: Int, removed: Int }

/// A redirect may only lead to another allowed read. It can never carry the sign-in to a different site.
final class StayOnGitHub: NSObject, URLSessionTaskDelegate {
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest n: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
        done(ReadOnly.allows(n) ? n : nil)
    }
}

/// Talks to GitHub with the app's own sign-in if there is one, then a read-only key, then the sign-in held by the `gh` tool.
public final class GitHub {
    public init() {}
    private var token: String?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.requestCachePolicy = .reloadIgnoringLocalCacheData   // we handle ETags ourselves
        return URLSession(configuration: c, delegate: StayOnGitHub(), delegateQueue: nil)
    }()

    public func forgetToken() { token = nil }

    private func currentToken() async throws -> String {
        if let t = try await SignIn.current() { return t }       // asked every time, because it runs out after eight hours
        if let t = token { return t }
        if let t = SavedKey.read() { token = t; return t }
        guard let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw LinkError.noToken("the gh tool is not installed")
        }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: gh)
        p.arguments = ["auth", "token", "--hostname", "github.com"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let t = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationStatus == 0, !t.isEmpty else { throw LinkError.noToken("run gh auth login") }
        token = t
        return t
    }

    private func send(_ req: URLRequest, what: String) async throws -> (Data, HTTPURLResponse) {
        guard ReadOnly.allows(req) else { throw LinkError.refused(what) }
        var req = req
        req.setValue("Bearer \(try await currentToken())", forHTTPHeaderField: "Authorization")
        req.setValue("AgentWatchLink", forHTTPHeaderField: "User-Agent")
        let (d, r) = try await session.data(for: req)
        let http = r as! HTTPURLResponse
        switch http.statusCode {
        case 200..<300, 304: return (d, http)
        case 401: throw LinkError.unauthorized
        case 403, 429:
            if let s = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) { throw LinkError.rateLimited(s) }
            if http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0",
               let reset = http.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Double.init) {
                throw LinkError.rateLimited(max(60, reset - Date().timeIntervalSince1970))
            }
            throw LinkError.http(http.statusCode, what)
        default: throw LinkError.http(http.statusCode, what)
        }
    }

    public func login() async throws -> String {
        let (d, _) = try await send(URLRequest(url: URL(string: "https://api.github.com/user")!), what: "user")
        return ((try JSONSerialization.jsonObject(with: d)) as? [String: Any])?["login"] as? String ?? ""
    }

    /// Whether the person has chosen any projects for the app to read.
    public func hasChosen() async throws -> Bool {
        let (d, _) = try await send(URLRequest(url: URL(string: "https://api.github.com/user/installations")!), what: "chosen projects")
        return (((try JSONSerialization.jsonObject(with: d)) as? [String: Any])?["total_count"] as? Int ?? 0) > 0
    }

    /// The standing question: has anything changed? Nil means GitHub said "no" (304), which is free.
    public func repos(etag: String?) async throws -> (repos: [Repo], etag: String?)? {
        var out: [Repo] = [], next: URL? = URL(string: "https://api.github.com/user/repos?affiliation=owner&sort=pushed&per_page=100")
        var firstTag: String?, first = true
        while let url = next {
            var req = URLRequest(url: url)
            if first, let e = etag { req.setValue(e, forHTTPHeaderField: "If-None-Match") }
            let (d, r) = try await send(req, what: "repository list")
            if r.statusCode == 304 { return nil }
            if first { firstTag = r.value(forHTTPHeaderField: "ETag"); first = false }
            guard let list = try JSONSerialization.jsonObject(with: d) as? [[String: Any]] else {
                throw LinkError.graphql("unreadable repository list")
            }
            for j in list {
                guard let id = j["id"] as? Int, let n = j["name"] as? String, let f = j["full_name"] as? String else { continue }
                out.append(Repo(id: id, name: n, fullName: f, pushedAt: j["pushed_at"] as? String ?? "", fork: j["fork"] as? Bool ?? false))
            }
            next = Self.nextLink(r.value(forHTTPHeaderField: "Link"))
        }
        return (out, firstTag)
    }

    static func nextLink(_ header: String?) -> URL? {
        for part in (header ?? "").components(separatedBy: ",") where part.contains("rel=\"next\"") {
            if let a = part.firstIndex(of: "<"), let b = part.firstIndex(of: ">") {
                return URL(string: String(part[part.index(after: a)..<b]))
            }
        }
        return nil
    }

    /// Commits on the main branch that are not in `known`.
    /// Returns `replaceAll` when the branch was rewritten and the known list no longer fits.
    public func newCommits(in repo: Repo, known: Set<String>) async throws -> (commits: [RawCommit], replaceAll: Bool) {
        let q = """
        query($o:String!,$n:String!,$c:String,$k:Int!){repository(owner:$o,name:$n){defaultBranchRef{target{... on Commit{
        history(first:$k,after:$c){totalCount pageInfo{hasNextPage endCursor} nodes{oid committedDate message additions deletions
        author{name email user{login}}}}}}}}}
        """
        let owner = repo.fullName.components(separatedBy: "/")[0]
        var all: [RawCommit] = [], cursor: String?, page = 100, fresh = 0
        let iso = ISO8601DateFormatter()
        while true {
            var vars: [String: Any] = ["o": owner, "n": repo.name, "k": page]
            if let c = cursor { vars["c"] = c }
            let j: [String: Any]
            do { j = try await graphql(q, vars, what: repo.name) }
            catch LinkError.http(let code, _) where code >= 500 && page > 10 { page /= 2; continue }   // line counts can time out
            guard let r = j["repository"] as? [String: Any] else { throw LinkError.graphql("\(repo.name) not readable") }
            guard let b = r["defaultBranchRef"] as? [String: Any], let t = b["target"] as? [String: Any],
                  let h = t["history"] as? [String: Any], let nodes = h["nodes"] as? [[String: Any]] else { return ([], true) } // empty repo
            for n in nodes {
                guard let sha = n["oid"] as? String, let ds = n["committedDate"] as? String, let d = iso.date(from: ds) else { continue }
                let a = n["author"] as? [String: Any]
                all.append(RawCommit(sha: sha, time: d.timeIntervalSince1970, message: n["message"] as? String ?? "",
                    author: .init(name: a?["name"] as? String ?? "", email: a?["email"] as? String ?? "",
                                  login: (a?["user"] as? [String: Any])?["login"] as? String),
                    added: n["additions"] as? Int ?? 0, removed: n["deletions"] as? Int ?? 0))
                if !known.contains(sha) { fresh += 1 }
            }
            let total = h["totalCount"] as? Int ?? 0
            // A merge can bring in commits dated before the last known one, so count them instead of stopping at a date.
            if !known.isEmpty && fresh == total - known.count { return (all.filter { !known.contains($0.sha) }, false) }
            let info = h["pageInfo"] as? [String: Any]
            guard info?["hasNextPage"] as? Bool == true, let c = info?["endCursor"] as? String else { return (all, true) }
            cursor = c
        }
    }

    private func graphql(_ q: String, _ vars: [String: Any], what: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://api.github.com/graphql")!)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": q, "variables": vars])
        let (d, _) = try await send(req, what: what)
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        if let e = j?["errors"] as? [[String: Any]], let m = e.first?["message"] as? String {
            if (e.first?["type"] as? String) == "RATE_LIMITED" { throw LinkError.rateLimited(600) }
            throw LinkError.graphql(m)
        }
        return j?["data"] as? [String: Any] ?? [:]
    }
}
