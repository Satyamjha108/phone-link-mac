import Foundation

public enum WireMessageType: String, Codable, Sendable {
    case pairRequest = "pair_request"
    case pairAck = "pair_ack"
    case deviceStatus = "device_status"
    case notification = "notification"
    case notificationRemoved = "notification_removed"
    case callEvent = "call_event"
    case callAction = "call_action"
    case makeCall = "make_call"
    case audioControl = "audio_control"
    case smsHistory = "sms_history"
    case smsReceived = "sms_received"
    case requestSmsHistory = "request_sms_history"
    case contactsSync = "contacts_sync"
    case requestContacts = "request_contacts"
    case photosList = "photos_list"
    case requestPhotos = "request_photos"
    case requestFullPhoto = "request_full_photo"
    case photoFull = "photo_full"
    case clipboardUpdate = "clipboard_update"
    case ringPhone = "ring_phone"
    case mediaControl = "media_control"
    case screenTouch = "screen_touch"
    case screenNav = "screen_nav"
    case screenMirrorControl = "screen_mirror_control"
    case listFiles = "list_files"
    case filesList = "files_list"
    case downloadFile = "download_file"
    case otpDetected = "otp_detected"
    case focusSync = "focus_sync"
    case requestCameraSnap = "request_camera_snap"
    case requestScreenMirror = "request_screen_mirror"
    case btScreenFrame = "bt_screen_frame"
    case btFileChunk = "bt_file_chunk"
    case btAudioChunk = "bt_audio_chunk"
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
    public let protocolVersion: Int?
    public let clientPubkey: String?

    enum CodingKeys: String, CodingKey {
        case deviceName = "device_name"
        case deviceId = "device_id"
        case pin, token
        case protocolVersion = "protocol_version"
        case clientPubkey = "client_pubkey"
    }

    public init(
        deviceName: String,
        deviceId: String,
        pin: String,
        token: String? = nil,
        protocolVersion: Int? = nil,
        clientPubkey: String? = nil
    ) {
        self.deviceName = deviceName
        self.deviceId = deviceId
        self.pin = pin
        self.token = token
        self.protocolVersion = protocolVersion
        self.clientPubkey = clientPubkey
    }
}

public struct PairAckPayload: Codable, Sendable, Equatable {
    public let accepted: Bool
    public let sessionToken: String?
    public let macName: String
    public let macIp: String?
    public let protocolVersion: Int?
    public let serverPubkey: String?
    public let kdfContext: String?

    enum CodingKeys: String, CodingKey {
        case accepted, sessionToken = "session_token", macName = "mac_name", macIp = "mac_ip"
        case protocolVersion = "protocol_version"
        case serverPubkey = "server_pubkey"
        case kdfContext = "kdf_context"
    }

    public init(
        accepted: Bool,
        sessionToken: String?,
        macName: String,
        macIp: String? = nil,
        protocolVersion: Int? = nil,
        serverPubkey: String? = nil,
        kdfContext: String? = nil
    ) {
        self.accepted = accepted
        self.sessionToken = sessionToken
        self.macName = macName
        self.macIp = macIp
        self.protocolVersion = protocolVersion
        self.serverPubkey = serverPubkey
        self.kdfContext = kdfContext
    }
}

public struct DeviceStatusPayload: Codable, Sendable, Equatable {
    public let deviceName: String
    public let batteryLevel: Int
    public let isCharging: Bool

    enum CodingKeys: String, CodingKey {
        case deviceName = "device_name", batteryLevel = "battery_level", isCharging = "is_charging"
    }

    public init(deviceName: String, batteryLevel: Int, isCharging: Bool) {
        self.deviceName = deviceName; self.batteryLevel = batteryLevel; self.isCharging = isCharging
    }
}

public enum NotificationCategory: String, Codable, Sendable {
    case message, call, email, social, other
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
        case id, packageName = "package_name", appName = "app_name", title, text, category, phoneNumber = "phone_number"
    }

    public init(id: String, packageName: String, appName: String, title: String, text: String, category: NotificationCategory = .other, phoneNumber: String? = nil) {
        self.id = id; self.packageName = packageName; self.appName = appName; self.title = title; self.text = text; self.category = category; self.phoneNumber = phoneNumber
    }
}

