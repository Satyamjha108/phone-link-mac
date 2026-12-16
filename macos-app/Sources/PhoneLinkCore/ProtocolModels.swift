import Foundation

public enum WireMessageType: String, Codable, Sendable {
    case pairRequest = "pair_request"
    case pairAck = "pair_ack"
    case deviceStatus = "device_status"
    case notification = "notification"
    case notificationRemoved = "notification_removed"
    case callEvent = "call_event"
    case callAction = "call_action"
    case audioControl = "audio_control"
    case smsHistory = "sms_history"
    case smsReceived = "sms_received"
    case requestSmsHistory = "request_sms_history"
    case dismissNotification = "dismiss_notification"
    case sendSms = "send_sms"
    case ping = "ping"
    case pong = "pong"
}

public struct PairRequestPayload: Codable, Sendable, Equatable {
    public let deviceName: String
    public let deviceId: String
    public let pin: String
    public let token: String?

    enum CodingKeys: String, CodingKey {
        case deviceName = "device_name"
        case deviceId = "device_id"
        case pin
        case token
    }

    public init(deviceName: String, deviceId: String, pin: String, token: String? = nil) {
        self.deviceName = deviceName
        self.deviceId = deviceId
        self.pin = pin
        self.token = token
    }
}

public struct PairAckPayload: Codable, Sendable, Equatable {
    public let accepted: Bool
    public let sessionToken: String?
    public let macName: String

    enum CodingKeys: String, CodingKey {
        case accepted
        case sessionToken = "session_token"
        case macName = "mac_name"
    }

    public init(accepted: Bool, sessionToken: String?, macName: String) {
        self.accepted = accepted
        self.sessionToken = sessionToken
        self.macName = macName
    }
}

public struct DeviceStatusPayload: Codable, Sendable, Equatable {
    public let deviceName: String
    public let batteryLevel: Int
    public let isCharging: Bool

    enum CodingKeys: String, CodingKey {
        case deviceName = "device_name"
        case batteryLevel = "battery_level"
        case isCharging = "is_charging"
    }

    public init(deviceName: String, batteryLevel: Int, isCharging: Bool) {
        self.deviceName = deviceName
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
    }
}

public enum NotificationCategory: String, Codable, Sendable {
    case message
    case call
    case email
    case social
    case other

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = NotificationCategory(rawValue: raw) ?? .other
    }
}

public struct NotificationPayload: Codable, Sendable, Equatable {
    public let id: String
    public let packageName: String
    public let appName: String
    public let title: String
    public let text: String
    public let category: NotificationCategory
    public let phoneNumber: String?

    enum CodingKeys: String, CodingKey {
        case id
        case packageName = "package_name"
        case appName = "app_name"
        case title
        case text
        case category
        case phoneNumber = "phone_number"
    }

    public init(
        id: String,
        packageName: String,
        appName: String,
        title: String,
        text: String,
        category: NotificationCategory = .other,
        phoneNumber: String? = nil
    ) {
        self.id = id
        self.packageName = packageName
        self.appName = appName
        self.title = title
        self.text = text
        self.category = category
        self.phoneNumber = phoneNumber
    }
}

public struct NotificationRemovedPayload: Codable, Sendable, Equatable {
    public let id: String

    public init(id: String) {
        self.id = id
    }
}

public enum CallState: String, Codable, Sendable {
    case ringing
    case offhook
    case idle
    case missed

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CallState(rawValue: raw) ?? .idle
    }
}

public struct CallEventPayload: Codable, Sendable, Equatable {
    public let callId: String
    public let state: CallState
    public let phoneNumber: String
    public let contactName: String?

    enum CodingKeys: String, CodingKey {
        case callId = "call_id"
        case state
        case phoneNumber = "phone_number"
        case contactName = "contact_name"
    }

    public init(callId: String, state: CallState, phoneNumber: String, contactName: String?) {
        self.callId = callId
        self.state = state
        self.phoneNumber = phoneNumber
        self.contactName = contactName
    }
}

public struct CallActionPayload: Codable, Sendable, Equatable {
    public let callId: String
    public let action: String

    enum CodingKeys: String, CodingKey {
        case callId = "call_id"
        case action
    }

    public init(callId: String, action: String) {
        self.callId = callId
        self.action = action
    }
}

public struct AudioControlPayload: Codable, Sendable, Equatable {
    public let enabled: Bool

    public init(enabled: Bool) {
        self.enabled = enabled
    }
}

public struct SmsItemPayload: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let threadId: String
    public let phoneNumber: String
    public let contactName: String?
    public let body: String
    public let dateMs: Int64
    public let isOutgoing: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case threadId = "thread_id"
        case phoneNumber = "phone_number"
        case contactName = "contact_name"
        case body
        case dateMs = "date_ms"
        case isOutgoing = "is_outgoing"
    }

    public var date: Date {
        Date(timeIntervalSince1970: TimeInterval(dateMs) / 1000.0)
    }

    public var displaySender: String {
        if let name = contactName, !name.isEmpty { return name }
        return phoneNumber
    }

    public init(
        id: String,
        threadId: String,
        phoneNumber: String,
        contactName: String?,
        body: String,
        dateMs: Int64,
        isOutgoing: Bool
    ) {
        self.id = id
        self.threadId = threadId
        self.phoneNumber = phoneNumber
        self.contactName = contactName
        self.body = body
        self.dateMs = dateMs
        self.isOutgoing = isOutgoing
    }
}

public struct SmsHistoryPayload: Codable, Sendable, Equatable {
    public let messages: [SmsItemPayload]

