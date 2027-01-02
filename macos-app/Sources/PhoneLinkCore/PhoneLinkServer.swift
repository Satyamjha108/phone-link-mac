import Foundation
import Network
import Security
import Darwin

public protocol PhoneLinkServerDelegate: AnyObject, Sendable {
    func serverDidUpdateListeningPort(_ port: UInt16)
    func serverDidUpdateBluetoothStatus(_ status: String)
    func serverDidPair(deviceName: String, deviceId: String, sessionToken: String, peerHost: String?)
    func serverDidRejectPairing(deviceName: String)
    func serverDidDisconnect()
    func serverDidReceiveMessage(_ message: IncomingWireMessage)
    func serverDidEstablishSecureSession(_ keys: SecureSessionKeys)
    func serverDidClearSecureSession()
    func serverDidUpdateTransport(_ label: String)
}

public extension PhoneLinkServerDelegate {
    func serverDidEstablishSecureSession(_ keys: SecureSessionKeys) {}
    func serverDidClearSecureSession() {}
    func serverDidUpdateTransport(_ label: String) {}
}

public final class PhoneLinkServer: @unchecked Sendable {
    public static let defaultPort: UInt16 = 48721

    private let queue = DispatchQueue(label: "com.phonelink.mac.server")
    private var listener: NWListener?
    private var activeConnection: NWConnection?
    private var receiveBuffer = Data()
    private var isAuthenticated = false
    private var controlChannel: SecureChannel?
    public private(set) var isSecureSessionActive = false
    private let bluetoothServer = BluetoothServer()
    private let bleServer = BleGattServer()
    private var isBluetoothActive = false
    private var isBleActive = false

    public weak var delegate: PhoneLinkServerDelegate?
    public private(set) var currentPin: String
    private var trustedTokens: Set<String>
    private let defaultsKey = "com.phonelink.mac.trustedTokens"
    private var failedPinAttempts = 0
    private var pinLockoutUntil: Date?
    private static let maxReceiveBufferBytes = 16 * 1024 * 1024
    private static let maxFailedPinAttempts = 5
    private static let pinLockoutSeconds: TimeInterval = 30

    public init() {
        self.currentPin = Self.generatePin()
        let saved = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        self.trustedTokens = Set(saved)
        self.bluetoothServer.delegate = self
        self.bleServer.delegate = self
    }

    public func regeneratePin() -> String {
        let newPin = Self.generatePin()
        queue.async {
            self.currentPin = newPin
        }
        return newPin
    }

    public func start(port: UInt16 = defaultPort) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopInternal()
            do {
                let nwPort = NWEndpoint.Port(rawValue: port) ?? .any
                let tcpOptions = NWProtocolTCP.Options()
                tcpOptions.noDelay = true
                tcpOptions.enableKeepalive = true
                tcpOptions.keepaliveIdle = 15
                tcpOptions.keepaliveInterval = 5
                tcpOptions.keepaliveCount = 3
                let params = NWParameters(tls: nil, tcp: tcpOptions)
                params.allowLocalEndpointReuse = true

                let listener = try NWListener(using: params, on: nwPort)
                listener.service = NWListener.Service(name: Host.current().localizedName ?? "Mac", type: "_phonelink._tcp")

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    if case .ready = state, let actualPort = listener.port?.rawValue {
                        self.delegate?.serverDidUpdateListeningPort(actualPort)
                    }
                }

                listener.newConnectionHandler = { [weak self] connection in
                    self?.handleNewConnection(connection)
                }

