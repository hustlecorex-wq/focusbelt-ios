import Combine
import CoreLocation
import FamilyControls
import Foundation
import SwiftUI
import UIKit
import UserNotifications

enum Tab: Hashable { case today, dms, rules }

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var tab: Tab = .today
    @Published private(set) var screenTime: AuthorizationStatus = .notDetermined
    @Published private(set) var notifications: UNAuthorizationStatus = .notDetermined
    @Published private(set) var rules = Vault.rules
    @Published private(set) var strict = Vault.strict
    @Published private(set) var lockOn = Vault.lockOn
    @Published private(set) var uninstallLock = Vault.uninstallLock
    @Published private(set) var selection = Locks.selection
    @Published private(set) var stats = Vault.stats
    @Published private(set) var safariSeenAt = Vault.safariSeenAt
    @Published private(set) var wa = Vault.waGate
    @Published private(set) var waSelection = Locks.waSelection
    /// The WhatsApp gate, drawn over everything.
    @Published var gateShown = false
    /// A new value starts the gate over (a new breath) even when it is already up.
    @Published private(set) var gateRun = UUID()
    @Published private(set) var instantSeenAt = WALock.instantSeenAt
    /// The saved home, a move waiting its day, where the phone is and whether WhatsApp is free there.
    @Published private(set) var waHome = WAWhere.home()
    @Published private(set) var waNextHome = WAWhere.nextHome
    @Published private(set) var waAway = false
    @Published private(set) var waPlace: WAPlace?
    @Published private(set) var location: CLAuthorizationStatus = .notDetermined
    @Published private(set) var preciseLocation = true
    /// Waiting for a position to save as home.
    @Published private(set) var findingHome = false
    /// "Save home" was tapped before location was allowed: carry on once it is.
    private var homeAfterAuth = false
    /// Asked for while the app was still in the background: shown once the screen is up.
    private var gateAskedAt: Date?
    /// CI screenshots only: `-fbDemo today|breath|form|shut|open|emergency`. Never set on a phone.
    let demo: String? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-fbDemo"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()
    /// A refused change, said once in an alert.
    @Published var refusal: String?

    private var bag = Set<AnyCancellable>()

    private init() {
        if let demo {
            wa = Self.demoGate(demo == "away" || demo == "rules" ? "today" : demo)
            gateShown = !["today", "away", "rules"].contains(demo)
            if demo == "away" || demo == "rules" {
                waHome = WAHome(lat: 50.0901, lon: 14.4004)
                location = .authorizedAlways
            }
            if demo == "rules" { tab = .rules }
        }
        screenTime = AuthorizationCenter.shared.authorizationStatus
        AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.screenTime = $0 }
            .store(in: &bag)
    }

    // MARK: - Derived

    var screenTimeOK: Bool { demo != nil || screenTime == .approved }
    var hasPick: Bool { !Locks.isEmpty(selection) }
    var notificationsOK: Bool { demo != nil || notifications == .authorized || notifications == .provisional || notifications == .ephemeral }
    var safariOK: Bool { safariSeenAt != nil }
    var handleSet: Bool { !rules.myHandle.isEmpty }
    var holding: Bool { lockOn && hasPick && screenTimeOK }
    var setupDone: Bool { screenTimeOK && hasPick && lockOn }
    var waPicked: Bool { demo != nil || !waSelection.applicationTokens.isEmpty }
    var notificationsDenied: Bool { demo == nil && notifications == .denied }
    var waHolding: Bool { wa.on && waPicked && screenTimeOK }
    /// The geofence only wakes the app with Always: without it leaving home goes unnoticed until
    /// the app is opened.
    var locationAlways: Bool { location == .authorizedAlways }

    // MARK: - Refresh

    func refresh() {
        rules = Vault.rules
        strict = Vault.strict
        lockOn = Vault.lockOn
        uninstallLock = Vault.uninstallLock
        selection = Locks.selection
        stats = Vault.stats
        safariSeenAt = Vault.safariSeenAt
        waSelection = Locks.waSelection
        instantSeenAt = WALock.instantSeenAt
        if demo == nil {
            var g = Vault.waGate
            g.roll()
            wa = g
            readPlace()
        } else {
            waAway = demo == "away"
        }
        if strict.until != nil && !strict.active() {
            // Strict ran out: clear it so the no-delete rule lifts.
            Vault.strict = Strict()
            strict = Strict()
        }
        Locks.sync()
        Task {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            self.notifications = s.authorizationStatus
        }
    }

    // MARK: - Setup

    func askScreenTime() {
        Task {
            try? await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            self.screenTime = AuthorizationCenter.shared.authorizationStatus
        }
    }

    func askNotifications() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            refresh()
        }
    }

    // MARK: - Changes (strict mode only lets them get stricter)

    func setSelection(_ new: FamilyActivitySelection) {
        if strict.active() && !Locks.covers(new, selection) {
            refuse("Strict mode is on. You can lock more apps, not fewer.")
            return
        }
        Locks.selection = new
        selection = new
        if !Locks.isEmpty(new) && !lockOn {
            Vault.lockOn = true
            lockOn = true
        }
        Locks.sync()
    }

    func setLock(_ on: Bool) {
        if !on && strict.active() {
            refuse("Strict mode is on until \(Fmt.until(strict.until ?? Date())). The lock stays.")
            return
        }
        Vault.lockOn = on
        lockOn = on
        Locks.sync()
    }

    func update(_ change: (inout WebRules) -> Void) {
        var next = rules
        change(&next)
        next.myHandle = WebRules.normHandle(next.myHandle)
        next.allowedHandles = Array(Set(next.allowedHandles.map(WebRules.normHandle).filter { !$0.isEmpty })).sorted()
        guard next != rules else { return }
        if strict.active() && next.isLooser(than: rules) {
            refuse("Strict mode is on. Rules can get stricter, not looser.")
            return
        }
        Vault.rules = next
        rules = next
        DMWeb.shared.apply(next)
    }

    func startStrict(for seconds: TimeInterval) {
        let now = Date()
        let until = max(strict.until ?? now, now).addingTimeInterval(seconds)
        let s = Strict(until: until, startedAt: strict.active() ? strict.startedAt : now)
        Vault.strict = s
        strict = s
        // Strict means the lock is on.
        if hasPick {
            Vault.lockOn = true
            lockOn = true
        }
        Locks.sync()
    }

    /// One way on purpose: there is no call that takes it off again.
    func lockUninstall() {
        guard screenTimeOK, demo == nil else { return }
        Vault.uninstallLock = true
        uninstallLock = true
        Locks.sync()
    }

    func note(_ what: String) {
        Vault.record(what)
        stats = Vault.stats
    }

    // MARK: - WhatsApp gate

    func setWASelection(_ new: FamilyActivitySelection) {
        if strict.active() && !waSelection.applicationTokens.isSubset(of: new.applicationTokens) {
            refuse("Strict mode is on. WhatsApp stays locked.")
            return
        }
        Locks.waSelection = new
        waSelection = new
        if !new.applicationTokens.isEmpty && !wa.on {
            var g = Vault.waGate
            g.on = true
            Vault.waGate = g
            wa = g
        }
        Locks.sync()
        // "I need it" on the lock screen works through a notification: ask now, not when it is needed.
        if !new.applicationTokens.isEmpty && notifications == .notDetermined { askNotifications() }
    }

    // MARK: - Showing the gate

    /// The automation, the notification or the focusbelt://whatsapp link asked for the gate.
    func requestGate() {
        // Where WhatsApp is not locked: no breath, no open spent.
        if demo == nil && WAWhere.away() {
            openURL(nil)
            return
        }
        gateAskedAt = Date()
        if UIApplication.shared.applicationState == .active {
            showGate()
        } else {
            // Coming to the front right now: catch it once the screen is up.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                if gateAskedAt != nil && UIApplication.shared.applicationState == .active { showGate() }
            }
        }
    }

    /// Up at once, no slide: the breath is the first thing on screen.
    func showGate() {
        gateAskedAt = nil
        gateRun = UUID()
        gateShown = true
    }

    func hideGate() {
        withAnimation(.easeOut(duration: 0.25)) { gateShown = false }
    }

    /// The app came to the front.
    func sceneActive() {
        refresh()
        // A fresh position each time the app opens, also without Always.
        if demo == nil { HomeWatch.shared.requestFix() }
        if let at = gateAskedAt, Date().timeIntervalSince(at) < 30 { showGate() }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
    }

    func openShortcuts() {
        if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
    }

    func updateWA(_ change: (inout WAGate) -> Void) {
        let old = Vault.waGate
        var next = old
        change(&next)
        guard next != old else { return }
        if strict.active() && next.isLooser(than: old) {
            refuse("Strict mode is on. The WhatsApp gate can get stricter, not looser.")
            return
        }
        Vault.waGate = next
        wa = next
        WALock.sync()
    }

    /// Checks the reason and opens WhatsApp. Returns what to tell him when it stays shut.
    func openWhatsApp(for person: WAPerson?, reason: String) async -> String? {
        var g = Vault.waGate
        g.roll()
        if let shut = g.shut() { return shut }
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard WAGate.isRealSentence(text) else {
            return "Write a real sentence: at least \(WAGate.minWords) words saying who and why."
        }
        if g.timesUsed(text) >= WAGate.maxSameReason {
            return "You already used that reason \(WAGate.maxSameReason) times today. Say what is different this time."
        }
        let who = person?.name ?? ""
        switch await ReasonJudge.check(who: who, reason: text) {
        case .refused(let why):
            var r = Vault.waGate
            r.noteRefused(who: who, reason: text)
            Vault.waGate = r
            wa = r
            return why
        case .ok(let unchecked):
            var n = Vault.waGate
            n.noteOpen(who: who, reason: text, unchecked: unchecked)
            Vault.waGate = n
            wa = n
            launch(minutes: n.allowMin, person: person)
            return nil
        }
    }

    /// The emergency door: no AI and no reason, after the one minute wait the gate already made.
    func emergencyOpen() {
        var g = Vault.waGate
        g.roll()
        guard g.emergenciesLeft() > 0 else { return }
        g.noteEmergency()
        Vault.waGate = g
        wa = g
        launch(minutes: WAGate.emergencyMin, person: nil)
    }

    /// Back into WhatsApp while its time is still running. Counts nothing.
    func reopenWhatsApp() {
        hideGate()
        openURL(nil)
    }

    func lockWhatsAppNow() {
        WAClock.stop()
        WALock.lockNow()
        wa = Vault.waGate
    }

    private func launch(minutes: Int, person: WAPerson?) {
        _ = WAClock.start(minutes: minutes, tokens: Vault.waTokens)
        WALock.sync()
        hideGate()
        openURL(person)
    }

    private func openURL(_ person: WAPerson?) {
        let link = person.map { "whatsapp://send?phone=\($0.phone)" } ?? "whatsapp://"
        guard let url = URL(string: link) else { return }
        // A moment for Screen Time to take the lock down before WhatsApp comes up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - Home only

    private func readPlace() {
        // CI screenshots keep their fake home.
        guard demo == nil else { return }
        let w = HomeWatch.shared
        location = w.authorization
        preciseLocation = w.precise
        waHome = WAWhere.home()
        waNextHome = WAWhere.nextHome
        waAway = WAWhere.away()
        waPlace = WAWhere.fix?.place
    }

    /// Location permission changed, or the phone reached or left home.
    func locationChanged() {
        readPlace()
        Locks.sync()
        if homeAfterAuth && (location == .authorizedWhenInUse || location == .authorizedAlways) {
            homeAfterAuth = false
            saveHomeHere()
        } else if location == .denied {
            homeAfterAuth = false
        }
    }

    /// Saves where the phone is as home. The first home counts at once, a moved one after a day.
    func saveHomeHere() {
        let w = HomeWatch.shared
        switch w.authorization {
        case .notDetermined:
            homeAfterAuth = true
            w.requestWhenInUse()
            return
        case .denied, .restricted:
            refuse("Location is off for Focus Belt. Turn it on in Settings, then save home again.")
            return
        default:
            break
        }
        guard w.precise else {
            refuse("Precise Location is off for Focus Belt. Turn it on in Settings so home is exact.")
            return
        }
        findingHome = true
        w.requestFix { [weak self] loc in
            Task { @MainActor in
                guard let self else { return }
                self.findingHome = false
                guard let loc, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 100 else {
                    self.refuse("No exact position yet. Wait a moment and try again.")
                    return
                }
                // A moved home shows on the Rules card with the day it starts to count.
                WAWhere.setHome(WAHome(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude))
                w.refreshMonitoring()
                self.locationChanged()
                self.askAlwaysLocation(openSettings: false)
            }
        }
    }

    func cancelHomeMove() {
        WAWhere.cancelMove()
        readPlace()
    }

    /// iOS asks for Always only once. After that the switch is in Settings.
    func askAlwaysLocation(openSettings: Bool = true) {
        let asked = UserDefaults.standard.bool(forKey: "askedAlwaysLocation")
        if location == .authorizedWhenInUse && !asked {
            UserDefaults.standard.set(true, forKey: "askedAlwaysLocation")
            HomeWatch.shared.requestAlways()
        } else if openSettings, location != .authorizedAlways, let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    /// What the CI screenshots show: three people, two opens used, today's log.
    private static func demoGate(_ kind: String) -> WAGate {
        var g = WAGate()
        g.on = true
        g.lockUntilMin = kind == "shut" ? 1439 : 0
        g.people = [WAPerson(name: "Sem", phone: "31612345678"), WAPerson(name: "Mum", phone: "420777123456"),
                    WAPerson(name: "Tom", phone: "420777000111")]
        g.roll()
        g.opens = 2
        if kind == "open" { g.openUntil = Date().addingTimeInterval(7 * 60 + 20) }
        let day = Calendar.current.startOfDay(for: Date())
        g.history = [
            WAEntry(at: day.addingTimeInterval(9 * 3600 + 12 * 60), who: "Sem", reason: "Reply to Sem about the edit he sent for Friday", kind: "open"),
            WAEntry(at: day.addingTimeInterval(11 * 3600 + 40 * 60), who: "", reason: "Just checking if anyone wrote", kind: "refused"),
            WAEntry(at: day.addingTimeInterval(13 * 3600 + 5 * 60), who: "Mum", reason: "Mum asked what time I am home tonight", kind: "open"),
        ]
        return g
    }

    private func refuse(_ text: String) {
        refusal = text
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
