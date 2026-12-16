import SwiftUI
import PhoneLinkCore

struct MenuBarView: View {
    @ObservedObject var store: PhoneLinkStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.deviceName)
                        .font(.headline)
                    Text("PIN: \(store.pairingPin) • \(store.localIP):\(store.listeningPort)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let battery = store.batteryLevel {
                    Label("\(battery)%", systemImage: store.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.caption)
                }
            }

            if let call = store.activeCall {
                HStack {
                    Image(systemName: "phone.fill")
                        .foregroundStyle(.green)
                    Text("Call: \(call.displayCaller)")
                        .font(.subheadline.bold())
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            if store.notifications.isEmpty {
                Text("No recent notifications")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(store.notifications.prefix(5)) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.appName)
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(item.receivedAt, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(item.title)
                            .font(.caption.bold())
                            .lineLimit(1)
                        Text(item.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Divider()
                }
            }

            HStack {
                Button("Open Dashboard") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 320)
    }
}
