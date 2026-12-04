import Combine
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
    @Published private(set) var selection = Locks.selection
    @Published private(set) var stats = Vault.stats
    @Published private(set) var safariSeenAt = Vault.safariSeenAt
    @Published private(set) var wa = Vault.waGate
    @Published private(set) var waSelection = Locks.waSelection
    /// The WhatsApp gate, drawn over everything.
    @Published var gateShown = false
    /// A refused change, said once in an alert.
    @Published var refusal: String?

    private var bag = Set<AnyCancellable>()

    private init() {
        screenTime = AuthorizationCenter.shared.authorizationStatus
        AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.screenTime = $0 }
            .store(in: &bag)
    }

    // MARK: - Derived

    var screenTimeOK: Bool { screenTime == .approved }
    var hasPick: Bool { !Locks.isEmpty(selection) }
    var notificationsOK: Bool { notifications == .authorized || notifications == .provisional || notifications == .ephemeral }
    var safariOK: Bool { safariSeenAt != nil }
    var handleSet: Bool { !rules.myHandle.isEmpty }
    var holding: Bool { lockOn && hasPick && screenTimeOK }
    var setupDone: Bool { screenTimeOK && hasPick && lockOn }
    var waPicked: Bool { !waSelection.applicationTokens.isEmpty }
    var waHolding: Bool { wa.on && waPicked && screenTimeOK }

    // MARK: - Refresh

    func refresh() {
        rules = Vault.rules
        strict = Vault.strict
        lockOn = Vault.lockOn
        selection = Locks.selection
        stats = Vault.stats
        safariSeenAt = Vault.safariSeenAt
        waSelection = Locks.waSelection
        var g = Vault.waGate
        g.roll()
        wa = g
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
        gateShown = false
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
        gateShown = false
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

    private func refuse(_ text: String) {
        refusal = text
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
