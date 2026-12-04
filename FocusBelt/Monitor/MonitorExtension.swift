import DeviceActivity
import Foundation

/// Runs in the system even when Focus Belt is closed. When WhatsApp's open window ends, or its
/// minutes of use are spent, WhatsApp locks again.
final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity == .waOpen else { return }
        // A newer open started after this window: leave that one alone.
        if let until = Vault.waGate.openUntil, until.timeIntervalSinceNow > 30 { return }
        WALock.lockNow()
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard activity == .waOpen, event == .waUsed else { return }
        WALock.lockNow()
        WAClock.stop()
    }
}
