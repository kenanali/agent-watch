import Foundation

/// Which colour a commit gets. Raw values are used by the shaders.
public enum Family: Int, Codable, CaseIterable {
    case opus = 0, fable = 1, sonnet = 2, other = 3

    public var label: String {
        switch self {
        case .opus: return "Opus"
        case .fable: return "Fable"
        case .sonnet: return "Sonnet"
        case .other: return "Automatic or unsigned"
        }
    }

    public init(agent: String) {
        if agent.hasPrefix("Opus") { self = .opus }
        else if agent.hasPrefix("Fable") { self = .fable }
        else if agent.hasPrefix("Sonnet") { self = .sonnet }
        else { self = .other }
    }
}

/// One commit as the screensaver sees it. There is deliberately no message field.
public struct FeedCommit: Codable, Equatable {
    public var sha: String
    public var time: Double        // seconds since 1970
    public var project: Int        // index into Feed.projects
    public var agent: String       // "Opus 5.5", or "" when no model signed it
    public var added: Int
    public var removed: Int

    public init(sha: String, time: Double, project: Int, agent: String, added: Int, removed: Int) {
        self.sha = sha; self.time = time; self.project = project
        self.agent = agent; self.added = added; self.removed = removed
    }

    public var family: Family { Family(agent: agent) }
    public var lines: Int { max(0, added) + max(0, removed) }
}

public struct Feed: Codable, Equatable {
    public var version = 1
    public var projects: [String]
    public var commits: [FeedCommit]   // oldest first

    public init(projects: [String], commits: [FeedCommit]) {
        self.projects = projects; self.commits = commits
    }
    public static let empty = Feed(projects: [], commits: [])
}

/// Written by GitHub Link after every check, so the screen can say whether the connection is up.
public struct LinkStatus: Codable, Equatable {
    public var lastCheck: Double
    public var ok: Bool
    public var note: String
    public init(lastCheck: Double, ok: Bool, note: String) {
        self.lastCheck = lastCheck; self.ok = ok; self.note = note
    }
}

/// Hand-edited settings: show a project under another name, or not at all.
public struct SaverConfig: Codable, Equatable {
    public var rename: [String: String] = [:]
    public var hide: [String] = []
    public init(rename: [String: String] = [:], hide: [String] = []) { self.rename = rename; self.hide = hide }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rename = try c.decodeIfPresent([String: String].self, forKey: .rename) ?? [:]
        hide = try c.decodeIfPresent([String].self, forKey: .hide) ?? []
    }

    /// Hidden projects are removed and the remaining indexes are packed.
    public func apply(to feed: Feed) -> Feed {
        let hidden = Set(hide.map { $0.lowercased() })
        var map: [Int: Int] = [:]
        var names: [String] = []
        for (i, name) in feed.projects.enumerated() where !hidden.contains(name.lowercased()) {
            map[i] = names.count
            names.append(rename.first { $0.key.lowercased() == name.lowercased() }?.value ?? name)
        }
        let commits = feed.commits.compactMap { c -> FeedCommit? in
            guard let p = map[c.project] else { return nil }
            var c = c; c.project = p; return c
        }
        return Feed(projects: names, commits: commits)
    }
}

public enum Store {
    /// The login home. Inside the screensaver sandbox NSHomeDirectory() points at a container instead.
    public static var home: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }
    public static var folder: URL {
        if let o = ProcessInfo.processInfo.environment["GITHUB_SCREENSAVER_DATA"] {
            return URL(fileURLWithPath: o, isDirectory: true)
        }
        return home.appendingPathComponent("Library/Application Support/GitHub Screensaver", isDirectory: true)
    }
    public static var feedURL: URL { folder.appendingPathComponent("feed.json") }
    public static var statusURL: URL { folder.appendingPathComponent("status.json") }
    public static var configURL: URL { folder.appendingPathComponent("config.json") }
    public static var stateURL: URL { folder.appendingPathComponent("link-state.json") }

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        try e.encode(value).write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// The feed with the user's config applied. Nil when GitHub Link has never written one.
    public static func loadFeed() -> Feed? {
        guard let f = read(Feed.self, from: feedURL) else { return nil }
        return (read(SaverConfig.self, from: configURL) ?? SaverConfig()).apply(to: f)
    }

    /// Changes whenever the feed or the config is saved.
    public static func stamp() -> String {
        [feedURL, configURL].map { url in
            let a = try? FileManager.default.attributesOfItem(atPath: url.path)
            let t = (a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\(t)-\(a?[.size] as? Int ?? 0)"
        }.joined(separator: "|")
    }
}
