import Foundation

/// What Agent Watch Link remembers between checks. The feed the screen reads is built from this.
public struct LinkState: Codable, Equatable {
    public struct Commit: Codable, Equatable {
        public var sha: String, time: Double, agent: String, added: Int, removed: Int
        /// False for other people's commits. Kept so the count still matches GitHub's.
        public var own: Bool
        public init(sha: String, time: Double, agent: String, added: Int, removed: Int, own: Bool) {
            self.sha = sha; self.time = time; self.agent = agent; self.added = added; self.removed = removed; self.own = own
        }
    }
    public struct Repo: Codable, Equatable {
        public var name: String, pushedAt: String, commits: [Commit]
        public init(name: String, pushedAt: String, commits: [Commit]) { self.name = name; self.pushedAt = pushedAt; self.commits = commits }
    }
    public var etag: String?
    public var owner = ""
    public var repos: [String: Repo] = [:]   // keyed by GitHub's repository id, which survives a rename
    public init() {}

    /// Projects ordered by first commit, each commit once, oldest first.
    public func feed() -> Feed {
        var seen = Set<String>()
        var rows: [(repo: String, c: Commit)] = []
        let ordered = repos.sorted {
            let a = $0.value.commits.map(\.time).min() ?? .infinity, b = $1.value.commits.map(\.time).min() ?? .infinity
            return a == b ? $0.key < $1.key : a < b
        }
        for (id, r) in ordered { for c in r.commits where c.own && seen.insert(c.sha).inserted { rows.append((id, c)) } }
        rows.sort { $0.c.time == $1.c.time ? $0.c.sha < $1.c.sha : $0.c.time < $1.c.time }
        var index: [String: Int] = [:], names: [String] = []
        let commits = rows.map { row -> FeedCommit in
            if index[row.repo] == nil { index[row.repo] = names.count; names.append(repos[row.repo]!.name) }
            return FeedCommit(sha: String(row.c.sha.prefix(10)), time: row.c.time, project: index[row.repo]!,
                              agent: row.c.agent, added: row.c.added, removed: row.c.removed)
        }
        return Feed(projects: names, commits: commits)
    }
}
