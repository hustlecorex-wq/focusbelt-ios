import FamilyControls
import Foundation
import ManagedSettings

extension ManagedSettingsStore.Name {
    static let belt = Self("focusBelt")
}

/// The Screen Time side: which apps are locked, and the no-delete rule.
/// Once applied the settings live in the system and survive the app being closed or the phone
/// restarting.
enum Locks {
    static var store: ManagedSettingsStore { ManagedSettingsStore(named: .belt) }

    static var selection: FamilyActivitySelection {
        get { Vault.load("selection", as: FamilyActivitySelection.self) ?? FamilyActivitySelection() }
        set { Vault.save("selection", newValue) }
    }

    static func isEmpty(_ s: FamilyActivitySelection) -> Bool {
        s.applicationTokens.isEmpty && s.categoryTokens.isEmpty && s.webDomainTokens.isEmpty
    }

    static func count(_ s: FamilyActivitySelection) -> Int {
        s.applicationTokens.count + s.categoryTokens.count + s.webDomainTokens.count
    }

    /// Makes the system match what is saved. Safe to call any time.
    static func sync() {
        let s = store
        let sel = selection
        // WhatsApp has its own lock (the gate). Locked here too, an open through the gate would
        // still meet this lock.
        let apps = sel.applicationTokens.subtracting(Vault.waTokens)
        if Vault.lockOn && !isEmpty(sel) {
            s.shield.applications = apps.isEmpty ? nil : apps
            s.shield.applicationCategories = sel.categoryTokens.isEmpty ? nil : .specific(sel.categoryTokens)
            s.shield.webDomains = sel.webDomainTokens.isEmpty ? nil : sel.webDomainTokens
        } else {
            s.shield.applications = nil
            s.shield.applicationCategories = nil
            s.shield.webDomains = nil
        }
        // The uninstall lock (for good) or strict mode (until its date): no deleting apps, Focus
        // Belt included. iOS has no per-app form of this rule.
        s.application.denyAppRemoval = Vault.uninstallLock || Vault.strict.active() ? true : nil
        WALock.sync()
    }

    /// The WhatsApp pick, kept apart from the Instagram one.
    static var waSelection: FamilyActivitySelection {
        get { Vault.load("waSelection", as: FamilyActivitySelection.self) ?? FamilyActivitySelection() }
        set {
            Vault.save("waSelection", newValue)
            Vault.waTokens = newValue.applicationTokens
        }
    }

    /// True when `new` still locks everything `old` locked (it may lock more).
    static func covers(_ new: FamilyActivitySelection, _ old: FamilyActivitySelection) -> Bool {
        old.applicationTokens.isSubset(of: new.applicationTokens)
            && old.categoryTokens.isSubset(of: new.categoryTokens)
            && old.webDomainTokens.isSubset(of: new.webDomainTokens)
    }
}
