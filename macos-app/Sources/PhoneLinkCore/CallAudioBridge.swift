import Foundation
import AVFoundation
import Network
import IOBluetooth

public final class CallAudioBridge: @unchecked Sendable {
    public static let audioPort: UInt16 = 48722

    private let queue = DispatchQueue(label: "com.phonelink.mac.audio", qos: .userInitiated)
    private var listener: NWListener?
    private var connection: NWConnection?
    private var allowedPeerIP: String?
    private var sessionKey: Data?
    private var activeChannel: SecureChannel?
    private var receiveBuffer = Data()

    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var converterToWire: AVAudioConverter?
    private var isRunning = false
    private var micEnabled = false
    private var configObserver: NSObjectProtocol?
    public var isMicMuted = false
    public var onMicAudioPacket: ((Data) -> Void)?

    private let wireFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: true
    )!

    private let playFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    public init() {}

    public func start(includeMicrophone: Bool = true) {
        if includeMicrophone {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                guard let self else { return }
                self.queue.async { [weak self] in
                    guard let self else { return }
                    if self.isRunning {
                        if granted && !self.micEnabled {
                            self.micEnabled = true
                            self.restartEngineLocked(includeMicrophone: true)
                        }
                        return
                    }
                    self.isRunning = true
                    self.micEnabled = granted
                    self.observeAudioRouteChanges()
                    self.startListener()
                    self.startAudioEngineSafely(includeMicrophone: granted)
                }
            }
        } else {
            queue.async { [weak self] in
                guard let self, !self.isRunning else { return }
                self.isRunning = true
                self.micEnabled = false
                self.observeAudioRouteChanges()
                self.startListener()
                self.startAudioEngineSafely(includeMicrophone: false)
            }
        }
    }

    private func restartEngineLocked(includeMicrophone: Bool) {
        if let engine = self.engine {
            engine.inputNode.removeTap(onBus: 0)
            self.playerNode?.stop()
            engine.stop()
        }
        self.engine = nil
        self.playerNode = nil
        self.converterToWire = nil
        self.startAudioEngineSafely(includeMicrophone: includeMicrophone)
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            if let obs = self.configObserver {
                NotificationCenter.default.removeObserver(obs)
                self.configObserver = nil
            }
            self.connection?.cancel()
            self.connection = nil
            self.listener?.cancel()
            self.listener = nil
            if let engine = self.engine {
                engine.inputNode.removeTap(onBus: 0)
                self.playerNode?.stop()
                engine.stop()
            }
            self.engine = nil
            self.playerNode = nil
            self.converterToWire = nil
        }
    }

    private func observeAudioRouteChanges() {
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard self.isRunning else { return }
                if let engine = self.engine {
                    engine.inputNode.removeTap(onBus: 0)
                    self.playerNode?.stop()
                    engine.stop()
                }
                self.engine = nil
                self.playerNode = nil
                self.converterToWire = nil
                self.startAudioEngineSafely(includeMicrophone: self.micEnabled)
            }
        }
    }

    private func startListener() {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let port = NWEndpoint.Port(rawValue: Self.audioPort) else { return }
            let listener = try NWListener(using: params, on: port)
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            // Port busy
        }
    }

    public func setAllowedPeerIP(_ ip: String?) {
        queue.async { self.allowedPeerIP = ip }
    }

    public func setSessionKey(_ key: Data?) {
        queue.async {
            self.sessionKey = key
            self.activeChannel = nil
            self.receiveBuffer.removeAll()
        }
    }

    private func handleConnection(_ conn: NWConnection) {
        guard PeerGuard.isAllowed(conn, allowedPeerIP: allowedPeerIP) else {
            conn.cancel()
            return
        }
        connection?.cancel()
        connection = conn
        receiveBuffer.removeAll()
        if let key = sessionKey {
            guard let ch = try? SecureChannel(keyData: key, isServer: true) else {
                conn.cancel()
                return
            }
            activeChannel = ch
        } else {
            activeChannel = nil
        }
        conn.stateUpdateHandler = { [weak self] state in
            if case .ready = state {
                self?.receiveAudioLoop(on: conn)
            }
        }
        conn.start(queue: queue)
    }

    private func startAudioEngineSafely(includeMicrophone: Bool) {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)

        let mainMixer = engine.mainMixerNode
        engine.connect(player, to: mainMixer, format: playFormat)

        if includeMicrophone {
            let inputNode = engine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            if inputFormat.sampleRate > 0, inputFormat.channelCount > 0 {
                self.converterToWire = AVAudioConverter(from: inputFormat, to: wireFormat)
                inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
                    guard let self, self.isRunning else { return }
                    self.queue.async {
                        self.processMicBuffer(buffer)
                    }
                }
            }
        }

        do {
            try engine.start()
            player.play()
            self.engine = engine
            self.playerNode = player
        } catch {
            if includeMicrophone {
                engine.inputNode.removeTap(onBus: 0)
            }
            self.converterToWire = nil
        }
    }

    private func processMicBuffer(_ buffer: AVAudioPCMBuffer) {
        guard isRunning, !isMicMuted, let converter = converterToWire else { return }
        let ratio = wireFormat.sampleRate / max(buffer.format.sampleRate, 1)
        let outFrames = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard outFrames > 0, let outBuffer = AVAudioPCMBuffer(pcmFormat: wireFormat, frameCapacity: outFrames) else { return }

        var error: NSError?
        var consumed = false
        converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard error == nil, outBuffer.frameLength > 0, let int16Ptr = outBuffer.int16ChannelData else { return }
        let byteCount = Int(outBuffer.frameLength) * 2
        let data = Data(bytes: int16Ptr[0], count: byteCount)
        if let conn = connection {
            let outbound = activeChannel.flatMap { try? $0.sealFrame(data) } ?? data
            if activeChannel != nil && outbound == data { return }
            conn.send(content: outbound, completion: .contentProcessed { _ in })
        } else {
            onMicAudioPacket?(data)
        }
    }

    public func playIncomingAudio(_ data: Data) {
        queue.async { [weak self] in
            self?.playWirePCM(data)
        }
    }

    private func receiveAudioLoop(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                if let ch = self.activeChannel {
                    self.receiveBuffer.append(data)
                    while true {
                        do {
                            guard let frame = try SecureChannel.extractNextFrame(from: &self.receiveBuffer) else { break }
                            let pcm = try ch.openFrame(frame)
                            self.playWirePCM(pcm)
                        } catch {
                            conn.cancel()
                            return
                        }
                    }
                } else {
                    self.playWirePCM(data)
                }
            }
            if !isComplete && error == nil && self.isRunning {
                self.receiveAudioLoop(on: conn)
            }
        }
    }

    private func playWirePCM(_ data: Data) {
        guard isRunning, let player = playerNode, let engine = engine, engine.isRunning else { return }
        let sampleCount = data.count / 2
        guard sampleCount > 0 else { return }
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(sampleCount)),
              let floatData = pcmBuffer.floatChannelData else { return }

        pcmBuffer.frameLength = AVAudioFrameCount(sampleCount)
        data.withUnsafeBytes { rawBuf in
            guard let int16 = rawBuf.bindMemory(to: Int16.self).baseAddress else { return }
            for i in 0..<sampleCount {
                floatData[0][i] = Float(int16[i]) / 32768.0
            }
        }
        player.scheduleBuffer(pcmBuffer, completionHandler: nil)
    }

    public static func connectedBluetoothPhoneName() -> String? {
        guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return nil }
        for dev in devices where dev.isConnected() {
            if let name = dev.name, !name.isEmpty {
                return name
            }
        }
        return nil
    }
}
