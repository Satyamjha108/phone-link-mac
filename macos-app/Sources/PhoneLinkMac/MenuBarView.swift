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
            HStack(spacing: 9) {
                PhoneLinkJewelIcon(
                    symbol: isConnected ? "iphone.gen3.radiowaves.left.and.right" : "iphone.gen3",
                    topColor: isConnected ? PhoneLinkPalette.emeraldTop : PhoneLinkPalette.amberTop,
                    bottomColor: isConnected ? PhoneLinkPalette.emeraldBottom : PhoneLinkPalette.amberBottom,
                    size: 26
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.deviceName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                        .lineLimit(1)
                    Text("PIN \(store.pairingPin) · \(store.localIP):\(store.listeningPort)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(PhoneLinkPalette.textSecondary)
                        .monospacedDigit()
                }
                Spacer()
                if let battery = store.batteryLevel {
                    Label("\(battery)%", systemImage: store.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(battery <= 20 && !store.isCharging ? PhoneLinkPalette.rose : PhoneLinkPalette.textSecondary)
                }
            }

            if let latestOtp = store.otpHistory.first {
                Button {
                    store.copyOtpToClipboard(latestOtp.code)
                } label: {
                    HStack(spacing: 7) {
                        PhoneLinkJewelIcon(symbol: "key.viewfinder", topColor: PhoneLinkPalette.emeraldTop, bottomColor: PhoneLinkPalette.emeraldBottom, size: 20)
                        Text("Copy OTP")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PhoneLinkPalette.textPrimary)
                        Spacer()
                        Text(latestOtp.code)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PhoneLinkPalette.sage)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .phoneLinkGlassCard(cornerRadius: 9, tint: PhoneLinkPalette.sage)
                }
                .buttonStyle(PhoneLinkButtonStyle(prominent: false))
            }

            // Quick Actions Row
            HStack(spacing: 6) {
                Button {
                    store.toggleRingPhone()
                } label: {
                    Label(store.isRingingPhone ? "Stop" : "Find", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(store.isRingingPhone ? .white : PhoneLinkPalette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .phoneLinkGlassCard(cornerRadius: 7, tint: store.isRingingPhone ? PhoneLinkPalette.rose : PhoneLinkPalette.amber)
                }
                .buttonStyle(PhoneLinkButtonStyle(topColor: PhoneLinkPalette.roseTop, bottomColor: PhoneLinkPalette.roseBottom, prominent: store.isRingingPhone, cornerRadius: 7))

                Button {
                    store.privacyHidePreviews.toggle()
                } label: {
                    Label(store.privacyHidePreviews ? "Locked" : "Privacy", systemImage: store.privacyHidePreviews ? "eye.slash" : "eye")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .phoneLinkGlassCard(cornerRadius: 7)
                }
                .buttonStyle(PhoneLinkButtonStyle(prominent: false))

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.pairingPin, forType: .string)
                } label: {
                    Label("Copy PIN", systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .phoneLinkGlassCard(cornerRadius: 7)
                }
                .buttonStyle(PhoneLinkButtonStyle(prominent: false))
            }

            Button {
                store.toggleWireGuard()
            } label: {
                HStack(spacing: 7) {
                    ZStack {
                        Circle().fill((store.isWireGuardUp ? PhoneLinkPalette.sage : PhoneLinkPalette.textTertiary).opacity(0.30)).frame(width: 10, height: 10)
                        Circle().fill(store.isWireGuardUp ? PhoneLinkPalette.sage : PhoneLinkPalette.textTertiary).frame(width: 5.5, height: 5.5)
                    }
                    Text(store.isWireGuardBusy ? "Switching WireGuard…" : (store.isWireGuardUp ? "Azure 5G Tunnel: On" : "Azure 5G Tunnel: Off"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                    Spacer()
                    Text("10.77.77.2")
                        .font(.system(size: 10, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(PhoneLinkPalette.textTertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .phoneLinkGlassCard(cornerRadius: 8, tint: store.isWireGuardUp ? PhoneLinkPalette.sage : nil)
            }
            .buttonStyle(PhoneLinkButtonStyle(prominent: false))
            .disabled(store.isWireGuardBusy)
            .onAppear { store.refreshWireGuardStatus() }

            if let call = store.activeCall {
                HStack(spacing: 7) {
                    PhoneLinkJewelIcon(symbol: "phone.fill", topColor: PhoneLinkPalette.emeraldTop, bottomColor: PhoneLinkPalette.emeraldBottom, size: 20)
                    Text("Call · \(call.displayCaller)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .phoneLinkGlassCard(cornerRadius: 9, tint: PhoneLinkPalette.sage)
            }

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 0.5)

            HStack {
                Text("RECENT NOTIFICATIONS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(PhoneLinkPalette.textTertiary)
                Spacer()
                if !store.notifications.isEmpty {
                    Button("Clear") {
                        store.clearAllNotifications()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                }
            }

            if store.notifications.isEmpty {
                Text("No recent notifications")
                    .font(.system(size: 11.5))
                    .foregroundStyle(PhoneLinkPalette.textTertiary)
                    .padding(.vertical, 6)
            } else {
                ForEach(store.notifications.prefix(5)) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.appName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(PhoneLinkPalette.textSecondary)
                            Spacer()
                            Text(item.receivedAt, style: .time)
                                .font(.system(size: 10, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(PhoneLinkPalette.textTertiary)
                        }
                        Text(store.privacyHidePreviews ? "••••••" : item.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(PhoneLinkPalette.textPrimary)
                            .lineLimit(1)
                        Text(store.privacyHidePreviews ? "Privacy Lock enabled" : item.text)
                            .font(.system(size: 11))
                            .foregroundStyle(PhoneLinkPalette.textSecondary)
                            .lineLimit(2)
                    }
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 0.5)
                }
            }

            HStack {
                Button("Open Dashboard") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .buttonStyle(PhoneLinkButtonStyle(topColor: PhoneLinkPalette.cobaltTop, bottomColor: PhoneLinkPalette.cobaltBottom, cornerRadius: 8))
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(PhoneLinkPalette.textSecondary)
                .controlSize(.small)
            }
        }
        .padding(13)
        .frame(width: 336)
        .background(
            PhoneLinkVisualEffectView(material: .popover, blendingMode: .behindWindow, state: .active)
        )
    }
}
