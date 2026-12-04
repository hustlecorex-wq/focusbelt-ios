import ManagedSettings
import UserNotifications

/// The buttons on the lock screen. An extension cannot open an app, so "Open my DMs" and
/// "I need it" post a notification; tapping it opens Focus Belt on the DMs tab or on the WhatsApp
/// gate (the same trick Opal and one sec use).
final class ShieldActionExtension: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        guard action == .primaryButtonPressed else {
            completionHandler(.close)
            return
        }
        if WALock.isWhatsApp(application) {
            post(id: "open-wagate", title: "WhatsApp gate",
                 body: "Tap to open it. The breath starts at once.", open: "wagate") { completionHandler(.close) }
        } else if InstagramTokens.isInstagram(application) {
            post(id: "open-dms", title: "Your DMs are ready",
                 body: "Tap to open them in Focus Belt. No feed, no Reels.", open: "dms") { completionHandler(.close) }
        } else {
            completionHandler(.close)
        }
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }

    private func post(id: String, title: String, body: String, open: String, _ done: @escaping () -> Void) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        // Time sensitive: it gets through a Focus mode and the notification summary, which is
        // what made "I need it" look like it only closed the app.
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 1
        content.userInfo = ["open": open]
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false))
        UNUserNotificationCenter.current().add(request) { _ in done() }
    }
}
