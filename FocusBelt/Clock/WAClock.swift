import DeviceActivity
import Foundation
import ManagedSettings

extension DeviceActivityName {
    /// The window WhatsApp is open for. When it ends, the monitor locks WhatsApp again.
    static let waOpen = Self("waOpen")
}

extension DeviceActivityEvent.Name {
    /// The minutes of real WhatsApp use the open allows. Reaching them locks it too.
    static let waUsed = Self("waUsed")
}

/// Starts the timer that closes WhatsApp again. It runs in the system, so the lock comes back on
/// time even when Focus Belt is closed. Screen Time only monitors windows of 15 minutes or more,
/// so the window starts in the past and ends exactly when the open does.
enum WAClock {
    static func start(minutes: Int, tokens: Set<ApplicationToken>, now: Date = Date()) -> Bool {
        let center = DeviceActivityCenter()
        center.stopMonitoring([.waOpen])
        let end = now.addingTimeInterval(TimeInterval(minutes * 60))
        let cal = Calendar.current
        let parts: Set<Calendar.Component> = [.hour, .minute, .second]
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        if !tokens.isEmpty {
            events[.waUsed] = DeviceActivityEvent(applications: tokens, threshold: DateComponents(minute: minutes),
                                                  includesPastActivity: false)
        }
        // First try: a window that ends on the minute. Second try: a plain 15 minute window from now.
        let windows = [
            (end.addingTimeInterval(-15 * 60 - 5), end),
            (now, now.addingTimeInterval(15 * 60 + 5)),
        ]
        for (from, to) in windows {
            let schedule = DeviceActivitySchedule(intervalStart: cal.dateComponents(parts, from: from),
                                                  intervalEnd: cal.dateComponents(parts, from: to),
                                                  repeats: false)
            do {
                try center.startMonitoring(.waOpen, during: schedule, events: events)
                return true
            } catch {
                continue
            }
        }
        return false
    }

    static func stop() {
        DeviceActivityCenter().stopMonitoring([.waOpen])
    }
}
