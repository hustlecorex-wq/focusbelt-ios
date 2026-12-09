import AppIntents
import Foundation

/// The instant route to the WhatsApp gate. A lock screen button cannot open an app, so on its own
/// "I need it" can only send a notification. A Shortcuts automation ("When WhatsApp is opened, run
/// Open WhatsApp gate") runs this the moment WhatsApp opens, and Focus Belt comes up on the breath.
///
/// It starts in the background and only comes forward when the gate has work to do: while an open
/// is running it returns at once, so WhatsApp opening after a passed gate never loops back here.
struct OpenWhatsAppGate: AppIntent {
    static let title: LocalizedStringResource = "Open WhatsApp gate"
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    func perform() async throws -> some IntentResult {
        WALock.instantSeenAt = Date()
        let g = Vault.waGate
        // Away from home WhatsApp is free: the automation lets it open untouched.
        guard g.on, !g.isOpen(), WAWhere.locksHere() else { return .result() }
        await AppModel.shared.requestGate()
        if systemContext.currentMode.canContinueInForeground {
            try? await continueInForeground(alwaysConfirm: false)
            await AppModel.shared.sceneActive()
        }
        return .result()
    }
}