                listener.start(queue: self.queue)
                self.listener = listener
                self.bluetoothServer.start()
                self.bleServer.start()
            } catch {
                // Retry on any available port if default port is busy
                if port != 0 {
                    self.start(port: 0)
                }
            }
        }
    }

    public func stop() {
        queue.async {
            self.stopInternal()
        }
    }

    private func stopInternal() {
        activeConnection?.cancel()
        activeConnection = nil
        listener?.cancel()
        listener = nil
        bluetoothServer.stop()
        bleServer.stop()
        isBluetoothActive = false
        isBleActive = false
        isAuthenticated = false
        receiveBuffer.removeAll()
    }

    public func sendDismissNotification(id: String) {
        let env = WireEnvelope(type: .dismissNotification, payload: DismissNotificationPayload(id: id))
        send(env)
    }

    public func sendSms(phoneNumber: String, message: String) {
        let env = WireEnvelope(type: .sendSms, payload: SendSmsPayload(phoneNumber: phoneNumber, message: message))
        send(env)
    }

    public func sendCallAction(callId: String, action: String) {
        let env = WireEnvelope(type: .callAction, payload: CallActionPayload(callId: callId, action: action))
        send(env)
    }

    public func sendAudioControl(enabled: Bool) {
        let env = WireEnvelope(type: .audioControl, payload: AudioControlPayload(enabled: enabled))
        send(env)
    }

    public func requestSmsHistory(limit: Int = 200) {
        let env = WireEnvelope(type: .requestSmsHistory, payload: RequestSmsHistoryPayload(limit: limit))
        send(env)
    }

    public func sendMakeCall(phoneNumber: String) {
        let env = WireEnvelope(type: .makeCall, payload: MakeCallPayload(phoneNumber: phoneNumber))
        send(env)
    }

    public func requestContacts() {
        let env = WireEnvelope(type: .requestContacts, payload: EmptyPayload())
        send(env)
    }

    public func requestPhotos(limit: Int = 48) {
        let env = WireEnvelope(type: .requestPhotos, payload: RequestPhotosPayload(limit: limit))
        send(env)
    }

    public func requestFullPhoto(photoId: String) {
        let env = WireEnvelope(type: .requestFullPhoto, payload: RequestFullPhotoPayload(photoId: photoId))
        send(env)
    }

    public func sendClipboard(text: String) {
        let env = WireEnvelope(type: .clipboardUpdate, payload: ClipboardPayload(text: text))
        send(env)
    }

    public func sendRingPhone(active: Bool) {
        let env = WireEnvelope(type: .ringPhone, payload: RingPhonePayload(active: active))
        send(env)
    }

    public func sendMediaControl(action: String) {
        let env = WireEnvelope(type: .mediaControl, payload: MediaControlPayload(action: action))
        send(env)
    }

    public func sendScreenTouch(action: String, x1: Double, y1: Double, x2: Double? = nil, y2: Double? = nil) {
        let env = WireEnvelope(type: .screenTouch, payload: ScreenTouchPayload(action: action, x1: x1, y1: y1, x2: x2, y2: y2))
        send(env)
    }

    public func sendScreenNav(action: String) {
        let env = WireEnvelope(type: .screenNav, payload: ScreenNavPayload(action: action))
        send(env)
    }

    public func sendScreenMirrorControl(enabled: Bool) {
        let env = WireEnvelope(type: .screenMirrorControl, payload: AudioControlPayload(enabled: enabled))
        send(env)
    }

    public func requestFileList(path: String) {
        let env = WireEnvelope(type: .listFiles, payload: ListFilesPayload(path: path))
        send(env)
    }

    public func requestDownloadFile(path: String) {
        let env = WireEnvelope(type: .downloadFile, payload: DownloadFilePayload(path: path))
        send(env)
    }

    public func sendFocusSync(enabled: Bool, minutes: Int = 25) {
        let env = WireEnvelope(type: .focusSync, payload: FocusSyncPayload(enabled: enabled, minutes: minutes))
        send(env)
    }

    public func requestCameraSnap() {
        let env = WireEnvelope(type: .requestCameraSnap, payload: EmptyPayload())
        send(env)
    }

    public func requestScreenMirror() {
        let env = WireEnvelope(type: .requestScreenMirror, payload: EmptyPayload())
        send(env)
    }

    public func sendBtFileChunk(_ chunk: BtFileChunkPayload) {
        let env = WireEnvelope(type: .btFileChunk, payload: chunk)
        send(env)
    }

    public func sendBtAudioChunk(_ pcmData: Data) {
        let env = WireEnvelope(type: .btAudioChunk, payload: BtAudioChunkPayload(pcmBase64: pcmData.base64EncodedString()))
        send(env)
    }

    private func send<T: Codable & Sendable>(_ envelope: WireEnvelope<T>) {
        queue.async {
            guard self.isAuthenticated else { return }
            if let conn = self.activeConnection, conn.state == .ready {
                self.sendRaw(envelope, on: conn)
            } else if self.isBluetoothActive {
                if let data = try? WireCodec.encodeLine(envelope) {
                    self.bluetoothServer.sendLine(data)
                }
            } else if self.isBleActive {
                if let data = try? WireCodec.encodeLine(envelope) {
                    self.bleServer.sendLine(data)
                }
            }
        }
    }

    private func sendRaw<T: Codable & Sendable>(_ envelope: WireEnvelope<T>, on connection: NWConnection) {
        guard let lineData = try? WireCodec.encodeLine(envelope) else { return }
        if let ch = controlChannel {
            guard let frame = try? ch.sealFrame(lineData) else { return }
            connection.send(content: frame, completion: .contentProcessed { _ in })
        } else {
            connection.send(content: lineData, completion: .contentProcessed { _ in })
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        activeConnection?.cancel()
        activeConnection = connection
        isAuthenticated = false
        controlChannel = nil
        isSecureSessionActive = false
        delegate?.serverDidClearSecureSession()
        receiveBuffer.removeAll()

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receiveNext(on: connection)
            case .failed, .cancelled:
                if self.activeConnection === connection {
                    self.activeConnection = nil
                    self.controlChannel = nil
                    self.isSecureSessionActive = false
                    self.delegate?.serverDidClearSecureSession()
                    if !self.isBluetoothActive && !self.isBleActive {
                        self.isAuthenticated = false
                        self.delegate?.serverDidDisconnect()
                    }
                }
            default:
                break
            }
        }

        connection.start(queue: queue)
    }

    private func receiveNext(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                if self.receiveBuffer.count + data.count > Self.maxReceiveBufferBytes {
                    self.receiveBuffer.removeAll()
                    connection.cancel()
                    return
                }
                self.receiveBuffer.append(data)
                self.processBuffer(on: connection)
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receiveNext(on: connection)
        }
    }

    private func processBuffer(on connection: NWConnection) {
        if let ch = controlChannel {
            while true {
                do {
                    guard let frame = try SecureChannel.extractNextFrame(from: &receiveBuffer) else { break }
                    let plain = try ch.openFrame(frame)
                    guard let message = try? WireCodec.decode(lineData: plain) else { continue }
                    handleDecodedMessage(message, on: connection)
                } catch {
                    connection.cancel()
                    return
                }
            }
            return
        }

        while let newlineRange = receiveBuffer.firstRange(of: Data([0x0A])) {
            let lineData = receiveBuffer.subdata(in: 0..<newlineRange.lowerBound)
            receiveBuffer.removeSubrange(0..<newlineRange.upperBound)

            guard !lineData.isEmpty else { continue }
            guard let message = try? WireCodec.decode(lineData: lineData) else { continue }

            handleDecodedMessage(message, on: connection)
            if controlChannel != nil {
                // Remaining bytes (if any) belong to the encrypted v2 stream.
                if !receiveBuffer.isEmpty {
                    processBuffer(on: connection)
                }
                return
            }
        }
    }

    private func handleDecodedMessage(_ message: IncomingWireMessage, on connection: NWConnection) {
        switch message {
        case .pairRequest(_, let req):
            let isLockedOut = pinLockoutUntil.map { Date() < $0 } ?? false
            let tokenValid = req.token.map { candidate in
                trustedTokens.contains { Self.constantTimeEquals($0, candidate) }
            } ?? false
            let pinValid = !isLockedOut && Self.constantTimeEquals(req.pin, currentPin)

            if tokenValid || pinValid {
                failedPinAttempts = 0
                pinLockoutUntil = nil
                let issuedToken = (tokenValid ? req.token : nil) ?? UUID().uuidString
                trustedTokens.insert(issuedToken)
                UserDefaults.standard.set(Array(trustedTokens), forKey: defaultsKey)
                isAuthenticated = true

                // Negotiate SecureChannel v2 (X25519 + HKDF-SHA256 + AES-256-GCM) when client supports it.
                var negotiatedServerPubB64: String?
                var negotiatedVersion: Int?
                var negotiatedKdfContext: String?
                var pendingChannel: SecureChannel?
                if req.protocolVersion == SecureChannel.protocolVersion,
                   let pubB64 = req.clientPubkey,
                   let clientPubData = Data(base64Encoded: pubB64),
                   clientPubData.count == 32 {
                    let serverKey = SecureChannel.generateKeyPair()
                    if let sharedSecret = try? SecureChannel.computeSharedSecret(
                        privateKey: serverKey,
                        peerPublicKeyData: clientPubData
                    ) {
                        let kdfContext = tokenValid ? "token" : "pin"
                        let kdfSecret = tokenValid ? issuedToken : req.pin
                        let keys = SecureChannel.deriveAllChannelKeys(sharedSecret: sharedSecret, pin: kdfSecret)
                        if let ch = try? SecureChannel(keyData: keys.control, isServer: true) {
                            negotiatedServerPubB64 = serverKey.publicKey.rawRepresentation.base64EncodedString()
                            negotiatedVersion = SecureChannel.protocolVersion
                            negotiatedKdfContext = kdfContext
                            pendingChannel = ch
                            delegate?.serverDidEstablishSecureSession(keys)
                        }
                    }
                }

                let ack = WireEnvelope(
                    type: .pairAck,
                    payload: PairAckPayload(
                        accepted: true,
                        sessionToken: issuedToken,
                        macName: Host.current().localizedName ?? "Mac",
                        protocolVersion: negotiatedVersion,
                        serverPubkey: negotiatedServerPubB64,
                        kdfContext: negotiatedKdfContext
                    )
                )
                // Send pair_ack in plaintext, then flip TCP 48721 to AES-256-GCM framing immediately.
                sendRaw(ack, on: connection)
                if let pendingChannel {
                    controlChannel = pendingChannel
                    isSecureSessionActive = true
                    delegate?.serverDidUpdateTransport("Wi-Fi · AES-256-GCM")
                } else {
                    delegate?.serverDidUpdateTransport("Wi-Fi Port \(Self.defaultPort)")
                }
                var peerIP: String?
                if case .hostPort(let host, _) = connection.endpoint {
                    peerIP = "\(host)".components(separatedBy: "%").first
                }
                delegate?.serverDidPair(deviceName: req.deviceName, deviceId: req.deviceId, sessionToken: issuedToken, peerHost: peerIP)
            } else {
                if !isLockedOut {
                    failedPinAttempts += 1
                    if failedPinAttempts >= Self.maxFailedPinAttempts {
                        pinLockoutUntil = Date().addingTimeInterval(Self.pinLockoutSeconds)
                        failedPinAttempts = 0
                    }
                }
                let ack = WireEnvelope(
                    type: .pairAck,
                    payload: PairAckPayload(
                        accepted: false,
                        sessionToken: nil,
                        macName: Host.current().localizedName ?? "Mac"
                    )
                )
                sendRaw(ack, on: connection)
                delegate?.serverDidRejectPairing(deviceName: req.deviceName)
            }

        case .ping:
            let pong = WireEnvelope(type: .pong, payload: EmptyPayload())
            sendRaw(pong, on: connection)

        default:
            guard isAuthenticated else { return }
            delegate?.serverDidReceiveMessage(message)
        }
    }

    public static func generatePin() -> String {
        let upperBound: UInt32 = 1_000_000
        let limit = UInt32.max - (UInt32.max % upperBound)
        var value: UInt32 = 0
        repeat {
            let status = withUnsafeMutableBytes(of: &value) { raw in
                SecRandomCopyBytes(kSecRandomDefault, raw.count, raw.baseAddress!)
            }
            if status != errSecSuccess {
                return String(format: "%06d", Int.random(in: 0...999_999))
            }
        } while value >= limit
        return String(format: "%06d", value % upperBound)
    }

    public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }

    public static func localWiFiIPAddress() -> String {
        var address = "127.0.0.1"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return address }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        socklen_t(0),
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    if !ip.isEmpty && !ip.hasPrefix("127.") {
                        address = ip
                        if name == "en0" { break }
                    }
                }
            }
        }
        return address
    }
}

