import SwiftUI
import AppKit
import PhoneLinkCore

struct MenuBarView: View {
    @ObservedObject var store: PhoneLinkStore
    @Environment(\.openWindow) private var openWindow

    private var isConnected: Bool {
        if case .connected = store.connectionState { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(isConnected ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.deviceName)
                        .font(.headline)
                        .lineLimit(1)
                    Text("PIN: \(store.pairingPin) • \(store.localIP):\(store.listeningPort)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                if let battery = store.batteryLevel {
                    Label("\(battery)%", systemImage: store.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.caption)
                        .foregroundStyle(battery <= 20 && !store.isCharging ? .red : .primary)
                }
            }

            // Quick Actions Row
            HStack(spacing: 6) {
                Button {
                    store.toggleRingPhone()
                } label: {
                    Label(store.isRingingPhone ? "Stop" : "Find", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(store.isRingingPhone ? .red : .orange)
                .controlSize(.small)

                Button {
                    store.privacyHidePreviews.toggle()
                } label: {
                    Label(store.privacyHidePreviews ? "Locked" : "Privacy", systemImage: store.privacyHidePreviews ? "eye.slash.fill" : "eye.fill")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.pairingPin, forType: .string)
                } label: {
                    Label("Copy PIN", systemImage: "doc.on.doc")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let call = store.activeCall {
                HStack {
                    Image(systemName: "phone.fill")
                        .foregroundStyle(.green)
                    Text("Call: \(call.displayCaller)")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            HStack {
                Text("Recent Notifications")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                if !store.notifications.isEmpty {
                    Button("Clear All") {
                        store.clearAllNotifications()
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }
            }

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
                        Text(store.privacyHidePreviews ? "••••••" : item.title)
                            .font(.caption.bold())
                            .lineLimit(1)
                        Text(store.privacyHidePreviews ? "Privacy Lock enabled" : item.text)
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
        .frame(width: 330)
    }
}
