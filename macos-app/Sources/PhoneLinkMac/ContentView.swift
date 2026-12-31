import SwiftUI
import UniformTypeIdentifiers
import PhoneLinkCore

enum DashboardTab: String, CaseIterable, Identifiable {
    case home = "Overview"
    case notifications = "Notifications"
    case screen = "Phone Screen"
    case messages = "Messages"
    case dialer = "Dialer & Calls"
    case contacts = "Contacts"
    case photos = "Photos"
    case explorer = "File Explorer"
    case filesAndTools = "Files & Tools"
    case pair = "Pair & Privacy"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .notifications: return "bell.badge.fill"
        case .screen: return "iphone.and.arrow.forward"
        case .messages: return "message.fill"
        case .dialer: return "phone.fill"
        case .contacts: return "person.crop.circle.fill"
        case .photos: return "photo.on.rectangle.angled"
        case .explorer: return "externaldrive.fill"
        case .filesAndTools: return "folder.fill.badge.gearshape"
        case .pair: return "lock.shield.fill"
        }
    }

    var jewelTop: Color {
        switch self {
        case .home: return PhoneLinkPalette.cobaltTop
        case .notifications: return PhoneLinkPalette.roseTop
        case .screen: return PhoneLinkPalette.violetTop
        case .messages: return PhoneLinkPalette.emeraldTop
        case .dialer: return PhoneLinkPalette.cyanTop
        case .contacts: return PhoneLinkPalette.cobaltTop
        case .photos: return PhoneLinkPalette.amberTop
        case .explorer: return PhoneLinkPalette.amberTop
        case .filesAndTools: return PhoneLinkPalette.cyanTop
        case .pair: return PhoneLinkPalette.slateTop
        }
    }

    var jewelBottom: Color {
        switch self {
        case .home: return PhoneLinkPalette.cobaltBottom
        case .notifications: return PhoneLinkPalette.roseBottom
        case .screen: return PhoneLinkPalette.violetBottom
        case .messages: return PhoneLinkPalette.emeraldBottom
        case .dialer: return PhoneLinkPalette.cyanBottom
        case .contacts: return PhoneLinkPalette.cobaltBottom
        case .photos: return PhoneLinkPalette.amberBottom
        case .explorer: return PhoneLinkPalette.amberBottom
        case .filesAndTools: return PhoneLinkPalette.cyanBottom
        case .pair: return PhoneLinkPalette.slateBottom
        }
    }

    var accentColor: Color {
        switch self {
        case .home: return PhoneLinkPalette.cobalt
        case .notifications: return PhoneLinkPalette.rose
        case .screen: return PhoneLinkPalette.violet
        case .messages: return PhoneLinkPalette.sage
        case .dialer: return PhoneLinkPalette.cyan
        case .contacts: return PhoneLinkPalette.cobalt
        case .photos: return PhoneLinkPalette.amber
        case .explorer: return PhoneLinkPalette.amber
        case .filesAndTools: return PhoneLinkPalette.cyan
        case .pair: return PhoneLinkPalette.cobalt
        }
    }
}

final class DashboardUIState: ObservableObject {
    @Published var selectedTab: DashboardTab {
        didSet {
            UserDefaults.standard.set(selectedTab.rawValue, forKey: "com.phonelink.mac.selectedTab")
        }
    }
    @Published var searchText: String = ""
    @Published var contactSearch: String = ""
    @Published var dialNumber: String = ""
    @Published var selectedThreadId: String?
    @Published var newSmsRecipient: String = ""
    @Published var isComposingNewSms: Bool = false
    @Published var replyMessage: String = ""
    @Published var isDropTargeted: Bool = false

    init() {
        let saved = UserDefaults.standard.string(forKey: "com.phonelink.mac.selectedTab") ?? ""
        self.selectedTab = DashboardTab(rawValue: saved) ?? .home
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 14
    let content: Content

    init(cornerRadius: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        content
            .phoneLinkGlassCard(cornerRadius: cornerRadius)
    }
}

struct ContentView: View {
    @ObservedObject var store: PhoneLinkStore
    @ObservedObject var uiState: DashboardUIState
    @Namespace private var sidebarNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PhoneLinkVisualEffectView(
                material: .underWindowBackground,
                blendingMode: .behindWindow,
                state: .active
            )
            .ignoresSafeArea()

            // Soft jewel aura that subtly echoes the selected section
            RadialGradient(
                colors: [uiState.selectedTab.accentColor.opacity(0.13), Color.clear],
                center: .topTrailing,
                startRadius: 30,
                endRadius: 520
            )
            .ignoresSafeArea()
            .animation(.easeOut(duration: 0.35), value: uiState.selectedTab)