extension PhoneLinkServer: BluetoothServerDelegate {
    public func bluetoothDidUpdateStatus(_ status: String) {
        if !isBleActive && status.contains("Ready") && !status.contains("No SDP") {
            delegate?.serverDidUpdateBluetoothStatus(status)
        }
    }

    public func bluetoothDidConnect(deviceName: String) {
        queue.async {
            self.isBluetoothActive = true
            self.delegate?.serverDidUpdateTransport("Bluetooth RFCOMM")
        }
    }

    public func bluetoothDidDisconnect() {
        queue.async {
            self.isBluetoothActive = false
            if self.activeConnection == nil && !self.isBleActive {
                self.isAuthenticated = false
                self.delegate?.serverDidDisconnect()
            }
        }
    }

    public func bluetoothDidReceiveLine(_ lineData: Data) {
        handleBluetoothLine(lineData) { [weak self] replyData in
            self?.bluetoothServer.sendLine(replyData)
        }
    }
}

extension PhoneLinkServer: BleGattServerDelegate {
    public func bleDidUpdateStatus(_ status: String) {
        delegate?.serverDidUpdateBluetoothStatus(status)
    }

    public func bleDidConnect(deviceName: String) {
        queue.async {
            self.isBleActive = true
            self.delegate?.serverDidUpdateTransport("Bluetooth LE (GATT)")
        }
    }

