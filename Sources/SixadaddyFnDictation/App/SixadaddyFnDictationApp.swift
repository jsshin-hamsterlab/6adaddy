import SwiftUI

@main
struct SixadaddyFnDictationApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var coordinator: AppCoordinator

    init() {
        let coordinator = AppCoordinator()
        _coordinator = StateObject(wrappedValue: coordinator)
        coordinator.startIfNeeded()
    }

    var body: some Scene {
        MenuBarExtra("6adaddy Fn 입력", systemImage: coordinator.menuBarSymbolName) {
            MenuBarContentView(coordinator: coordinator)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(coordinator: coordinator)
        }
    }
}
