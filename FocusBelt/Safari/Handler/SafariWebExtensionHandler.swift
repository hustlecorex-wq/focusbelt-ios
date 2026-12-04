import Foundation
import SafariServices

/// The Safari extension's line to the app. Two messages:
///   {type: "rules"}            -> {rules: <WebRules>}
///   {type: "note", what: "reel"} -> counts the block, answers with the rules too
/// Every call also stamps `safariSeenAt`, which is how the app knows the extension is on.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]

        if (message["type"] as? String) == "note", let what = message["what"] as? String {
            Vault.record(what)
        }
        Vault.safariSeenAt = Date()

        var reply: [String: Any] = [:]
        if let data = try? JSONEncoder().encode(Vault.rules),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            reply["rules"] = obj
        }
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
