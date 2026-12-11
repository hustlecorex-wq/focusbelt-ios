import Foundation
import ManagedSettings

/// The WhatsApp gate: the same rules as the Android Focus Belt (MindfulGateHandler) and the PC's
/// Focus Guard (gate.js). WhatsApp stays locked. To open it you breathe, say who it is for and
/// why, an AI checks the reason, and it opens for 10 minutes. Five opens a day, shut before 08:00,
/// the same reason works twice a day at most. An emergency door works any time: no AI, a one
/// minute wait, three minutes open, twice a day.
struct WAPerson: Codable, Hashable, Identifiable {
    var name: String
    /// International number, digits only (420777123456). What whatsapp://send?phone= wants.
    var phone: String
    var id: String { phone }

    /// "+420 777 123 456", "00420...", "777 123 456" all become digits with a country code.
    /// A number without one gets the phone's own country code.
    static func normPhone(_ raw: String, region: String? = Locale.current.region?.identifier) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = t.filter(\.isASCII).filter(\.isNumber)
        if t.hasPrefix("+") { return digits }
        if digits.hasPrefix("00") { return String(digits.dropFirst(2)) }
        guard !digits.isEmpty else { return "" }
        let local = digits.hasPrefix("0") ? String(digits.dropFirst()) : digits
        return (callingCode[region ?? "CZ"] ?? "420") + local
    }

    private static let callingCode: [String: String] = [
        "CZ": "420", "SK": "421", "NL": "31", "BE": "32", "DE": "49", "AT": "43", "PL": "48",
        "GB": "44", "IE": "353", "FR": "33", "ES": "34", "IT": "39", "US": "1", "CA": "1",
    ]
}

/// One line of the gate's history: an open, an emergency, or a refused reason.
struct WAEntry: Codable, Hashable {
    var at: Date
    var who: String
    var reason: String
    /// open, emergency, refused
    var kind: String
    /// True when the AI could not be reached and the reason went through unchecked.
    var unchecked = false
}

struct WAGate: Codable, Equatable {
    var on = false
    var maxOpens = 5
    /// Minutes after midnight before which nothing but the emergency door opens it. 0 = no lock.
    var lockUntilMin = 480
    var allowMin = 10
    var people: [WAPerson] = []

    var day = ""
    var opens = 0
    var emergencies = 0
    var reasons: [String] = []
    /// While set and in the future, WhatsApp is open.
    var openUntil: Date?
    var history: [WAEntry] = []

    static let minWords = 5
    static let maxSameReason = 2
    static let maxEmergencies = 2
    static let emergencyMin = 3
    static let emergencyWait = 60

    init() {}