    public init(messages: [SmsItemPayload]) {
        self.messages = messages
    }
}

public struct RequestSmsHistoryPayload: Codable, Sendable, Equatable {
    public let limit: Int

    public init(limit: Int = 200) {
        self.limit = limit
    }
}

public struct DismissNotificationPayload: Codable, Sendable, Equatable {
    public let id: String

    public init(id: String) {
        self.id = id
    }
}

public struct SendSmsPayload: Codable, Sendable, Equatable {
    public let phoneNumber: String
    public let message: String

    enum CodingKeys: String, CodingKey {
        case phoneNumber = "phone_number"
        case message
    }

    public init(phoneNumber: String, message: String) {
        self.phoneNumber = phoneNumber
        self.message = message
    }
}

public struct EmptyPayload: Codable, Sendable, Equatable {
    public init() {}
}

public struct WireEnvelope<T: Codable & Sendable>: Codable, Sendable {
    public let type: WireMessageType
    public let timestamp: Int64
    public let payload: T

    public init(type: WireMessageType, timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000), payload: T) {
        self.type = type
        self.timestamp = timestamp
        self.payload = payload
    }
}

public enum IncomingWireMessage: Sendable, Equatable {
    case pairRequest(timestamp: Int64, payload: PairRequestPayload)
    case deviceStatus(timestamp: Int64, payload: DeviceStatusPayload)
    case notification(timestamp: Int64, payload: NotificationPayload)
    case notificationRemoved(timestamp: Int64, payload: NotificationRemovedPayload)
    case callEvent(timestamp: Int64, payload: CallEventPayload)
    case smsHistory(timestamp: Int64, payload: SmsHistoryPayload)
    case smsReceived(timestamp: Int64, payload: SmsItemPayload)
    case ping(timestamp: Int64)
    case unknown(type: String)
}

public enum WireCodec {
    private struct RawHeader: Decodable {
        let type: String
        let timestamp: Int64?
    }

    public static func decode(lineData: Data) throws -> IncomingWireMessage {
        let decoder = JSONDecoder()
        let header = try decoder.decode(RawHeader.self, from: lineData)
        let ts = header.timestamp ?? Int64(Date().timeIntervalSince1970 * 1000)

        guard let msgType = WireMessageType(rawValue: header.type) else {
            return .unknown(type: header.type)
        }

        switch msgType {
        case .pairRequest:
            let env = try decoder.decode(WireEnvelope<PairRequestPayload>.self, from: lineData)
            return .pairRequest(timestamp: env.timestamp, payload: env.payload)
        case .deviceStatus:
            let env = try decoder.decode(WireEnvelope<DeviceStatusPayload>.self, from: lineData)
            return .deviceStatus(timestamp: env.timestamp, payload: env.payload)
        case .notification:
            let env = try decoder.decode(WireEnvelope<NotificationPayload>.self, from: lineData)
            return .notification(timestamp: env.timestamp, payload: env.payload)
        case .notificationRemoved:
            let env = try decoder.decode(WireEnvelope<NotificationRemovedPayload>.self, from: lineData)
            return .notificationRemoved(timestamp: env.timestamp, payload: env.payload)
        case .callEvent:
            let env = try decoder.decode(WireEnvelope<CallEventPayload>.self, from: lineData)
            return .callEvent(timestamp: env.timestamp, payload: env.payload)
        case .smsHistory:
            let env = try decoder.decode(WireEnvelope<SmsHistoryPayload>.self, from: lineData)
            return .smsHistory(timestamp: env.timestamp, payload: env.payload)
        case .smsReceived:
            let env = try decoder.decode(WireEnvelope<SmsItemPayload>.self, from: lineData)
            return .smsReceived(timestamp: env.timestamp, payload: env.payload)
        case .ping:
            return .ping(timestamp: ts)
        default:
            return .unknown(type: header.type)
        }
    }

    public static func encodeLine<T: Codable & Sendable>(_ envelope: WireEnvelope<T>) throws -> Data {
        var data = try JSONEncoder().encode(envelope)
        data.append(0x0A) // '\n'
        return data
    }
}

public struct PhoneNotification: Identifiable, Hashable, Sendable {
    public let id: String
    public let packageName: String
    public let appName: String
    public let title: String
    public let text: String
    public let category: NotificationCategory
    public let phoneNumber: String?
    public let receivedAt: Date

    public init(payload: NotificationPayload, timestampMs: Int64) {
        self.id = payload.id
        self.packageName = payload.packageName
        self.appName = payload.appName
        self.title = payload.title
        self.text = payload.text
        self.category = payload.category
        self.phoneNumber = payload.phoneNumber
        self.receivedAt = Date(timeIntervalSince1970: TimeInterval(timestampMs) / 1000.0)
    }
}

public struct PhoneCallEvent: Identifiable, Hashable, Sendable {
    public let id: String
    public let state: CallState
    public let phoneNumber: String
    public let contactName: String?
    public let timestamp: Date

    public var displayCaller: String {
        if let name = contactName, !name.isEmpty {
            return name
        }
        return phoneNumber.isEmpty ? "Unknown Caller" : phoneNumber
    }

    public init(payload: CallEventPayload, timestampMs: Int64) {
        self.id = payload.callId
        self.state = payload.state
        self.phoneNumber = payload.phoneNumber
        self.contactName = payload.contactName
        self.timestamp = Date(timeIntervalSince1970: TimeInterval(timestampMs) / 1000.0)
    }
}