    public func bleDidDisconnect() {
        queue.async {
            self.isBleActive = false
            if self.activeConnection == nil && !self.isBluetoothActive {
                self.isAuthenticated = false
                self.delegate?.serverDidDisconnect()
            }
        }
    }

    public func bleDidReceiveLine(_ lineData: Data) {
        handleBluetoothLine(lineData) { [weak self] replyData in
            self?.bleServer.sendLine(replyData)
        }
    }
}

extension PhoneLinkServer {
    fileprivate func handleBluetoothLine(_ lineData: Data, reply: @escaping @Sendable (Data) -> Void) {
        queue.async {
            guard let message = try? WireCodec.decode(lineData: lineData) else { return }
            switch message {
            case .pairRequest(_, let req):
                let isLockedOut = self.pinLockoutUntil.map { Date() < $0 } ?? false
                let tokenValid = req.token.map { candidate in
                    self.trustedTokens.contains { Self.constantTimeEquals($0, candidate) }
                } ?? false
                let pinValid = !isLockedOut && Self.constantTimeEquals(req.pin, self.currentPin)
                if tokenValid || pinValid {
                    self.failedPinAttempts = 0
                    self.pinLockoutUntil = nil
                    let issuedToken = (tokenValid ? req.token : nil) ?? UUID().uuidString
                    self.trustedTokens.insert(issuedToken)
                    UserDefaults.standard.set(Array(self.trustedTokens), forKey: self.defaultsKey)
                    self.isAuthenticated = true
                    let ack = WireEnvelope(
                        type: .pairAck,
                        payload: PairAckPayload(
                            accepted: true,
                            sessionToken: issuedToken,
                            macName: Host.current().localizedName ?? "Mac",
                            macIp: Self.localWiFiIPAddress()
                        )
                    )
                    if let data = try? WireCodec.encodeLine(ack) {
                        reply(data)
                    }
                    self.delegate?.serverDidPair(deviceName: req.deviceName, deviceId: req.deviceId, sessionToken: issuedToken, peerHost: nil)
                } else {
                    let ack = WireEnvelope(
                        type: .pairAck,
                        payload: PairAckPayload(accepted: false, sessionToken: nil, macName: Host.current().localizedName ?? "Mac")
                    )
                    if let data = try? WireCodec.encodeLine(ack) {
                        reply(data)
                    }
                    self.delegate?.serverDidRejectPairing(deviceName: req.deviceName)
                }
            case .ping:
                let pong = WireEnvelope(type: .pong, payload: EmptyPayload())
                if let data = try? WireCodec.encodeLine(pong) {
                    reply(data)
                }
            default:
                guard self.isAuthenticated else { return }
                self.delegate?.serverDidReceiveMessage(message)
            }
        }
    }
}
