import SwiftUI
import PhoneLinkCore

@main
struct PhoneLinkMacApp: App {
    @StateObject private var store = PhoneLinkStore()

    var body: some Scene {
        WindowGroup("Phone Link for Mac") {
            ContentView(store: store)
                .frame(minWidth: 760, minHeight: 520)
        }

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
