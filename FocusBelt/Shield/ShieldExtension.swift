import ManagedSettings
import ManagedSettingsUI
import UIKit

/// The screen iOS draws over a locked app. Instagram gets "Open my DMs", which the
/// ShieldAction extension turns into a notification that opens the DMs tab. Any other locked
/// app only gets "Close".
final class ShieldExtension: ShieldConfigurationDataSource {
    private static let instagram = "com.burbn.instagram"
    private static let ember = UIColor(red: 1.0, green: 0.478, blue: 0.0, alpha: 1)

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        shield(for: application)
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        shield(for: application)
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        plain(title: "\(webDomain.domain ?? "This site") is locked")
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        plain(title: "\(webDomain.domain ?? "This site") is locked")
    }

    private func shield(for app: Application) -> ShieldConfiguration {
        if isWhatsApp(app) {
            if let token = app.token { WALock.remember(token) }
            countOpen("whatsapp")
            return whatsApp()
        }
        countOpen("app")
        let isInstagram = app.bundleIdentifier == Self.instagram
        if isInstagram, let token = app.token { InstagramTokens.remember(token) }
        let name = app.localizedDisplayName ?? "This app"
        guard isInstagram else { return plain(title: "\(name) is locked") }

        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.04, green: 0.035, blue: 0.03, alpha: 0.92),
            icon: icon(),
            title: ShieldConfiguration.Label(text: "Instagram is locked", color: .white),
            subtitle: ShieldConfiguration.Label(text: subtitle("No feed, no Reels. Your DMs still work: tap below and Focus Belt opens them."),
                                                color: UIColor(white: 0.7, alpha: 1)),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Open my DMs", color: .black),
            primaryButtonBackgroundColor: Self.ember,
            secondaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: UIColor(white: 0.75, alpha: 1)))
    }

    private func isWhatsApp(_ app: Application) -> Bool {
        if let id = app.bundleIdentifier, WALock.bundleIDs.contains(id) { return true }
        if let token = app.token { return WALock.isWhatsApp(token) }
        return false
    }

    /// WhatsApp: "I need it" sends a notification that opens the gate in Focus Belt (a lock screen
    /// cannot hold a text box, so the breath and the reason happen there).
    private func whatsApp() -> ShieldConfiguration {
        let g = Vault.waGate
        let line: String
        if let shut = g.shut() {
            line = shut + "\n\nEmergency? Tap I need it, then the notification."
        } else {
            line = "\(g.opensLeft()) of \(g.maxOpens) opens left today.\n\nTap I need it, then the notification."
        }
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.04, green: 0.035, blue: 0.03, alpha: 0.96),
            icon: icon(),
            title: ShieldConfiguration.Label(text: "WhatsApp is locked", color: .white),
            subtitle: ShieldConfiguration.Label(text: line, color: UIColor(white: 0.62, alpha: 1)),
            primaryButtonLabel: ShieldConfiguration.Label(text: "I need it", color: .black),
            primaryButtonBackgroundColor: Self.ember,
            secondaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: UIColor(white: 0.62, alpha: 1)))
    }

    private func plain(title: String) -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.04, green: 0.035, blue: 0.03, alpha: 0.92),
            icon: icon(),
            title: ShieldConfiguration.Label(text: title, color: .white),
            subtitle: ShieldConfiguration.Label(text: subtitle("Focus Belt is holding this one."), color: UIColor(white: 0.7, alpha: 1)),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: .black),
            primaryButtonBackgroundColor: Self.ember,
            secondaryButtonLabel: nil)
    }

    private func subtitle(_ base: String) -> String {
        let s = Vault.strict
        guard s.active(), let until = s.until else { return base }
        return base + "\n\nStrict mode until " + until.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) + "."
    }

    private func icon() -> UIImage? {
        let cfg = UIImage.SymbolConfiguration(pointSize: 44, weight: .semibold)
        return UIImage(systemName: "lock.circle.fill", withConfiguration: cfg)?
            .withTintColor(Self.ember, renderingMode: .alwaysOriginal)
    }

    /// One count per time the shield is drawn. iOS can ask twice for one open, so asks within
    /// 20 seconds count once.
    private func countOpen(_ kind: String) {
        var s = Vault.stats
        let now = Date()
        if let last = s.lastAppShieldAt, now.timeIntervalSince(last) < 20 { return }
        s.lastAppShieldAt = now
        s.add(kind, at: now)
        Vault.stats = s
    }
}
