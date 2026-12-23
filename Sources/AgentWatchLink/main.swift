import Foundation
import SaverCore
import LinkCore

// Agent Watch Link: the standing connection.
//   AgentWatchLink run     stay connected (what the login item runs)
//   AgentWatchLink once    one check, then stop
//   AgentWatchLink status  say how the connection is doing
//   AgentWatchLink key     save a read-only GitHub key in the Keychain; `key remove` deletes it

setvbuf(stdout, nil, _IOLBF, 0)

func log(_ s: String) {
    let f = ISO8601DateFormatter(); f.timeZone = .current
    print("\(f.string(from: Date())) \(s)")
}

struct Outcome { var changed = false; var newCommits = 0; var failed: [String] = [] }

/// One check. Saves after every repository, so an interrupted first read picks up where it stopped.
func check(_ gh: GitHub, _ state: inout LinkState) async throws -> Outcome {
    var out = Outcome()
    guard let answer = try await gh.repos(etag: state.etag) else { return out }   // 304: nothing new
    if state.owner.isEmpty { state.owner = try await gh.login() }
    let live = answer.repos.filter { !$0.fork }
    let liveIDs = Set(live.map { String($0.id) })
    for id in state.repos.keys where !liveIDs.contains(id) { state.repos[id] = nil; out.changed = true }

    for r in live {
        let id = String(r.id), old = state.repos[id]
        if old?.name != nil, old!.name != r.name { state.repos[id]!.name = r.name; out.changed = true }
        if old?.pushedAt == r.pushedAt { continue }
        do {
            let known = Set((old?.commits ?? []).map(\.sha))
            let got = try await gh.newCommits(in: r, known: known)
            let fresh = got.commits.map { c in
                LinkState.Commit(sha: c.sha, time: c.time, agent: Attribution.agent(inMessage: c.message), added: c.added, removed: c.removed,
                                 own: Attribution.isOwn(c.author, owner: state.owner, ownerEmails: []))
            }
            let added = fresh.filter { !known.contains($0.sha) }
            state.repos[id] = .init(name: r.name, pushedAt: r.pushedAt, commits: got.replaceAll ? fresh : (old?.commits ?? []) + fresh)
            if !added.isEmpty { log("\(r.name): \(added.count) new"); out.newCommits += added.count }
            out.changed = true
            try Store.write(state, to: Store.stateURL)
        } catch let e as LinkError {
            switch e {
            case .unauthorized, .rateLimited, .noToken: throw e
            default: out.failed.append(r.name); log("\(r.name): \(e)")
            }
        }
    }
    // Keep the old tag while anything failed, so the next check asks for the list again.
    state.etag = out.failed.isEmpty ? answer.etag : nil
    try Store.write(state, to: Store.stateURL)
    return out
}

func publish(_ state: LinkState) throws {
    let feed = state.feed()
    if Store.read(Feed.self, from: Store.feedURL) != feed { try Store.write(feed, to: Store.feedURL) }
}

/// `lastCheck` is the last time GitHub actually answered, so an outage shows how old the picture is.
func save(ok: Bool, _ note: String) {
    let last = ok ? Date().timeIntervalSince1970 : Store.read(LinkStatus.self, from: Store.statusURL)?.lastCheck ?? 0
    try? Store.write(LinkStatus(lastCheck: last, ok: ok, note: note), to: Store.statusURL)
}

func single() -> Bool {
    try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let fd = open(Store.folder.appendingPathComponent("link.lock").path, O_CREAT | O_RDWR, 0o600)
    return fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0   // held until the process ends
}

let command = CommandLine.arguments.dropFirst().first ?? "run"

switch command {
case "status":
    guard let s = Store.read(LinkStatus.self, from: Store.statusURL) else { print("Agent Watch Link has not run yet."); exit(1) }
    let age = Int(Date().timeIntervalSince1970 - s.lastCheck)
    let f = Store.read(Feed.self, from: Store.feedURL) ?? .empty
    print("\(s.ok ? "Connected" : "Not connected"). GitHub last answered \(age < 5400 ? "\(age / 60) min" : "\(age / 3600) h") ago. It checks every \(Int(Schedule.every / 3600)) hours. \(s.note)")
    print("\(f.commits.count) commits in \(f.projects.count) projects.")
    exit(s.ok && Double(age) < Schedule.quiet ? 0 : 1)

case "once", "run":
    guard single() else { print("Agent Watch Link is already running."); exit(command == "once" ? 1 : 0) }
    let gh = GitHub()
    var state = Store.read(LinkState.self, from: Store.stateURL) ?? LinkState()
    var lastError = ""
    log("Agent Watch Link started")
    var next = command == "once" ? 0 : Schedule.first(after: Store.read(LinkStatus.self, from: Store.statusURL), now: Date().timeIntervalSince1970)
    while true {
        // Looks at the clock once a minute, without going online, so a check that fell due while the Mac slept runs soon after it wakes.
        while Date().timeIntervalSince1970 < next { try? await Task.sleep(nanoseconds: 60_000_000_000) }
        var wait = Schedule.every
        do {
            let o = try await check(gh, &state)
            try publish(state)
            if !o.failed.isEmpty { wait = Schedule.retry }
            save(ok: o.failed.isEmpty, o.failed.isEmpty ? "" : "Could not read \(o.failed.joined(separator: ", ")).")
            if !lastError.isEmpty { log("connected again"); lastError = "" }
        } catch {
            wait = Schedule.retry
            if case LinkError.unauthorized = error { gh.forgetToken() }
            if case LinkError.noToken = error { gh.forgetToken() }
            if case LinkError.rateLimited(let s) = error { wait = max(Schedule.retry, s) }
            let text = (error as? LinkError)?.description ?? (error as? SignIn.Trouble)?.description ?? error.localizedDescription
            if text != lastError { log(text); lastError = text }   // one line per outage, not one a try
            try? publish(state)
            save(ok: false, text)
            if command == "once" { exit(1) }
        }
        if command == "once" { break }
        next = Date().timeIntervalSince1970 + wait
    }

case "key":
    if CommandLine.arguments.dropFirst(2).first == "remove" { print(SavedKey.remove() ? "Key removed." : "There was no saved key."); exit(0) }
    guard let c = getpass("Paste the key, then press Return (it stays hidden): ") else { exit(1) }
    let key = String(cString: c).trimmingCharacters(in: .whitespacesAndNewlines)
    guard key.hasPrefix("github_pat_") else { print("That is not a fine-grained key. Those start with github_pat_ and are the only kind that can be read-only."); exit(1) }
    guard SavedKey.save(key) else { print("The Keychain did not accept the key."); exit(1) }
    print("Saved in your Keychain.")

default:
    print("Use: AgentWatchLink run | once | status | key"); exit(2)
}
