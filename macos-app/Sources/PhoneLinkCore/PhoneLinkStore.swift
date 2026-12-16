import Foundation
import UserNotifications
import AppKit

public enum ConnectionState: Equatable, Sendable {
    case listening
    case connected(deviceName: String)
    case rejected(deviceName: String)
}

public struct SmsThread: Identifiable, Hashable, Sendable {
    public let id: String
    public let phoneNumber: String
    public let contactName: String?
    public let messages: [SmsItemPayload]

    public var displayTitle: String {
        if let name = contactName, !name.isEmpty { return name }
        return phoneNumber
    }

    public var lastMessage: SmsItemPayload? {
        messages.last
    }
}

@MainActor
public final class PhoneLinkStore: ObservableObject {
    @Published public var connectionState: ConnectionState = .listening
    @Published public var listeningPort: UInt16 = PhoneLinkServer.defaultPort
    @Published public var localIP: String = PhoneLinkServer.localWiFiIPAddress()
    @Published public var pairingPin: String
    @Published public var deviceName: String = "No Phone Connected"
    @Published public var batteryLevel: Int?
    @Published public var isCharging: Bool = false
    @Published public var bluetoothDeviceName: String?

    @Published public var notifications: [PhoneNotification] = []
    @Published public var callHistory: [PhoneCallEvent] = []
    @Published public var activeCall: PhoneCallEvent?
    @Published public var unreadCount: Int = 0

    @Published public var smsMessages: [SmsItemPayload] = []
    @Published public var isAudioBridgeActive: Bool = false
    @Published public var isMicMuted: Bool = false

    private let server = PhoneLinkServer()
    private let audioBridge = CallAudioBridge()
    private let hasBundleIdentifier = Bundle.main.bundleIdentifier != nil

    public var qrPayload: String {
        "phonelink://pair?host=\(localIP)&port=\(listeningPort)&pin=\(pairingPin)"
    }

    public var smsThreads: [SmsThread] {
        let grouped = Dictionary(grouping: smsMessages) { msg in
            let digits = msg.phoneNumber.filter { $0.isNumber || $0 == "+" }
            return digits.isEmpty ? msg.phoneNumber : String(digits.suffix(10))
        }
        return grouped.map { key, msgs in
            let sorted = msgs.sorted { $0.dateMs < $1.dateMs }
            let name = sorted.compactMap { $0.contactName }.first { !$0.isEmpty }
            let number = sorted.last?.phoneNumber ?? key
            return SmsThread(id: key, phoneNumber: number, contactName: name, messages: sorted)
        }
        .sorted { ($0.lastMessage?.dateMs ?? 0) > ($1.lastMessage?.dateMs ?? 0) }
    }

    public init(autoStart: Bool = true) {
        self.pairingPin = server.currentPin
        server.delegate = self
        if autoStart {
            requestNotificationPermissionIfBundled()
            server.start()
            refreshBluetoothStatus()
        }
    }

    public func refreshNetworkInfo() {
        localIP = PhoneLinkServer.localWiFiIPAddress()
        refreshBluetoothStatus()
    }

    public func refreshBluetoothStatus() {
        bluetoothDeviceName = CallAudioBridge.connectedBluetoothPhoneName()
    }

    public func regeneratePin() {
        pairingPin = server.regeneratePin()
    }

    public func dismissNotification(_ notification: PhoneNotification) {
        notifications.removeAll { $0.id == notification.id }
        server.sendDismissNotification(id: notification.id)
    }

    public func clearAllNotifications() {
        for n in notifications {
            server.sendDismissNotification(id: n.id)
        }
        notifications.removeAll()
        unreadCount = 0
    }

    public func refreshSmsInbox() {
        server.requestSmsHistory(limit: 200)
    }

    public func sendSms(to phoneNumber: String, message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phoneNumber.isEmpty, !trimmed.isEmpty else { return }
        server.sendSms(phoneNumber: phoneNumber, message: trimmed)

        // Optimistically append to local SMS inbox
        let item = SmsItemPayload(
            id: UUID().uuidString,
            threadId: phoneNumber,
            phoneNumber: phoneNumber,
            contactName: nil,
            body: trimmed,
            dateMs: Int64(Date().timeIntervalSince1970 * 1000),
            isOutgoing: true
        )
        smsMessages.append(item)
    }

    public func answerActiveCall() {
        guard let call = activeCall else { return }
        server.sendCallAction(callId: call.id, action: "answer")
        startCallAudioBridge()
    }

    public func rejectActiveCall() {
        guard let call = activeCall else { return }
        server.sendCallAction(callId: call.id, action: "reject")
        stopCallAudioBridge()
        activeCall = nil
    }

