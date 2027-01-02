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
    @Published public var bluetoothServerStatus: String = "Starting BT..."

    @Published public var notifications: [PhoneNotification] = []
    @Published public var callHistory: [PhoneCallEvent] = []
    @Published public var activeCall: PhoneCallEvent?
    @Published public var unreadCount: Int = 0

    @Published public var smsMessages: [SmsItemPayload] = []
    @Published public var contacts: [ContactItem] = []
    @Published public var photos: [PhotoThumbItem] = []
    @Published public var savedFullPhotoPath: String?
    @Published public var sharedFiles: [SharedFileItem] = []
    @Published public var lastPhoneClipboard: String = ""
    @Published public var isRingingPhone: Bool = false
    @Published public var privacyHidePreviews: Bool = false

    @Published public var isAudioBridgeActive: Bool = false
    @Published public var isMicMuted: Bool = false
    @Published public var isEncryptedV2: Bool = false
    @Published public var transportLabel: String = "Listening (TCP 48721)"
    @Published public var latestScreenImage: NSImage?
    @Published public var isScreenMirrorActive: Bool = false
    @Published public var explorerPath: String = ""
    @Published public var explorerParentPath: String?
    @Published public var explorerEntries: [PhoneFileEntry] = []
    @Published public var autoCopyOtp: Bool = true
    @Published public var otpHistory: [OtpDetectedPayload] = []
    @Published public var isFocusActive: Bool = false
    @Published public var focusRemainingSeconds: Int = 0
    @Published public var batteryAlertMessage: String?
    @Published public var isExperimentalHfpEnabled: Bool = false
    @Published public var hfpStatusText: String = "Off (opt-in experimental)"
    @Published public var hfpCallState: HfpCallState = .idle
    @Published public var isWireGuardUp: Bool = false
    @Published public var isWireGuardBusy: Bool = false

    private let server = PhoneLinkServer()
    private let hfpServer = HfpHandsFreeServer()
    private let audioBridge = CallAudioBridge()
    private let fileServer = FileTransferServer()
    private let screenMirrorServer = ScreenMirrorServer()
    private let hasBundleIdentifier = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    private var focusTimer: Timer?
    private var notifiedFullCharge = false
    private var notifiedLowBattery = false
    private var btFileBuffers: [String: [Int: Data]] = [:]
    private var hasPeerIP = false

    public var qrPayload: String {
        "phonelink://pair?host=\(localIP)&port=\(listeningPort)&pin=\(pairingPin)"
    }

    public var smsThreads: [SmsThread] {
        let contactLookup: [String: String] = Dictionary(
            contacts.map { (Self.normalizeDigits($0.phoneNumber), $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        let grouped = Dictionary(grouping: smsMessages) { msg in
            Self.normalizeDigits(msg.phoneNumber)
        }
        return grouped.map { key, msgs in
            let sorted = msgs.sorted { $0.dateMs < $1.dateMs }
            let name = sorted.compactMap { $0.contactName }.first { !$0.isEmpty } ?? contactLookup[key]
            let number = sorted.last?.phoneNumber ?? key
            return SmsThread(id: key, phoneNumber: number, contactName: name, messages: sorted)
        }
        .sorted { ($0.lastMessage?.dateMs ?? 0) > ($1.lastMessage?.dateMs ?? 0) }
    }

    public init(autoStart: Bool = true) {
        self.pairingPin = server.currentPin
        server.delegate = self
        hfpServer.delegate = self
        fileServer.delegate = self
        screenMirrorServer.delegate = self
        audioBridge.onMicAudioPacket = { [weak self] pcm in
            self?.server.sendBtAudioChunk(pcm)
        }
        if autoStart {
            requestNotificationPermissionIfBundled()
            server.start()
            fileServer.start()
            screenMirrorServer.start()
            refreshBluetoothStatus()
        }
    }

    private static func normalizeDigits(_ phone: String) -> String {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        return digits.isEmpty ? phone : String(digits.suffix(10))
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

    public func syncContacts() {
        server.requestContacts()
    }

    public func syncPhotos() {
        server.requestPhotos(limit: 48)
    }

    public func downloadFullPhoto(_ photo: PhotoThumbItem) {
        server.requestFullPhoto(photoId: photo.id)
    }

    public func sendFileToPhone(url: URL) {
        if hasPeerIP {
            fileServer.sendFile(url: url)
        } else {
            // Bluetooth RFCOMM chunked fallback
            guard let data = try? Data(contentsOf: url) else { return }
            let fileName = url.lastPathComponent
            let chunkSize = 24 * 1024
            let total = max(1, Int(ceil(Double(data.count) / Double(chunkSize))))
            let tid = UUID().uuidString
            for idx in 0..<total {
                let start = idx * chunkSize
                let end = min(start + chunkSize, data.count)
                let slice = data.subdata(in: start..<end)
                let payload = BtFileChunkPayload(
                    transferId: tid,
                    fileName: fileName,
                    fileSize: Int64(data.count),
                    chunkIndex: idx,
                    totalChunks: total,
                    dataBase64: slice.base64EncodedString()
                )
                server.sendBtFileChunk(payload)
            }
            sharedFiles.insert(SharedFileItem(fileName: fileName, fileSize: Int64(data.count), localPath: url.path, isOutgoing: true), at: 0)
        }
    }

    public func pushClipboardToPhone() {
        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
            server.sendClipboard(text: text)
        }
    }

    public func toggleRingPhone() {
        isRingingPhone.toggle()
        server.sendRingPhone(active: isRingingPhone)
    }

    public func sendMedia(_ action: String) {
        server.sendMediaControl(action: action)
    }

    public func sendScreenTap(xNorm: Double, yNorm: Double) {
        server.sendScreenTouch(action: "tap", x1: xNorm, y1: yNorm)
    }

    public func sendScreenSwipe(x1: Double, y1: Double, x2: Double, y2: Double) {
        server.sendScreenTouch(action: "swipe", x1: x1, y1: y1, x2: x2, y2: y2)
    }

    public func sendScreenNav(_ action: String) {
        server.sendScreenNav(action: action)
    }

    public func stopScreenMirror() {
        server.sendScreenMirrorControl(enabled: false)
        isScreenMirrorActive = false
        latestScreenImage = nil
    }

    public func browsePhoneFiles(path: String = "") {
        server.requestFileList(path: path)
    }

    public func downloadPhoneFile(_ entry: PhoneFileEntry) {
        guard !entry.isDir else {
            browsePhoneFiles(path: entry.path)
            return
        }
        server.requestDownloadFile(path: entry.path)
    }

    public func copyOtpToClipboard(_ code: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
    }

    public func requestPhoneCameraSnap() {
        server.requestCameraSnap()
    }

    public func requestPhoneScreenMirror() {
        server.requestScreenMirror()
    }

    public func startFocusSession(minutes: Int = 25) {
        focusTimer?.invalidate()
        isFocusActive = true
        focusRemainingSeconds = minutes * 60
        server.sendFocusSync(enabled: true, minutes: minutes)
        focusTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.focusRemainingSeconds > 1 {
                    self.focusRemainingSeconds -= 1
                } else {
                    self.stopFocusSession()
                }
            }
        }
    }

    public func stopFocusSession() {
        focusTimer?.invalidate()
        focusTimer = nil
        isFocusActive = false
        focusRemainingSeconds = 0
        server.sendFocusSync(enabled: false, minutes: 0)
    }

    public func placeCall(to phoneNumber: String) {
        let trimmed = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        server.sendMakeCall(phoneNumber: trimmed)
    }

    public func sendSms(to phoneNumber: String, message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phoneNumber.isEmpty, !trimmed.isEmpty else { return }
        server.sendSms(phoneNumber: phoneNumber, message: trimmed)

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

    public func startCallAudioBridge(includeMicrophone: Bool = true) {
        if isAudioBridgeActive && !includeMicrophone { return }
        isAudioBridgeActive = true
        isMicMuted = false
        audioBridge.isMicMuted = false
        audioBridge.start(includeMicrophone: includeMicrophone)
        if includeMicrophone {
            server.sendAudioControl(enabled: true)
        }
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
            checkBatteryAlerts(level: status.batteryLevel, charging: status.isCharging)

        case .notification(let ts, let payload):
            let item = PhoneNotification(payload: payload, timestampMs: ts)
            notifications.removeAll { $0.id == item.id }
            notifications.insert(item, at: 0)
            if notifications.count > 200 {
                notifications = Array(notifications.prefix(200))
            }
            unreadCount += 1
            let bodyText = privacyHidePreviews ? "New notification (hidden by Privacy Lock)" : item.text
            postMacNotification(
                id: "notif-\(item.id)",
                title: "\(item.appName): \(item.title)",
                body: bodyText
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
            let bodyText = privacyHidePreviews ? "New message (hidden by Privacy Lock)" : sms.body
            postMacNotification(
                id: "sms-\(sms.id)",
                title: "SMS from \(sms.displaySender)",
                body: bodyText
            )

        case .contactsSync(_, let payload):
            contacts = payload.contacts.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        case .photosList(_, let payload):
            photos = payload.photos

        case .photoFull(_, let payload):
            if let data = Data(base64Encoded: payload.imageBase64) {
                let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
                    .appendingPathComponent("PhoneLink/Photos", isDirectory: true)
                try? FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
                let target = downloads.appendingPathComponent(payload.displayName)
                try? data.write(to: target)
                savedFullPhotoPath = target.path
                sharedFiles.insert(SharedFileItem(fileName: payload.displayName, fileSize: Int64(data.count), localPath: target.path, isOutgoing: false), at: 0)
                NSWorkspace.shared.open(target)
            }

        case .clipboardUpdate(_, let payload):
            lastPhoneClipboard = payload.text
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(payload.text, forType: .string)

        case .filesList(_, let payload):
            explorerPath = payload.path
            explorerParentPath = payload.parentPath
            explorerEntries = payload.entries

        case .otpDetected(_, let otp):
            otpHistory.insert(otp, at: 0)
            if otpHistory.count > 20 { otpHistory = Array(otpHistory.prefix(20)) }
            if autoCopyOtp {
                copyOtpToClipboard(otp.code)
                postMacNotification(
                    id: "otp-\(otp.id)",
                    title: "OTP \(otp.code) Copied (⌘V)",
                    body: "From \(otp.sender)"
                )
            }

        case .btScreenFrame(_, let frame):
            if let data = Data(base64Encoded: frame.jpegBase64), let img = NSImage(data: data) {
                isScreenMirrorActive = true
                latestScreenImage = img
            }

        case .btFileChunk(_, let chunk):
            guard let part = Data(base64Encoded: chunk.dataBase64) else { return }
            var map = btFileBuffers[chunk.transferId] ?? [:]
            map[chunk.chunkIndex] = part
            btFileBuffers[chunk.transferId] = map
            if map.count >= chunk.totalChunks {
                btFileBuffers.removeValue(forKey: chunk.transferId)
                var full = Data()
                for i in 0..<chunk.totalChunks {
                    if let d = map[i] { full.append(d) }
                }
                let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
                    .appendingPathComponent("PhoneLink", isDirectory: true)
                try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
                let safeName = URL(fileURLWithPath: chunk.fileName).lastPathComponent
                let target = downloadsDir.appendingPathComponent(safeName)
                try? full.write(to: target)
                sharedFiles.insert(SharedFileItem(fileName: safeName, fileSize: Int64(full.count), localPath: target.path, isOutgoing: false), at: 0)
                postMacNotification(id: "btfile-\(chunk.transferId)", title: "File Received (Bluetooth)", body: safeName)
            }

        case .btAudioChunk(_, let audio):
            if let data = Data(base64Encoded: audio.pcmBase64) {
                if !isAudioBridgeActive {
                    startCallAudioBridge(includeMicrophone: false)
                }
                audioBridge.playIncomingAudio(data)
            }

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

    private func checkBatteryAlerts(level: Int, charging: Bool) {
        if charging && level >= 100 {
            if !notifiedFullCharge {
                notifiedFullCharge = true
                batteryAlertMessage = "Phone Battery 100% — Unplug Charger"
                postMacNotification(id: "bat-full", title: "Phone Fully Charged (100%)", body: "Unplug your phone charger to protect battery health.")
            }
        } else if level < 95 {
            notifiedFullCharge = false
        }

        if !charging && level <= 15 && level > 0 {
            if !notifiedLowBattery {
                notifiedLowBattery = true
                batteryAlertMessage = "Low Phone Battery (\(level)%) — Plug In Charger"
                postMacNotification(id: "bat-low", title: "Low Phone Battery (\(level)%)", body: "Connect your phone to a charger soon.")
            }
        } else if level > 20 || charging {
            notifiedLowBattery = false
            if charging { batteryAlertMessage = nil }
        }
    }

    private func requestNotificationPermissionIfBundled() {
        guard hasBundleIdentifier else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func postMacNotification(id: String, title: String, body: String) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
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
        Task { @MainActor in self.listeningPort = port }
    }

    nonisolated public func serverDidUpdateBluetoothStatus(_ status: String) {
        Task { @MainActor in self.bluetoothServerStatus = status }
    }

    nonisolated public func serverDidEstablishSecureSession(_ keys: SecureSessionKeys) {
        self.fileServer.setSessionKey(keys.files)
        self.screenMirrorServer.setSessionKey(keys.mirror)
        self.audioBridge.setSessionKey(keys.audio)
        Task { @MainActor in self.isEncryptedV2 = true }
    }

    nonisolated public func serverDidClearSecureSession() {
        self.fileServer.setSessionKey(nil)
        self.screenMirrorServer.setSessionKey(nil)
        self.audioBridge.setSessionKey(nil)
        Task { @MainActor in self.isEncryptedV2 = false }
    }

    nonisolated public func serverDidUpdateTransport(_ label: String) {
        Task { @MainActor in self.transportLabel = label }
    }

    nonisolated public func serverDidPair(deviceName: String, deviceId: String, sessionToken: String, peerHost: String?) {
        Task { @MainActor in
            self.deviceName = deviceName
            self.connectionState = .connected(deviceName: deviceName)
            self.hasPeerIP = (peerHost != nil && !(peerHost?.isEmpty ?? true))
            self.fileServer.setPeerHost(peerHost)
            self.screenMirrorServer.setAllowedPeerIP(peerHost)
            self.audioBridge.setAllowedPeerIP(peerHost)
            self.refreshBluetoothStatus()
            self.startCallAudioBridge(includeMicrophone: false)
            // Android auto-pushes SMS/contacts/photos on pair_ack; request File Explorer once settled.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 600_000_000)
                self?.browsePhoneFiles(path: "")
            }
        }
    }

    nonisolated public func serverDidRejectPairing(deviceName: String) {
        Task { @MainActor in self.connectionState = .rejected(deviceName: deviceName) }
    }

    nonisolated public func serverDidDisconnect() {
        Task { @MainActor in
            self.connectionState = .listening
            self.transportLabel = "Listening (TCP 48721)"
            self.hasPeerIP = false
            self.fileServer.setPeerHost(nil)
            self.screenMirrorServer.setAllowedPeerIP(nil)
            self.audioBridge.setAllowedPeerIP(nil)
            self.stopCallAudioBridge()
            self.activeCall = nil
        }
    }

    nonisolated public func serverDidReceiveMessage(_ message: IncomingWireMessage) {
        Task { @MainActor in self.handleIncomingMessage(message) }
    }
}

extension PhoneLinkStore: FileTransferDelegate {
    nonisolated public func fileTransferDidReceive(fileName: String, fileSize: Int64, localPath: String) {
        Task { @MainActor in
            self.sharedFiles.insert(SharedFileItem(fileName: fileName, fileSize: fileSize, localPath: localPath, isOutgoing: false), at: 0)
            self.postMacNotification(id: "file-\(UUID().uuidString)", title: "File Received from Phone", body: fileName)
        }
    }

    nonisolated public func fileTransferDidSend(fileName: String, fileSize: Int64, localPath: String) {
        Task { @MainActor in
            self.sharedFiles.insert(SharedFileItem(fileName: fileName, fileSize: fileSize, localPath: localPath, isOutgoing: true), at: 0)
        }
    }
}

extension PhoneLinkStore: ScreenMirrorDelegate {
    nonisolated public func screenMirrorDidReceiveFrame(_ image: NSImage) {
        Task { @MainActor in
            if !self.isScreenMirrorActive {
                self.isScreenMirrorActive = true
                self.startCallAudioBridge(includeMicrophone: false)
            }
            self.latestScreenImage = image
        }
    }

    nonisolated public func screenMirrorDidDisconnect() {
        Task { @MainActor in
            self.isScreenMirrorActive = false
            // The audio bridge belongs to the paired-phone session, not the mirror
            // socket; keep its listener available for retries and call audio.
        }
    }
}

extension PhoneLinkStore {
    public func setExperimentalHfpEnabled(_ enabled: Bool) {
        isExperimentalHfpEnabled = enabled
        if enabled {
            hfpStatusText = "Starting HFP Hands-Free (0x111E)..."
            hfpServer.start()
        } else {
            hfpServer.stop()
            hfpCallState = .idle
            hfpStatusText = "Off (opt-in experimental)"
        }
    }

    public func hfpAnswerCall() { hfpServer.answerCall() }
    public func hfpHangUpCall() { hfpServer.hangUpCall() }
    public func hfpDial(_ number: String) { hfpServer.dial(number: number) }

    public func refreshWireGuardStatus() {
        Task.detached {
            let p = Process()
            let pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/sbin/ifconfig")
            p.standardOutput = pipe
            p.standardError = pipe
            try? p.run()
            p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let up = out.contains("10.77.77.")
            await MainActor.run {
                self.isWireGuardUp = up
            }
        }
    }

    public func toggleWireGuard() {
        guard !isWireGuardBusy else { return }
        let confPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads/phonelink-mac.conf").path
        guard FileManager.default.fileExists(atPath: confPath) else {
            transportLabel = "Missing ~/Downloads/phonelink-mac.conf"
            return
        }
        let action = isWireGuardUp ? "down" : "up"
        isWireGuardBusy = true
        Task.detached {
            let escapedPath = confPath.replacingOccurrences(of: "\"", with: "\\\"")
            let fullCommand = "/usr/bin/env PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin /opt/homebrew/bin/wg-quick \(action) \"\(escapedPath)\""

            // Try passwordless sudo -n first
            let sudoProcess = Process()
            sudoProcess.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            sudoProcess.arguments = ["-n"] + fullCommand.split(separator: " ").map(String.init)
            try? sudoProcess.run()
            sudoProcess.waitUntilExit()

            if sudoProcess.terminationStatus != 0 {
                // Fall back to osascript with administrator privileges
                let appleScript = "do shell script \"\(fullCommand.replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
                let osascriptProcess = Process()
                osascriptProcess.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                osascriptProcess.arguments = ["-e", appleScript]
                try? osascriptProcess.run()
                osascriptProcess.waitUntilExit()
            }

            await MainActor.run {
                self.isWireGuardBusy = false
                self.refreshWireGuardStatus()
            }
        }
    }
}

extension PhoneLinkStore: HfpHandsFreeDelegate {
    nonisolated public func hfpDidUpdateState(_ state: HfpConnectionState) {
        Task { @MainActor in
            switch state {
            case .disconnected:
                self.hfpStatusText = self.isExperimentalHfpEnabled ? "Disconnected" : "Off (opt-in experimental)"
            case .advertising(let ch):
                self.hfpStatusText = "Advertising HFP HF (RFCOMM Ch \(ch))"
            case .slcNegotiating(let name):
                self.hfpStatusText = "Negotiating HFP SLC with \(name)..."
            case .slcReady(let name, let codec):
                self.hfpStatusText = "HFP Ready: \(name) (\(codec.rawValue))"
            case .blocked(let reason):
                self.hfpStatusText = "Blocked: \(reason)"
            }
        }
    }

    nonisolated public func hfpDidUpdateCallState(_ callState: HfpCallState) {
        Task { @MainActor in
            self.hfpCallState = callState
        }
    }

    nonisolated public func hfpDidUpdateRemoteVolume(speaker: Int?, mic: Int?) {
        // Reserved for bidirectional volume UI sync.
    }

    nonisolated public func hfpDidLogEvent(_ message: String) {
        Task { @MainActor in
            self.hfpStatusText = message
        }
    }
}