    // Every field optional on the way in, so a field added later never wipes saved ones.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WAGate()
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? d.on
        maxOpens = try c.decodeIfPresent(Int.self, forKey: .maxOpens) ?? d.maxOpens
        lockUntilMin = try c.decodeIfPresent(Int.self, forKey: .lockUntilMin) ?? d.lockUntilMin
        allowMin = try c.decodeIfPresent(Int.self, forKey: .allowMin) ?? d.allowMin
        people = try c.decodeIfPresent([WAPerson].self, forKey: .people) ?? d.people
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? d.day
        opens = try c.decodeIfPresent(Int.self, forKey: .opens) ?? d.opens
        emergencies = try c.decodeIfPresent(Int.self, forKey: .emergencies) ?? d.emergencies
        reasons = try c.decodeIfPresent([String].self, forKey: .reasons) ?? d.reasons
        openUntil = try c.decodeIfPresent(Date.self, forKey: .openUntil)
        history = try c.decodeIfPresent([WAEntry].self, forKey: .history) ?? d.history
    }

    // MARK: - The day

    /// A new day starts with a full count.
    mutating func roll(_ now: Date = Date()) {
        let k = Stats.key(now)
        guard day != k else { return }
        day = k
        opens = 0
        emergencies = 0
        reasons = []
    }

    func opensLeft(_ now: Date = Date()) -> Int {
        var g = self
        g.roll(now)
        return max(0, g.maxOpens - g.opens)
    }

    func emergenciesLeft(_ now: Date = Date()) -> Int {
        var g = self
        g.roll(now)
        return max(0, Self.maxEmergencies - g.emergencies)
    }

    func isOpen(_ now: Date = Date()) -> Bool {
        (openUntil ?? .distantPast) > now
    }

    func today(_ now: Date = Date()) -> [WAEntry] {
        let k = Stats.key(now)
        return history.filter { Stats.key($0.at) == k }
    }

    /// Why only the emergency door opens it right now, or nil when a reason may open it.
    func shut(_ now: Date = Date()) -> String? {
        if beforeLock(now) {
            return "WhatsApp opens at \(Self.clock(lockUntilMin)). Mornings are yours."
        }
        if opensLeft(now) == 0 {
            return "You used all \(maxOpens) opens today. WhatsApp opens again tomorrow."
        }
        return nil
    }

    /// Still inside the morning lock.
    func beforeLock(_ now: Date = Date()) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return lockUntilMin > 0 && (c.hour ?? 0) * 60 + (c.minute ?? 0) < lockUntilMin
    }

    static func clock(_ min: Int) -> String {
        String(format: "%02d:%02d", min / 60, min % 60)
    }

    // MARK: - Recording

    mutating func noteOpen(who: String, reason: String, unchecked: Bool, now: Date = Date()) {
        roll(now)
        opens += 1
        reasons.append(String(reason.prefix(400)))
        openUntil = now.addingTimeInterval(TimeInterval(allowMin * 60))
        log(WAEntry(at: now, who: who, reason: reason, kind: "open", unchecked: unchecked))
    }

    mutating func noteEmergency(now: Date = Date()) {
        roll(now)
        emergencies += 1
        openUntil = now.addingTimeInterval(TimeInterval(Self.emergencyMin * 60))
        log(WAEntry(at: now, who: "", reason: "Emergency", kind: "emergency"))
    }

    mutating func noteRefused(who: String, reason: String, now: Date = Date()) {
        roll(now)
        log(WAEntry(at: now, who: who, reason: reason, kind: "refused"))
    }

    private mutating func log(_ e: WAEntry) {
        history.append(e)
        if history.count > 200 { history.removeFirst(history.count - 200) }
    }

    // MARK: - Strict mode

    /// True when `self` lets WhatsApp open more easily than `old`. Strict mode refuses those.
    func isLooser(than old: WAGate) -> Bool {
        (old.on && !on) || maxOpens > old.maxOpens || allowMin > old.allowMin
            || (old.lockUntilMin > 0 && (lockUntilMin == 0 || lockUntilMin < old.lockUntilMin))
    }

    // MARK: - The reason

    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// A real sentence: five words, twenty letters, three different words. "aaaa aaaa aaaa" is not.
    static func isRealSentence(_ text: String) -> Bool {
        let w = words(text)
        guard w.count >= minWords, text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20 else { return false }
        let distinct = Set(w.map { $0.lowercased().trimmingCharacters(in: CharacterSet.letters.union(.decimalDigits).inverted) })
        return distinct.count >= 3
    }

    /// Lower-case letters and digits only: "Ask Tom!" and "ask  tom" are the same words.
    static func reasonWords(_ text: String) -> [String] {
        var out: [String] = []
        var word = ""
        for ch in text.lowercased() {
            if ch.isLetter || ch.isNumber {
                word.append(ch)
            } else if !word.isEmpty {
                out.append(word)
                word = ""
            }
        }
        if !word.isEmpty { out.append(word) }
        return out
    }

    /// The same reason again: identical once case and punctuation are gone, or so close that only a
    /// word or two changed. Two honestly different reasons share too little to match.
    static func sameReason(_ a: String, _ b: String) -> Bool {
        let x = reasonWords(a), y = reasonWords(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        let sx = Set(x), sy = Set(y)
        guard sx.count >= 3, sy.count >= 3 else { return false }
        let shared = sx.intersection(sy).count
        return Double(shared) / Double(sx.count + sy.count - shared) >= 0.8
    }

    func timesUsed(_ reason: String, _ now: Date = Date()) -> Int {
        var g = self
        g.roll(now)
        return g.reasons.filter { Self.sameReason($0, reason) }.count
    }
}

extension ManagedSettingsStore.Name {
    /// Its own store, so opening WhatsApp never touches the Instagram lock.
    static let whatsapp = Self("focusBeltWhatsApp")
}

/// The Screen Time side of the gate. Called from the app, the lock screen buttons and the monitor
/// that closes WhatsApp again when its time is up.
enum WALock {
    static var store: ManagedSettingsStore { ManagedSettingsStore(named: .whatsapp) }

    /// Makes the system match what is saved. Safe to call any time: an open whose time ran out is
    /// closed here too, so the app catches what the monitor missed.
    static func sync(now: Date = Date()) {
        let g = Vault.waGate
        let tokens = Vault.waTokens
        if g.on && !tokens.isEmpty && !g.isOpen(now) && WAWhere.locksHere(now) {
            store.shield.applications = tokens
        } else {
            store.shield.applications = nil
        }
    }

    /// Time is up (or he pressed "Lock it now").
    static func lockNow() {
        var g = Vault.waGate
        g.openUntil = nil
        Vault.waGate = g
        sync()
    }

    /// The picked WhatsApp, or a token the lock screen saw on WhatsApp's own bundle ID. The button
    /// handler only gets the token, so both lists count.
    static func isWhatsApp(_ token: ApplicationToken) -> Bool {
        Vault.waTokens.contains(token) || (Vault.load("waSeenTokens", as: [ApplicationToken].self) ?? []).contains(token)
    }

