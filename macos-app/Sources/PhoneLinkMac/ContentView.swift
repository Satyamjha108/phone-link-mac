import SwiftUI
import PhoneLinkCore

enum DashboardTab: String, CaseIterable, Identifiable {
    case notifications = "Notifications"
    case messages = "Messages"
    case calls = "Calls"
    case pair = "Pair Phone"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .notifications: return "bell.badge"
        case .messages: return "message"
        case .calls: return "phone"
        case .pair: return "qrcode"
        }
    }
}

final class DashboardUIState: ObservableObject {
    @Published var selectedTab: DashboardTab = .notifications
    @Published var searchText: String = ""
    @Published var replyTargetNumber: String = ""
    @Published var replyMessage: String = ""
}

struct ContentView: View {
    @ObservedObject var store: PhoneLinkStore
    @ObservedObject var uiState = DashboardUIState()

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 16) {
                deviceHeader

                List(DashboardTab.allCases, selection: $uiState.selectedTab) { tab in
                    Label(tab.rawValue, systemImage: tab.icon)
                        .tag(tab)
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            VStack(spacing: 0) {
                if let call = store.activeCall {
                    activeCallBanner(call)
                }

                switch uiState.selectedTab {
                case .notifications:
                    notificationsView(filterMessagesOnly: false)
                case .messages:
                    notificationsView(filterMessagesOnly: true)
                case .calls:
                    callsView
                case .pair:
                    pairView
                }
            }
        }
        .onAppear {
            store.markAllRead()
        }
    }

    private var deviceHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 9, height: 9)
                Text(statusTitle)
                    .font(.headline)
                    .lineLimit(1)
            }

            if let battery = store.batteryLevel {
                HStack(spacing: 4) {
                    Image(systemName: store.isCharging ? "battery.100.bolt" : "battery.75")
                    Text("\(battery)%")
                    if store.isCharging {
                        Text("Charging")
                            .foregroundStyle(.green)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Port \(store.listeningPort)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding([.top, .horizontal])
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return .green
        case .listening: return .orange
        case .rejected: return .red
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
                Text(call.state == .ringing ? "Incoming Call" : "On Call")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.85))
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
        }
        .padding()
        .background(call.state == .ringing ? Color.green : Color.blue)
    }

    private func notificationsView(filterMessagesOnly: Bool) -> some View {
        let items = store.notifications.filter { item in
            let matchesCategory = !filterMessagesOnly || item.category == .message
            let matchesSearch = uiState.searchText.isEmpty ||
                item.title.localizedCaseInsensitiveContains(uiState.searchText) ||
                item.text.localizedCaseInsensitiveContains(uiState.searchText) ||
                item.appName.localizedCaseInsensitiveContains(uiState.searchText)
            return matchesCategory && matchesSearch
        }

        return VStack(spacing: 0) {
            HStack {
                TextField("Search notifications...", text: $uiState.searchText)
                    .textFieldStyle(.roundedBorder)
                if !store.notifications.isEmpty {
                    Button("Clear All") {
                        store.clearAllNotifications()
                    }
                }
            }
            .padding()

            if filterMessagesOnly {
                smsComposer
                    .padding([.horizontal, .bottom])
            }

            Divider()

            if items.isEmpty {
                ContentUnavailableView(
                    filterMessagesOnly ? "No Messages Yet" : "No Notifications Yet",
                    systemImage: filterMessagesOnly ? "message" : "bell.slash",
                    description: Text("Notifications from your Android phone will appear here in real time.")
                )
            } else {
                List(items) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: iconForCategory(item.category))
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.appName)
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(item.receivedAt, style: .time)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(item.title)
                                .font(.headline)
                            Text(item.text)
                                .font(.body)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)

                            if let number = item.phoneNumber, !number.isEmpty {
                                Button("Reply to \(number)") {
                                    uiState.replyTargetNumber = number
                                    uiState.selectedTab = .messages
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }
                        }

                        Button {
                            store.dismissNotification(item)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss on Mac & Phone")
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var smsComposer: some View {
        HStack(spacing: 8) {
            TextField("Phone number", text: $uiState.replyTargetNumber)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
            TextField("Type an SMS reply...", text: $uiState.replyMessage)
                .textFieldStyle(.roundedBorder)
            Button("Send SMS") {
                store.sendSms(to: uiState.replyTargetNumber, message: uiState.replyMessage)
                uiState.replyMessage = ""
            }
            .buttonStyle(.borderedProminent)
            .disabled(uiState.replyTargetNumber.isEmpty || uiState.replyMessage.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var callsView: some View {
        Group {
            if store.callHistory.isEmpty {
                ContentUnavailableView(
                    "No Calls Recorded",
                    systemImage: "phone.down",
                    description: Text("Incoming and missed calls from your Android phone will appear here.")
                )
            } else {
                List(store.callHistory) { call in
                    HStack {
                        Image(systemName: call.state == .missed ? "phone.arrow.down.left" : "phone.fill")
                            .foregroundStyle(call.state == .missed ? .red : .green)
                        VStack(alignment: .leading) {
                            Text(call.displayCaller)
                                .font(.headline)
                            Text(call.phoneNumber)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(call.state.rawValue.capitalized)
                                .font(.caption.bold())
                            Text(call.timestamp, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var pairView: some View {
        VStack(spacing: 20) {
            Text("Pair Your Android Phone")
                .font(.title2.bold())

            Text("Make sure your Mac and Android phone are on the same Wi-Fi network, then scan this QR code or enter the details in the Phone Link Android app.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)

            QRCodeView(payload: store.qrPayload)
                .frame(width: 180, height: 180)
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(radius: 4)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("Mac IP:")
                        .foregroundStyle(.secondary)
                    Text(store.localIP)
                        .font(.monospaced(.body)())
                        .textSelection(.enabled)
                }
                GridRow {
                    Text("Port:")
                        .foregroundStyle(.secondary)
                    Text("\(store.listeningPort)")
                        .font(.monospaced(.body)())
                }
                GridRow {
                    Text("Pairing PIN:")
                        .foregroundStyle(.secondary)
                    Text(store.pairingPin)
                        .font(.monospaced(.title3)().bold())
                        .textSelection(.enabled)
                }
            }

            HStack(spacing: 12) {
                Button("Refresh Network") {
                    store.refreshNetworkInfo()
                }
                Button("New PIN") {
                    store.regeneratePin()
                }
            }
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
