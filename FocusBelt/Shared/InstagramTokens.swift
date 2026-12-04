import Foundation
import ManagedSettings

/// The lock screen knows an app's bundle ID, the button handler only gets its opaque token. The
/// lock screen writes Instagram's token down here so the handler can tell an Instagram tap apart.
enum InstagramTokens {
    static func remember(_ token: ApplicationToken) {
        var all = Vault.load("igTokens", as: [ApplicationToken].self) ?? []
        guard !all.contains(token) else { return }
        all.append(token)
        Vault.save("igTokens", Array(all.suffix(4)))
    }

    static func isInstagram(_ token: ApplicationToken) -> Bool {
        (Vault.load("igTokens", as: [ApplicationToken].self) ?? []).contains(token)
    }
}