            HStack(spacing: 12) {
                sidebar
                    .frame(width: 236)

                VStack(spacing: 10) {
                    topCommandBar

                    if let alert = store.batteryAlertMessage {
                        batteryAlertBanner(alert)
                    }

                    if let call = store.activeCall {
                        activeCallBanner(call)
                    }

                    Group {
                        switch uiState.selectedTab {
                        case .home:
                            homeOverviewView
                        case .notifications:
                            notificationsView
                        case .screen:
                            phoneScreenView
                        case .messages:
                            smsInboxView
                        case .dialer:
                            dialerAndCallsView
                        case .contacts:
                            contactsView
                        case .photos:
                            photosView
                        case .explorer:
                            phoneExplorerView
                        case .filesAndTools:
                            filesAndToolsView
                        case .pair:
                            pairView
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .phoneLinkGlassCard(cornerRadius: 16, tint: uiState.selectedTab.accentColor)
                }
            }
            .padding(12)
            .padding(.top, 16)
        }
        .tint(PhoneLinkPalette.cobalt)
        .onAppear {
            store.markAllRead()
        }
    }

    private var topCommandBar: some View {
        HStack(spacing: 10) {
            PhoneLinkJewelIcon(
                symbol: uiState.selectedTab.icon,
                topColor: uiState.selectedTab.jewelTop,
                bottomColor: uiState.selectedTab.jewelBottom,
                size: 24
            )
            Text(uiState.selectedTab.rawValue)
                .font(.system(size: 14, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(PhoneLinkPalette.textPrimary)

            Spacer()

            if let latestOtp = store.otpHistory.first {
                Button {
                    store.copyOtpToClipboard(latestOtp.code)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "key.viewfinder")
                        Text(latestOtp.code)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
                .buttonStyle(PhoneLinkButtonStyle(topColor: PhoneLinkPalette.emeraldTop, bottomColor: PhoneLinkPalette.emeraldBottom, cornerRadius: 8))
                .help("Click to copy latest OTP from \(latestOtp.sender)")
            }

            Button {
                if store.isFocusActive {
                    store.stopFocusSession()
                } else {
                    store.startFocusSession(minutes: 25)
                }
            } label: {
                if store.isFocusActive {
                    let m = store.focusRemainingSeconds / 60
                    let s = store.focusRemainingSeconds % 60
                    Label(String(format: "%02d:%02d", m, s), systemImage: "moon.fill")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                } else {
                    Label("25m Focus", systemImage: "moon.stars")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .phoneLinkGlassCard(cornerRadius: 8)
                }
            }
            .buttonStyle(PhoneLinkButtonStyle(topColor: PhoneLinkPalette.violetTop, bottomColor: PhoneLinkPalette.violetBottom, prominent: store.isFocusActive, cornerRadius: 8))

            Button {
                store.toggleRingPhone()
            } label: {
                Label(store.isRingingPhone ? "Stop Ring" : "Find Phone", systemImage: "iphone.radiowaves.left.and.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(store.isRingingPhone ? .white : PhoneLinkPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .phoneLinkGlassCard(cornerRadius: 8, tint: store.isRingingPhone ? PhoneLinkPalette.rose : nil)
            }
            .buttonStyle(PhoneLinkButtonStyle(topColor: PhoneLinkPalette.roseTop, bottomColor: PhoneLinkPalette.roseBottom, prominent: store.isRingingPhone, cornerRadius: 8))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .phoneLinkGlassCard(cornerRadius: 12, elevated: true)
    }

    private func batteryAlertBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            PhoneLinkJewelIcon(symbol: "battery.100.bolt", topColor: PhoneLinkPalette.amberTop, bottomColor: PhoneLinkPalette.amberBottom, size: 20)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PhoneLinkPalette.textPrimary)
            Spacer()
            Button("Dismiss") { store.batteryAlertMessage = nil }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .phoneLinkGlassCard(cornerRadius: 10, tint: PhoneLinkPalette.amber)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    ZStack {
                        Circle().fill(statusColor.opacity(0.32)).frame(width: 11, height: 11)
                        Circle().fill(statusColor).frame(width: 6.5, height: 6.5)
                    }
                    Text(statusTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PhoneLinkPalette.textPrimary)
                        .lineLimit(1)
                }

                if let battery = store.batteryLevel {
                    HStack(spacing: 5) {
                        Image(systemName: store.isCharging ? "battery.100.bolt" : "battery.75")
                            .foregroundStyle(store.isCharging ? PhoneLinkPalette.sage : PhoneLinkPalette.textSecondary)
                        Text("\(battery)%")
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PhoneLinkPalette.textSecondary)
                        if store.isCharging {
                            Text("· Charging")
                                .font(.system(size: 11))
                                .foregroundStyle(PhoneLinkPalette.sage)
                        }
                    }
                } else {
                    Text(store.transportLabel)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(store.isEncryptedV2 ? PhoneLinkPalette.sage : PhoneLinkPalette.textSecondary)
                    Text(store.bluetoothServerStatus)
                        .font(.system(size: 10.5))
                        .foregroundStyle(PhoneLinkPalette.cyan.opacity(0.9))
                        .lineLimit(1)
                }

                if let bt = store.bluetoothDeviceName {
                    HStack(spacing: 4) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(PhoneLinkPalette.cyan)
                        Text(bt)
                            .lineLimit(1)
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(PhoneLinkPalette.textSecondary)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .phoneLinkGlassCard(cornerRadius: 11, tint: statusColor)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(DashboardTab.allCases) { tab in
                        let isSelected = uiState.selectedTab == tab
                        Button {
                            withAnimation(reduceMotion ? .easeOut(duration: 0.1) : .snappy(duration: 0.22)) {
                                uiState.selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 10) {
                                PhoneLinkJewelIcon(
                                    symbol: tab.icon,
                                    topColor: tab.jewelTop,
                                    bottomColor: tab.jewelBottom,
                                    size: 24
                                )
                                Text(tab.rawValue)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(PhoneLinkPalette.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(tab.accentColor.opacity(0.20))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color.white.opacity(0.26), tab.accentColor.opacity(0.28)],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    ),
                                                    lineWidth: 0.5
                                                )
                                        )
                                        .matchedGeometryEffect(id: "pl-sidebar-active", in: sidebarNS)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollContentBackground(.hidden)

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    store.toggleWireGuard()
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(store.isWireGuardUp ? PhoneLinkPalette.sage : PhoneLinkPalette.textTertiary)
                            .frame(width: 6.5, height: 6.5)
                        Text(store.isWireGuardBusy ? "Switching…" : (store.isWireGuardUp ? "5G Tunnel On" : "5G Tunnel Off"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PhoneLinkPalette.textPrimary)
                        Spacer()
                        Text("WG")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(PhoneLinkPalette.textTertiary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5.5)
                    .phoneLinkGlassCard(cornerRadius: 8, tint: store.isWireGuardUp ? PhoneLinkPalette.sage : nil)
                }
                .buttonStyle(PhoneLinkButtonStyle(prominent: false))
                .disabled(store.isWireGuardBusy)
                .onAppear { store.refreshWireGuardStatus() }

                Toggle(isOn: $store.privacyHidePreviews) {
                    Label("Privacy Lock", systemImage: store.privacyHidePreviews ? "eye.slash" : "eye")
                        .font(.system(size: 11.5))
                        .foregroundStyle(PhoneLinkPalette.textSecondary)
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 0.5)

                HStack(spacing: 9) {
                    PhoneLinkJewelIcon(
                        symbol: store.isEncryptedV2 ? "lock.shield.fill" : "lock.shield",
                        topColor: store.isEncryptedV2 ? PhoneLinkPalette.emeraldTop : PhoneLinkPalette.slateTop,
                        bottomColor: store.isEncryptedV2 ? PhoneLinkPalette.emeraldBottom : PhoneLinkPalette.slateBottom,
                        size: 24
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Satyam Kumar")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(PhoneLinkPalette.textPrimary)
                        Text(store.isEncryptedV2 ? "AES-256-GCM · v2" : "Phone Link v2.0")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(PhoneLinkPalette.textTertiary)
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(12)
        .phoneLinkSidebarGlass()
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.20), Color.white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.5
                )
        )
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return PhoneLinkPalette.sage
        case .listening: return PhoneLinkPalette.amber
        case .rejected: return PhoneLinkPalette.rose
        }
    }

