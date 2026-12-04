import Foundation

/// What the blocker does on instagram.com, in the app's DMs tab and in Safari. Same rules as the
/// Android app's InstagramHandler (DMs and your own profile only) and the Chrome extension.
struct WebRules: Codable, Equatable {
    var myHandle: String = ""
    var allowedHandles: [String] = []
    var blockHome = true
    var blockReelsTab = true
    var blockExplore = true
    var blockSearch = true
    /// Stories from anyone but you.
    var blockStories = true
    /// Any reel whose author is not you or on the allowed list.
    var blockOtherReels = true
    /// A reel a friend sends in DMs plays once, with scrolling dead. Off: it never plays.
    var dmReelsOnce = false
    /// youtube.com/shorts in Safari opens as a normal video, the Shorts shelves are hidden.
    var blockShorts = true

    init() {}

    // Every field optional on the way in, so a rule added later never wipes saved ones.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WebRules()
        myHandle = try c.decodeIfPresent(String.self, forKey: .myHandle) ?? d.myHandle
        allowedHandles = try c.decodeIfPresent([String].self, forKey: .allowedHandles) ?? d.allowedHandles
        blockHome = try c.decodeIfPresent(Bool.self, forKey: .blockHome) ?? d.blockHome
        blockReelsTab = try c.decodeIfPresent(Bool.self, forKey: .blockReelsTab) ?? d.blockReelsTab
        blockExplore = try c.decodeIfPresent(Bool.self, forKey: .blockExplore) ?? d.blockExplore
        blockSearch = try c.decodeIfPresent(Bool.self, forKey: .blockSearch) ?? d.blockSearch
        blockStories = try c.decodeIfPresent(Bool.self, forKey: .blockStories) ?? d.blockStories
        blockOtherReels = try c.decodeIfPresent(Bool.self, forKey: .blockOtherReels) ?? d.blockOtherReels
        dmReelsOnce = try c.decodeIfPresent(Bool.self, forKey: .dmReelsOnce) ?? d.dmReelsOnce
        blockShorts = try c.decodeIfPresent(Bool.self, forKey: .blockShorts) ?? d.blockShorts
    }

    /// True when `self` lets through anything `old` blocked. Strict mode refuses those changes.
    func isLooser(than old: WebRules) -> Bool {
        let blocks: [KeyPath<WebRules, Bool>] = [\.blockHome, \.blockReelsTab, \.blockExplore, \.blockSearch,
                                                  \.blockStories, \.blockOtherReels, \.blockShorts]
        if blocks.contains(where: { old[keyPath: $0] && !self[keyPath: $0] }) { return true }
        if dmReelsOnce && !old.dmReelsOnce { return true }
        if !Set(allowedHandles).isSubset(of: Set(old.allowedHandles)) { return true }
        if !old.myHandle.isEmpty && myHandle != old.myHandle { return true }
        return false
    }

    /// The rules as plain JSON for the blocker script.
    var json: String {
        guard let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    /// @ signs, full profile links and stray spaces all mean the same handle.
    static func normHandle(_ raw: String) -> String {
        var v = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://www.instagram.com/", "http://www.instagram.com/", "https://instagram.com/", "instagram.com/", "www.instagram.com/", "@"] {
            if v.hasPrefix(prefix) { v.removeFirst(prefix.count) }
        }
        if let cut = v.firstIndex(where: { "/?#".contains($0) }) { v = String(v[..<cut]) }
        let ok = !v.isEmpty && v.count <= 30 && v.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" } && v.allSatisfy(\.isASCII)
        return ok ? v : ""
    }
}

/// Strict mode: until the end date nothing can be loosened, the lock cannot be switched off and
/// no app can be deleted. Same idea as Strict(on, untilMs) on Android.
struct Strict: Codable, Equatable {
    var until: Date?
    var startedAt: Date?

    func active(_ now: Date = Date()) -> Bool {
        guard let until else { return false }
        return until > now
    }
}

/// Blocks per day, newest last. Kinds: home, reels, reel, explore, search, stories, shorts, app.
struct Stats: Codable {
    struct Day: Codable {
        var day: String
        var counts: [String: Int]
        var total: Int { counts.values.reduce(0, +) }
    }

    var days: [Day] = []
    var allTime: Int = 0
    var lastAppShieldAt: Date?

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    mutating func add(_ what: String, at now: Date = Date()) {
        let kind = what.split(separator: ":").last.map(String.init) ?? what
        let k = Stats.key(now)
        if days.last?.day != k { days.append(Day(day: k, counts: [:])) }
        days[days.count - 1].counts[kind, default: 0] += 1
        allTime += 1
        if days.count > 60 { days.removeFirst(days.count - 60) }
    }

    func day(_ d: Date) -> Day {
        let k = Stats.key(d)
        return days.last(where: { $0.day == k }) ?? Day(day: k, counts: [:])
    }

    /// The last seven days, oldest first, for the bar chart.
    func week(endingAt now: Date = Date()) -> [(date: Date, total: Int)] {
        (0..<7).reversed().compactMap { back in
            guard let d = Calendar.current.date(byAdding: .day, value: -back, to: now) else { return nil }
            return (d, day(d).total)
        }
    }
}

enum BlockKind: String, CaseIterable {
    case app, whatsapp, reels, reel, home, stories, explore, search, shorts

    var label: String {
        switch self {
        case .app: return "Instagram app"
        case .whatsapp: return "WhatsApp"
        case .reels: return "Reels tab"
        case .reel: return "Reels"
        case .home: return "Feed"
        case .stories: return "Stories"
        case .explore: return "Explore"
        case .search: return "Search"
        case .shorts: return "Shorts"
        }
    }
}
