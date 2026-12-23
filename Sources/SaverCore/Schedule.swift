import Foundation

/// How often Agent Watch Link asks GitHub whether anything changed. Change `every` to check more or less often.
public enum Schedule {
    public static let every: Double = 6 * 3600
    /// After a check fails, such as when the Mac is offline, it tries again sooner.
    public static let retry: Double = 15 * 60
    /// Two missed checks. Past this, the screen says GitHub has gone quiet.
    public static let quiet: Double = 13 * 3600

    /// When the first check after starting is due. A restart does not cause an extra check if the last one worked and is recent.
    public static func first(after s: LinkStatus?, now: Double) -> Double {
        guard let s, s.ok, s.lastCheck <= now else { return now }
        return max(now, s.lastCheck + every)
    }
}
