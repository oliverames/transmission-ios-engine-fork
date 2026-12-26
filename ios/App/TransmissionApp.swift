import SwiftUI
import UIKit

final class TransmissionAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BackgroundTransferCoordinator.shared.registerBackgroundTasks()
        return true
    }
}

@main
struct TransmissionApp: App {
    @UIApplicationDelegateAdaptor(TransmissionAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = TransmissionStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(TransmissionTheme.accentRed)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    store.handleScenePhase(newPhase)
                }
        }
    }
}
