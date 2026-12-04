import SwiftUI
import UIKit
import UserNotifications

@main
struct FocusBeltApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Theme.ember)
                .onOpenURL { url in
                    // focusbelt://dms, focusbelt://whatsapp (a Home Screen shortcut can open the gate)
                    if url.host == "dms" { model.tab = .dms }
                    if url.host == "whatsapp" { model.gateShown = true }
                }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { model.refresh() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Locks.sync()
        return true
    }

    /// "Open my DMs" from the Instagram lock screen, "I need it" from the WhatsApp one.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        switch response.notification.request.content.userInfo["open"] as? String {
        case "dms": Task { @MainActor in AppModel.shared.tab = .dms }
        case "wagate": Task { @MainActor in AppModel.shared.gateShown = true }
        default: break
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("setupSeen") private var setupSeen = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if setupSeen {
                TabView(selection: $model.tab) {
                    TodayView()
                        .tabItem { Label("Today", systemImage: "circle.hexagongrid.fill") }
                        .tag(Tab.today)
                    DMsView()
                        .tabItem { Label("DMs", systemImage: "paperplane.fill") }
                        .tag(Tab.dms)
                    RulesView()
                        .tabItem { Label("Rules", systemImage: "slider.horizontal.3") }
                        .tag(Tab.rules)
                }
            } else {
                SetupView { withAnimation(.easeInOut(duration: 0.35)) { setupSeen = true } }
            }
        }
        .onAppear { model.refresh() }
        .fullScreenCover(isPresented: $model.gateShown) {
            GateView().environmentObject(model)
        }
        .alert("Not now", isPresented: Binding(get: { model.refusal != nil }, set: { if !$0 { model.refusal = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.refusal ?? "")
        }
    }
}
