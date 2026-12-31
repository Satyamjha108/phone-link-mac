import AppKit
import SwiftUI
import PhoneLinkCore

final class PhoneLinkAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        focusMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        focusMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func focusMainWindow() {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
                win.makeKeyAndOrderFront(nil)
            }
        }
    }
}

@main
struct PhoneLinkMacApp: App {
    @NSApplicationDelegateAdaptor(PhoneLinkAppDelegate.self) private var appDelegate
    @StateObject private var store = PhoneLinkStore()
    @StateObject private var uiState = DashboardUIState()

    var body: some Scene {
        Window("Phone Link for Mac", id: "main") {
            ContentView(store: store, uiState: uiState)
                .frame(minWidth: 940, minHeight: 650)
                .background(PhoneLinkWindowConfigurator())
                .clearWindowContainer()
        }
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuBarView(store: store)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: store.activeCall != nil ? "phone.arrow.down.left.fill" : "iphone.gen3")
                if store.unreadCount > 0 {
                    Text("\(store.unreadCount)")
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
