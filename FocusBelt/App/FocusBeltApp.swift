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
                    if url.host == "whatsapp" { model.requestGate() }
                }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { model.sceneActive() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // First: a leave-home or reach-home event may be what launched the app.
        HomeWatch.shared.onChange = { Task { @MainActor in AppModel.shared.locationChanged() } }
        HomeWatch.shared.boot()
        Locks.sync()
        return true
    }

    /// "Open my DMs" from the Instagram lock screen, "I need it" from the WhatsApp one.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        switch response.notification.request.content.userInfo["open"] as? String {
        case "dms": Task { @MainActor in AppModel.shared.tab = .dms }
        case "wagate": Task { @MainActor in AppModel.shared.requestGate() }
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
            // Drawn in place, not presented: no slide-up to wait for, and it is there the moment
            // the app is, even on a cold start from the automation or the notification.
            if model.gateShown {
                GateView()
                    .id(model.gateRun)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .onAppear { model.refresh() }
        .alert("Not now", isPresented: Binding(get: { model.refusal != nil }, set: { if !$0 { model.refusal = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.refusal ?? "")
        }
    }
}