    /// Called by the lock screen, which knows the bundle ID.
    static func remember(_ token: ApplicationToken) {
        var all = Vault.load("waSeenTokens", as: [ApplicationToken].self) ?? []
        guard !all.contains(token) else { return }
        all.append(token)
        Vault.save("waSeenTokens", Array(all.suffix(4)))
    }

    /// When the Shortcuts automation last ran the gate intent. Set means the instant route works.
    static var instantSeenAt: Date? {
        get { Vault.load("waInstantSeen", as: Date.self) }
        set { Vault.save("waInstantSeen", newValue) }
    }

    static let bundleIDs: Set<String> = ["net.whatsapp.WhatsApp", "net.whatsapp.WhatsAppSMB"]
}

// MARK: - Where it locks

/// A saved home: the centre of the circle where the WhatsApp lock holds.
struct WAHome: Codable, Equatable {
    var lat: Double
    var lon: Double
    /// Metres. Region monitoring is reliable from about 100 m, so the circle is a little wider.
    static let radius: Double = 150
}

/// A moved home that only counts after a day: otherwise moving home is the way to switch the lock off.
struct WAPendingHome: Codable, Equatable {
    var home: WAHome
    var from: Date
}

enum WAPlace: String, Codable { case home, gym, school, away }

/// A circle on the map. The gym and the school come from the build as "lat,lon,radius", never
/// from the source: this folder is copied to a public build mirror.
struct WACircle: Equatable {
    var lat: Double
    var lon: Double
    var radius: Double

    init(lat: Double, lon: Double, radius: Double) {
        self.lat = lat
        self.lon = lon
        self.radius = radius
    }

    init?(_ text: String?) {
        let n = (text ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard n.count == 3, n[2] > 0 else { return nil }
        self.init(lat: n[0], lon: n[1], radius: n[2])
    }
}

struct WAPlaceFix: Codable, Equatable {
    var place: WAPlace
    var at: Date
}

/// Where the WhatsApp lock runs: at home and at the gym. At school and everywhere else WhatsApp
/// opens freely. With no home saved it holds everywhere except at school. Anything unsure (no
/// position yet, location switched off) counts as locked, so the lock never drops by accident. The
/// place is worked out on the phone (geofences and location changes in the app) and never sent
/// anywhere.
enum WAWhere {
    static let moveWait: TimeInterval = 24 * 3600

    /// The home in force. A moved home whose day has passed takes over here.
    static func home(_ now: Date = Date()) -> WAHome? {
        if let next = nextHome, now >= next.from {
            Vault.save("waHome", next.home)
            Vault.save("waNextHome", nil as WAPendingHome?)
            // The last place was judged against the old home.
            Vault.save("waPlace", nil as WAPlaceFix?)
            inside[WAPlace.home.rawValue] = nil
            return next.home
        }
        return Vault.load("waHome", as: WAHome.self)
    }

    static var nextHome: WAPendingHome? {
        Vault.load("waNextHome", as: WAPendingHome.self)
    }

    static var fix: WAPlaceFix? {
        get { Vault.load("waPlace", as: WAPlaceFix.self) }
        set { Vault.save("waPlace", newValue) }
    }

    /// The first home counts at once. A new one waits a day. Returns when it counts.
    @discardableResult
    static func setHome(_ h: WAHome, now: Date = Date()) -> Date {
        guard home(now) != nil else {
            Vault.save("waHome", h)
            Vault.save("waNextHome", nil as WAPendingHome?)
            inside[WAPlace.home.rawValue] = true
            fix = WAPlaceFix(place: .home, at: now)
            return now
        }
        let from = now.addingTimeInterval(moveWait)
        Vault.save("waNextHome", WAPendingHome(home: h, from: from))
        return from
    }

    static func cancelMove() {
        Vault.save("waNextHome", nil as WAPendingHome?)
    }

    /// What each circle last said: true inside, false outside, missing when not known yet.
    static var inside: [String: Bool] {
        get { Vault.load("waInside", as: [String: Bool].self) ?? [:] }
        set { Vault.save("waInside", newValue) }
    }

    /// Where the phone is, from what the watched circles said. Home and gym win over school, so a
    /// circle that overlaps never opens the lock. Nil while it cannot tell: the last place stands.
    static func place(from inside: [String: Bool], watched: [WAPlace]) -> WAPlace? {
        for p in [WAPlace.home, .gym, .school] where watched.contains(p) && inside[p.rawValue] == true {
            return p
        }
        return watched.allSatisfy { inside[$0.rawValue] == false } ? .away : nil
    }

    /// True when the WhatsApp lock should hold where the phone is now.
    static func locksHere(_ now: Date = Date()) -> Bool {
        switch fix?.place {
        case .school: return false
        case .away: return home(now) == nil
        case .home, .gym, nil: return true
        }
    }

    /// Somewhere WhatsApp is free.
    static func away(_ now: Date = Date()) -> Bool { !locksHere(now) }
}