public struct NotificationRemovedPayload: Codable, Sendable, Equatable {
    public let id: String
    public init(id: String) { self.id = id }
}

public enum CallState: String, Codable, Sendable {
    case ringing, offhook, idle, missed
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
        case callId = "call_id", state, phoneNumber = "phone_number", contactName = "contact_name"
    }

    public init(callId: String, state: CallState, phoneNumber: String, contactName: String?) {
        self.callId = callId; self.state = state; self.phoneNumber = phoneNumber; self.contactName = contactName
    }
}

public struct CallActionPayload: Codable, Sendable, Equatable {
    public let callId: String
    public let action: String
    enum CodingKeys: String, CodingKey { case callId = "call_id", action }
    public init(callId: String, action: String) { self.callId = callId; self.action = action }
}

public struct MakeCallPayload: Codable, Sendable, Equatable {
    public let phoneNumber: String
    enum CodingKeys: String, CodingKey { case phoneNumber = "phone_number" }
    public init(phoneNumber: String) { self.phoneNumber = phoneNumber }
}

public struct AudioControlPayload: Codable, Sendable, Equatable {
    public let enabled: Bool
    public init(enabled: Bool) { self.enabled = enabled }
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
        case id, threadId = "thread_id", phoneNumber = "phone_number", contactName = "contact_name", body, dateMs = "date_ms", isOutgoing = "is_outgoing"
    }

    public var date: Date { Date(timeIntervalSince1970: TimeInterval(dateMs) / 1000.0) }
    public var displaySender: String {
        if let name = contactName, !name.isEmpty { return name }
        return phoneNumber
    }

    public init(id: String, threadId: String, phoneNumber: String, contactName: String?, body: String, dateMs: Int64, isOutgoing: Bool) {
        self.id = id; self.threadId = threadId; self.phoneNumber = phoneNumber; self.contactName = contactName; self.body = body; self.dateMs = dateMs; self.isOutgoing = isOutgoing
    }
}

public struct SmsHistoryPayload: Codable, Sendable, Equatable {
    public let messages: [SmsItemPayload]
    public init(messages: [SmsItemPayload]) { self.messages = messages }
}

public struct RequestSmsHistoryPayload: Codable, Sendable, Equatable {
    public let limit: Int
    public init(limit: Int = 200) { self.limit = limit }
}

public struct ContactItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let phoneNumber: String

    enum CodingKeys: String, CodingKey {
        case id, name, phoneNumber = "phone_number"
    }

    public init(id: String, name: String, phoneNumber: String) {
        self.id = id; self.name = name; self.phoneNumber = phoneNumber
    }
}

public struct ContactsSyncPayload: Codable, Sendable, Equatable {
    public let contacts: [ContactItem]
    public init(contacts: [ContactItem]) { self.contacts = contacts }
}

public struct PhotoThumbItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let displayName: String
    public let dateMs: Int64
    public let thumbnailBase64: String

    enum CodingKeys: String, CodingKey {
        case id, displayName = "display_name", dateMs = "date_ms", thumbnailBase64 = "thumbnail_base64"
    }

    public init(id: String, displayName: String, dateMs: Int64, thumbnailBase64: String) {
        self.id = id; self.displayName = displayName; self.dateMs = dateMs; self.thumbnailBase64 = thumbnailBase64
    }
}

public struct PhotosListPayload: Codable, Sendable, Equatable {
    public let photos: [PhotoThumbItem]
    public init(photos: [PhotoThumbItem]) { self.photos = photos }
}

public struct RequestPhotosPayload: Codable, Sendable, Equatable {
    public let limit: Int
    public init(limit: Int = 48) { self.limit = limit }
}

public struct RequestFullPhotoPayload: Codable, Sendable, Equatable {
    public let photoId: String
    enum CodingKeys: String, CodingKey { case photoId = "photo_id" }
    public init(photoId: String) { self.photoId = photoId }
}

public struct PhotoFullPayload: Codable, Sendable, Equatable {
    public let photoId: String
    public let displayName: String
    public let imageBase64: String

    enum CodingKeys: String, CodingKey {
        case photoId = "photo_id", displayName = "display_name", imageBase64 = "image_base64"
    }
}

public struct ClipboardPayload: Codable, Sendable, Equatable {
    public let text: String
    public init(text: String) { self.text = text }
}

