import Foundation
import UserNotifications
import AppKit

public enum ConnectionState: Equatable, Sendable {
    case listening
    case connected(deviceName: String)
    case rejected(deviceName: String)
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

    @Published public var notifications: [PhoneNotification] = []
    @Published public var callHistory: [PhoneCallEvent] = []
    @Published public var activeCall: PhoneCallEvent?
    @Published public var unreadCount: Int = 0

    private let server = PhoneLinkServer()
    private let hasBundleIdentifier = Bundle.main.bundleIdentifier != nil

    public var qrPayload: String {
        "phonelink://pair?host=\(localIP)&port=\(listeningPort)&pin=\(pairingPin)"
    }

    public init(autoStart: Bool = true) {
        self.pairingPin = server.currentPin
        server.delegate = self
        if autoStart {
            requestNotificationPermissionIfBundled()
            server.start()
        }
    }

    public func refreshNetworkInfo() {
        localIP = PhoneLinkServer.localWiFiIPAddress()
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

    public func sendSms(to phoneNumber: String, message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phoneNumber.isEmpty, !trimmed.isEmpty else { return }
        server.sendSms(phoneNumber: phoneNumber, message: trimmed)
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
            case .missed:
                activeCall = nil
                callHistory.insert(call, at: 0)
                postMacNotification(
                    id: "missed-\(call.id)",
                    title: "Missed Call from \(call.displayCaller)",
                    body: call.phoneNumber
                )
            case .idle:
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
            // Fallback when launched directly via `swift run` without an .app bundle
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
            self.activeCall = nil
        }
    }

    nonisolated public func serverDidReceiveMessage(_ message: IncomingWireMessage) {
        Task { @MainActor in
            self.handleIncomingMessage(message)
        }
    }
}