    private var statusTitle: String {
        switch store.connectionState {
        case .connected(let name): return name
        case .listening: return "Waiting for Phone"
        case .rejected: return "PIN Rejected"
        }
    }

    private func activeCallBanner(_ call: PhoneCallEvent) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "phone.fill.connection")
                .font(.title2)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.state == .ringing ? "Incoming Call" : (store.isAudioBridgeActive ? "On Call • Mac Mic & Speaker Active" : "On Call"))
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.9))
                Text(call.displayCaller)
                    .font(.headline)
                    .foregroundStyle(.white)
                if !call.phoneNumber.isEmpty && call.displayCaller != call.phoneNumber {
                    Text(call.phoneNumber)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            Spacer()

            if call.state == .ringing {
                Button("Answer") { store.answerActiveCall() }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(.green)

                Button("Decline") { store.rejectActiveCall() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            } else {
                Button {
                    store.toggleMicMute()
                } label: {
                    Label(store.isMicMuted ? "Unmute" : "Mute", systemImage: store.isMicMuted ? "mic.slash.fill" : "mic.fill")
                }
                .buttonStyle(.bordered)
                .tint(.white)

                Button("End Call") { store.endActiveCall() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
        }
        .padding()
        .background(
            LinearGradient(
                colors: call.state == .ringing ? [.green, .mint.opacity(0.8)] : [.blue, .indigo],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    // MARK: - Home Overview Hub
    private var homeOverviewView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Hero Stats Row
                HStack(spacing: 14) {
                    statCard(
                        title: "Notifications",
                        value: "\(store.notifications.count)",
                        icon: "bell.badge.fill",
                        tint: .cyan
                    ) { uiState.selectedTab = .notifications }

                    statCard(
                        title: "SMS Threads",
                        value: "\(store.smsThreads.count)",
                        icon: "message.fill",
                        tint: .indigo
                    ) { uiState.selectedTab = .messages }

                    statCard(
                        title: "Contacts",
                        value: "\(store.contacts.count)",
                        icon: "person.2.fill",
                        tint: .mint
                    ) { uiState.selectedTab = .contacts }

                    statCard(
                        title: "Captured OTPs",
                        value: "\(store.otpHistory.count)",
                        icon: "key.fill",
                        tint: .orange
                    ) { uiState.selectedTab = .filesAndTools }
                }

                // Quick Actions Bar
                VStack(alignment: .leading, spacing: 10) {
                    Text("Quick Actions")
                        .font(.headline)
                    HStack(spacing: 12) {
                        Button { uiState.selectedTab = .screen } label: {
                            Label("Cast Phone Screen", systemImage: "iphone.and.arrow.forward")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.indigo)

                        Button { store.requestPhoneCameraSnap() } label: {
                            Label("Scan Doc / Camera", systemImage: "camera.viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)

                        Button { uiState.selectedTab = .explorer } label: {
                            Label("Browse Phone Files", systemImage: "externaldrive.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)

                        Button { store.toggleRingPhone() } label: {
                            Label(store.isRingingPhone ? "Stop Ringing" : "Ring Phone", systemImage: "bell.and.waves.left.and.right.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(store.isRingingPhone ? .red : .orange)
                    }
                }
                .padding()
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                // Auto-OTP & Focus Status
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Auto-OTP Copier", systemImage: "key.viewfinder")
                                .font(.headline)
                            Spacer()
                            Toggle("", isOn: $store.autoCopyOtp)
                                .toggleStyle(.switch)
                        }
                        if let otp = store.otpHistory.first {
                            HStack {
                                Text(otp.code)
                                    .font(.system(.title2, design: .monospaced).bold())
                                    .foregroundStyle(.mint)
                                Spacer()
                                Button("Copy") { store.copyOtpToClipboard(otp.code) }
                                    .buttonStyle(.bordered)
                            }
                            Text("From \(otp.sender)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Incoming SMS / notification OTPs are automatically copied to your Mac clipboard.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Study / Deep-Work Focus Sync", systemImage: "moon.stars.fill")
                            .font(.headline)
                        Text(store.isFocusActive ? "Phone DND is ON during your Mac focus session." : "Start a focus session to silence your Android phone automatically.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("25m") { store.startFocusSession(minutes: 25) }
                            Button("50m") { store.startFocusSession(minutes: 50) }
                            if store.isFocusActive {
                                Button("Stop") { store.stopFocusSession() }
                                    .tint(.red)
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }

                // Recent Activity Preview
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent Notifications")
                        .font(.headline)
                    if store.notifications.isEmpty {
                        Text("No notifications yet — once paired, live alerts from your Android phone appear here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.notifications.prefix(4)) { item in
                            HStack {
                                Image(systemName: iconForCategory(item.category))
                                    .foregroundStyle(.cyan)
                                Text(item.appName).font(.caption.bold()).foregroundStyle(.cyan)
                                Text(item.title).font(.subheadline.bold()).lineLimit(1)
                                Text(store.privacyHidePreviews ? "••••••" : item.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.receivedAt, style: .time)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding()
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }
            .padding()
        }
    }

    private func statCard(title: String, value: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: icon)
                        .foregroundStyle(tint)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(value)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Phone Screen Mirroring
    private var phoneScreenView: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Android Screen Mirroring & Control")
                    .font(.title3.bold())
                Spacer()
                if store.isScreenMirrorActive {
                    Button("Stop Mirror") { store.stopScreenMirror() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                }
            }
            .padding([.top, .horizontal])

            if let img = store.latestScreenImage {
                GeometryReader { geo in
                    let aspect = img.size.width / max(img.size.height, 1)
                    let maxH = geo.size.height - 16
                    let targetW = min(geo.size.width - 24, maxH * aspect)
                    let targetH = targetW / max(aspect, 0.1)

                    Image(nsImage: img)
                        .resizable()
                        .frame(width: targetW, height: targetH)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(.white.opacity(0.35), lineWidth: 3)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 16)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onEnded { value in
                                    let x1 = max(0, min(1, value.startLocation.x / targetW))
                                    let y1 = max(0, min(1, value.startLocation.y / targetH))
                                    let x2 = max(0, min(1, value.location.x / targetW))
                                    let y2 = max(0, min(1, value.location.y / targetH))
                                    let dist = hypot(value.translation.width, value.translation.height)
                                    if dist < 10 {
                                        store.sendScreenTap(xNorm: x1, yNorm: y1)
                                    } else {
                                        store.sendScreenSwipe(x1: x1, y1: y1, x2: x2, y2: y2)
                                    }
                                }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                HStack(spacing: 24) {
                    Button { store.sendScreenNav("back") } label: { Label("Back", systemImage: "chevron.left") }
                    Button { store.sendScreenNav("home") } label: { Label("Home", systemImage: "circle") }
                    Button { store.sendScreenNav("recents") } label: { Label("Recents", systemImage: "square.on.square") }
                }
                .buttonStyle(.bordered)
                .padding(.bottom, 12)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("Phone Screen Not Streaming")
                        .font(.headline)
                    Text("Start mirroring directly from your Mac. If \"Phone Link Remote Control\" Accessibility is enabled on Android, the consent prompt auto-confirms.")
                        .multilineTextAlignment(.center)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 420)
                    Button {
                        store.requestPhoneScreenMirror()
                    } label: {
                        Label("Start Screen Mirror", systemImage: "play.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Notifications
    private var notificationsView: some View {
        let items = store.notifications.filter { item in
            uiState.searchText.isEmpty ||
                item.title.localizedCaseInsensitiveContains(uiState.searchText) ||
                item.text.localizedCaseInsensitiveContains(uiState.searchText) ||
                item.appName.localizedCaseInsensitiveContains(uiState.searchText)
        }

        return VStack(spacing: 0) {
            HStack {
                Text("Live Notifications")
                    .font(.title3.bold())
                Spacer()
                TextField("Search...", text: $uiState.searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                if !store.notifications.isEmpty {
                    Button("Clear All") { store.clearAllNotifications() }
                }
            }
            .padding()

            Divider().opacity(0.3)

            if items.isEmpty {
                ContentUnavailableView(
                    "No Notifications Yet",
                    systemImage: "bell.slash",
                    description: Text("Notifications from WhatsApp, Google Messages, Gmail, and all apps appear here.")
                )
            } else {
                List(items) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: iconForCategory(item.category))
                            .font(.title3)
                            .foregroundStyle(.cyan)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.appName)
                                    .font(.caption.bold())
                                    .foregroundStyle(.cyan)
                                Spacer()
                                Text(item.receivedAt, style: .time)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(item.title)
                                .font(.headline)
                            Text(store.privacyHidePreviews ? "•••••• (Privacy Lock Enabled)" : item.text)
                                .font(.body)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }

                        Button { store.dismissNotification(item) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - SMS Inbox
    private var smsInboxView: some View {
        let threads = store.smsThreads
        let activeThread = threads.first { $0.id == uiState.selectedThreadId } ?? threads.first

        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("Messages")
                        .font(.headline)
                    Spacer()
                    Button { store.refreshSmsInbox() } label: { Image(systemName: "arrow.clockwise") }
                        .help("Sync Text History")
                    Button {
                        uiState.isComposingNewSms = true
                        uiState.selectedThreadId = nil
                    } label: { Image(systemName: "square.and.pencil") }
                        .help("New SMS")
                }
                .padding(12)

                Divider().opacity(0.3)

                if threads.isEmpty {
                    ContentUnavailableView("No Text History", systemImage: "message", description: Text("Tap Sync after granting SMS permission."))
                } else {
                    List(threads, selection: $uiState.selectedThreadId) { thread in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(thread.displayTitle)
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                Spacer()
                                if let last = thread.lastMessage {
                                    Text(last.date, style: .time)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let last = thread.lastMessage {
                                Text(store.privacyHidePreviews ? "••••••" : ((last.isOutgoing ? "You: " : "") + last.body))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 4)
                        .tag(thread.id)
                        .listRowBackground(Color.clear)
                        .onTapGesture {
                            uiState.isComposingNewSms = false
                            uiState.selectedThreadId = thread.id
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(width: 250)

            Divider().opacity(0.3)

            VStack(spacing: 0) {
                if uiState.isComposingNewSms {
                    HStack {
                        Text("To:").foregroundStyle(.secondary)
                        TextField("Phone number (e.g. +919876543210)", text: $uiState.newSmsRecipient)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding()
                    Divider().opacity(0.3)
                    Spacer()
                    smsReplyBar(targetNumber: uiState.newSmsRecipient)
                } else if let thread = activeThread {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(thread.displayTitle).font(.headline)
                            if thread.displayTitle != thread.phoneNumber {
                                Text(thread.phoneNumber).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            store.placeCall(to: thread.phoneNumber)
                        } label: {
                            Label("Call", systemImage: "phone.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                    }
                    .padding()
                    Divider().opacity(0.3)

                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(thread.messages) { msg in
                                    HStack {
                                        if msg.isOutgoing { Spacer(minLength: 60) }
                                        VStack(alignment: msg.isOutgoing ? .trailing : .leading, spacing: 2) {
                                            Text(msg.body)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .background(
                                                    msg.isOutgoing
                                                        ? AnyShapeStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                                                        : AnyShapeStyle(.white.opacity(0.14))
                                                )
                                                .foregroundStyle(.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                                .textSelection(.enabled)
                                            Text(msg.date, style: .time)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if !msg.isOutgoing { Spacer(minLength: 60) }
                                    }
                                    .id(msg.id)
                                }
                            }
                            .padding()
                        }
                        .onChange(of: thread.messages.count) { _, _ in
                            if let lastId = thread.messages.last?.id {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }

                    Divider().opacity(0.3)
                    smsReplyBar(targetNumber: thread.phoneNumber)
                } else {
                    ContentUnavailableView("Select a Conversation", systemImage: "bubble.left.and.bubble.right")
                }
            }
        }
    }

    private func smsReplyBar(targetNumber: String) -> some View {
        HStack(spacing: 8) {
            TextField("Type an SMS message...", text: $uiState.replyMessage)
                .textFieldStyle(.roundedBorder)
                .onSubmit { sendReply(to: targetNumber) }
            Button("Send") { sendReply(to: targetNumber) }
                .buttonStyle(.borderedProminent)
                .disabled(targetNumber.trimmingCharacters(in: .whitespaces).isEmpty || uiState.replyMessage.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding()
    }

    private func sendReply(to number: String) {
        let trimmed = uiState.replyMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty, !trimmed.isEmpty else { return }
        store.sendSms(to: number, message: trimmed)
        uiState.replyMessage = ""
        if uiState.isComposingNewSms { uiState.isComposingNewSms = false }
    }

    // MARK: - Dialer & Calls
    private var dialerAndCallsView: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                Text("Phone Dialer")
                    .font(.title3.bold())

                HStack {
                    TextField("Enter number...", text: $uiState.dialNumber)
                        .font(.system(size: 22, weight: .medium, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    if !uiState.dialNumber.isEmpty {
                        Button { uiState.dialNumber.removeLast() } label: {
                            Image(systemName: "delete.left.fill")
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)

                let rows = [
                    ["1", "2", "3"],
                    ["4", "5", "6"],
                    ["7", "8", "9"],
                    ["*", "0", "#"]
                ]
                VStack(spacing: 10) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: 14) {
                            ForEach(row, id: \.self) { digit in
                                Button {
                                    uiState.dialNumber.append(digit)
                                } label: {
                                    Text(digit)
                                        .font(.title2.bold())
                                        .frame(width: 58, height: 58)
                                        .background(.white.opacity(0.12), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: 16) {
                    Button {
                        store.placeCall(to: uiState.dialNumber)
                    } label: {
                        Label("Call", systemImage: "phone.fill")
                            .font(.headline)
                            .frame(width: 140, height: 42)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(uiState.dialNumber.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding()
            .frame(width: 300)

            Divider().opacity(0.3)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Recent Calls")
                        .font(.headline)
                    Spacer()
                    Button {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label(store.bluetoothDeviceName != nil ? "BT Connected" : "Bluetooth Settings", systemImage: "wave.3.right.circle.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(store.bluetoothDeviceName != nil ? .green : .cyan)
                }
                .padding()
                Divider().opacity(0.3)
                if store.callHistory.isEmpty {
                    ContentUnavailableView("No Calls Yet", systemImage: "phone.down")
                } else {
                    List(store.callHistory) { call in
                        HStack {
                            Image(systemName: call.state == .missed ? "phone.arrow.down.left" : "phone.fill")
                                .foregroundStyle(call.state == .missed ? .red : .green)
                            VStack(alignment: .leading) {
                                Text(call.displayCaller).font(.headline)
                                Text(call.phoneNumber).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                store.placeCall(to: call.phoneNumber)
                            } label: {
                                Image(systemName: "phone.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Color.clear)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }

    // MARK: - Contacts
    private var contactsView: some View {
        let filtered = store.contacts.filter {
            uiState.contactSearch.isEmpty ||
            $0.name.localizedCaseInsensitiveContains(uiState.contactSearch) ||
            $0.phoneNumber.localizedCaseInsensitiveContains(uiState.contactSearch)
        }

        return VStack(spacing: 0) {
            HStack {
                Text("Contacts (\(store.contacts.count))")
                    .font(.title3.bold())
                Spacer()
                TextField("Search contacts...", text: $uiState.contactSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                Button { store.syncContacts() } label: { Label("Sync", systemImage: "arrow.clockwise") }
            }
            .padding()
            Divider().opacity(0.3)

            if filtered.isEmpty {
                ContentUnavailableView("No Contacts Synced", systemImage: "person.2.slash", description: Text("Tap Sync once connected to your phone."))
            } else {
                List(filtered) { c in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(c.name).font(.headline)
                            Text(c.phoneNumber).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            uiState.isComposingNewSms = true
                            uiState.newSmsRecipient = c.phoneNumber
                            uiState.selectedTab = .messages
                        } label: {
                            Image(systemName: "message.fill")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            store.placeCall(to: c.phoneNumber)
                        } label: {
                            Image(systemName: "phone.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Photos
    private var photosView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Phone Photos & Google Photos")
                    .font(.title3.bold())
                Spacer()
                if let saved = store.savedFullPhotoPath {
                    Text("Saved: \(URL(fileURLWithPath: saved).lastPathComponent)")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                Button { store.syncPhotos() } label: { Label("Sync Photos", systemImage: "arrow.clockwise") }
            }
            .padding()
            Divider().opacity(0.3)

            if store.photos.isEmpty {
                ContentUnavailableView("No Photos Loaded", systemImage: "photo.on.rectangle", description: Text("Grant Photos permission on Android and tap Sync Photos."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                        ForEach(store.photos) { photo in
                            Button {
                                store.downloadFullPhoto(photo)
                            } label: {
                                VStack(spacing: 4) {
                                    if let data = Data(base64Encoded: photo.thumbnailBase64), let img = NSImage(data: data) {
                                        Image(nsImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 130, height: 130)
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                    } else {
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(.white.opacity(0.1))
                                            .frame(width: 130, height: 130)
                                    }
                                    Text(photo.displayName)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .help("Click to download full resolution to ~/Downloads/PhoneLink/Photos")
                        }
                    }
                    .padding()
                }
            }
        }
    }

    // MARK: - Phone File Explorer
    private var phoneExplorerView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Phone File Explorer")
                    .font(.title3.bold())
                Spacer()
                Button {
                    if let parent = store.explorerParentPath {
                        store.browsePhoneFiles(path: parent)
                    }
                } label: { Label("Up", systemImage: "arrow.up") }
                .disabled(store.explorerParentPath == nil)

                Button { store.browsePhoneFiles(path: "") } label: { Label("Home", systemImage: "house.fill") }
                Button { store.browsePhoneFiles(path: store.explorerPath) } label: { Label("Refresh", systemImage: "arrow.clockwise") }

                Button {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK {
                        for url in panel.urls {
                            store.sendFileToPhone(url: url)
                        }
                    }
                } label: { Label("Upload", systemImage: "square.and.arrow.up") }
                .buttonStyle(.borderedProminent)
            }
            .padding()

            HStack {
                Image(systemName: "folder.fill").foregroundStyle(.cyan)
                Text(store.explorerPath.isEmpty ? "/storage/emulated/0" : store.explorerPath)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text("\(store.explorerEntries.count) items")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            Divider().opacity(0.3)

            if store.explorerEntries.isEmpty {
                ContentUnavailableView(
                    "No Files Listed",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("Tap Refresh once connected, and grant \"All Files Access\" on your Android phone to browse every folder.")
                )
            } else {
                List(store.explorerEntries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.isDir ? "folder.fill" : "doc.fill")
                            .font(.title3)
                            .foregroundStyle(entry.isDir ? .cyan : .secondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                                .font(.subheadline.weight(entry.isDir ? .semibold : .regular))
                                .lineLimit(1)
                            if !entry.isDir {
                                Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        if entry.isDir {
                            Button("Open") { store.browsePhoneFiles(path: entry.path) }
                                .buttonStyle(.bordered)
                        } else {
                            Button { store.downloadPhoneFile(entry) } label: {
                                Label("Download", systemImage: "arrow.down.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.cyan)
                        }
                    }
                    .padding(.vertical, 3)
                    .listRowBackground(Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if entry.isDir {
                            store.browsePhoneFiles(path: entry.path)
                        } else {
                            store.downloadPhoneFile(entry)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Files & Tools
    private var filesAndToolsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Seamless File Sharing, Auto-OTP & Remote Tools")
                    .font(.title3.bold())

                VStack(spacing: 8) {
                    Image(systemName: "arrow.up.doc.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.cyan)
                    Text("Drop any file or photo here to send to your Android phone")
                        .font(.subheadline)
                    HStack(spacing: 12) {
                        Button("Choose File to Send...") {
                            let panel = NSOpenPanel()
                            panel.allowsMultipleSelection = true
                            if panel.runModal() == .OK {
                                for url in panel.urls {
                                    store.sendFileToPhone(url: url)
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)

                        Button { store.requestPhoneCameraSnap() } label: {
                            Label("Snap Document from Phone Camera", systemImage: "camera.viewfinder")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(uiState.isDropTargeted ? Color.cyan.opacity(0.2) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6])).foregroundStyle(.cyan.opacity(0.6)))
                .onDrop(of: [.fileURL], isTargeted: $uiState.isDropTargeted) { providers in
                    for p in providers {
                        p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                            if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                                Task { @MainActor in store.sendFileToPhone(url: url) }
                            }
                        }
                    }
                    return true
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Shared Clipboard", systemImage: "doc.on.clipboard.fill").font(.headline)
                        Button("Send Mac Clipboard -> Phone") { store.pushClipboardToPhone() }
                            .buttonStyle(.bordered)
                        if !store.lastPhoneClipboard.isEmpty {
                            Text("From Phone: \(store.lastPhoneClipboard)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Find My Phone", systemImage: "iphone.radiowaves.left.and.right").font(.headline)
                        Button(store.isRingingPhone ? "Stop Ringing" : "Ring Phone Loudly") {
                            store.toggleRingPhone()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(store.isRingingPhone ? .red : .orange)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Media Remote", systemImage: "music.note").font(.headline)
                        HStack {
                            Button { store.sendMedia("prev") } label: { Image(systemName: "backward.fill") }
                            Button { store.sendMedia("play_pause") } label: { Image(systemName: "playpause.fill") }
                            Button { store.sendMedia("next") } label: { Image(systemName: "forward.fill") }
                            Button { store.sendMedia("vol_down") } label: { Image(systemName: "speaker.wave.1.fill") }
                            Button { store.sendMedia("vol_up") } label: { Image(systemName: "speaker.wave.3.fill") }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }

                if !store.otpHistory.isEmpty {
                    Text("Captured OTPs")
                        .font(.headline)
                    ForEach(store.otpHistory.prefix(5)) { otp in
                        HStack {
                            Image(systemName: "key.fill").foregroundStyle(.mint)
                            Text(otp.code).font(.monospaced(.headline)()).foregroundStyle(.mint)
                            Text("from \(otp.sender)").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Copy") { store.copyOtpToClipboard(otp.code) }
                                .buttonStyle(.bordered)
                        }
                        .padding(8)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                Text("Recent File Transfers (~/Downloads/PhoneLink/)")
                    .font(.headline)
                if store.sharedFiles.isEmpty {
                    Text("No files transferred yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.sharedFiles) { file in
                        HStack {
                            Image(systemName: file.isOutgoing ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                                .foregroundStyle(file.isOutgoing ? .cyan : .green)
                            Text(file.fileName).font(.subheadline)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: file.fileSize, countStyle: .file))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Reveal") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.localPath)])
                            }
                            .buttonStyle(.link)
                        }
                        .padding(8)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding()
        }
    }

    // MARK: - Pair & Privacy
    private var pairView: some View {
        VStack(spacing: 18) {
            Text("Pair Your Android Phone")
                .font(.title2.bold())

            Text("100% Local Wi-Fi Only — zero cloud servers, zero tracking, zero third-party relays. Your messages, calls, photos, and files stay strictly between your phone and your Mac.")
                .multilineTextAlignment(.center)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 480)

            QRCodeView(payload: store.qrPayload)
                .frame(width: 170, height: 170)
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .shadow(radius: 6)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("Mac IP:").foregroundStyle(.secondary)
                    Text(store.localIP).font(.monospaced(.body)()).textSelection(.enabled)
                }
                GridRow {
                    Text("Control / Audio / File / Screen Ports:").foregroundStyle(.secondary)
                    Text("\(store.listeningPort) / 48722 / 48723 / 48724").font(.monospaced(.body)())
                }
                GridRow {
                    Text("Pairing PIN:").foregroundStyle(.secondary)
                    Text(store.pairingPin).font(.monospaced(.title3)().bold()).textSelection(.enabled)
                }
            }

            HStack(spacing: 12) {
                Button("Refresh Network") { store.refreshNetworkInfo() }
                Button("New PIN") { store.regeneratePin() }
            }

            VStack(spacing: 6) {
                Toggle(
                    "Experimental Bluetooth Call Mode (HFP 1.7)",
                    isOn: Binding(
                        get: { store.isExperimentalHfpEnabled },
                        set: { store.setExperimentalHfpEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .font(.caption.weight(.semibold))
                Text(store.hfpStatusText)
                    .font(.caption2.monospaced())
                    .foregroundStyle(store.hfpStatusText.hasPrefix("Blocked") ? .orange : .secondary)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: 460)

            Text("Admin: Satyam Kumar • Phone Link for Mac v2.0")
                .font(.footnote.bold())
                .foregroundStyle(.cyan)
                .padding(.top, 8)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func iconForCategory(_ category: NotificationCategory) -> String {
        switch category {
        case .message: return "message.fill"
        case .call: return "phone.fill"
        case .email: return "envelope.fill"
        case .social: return "person.2.fill"
        case .other: return "bell.fill"
        }
    }
}