public struct RingPhonePayload: Codable, Sendable, Equatable {
    public let active: Bool
    public init(active: Bool) { self.active = active }
}

public struct MediaControlPayload: Codable, Sendable, Equatable {
    public let action: String // "play_pause", "next", "prev", "vol_up", "vol_down"
    public init(action: String) { self.action = action }
}

public struct ScreenTouchPayload: Codable, Sendable, Equatable {
    public let action: String // "tap" | "swipe"
    public let x1: Double
    public let y1: Double
    public let x2: Double?
    public let y2: Double?

    public init(action: String, x1: Double, y1: Double, x2: Double? = nil, y2: Double? = nil) {
        self.action = action; self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2
    }
}

public struct ScreenNavPayload: Codable, Sendable, Equatable {
    public let action: String // "back" | "home" | "recents"
    public init(action: String) { self.action = action }
}

public struct ListFilesPayload: Codable, Sendable, Equatable {
    public let path: String
    public init(path: String = "") { self.path = path }
}

public struct PhoneFileEntry: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDir: Bool
    public let size: Int64
    public let modifiedMs: Int64

    enum CodingKeys: String, CodingKey {
        case name, path
        case isDir = "is_dir"
        case size
        case modifiedMs = "modified_ms"
    }
}

public struct FilesListPayload: Codable, Sendable, Equatable {
    public let path: String
    public let parentPath: String?
    public let entries: [PhoneFileEntry]

    enum CodingKeys: String, CodingKey {
        case path
        case parentPath = "parent_path"
        case entries
    }
}

public struct DownloadFilePayload: Codable, Sendable, Equatable {
    public let path: String
    public init(path: String) { self.path = path }
}

public struct OtpDetectedPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(code)-\(receivedMs)" }
    public let code: String
    public let sender: String
    public let preview: String
    public let receivedMs: Int64

    enum CodingKeys: String, CodingKey {
        case code, sender, preview
        case receivedMs = "received_ms"
    }

    public init(code: String, sender: String, preview: String, receivedMs: Int64) {
        self.code = code; self.sender = sender; self.preview = preview; self.receivedMs = receivedMs
    }
}

public struct FocusSyncPayload: Codable, Sendable, Equatable {
    public let enabled: Bool
    public let minutes: Int
    public init(enabled: Bool, minutes: Int = 25) {
        self.enabled = enabled; self.minutes = minutes
    }
}

public struct BtScreenFramePayload: Codable, Sendable, Equatable {
    public let jpegBase64: String
    enum CodingKeys: String, CodingKey { case jpegBase64 = "jpeg_base64" }
    public init(jpegBase64: String) { self.jpegBase64 = jpegBase64 }
}

public struct BtFileChunkPayload: Codable, Sendable, Equatable {
    public let transferId: String
    public let fileName: String
    public let fileSize: Int64
    public let chunkIndex: Int
    public let totalChunks: Int
    public let dataBase64: String

    enum CodingKeys: String, CodingKey {
        case transferId = "transfer_id"
        case fileName = "file_name"
        case fileSize = "file_size"
        case chunkIndex = "chunk_index"
        case totalChunks = "total_chunks"
        case dataBase64 = "data_base64"
    }

    public init(transferId: String, fileName: String, fileSize: Int64, chunkIndex: Int, totalChunks: Int, dataBase64: String) {
        self.transferId = transferId; self.fileName = fileName; self.fileSize = fileSize
        self.chunkIndex = chunkIndex; self.totalChunks = totalChunks; self.dataBase64 = dataBase64
    }
}

public struct BtAudioChunkPayload: Codable, Sendable, Equatable {
    public let pcmBase64: String
    enum CodingKeys: String, CodingKey { case pcmBase64 = "pcm_base64" }
    public init(pcmBase64: String) { self.pcmBase64 = pcmBase64 }
}

public struct DismissNotificationPayload: Codable, Sendable, Equatable {
    public let id: String
    public init(id: String) { self.id = id }
}

public struct SendSmsPayload: Codable, Sendable, Equatable {
    public let phoneNumber: String
    public let message: String
    enum CodingKeys: String, CodingKey { case phoneNumber = "phone_number", message }
    public init(phoneNumber: String, message: String) { self.phoneNumber = phoneNumber; self.message = message }
}

public struct EmptyPayload: Codable, Sendable, Equatable {
    public init() {}
}