    public func endActiveCall() {
        guard let call = activeCall else { return }
        server.sendCallAction(callId: call.id, action: "end")
        stopCallAudioBridge()
        activeCall = nil
    }

    public func toggleMicMute() {
        isMicMuted.toggle()
        audioBridge.isMicMuted = isMicMuted
    }

    public func startCallAudioBridge() {
        guard !isAudioBridgeActive else { return }
        isAudioBridgeActive = true
        isMicMuted = false
        audioBridge.isMicMuted = false
        audioBridge.start()
        server.sendAudioControl(enabled: true)
    }

    public func stopCallAudioBridge() {
        guard isAudioBridgeActive else { return }
        isAudioBridgeActive = false
        audioBridge.stop()
        server.sendAudioControl(enabled: false)
    }

    public func markAllRead() {
        unreadCount = 0
    }

    public func handleIncomingMessage(_ message: IncomingWireMessage) {
        switch message {
        case .deviceStatus(_, let status):
            deviceName = status.deviceName
            batteryLevel = status.batteryLevel
            isCharging = status.isCharging
            connectionState = .connected(deviceName: status.deviceName)
            refreshBluetoothStatus()

        case .notification(let ts, let payload):
            let item = PhoneNotification(payload: payload, timestampMs: ts)
            notifications.removeAll { $0.id == item.id }
            notifications.insert(item, at: 0)
            if notifications.count > 200 {
                notifications = Array(notifications.prefix(200))
            }
            unreadCount += 1
            postMacNotification(
                id: "notif-\(item.id)",
                title: "\(item.appName): \(item.title)",
                body: item.text
            )

        case .notificationRemoved(_, let payload):
            notifications.removeAll { $0.id == payload.id }

        case .smsHistory(_, let history):
            let existingIds = Set(history.messages.map { $0.id })
            let remaining = smsMessages.filter { !existingIds.contains($0.id) && !$0.isOutgoing }
            smsMessages = (history.messages + remaining).sorted { $0.dateMs < $1.dateMs }

        case .smsReceived(_, let sms):
            if !smsMessages.contains(where: { $0.id == sms.id }) {
                smsMessages.append(sms)
            }
            postMacNotification(
                id: "sms-\(sms.id)",
                title: "SMS from \(sms.displaySender)",
                body: sms.body
            )

        case .callEvent(let ts, let payload):
            let call = PhoneCallEvent(payload: payload, timestampMs: ts)
            switch call.state {
            case .ringing:
                activeCall = call
                callHistory.insert(call, at: 0)
                postMacNotification(
                    id: "call-\(call.id)",
                    title: "Incoming Call: \(call.displayCaller)",
                    body: call.phoneNumber
                )
                NSSound.beep()
            case .offhook:
                activeCall = call
                startCallAudioBridge()
            case .missed:
                stopCallAudioBridge()
                activeCall = nil
                callHistory.insert(call, at: 0)
                postMacNotification(
                    id: "missed-\(call.id)",
                    title: "Missed Call from \(call.displayCaller)",
                    body: call.phoneNumber
                )
            case .idle:
                stopCallAudioBridge()
                activeCall = nil
            }

        case .pairRequest, .ping, .unknown:
            break
        }
    }

    private func requestNotificationPermissionIfBundled() {
        guard hasBundleIdentifier else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func postMacNotification(id: String, title: String, body: String) {
        if hasBundleIdentifier {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        } else {
            let escapedTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
            let escapedBody = body.replacingOccurrences(of: "\"", with: "\\\"")
            let script = "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\""
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            try? process.run()
        }
    }
}

extension PhoneLinkStore: PhoneLinkServerDelegate {
    nonisolated public func serverDidUpdateListeningPort(_ port: UInt16) {
        Task { @MainActor in
            self.listeningPort = port
        }
    }

    nonisolated public func serverDidPair(deviceName: String, deviceId: String, sessionToken: String) {
        Task { @MainActor in
            self.deviceName = deviceName
            self.connectionState = .connected(deviceName: deviceName)
            self.refreshBluetoothStatus()
            self.refreshSmsInbox()
        }
    }

    nonisolated public func serverDidRejectPairing(deviceName: String) {
        Task { @MainActor in
            self.connectionState = .rejected(deviceName: deviceName)
        }
    }

    nonisolated public func serverDidDisconnect() {
        Task { @MainActor in
            self.connectionState = .listening
            self.stopCallAudioBridge()
            self.activeCall = nil
        }
    }

    nonisolated public func serverDidReceiveMessage(_ message: IncomingWireMessage) {
        Task { @MainActor in
            self.handleIncomingMessage(message)
        }
    }
}