public struct WireEnvelope<T: Codable & Sendable>: Codable, Sendable {
    public let type: WireMessageType
    public let timestamp: Int64
    public let payload: T

    public init(type: WireMessageType, timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000), payload: T) {
        self.type = type; self.timestamp = timestamp; self.payload = payload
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
    case contactsSync(timestamp: Int64, payload: ContactsSyncPayload)
    case photosList(timestamp: Int64, payload: PhotosListPayload)
    case photoFull(timestamp: Int64, payload: PhotoFullPayload)
    case clipboardUpdate(timestamp: Int64, payload: ClipboardPayload)
    case filesList(timestamp: Int64, payload: FilesListPayload)
    case otpDetected(timestamp: Int64, payload: OtpDetectedPayload)
    case btScreenFrame(timestamp: Int64, payload: BtScreenFramePayload)
    case btFileChunk(timestamp: Int64, payload: BtFileChunkPayload)
    case btAudioChunk(timestamp: Int64, payload: BtAudioChunkPayload)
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
        case .contactsSync:
            let env = try decoder.decode(WireEnvelope<ContactsSyncPayload>.self, from: lineData)
            return .contactsSync(timestamp: env.timestamp, payload: env.payload)
        case .photosList:
            let env = try decoder.decode(WireEnvelope<PhotosListPayload>.self, from: lineData)
            return .photosList(timestamp: env.timestamp, payload: env.payload)
        case .photoFull:
            let env = try decoder.decode(WireEnvelope<PhotoFullPayload>.self, from: lineData)
            return .photoFull(timestamp: env.timestamp, payload: env.payload)
        case .clipboardUpdate:
            let env = try decoder.decode(WireEnvelope<ClipboardPayload>.self, from: lineData)
            return .clipboardUpdate(timestamp: env.timestamp, payload: env.payload)
        case .filesList:
            let env = try decoder.decode(WireEnvelope<FilesListPayload>.self, from: lineData)
            return .filesList(timestamp: env.timestamp, payload: env.payload)
        case .otpDetected:
            let env = try decoder.decode(WireEnvelope<OtpDetectedPayload>.self, from: lineData)
            return .otpDetected(timestamp: env.timestamp, payload: env.payload)
        case .btScreenFrame:
            let env = try decoder.decode(WireEnvelope<BtScreenFramePayload>.self, from: lineData)
            return .btScreenFrame(timestamp: env.timestamp, payload: env.payload)
        case .btFileChunk:
            let env = try decoder.decode(WireEnvelope<BtFileChunkPayload>.self, from: lineData)
            return .btFileChunk(timestamp: env.timestamp, payload: env.payload)
        case .btAudioChunk:
            let env = try decoder.decode(WireEnvelope<BtAudioChunkPayload>.self, from: lineData)
            return .btAudioChunk(timestamp: env.timestamp, payload: env.payload)
        case .ping:
            return .ping(timestamp: ts)
        default:
            return .unknown(type: header.type)
        }
    }

    public static func encodeLine<T: Codable & Sendable>(_ envelope: WireEnvelope<T>) throws -> Data {
        var data = try JSONEncoder().encode(envelope)
        data.append(0x0A)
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
        self.id = payload.id; self.packageName = payload.packageName; self.appName = payload.appName
        self.title = payload.title; self.text = payload.text; self.category = payload.category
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
        if let name = contactName, !name.isEmpty { return name }
        return phoneNumber.isEmpty ? "Unknown Caller" : phoneNumber
    }

    public init(payload: CallEventPayload, timestampMs: Int64) {
        self.id = payload.callId; self.state = payload.state
        self.phoneNumber = payload.phoneNumber; self.contactName = payload.contactName
        self.timestamp = Date(timeIntervalSince1970: TimeInterval(timestampMs) / 1000.0)
    }
}

public struct SharedFileItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let fileSize: Int64
    public let localPath: String
    public let isOutgoing: Bool
    public let timestamp: Date

    public init(id: String = UUID().uuidString, fileName: String, fileSize: Int64, localPath: String, isOutgoing: Bool, timestamp: Date = Date()) {
        self.id = id; self.fileName = fileName; self.fileSize = fileSize; self.localPath = localPath; self.isOutgoing = isOutgoing; self.timestamp = timestamp
    }
}
