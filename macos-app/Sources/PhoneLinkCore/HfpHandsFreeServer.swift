import Foundation
import IOBluetooth
import CoreBluetooth

public enum HfpConnectionState: Equatable, Sendable {
    case disconnected
    case advertising(channel: UInt8)
    case slcNegotiating(deviceName: String)
    case slcReady(deviceName: String, codec: HfpCodec)
    case blocked(reason: String)
}

public enum HfpCodec: String, Equatable, Sendable {
    case cvsd = "CVSD (8 kHz)"
    case msbc = "mSBC (16 kHz Wideband)"
}

public enum HfpCallState: Equatable, Sendable {
    case idle
    case ringing(number: String?)
    case active(number: String?)
}

public protocol HfpHandsFreeDelegate: AnyObject, Sendable {
    func hfpDidUpdateState(_ state: HfpConnectionState)
    func hfpDidUpdateCallState(_ callState: HfpCallState)
    func hfpDidUpdateRemoteVolume(speaker: Int?, mic: Int?)
    func hfpDidLogEvent(_ message: String)
}

/// Pure, hardware-independent Bluetooth HFP 1.7 Hands-Free (HF) Service Level Connection
/// AT command state machine. Unit-tested in `HfpHandsFreeTests`.
public final class HfpSlcStateMachine: @unchecked Sendable {
    public enum Step: Equatable, Sendable {
        case sendBRSF
        case sendBAC
        case sendCINDTest
        case sendCINDRead
        case sendCMER
        case sendCHLDTest
        case ready
    }

    /// Supported HF features bitmask (HFP 1.7):
    /// bit 0: EC/NR | bit 1: 3-way | bit 2: CLI | bit 4: Remote volume | bit 5: ECS | bit 7: Codec neg
    public static let defaultHfFeatures: Int = (1 << 0) | (1 << 2) | (1 << 4) | (1 << 5) | (1 << 7)

    public private(set) var currentStep: Step = .sendBRSF
    public private(set) var isSlcReady = false
    public private(set) var agFeatures: Int = 0
    public private(set) var negotiatedCodec: HfpCodec = .cvsd
    public private(set) var callState: HfpCallState = .idle
    public private(set) var lastCallerNumber: String?
    public private(set) var callIndicatorIndex: Int?
    public private(set) var callSetupIndicatorIndex: Int?
    public private(set) var speakerVolume: Int?
    public private(set) var micVolume: Int?

    public init() {}

    public func reset() {
        currentStep = .sendBRSF
        isSlcReady = false
        agFeatures = 0
        negotiatedCodec = .cvsd
        callState = .idle
        lastCallerNumber = nil
        callIndicatorIndex = nil
        callSetupIndicatorIndex = nil
        speakerVolume = nil
        micVolume = nil
    }

    /// Returns the opening AT command to initiate the HFP Service Level Connection.
    public func startHandshake() -> String {
        reset()
        return "AT+BRSF=\(Self.defaultHfFeatures)\r"
    }

    /// Processes a single CR/LF-delimited line from the Audio Gateway (Android phone)
    /// and returns zero or more AT commands to send back.
    public func handleLine(_ rawLine: String) -> [String] {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return [] }

        // Codec selection from AG (1 = CVSD, 2 = mSBC wideband)
        if line.hasPrefix("+BCS:") {
            let value = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            negotiatedCodec = (value == "2") ? .msbc : .cvsd
            return ["AT+BCS=\(value)\r"]
        }

        // Caller Line Identification (+CLIP: "+91...",145)
        if line.hasPrefix("+CLIP:") {
            if let extracted = Self.parseQuotedValue(from: line) {
                lastCallerNumber = extracted
                if case .ringing = callState {
                    callState = .ringing(number: extracted)
                } else if case .active = callState {
                    callState = .active(number: extracted)
                }
            }
            return []
        }

        // Incoming ring indicator
        if line == "RING" {
            callState = .ringing(number: lastCallerNumber)
            return []
        }

        // Remote volume updates
        if line.hasPrefix("+VGS:") {
            if let v = Int(line.dropFirst(5).trimmingCharacters(in: .whitespaces)) {
                speakerVolume = min(max(v, 0), 15)
            }
            return []
        }
        if line.hasPrefix("+VGM:") {
            if let v = Int(line.dropFirst(5).trimmingCharacters(in: .whitespaces)) {
                micVolume = min(max(v, 0), 15)
            }
            return []
        }

        // Indicator change events (+CIEV: <index>,<value>)
        if line.hasPrefix("+CIEV:") {
            handleCIEV(String(line.dropFirst(6)))
            return []
        }

        // Handshake responses
        if line.hasPrefix("+BRSF:") {
            agFeatures = Int(line.dropFirst(6).trimmingCharacters(in: .whitespaces)) ?? 0
            return []
        }

        if line.hasPrefix("+CIND:") {
            let payload = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            if currentStep == .sendCINDTest {
                parseCindTestMap(payload)
            }
            return []
        }

        if line == "OK" {
            return advanceHandshake()
        }

        if line == "ERROR" || line.hasPrefix("+CME ERROR:") {
            // Skip optional steps gracefully so older Android stacks still reach SLC ready.
            if currentStep == .sendBAC || currentStep == .sendCHLDTest {
                return advanceHandshake()
            }
            return []
        }

        return []
    }

    public func commandAnswer() -> String { "ATA\r" }
    public func commandHangUp() -> String { "AT+CHUP\r" }
    public func commandDial(_ number: String) -> String {
        let sanitized = number.filter { $0.isNumber || $0 == "+" || $0 == "*" || $0 == "#" }
        return "ATD\(sanitized);\r"
    }
    public func commandSetSpeakerVolume(_ level: Int) -> String {
        let clamped = min(max(level, 0), 15)
        speakerVolume = clamped
        return "AT+VGS=\(clamped)\r"
    }
    public func commandSetMicVolume(_ level: Int) -> String {
        let clamped = min(max(level, 0), 15)
        micVolume = clamped
        return "AT+VGM=\(clamped)\r"
    }

    private func advanceHandshake() -> [String] {
        switch currentStep {
        case .sendBRSF:
            let supportsCodecNeg = (agFeatures & (1 << 9)) != 0
            if supportsCodecNeg {
                currentStep = .sendBAC
                // Advertise CVSD (1) and mSBC wideband (2)
                return ["AT+BAC=1,2\r"]
            } else {
                currentStep = .sendCINDTest
                return ["AT+CIND=?\r"]
            }
        case .sendBAC:
            currentStep = .sendCINDTest
            return ["AT+CIND=?\r"]
        case .sendCINDTest:
            currentStep = .sendCINDRead
            return ["AT+CIND?\r"]
        case .sendCINDRead:
            currentStep = .sendCMER
            return ["AT+CMER=3,0,0,1\r"]
        case .sendCMER:
            currentStep = .sendCHLDTest
            return ["AT+CHLD=?\r"]
        case .sendCHLDTest:
            currentStep = .ready
            isSlcReady = true
            return ["AT+CLIP=1\r", "AT+NREC=0\r"]
        case .ready:
            return []
        }
    }

    private func parseCindTestMap(_ payload: String) {
        // Example: ("service",(0-1)),("call",(0-1)),("callsetup",(0-3)),("signal",(0-5))
        let pattern = "\\(\"([^\"]+)\","
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let range = NSRange(payload.startIndex..<payload.endIndex, in: payload)
        let matches = regex.matches(in: payload, range: range)
        for (idx, match) in matches.enumerated() {
            guard match.numberOfRanges >= 2,
                  let nameRange = Range(match.range(at: 1), in: payload) else { continue }
            let name = String(payload[nameRange]).lowercased()
            let oneBased = idx + 1
            if name == "call" {
                callIndicatorIndex = oneBased
            } else if name == "callsetup" {
                callSetupIndicatorIndex = oneBased
            }
        }
    }

    private func handleCIEV(_ payload: String) {
        let parts = payload.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let index = Int(parts[0]), let value = Int(parts[1]) else { return }

        if index == callIndicatorIndex {
            if value == 1 {
                callState = .active(number: lastCallerNumber)
            } else if value == 0 {
                callState = .idle
                lastCallerNumber = nil
            }
        } else if index == callSetupIndicatorIndex {
            if value == 1 || value == 2 {
                callState = .ringing(number: lastCallerNumber)
            } else if value == 0, case .ringing = callState {
                callState = .idle
                lastCallerNumber = nil
            }
        }
    }

    private static func parseQuotedValue(from line: String) -> String? {
        let parts = line.split(separator: "\"")
        guard parts.count >= 2 else { return nil }
        let val = String(parts[1]).trimmingCharacters(in: .whitespaces)
        return val.isEmpty ? nil : val
    }
}

/// Experimental userspace Bluetooth HFP Hands-Free (HF) server using `IOBluetooth`.
///
/// Publishes HFP Hands-Free (`0x111E`) + Generic Audio (`0x1203`) SDP records on RFCOMM
/// channels `9...16` (isolated from `BluetoothServer` channels `1...8`) and runs the full
/// HFP 1.7 AT Service Level Connection handshake.
///
/// Note: On modern macOS, Apple's `bluetoothd` restricts public synchronous SCO/eSCO audio
/// socket access; call control (SLC, caller ID, answer/hangup/dial) works directly over
/// RFCOMM while SCO audio routing status is reported transparently via `delegate`.
public final class HfpHandsFreeServer: NSObject, @unchecked Sendable {
    public static let serviceName = "PhoneLink Hands-Free"
    public static let hfpHandsFreeUUID16: UInt16 = 0x111E
    public static let genericAudioUUID16: UInt16 = 0x1203

    private var sdpRecord: IOBluetoothSDPServiceRecord?
    private var rfcommNotifications: [IOBluetoothUserNotification] = []
    private var activeChannel: IOBluetoothRFCOMMChannel?
    private var receiveBuffer = Data()
    private let slc = HfpSlcStateMachine()
    private let queue = DispatchQueue(label: "com.phonelink.mac.hfp")

    public weak var delegate: HfpHandsFreeDelegate?
    public private(set) var currentState: HfpConnectionState = .disconnected

    public func start() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stopInternal()
            self.publishHandsFreeRecord()
        }
    }

    public func stop() {
        DispatchQueue.main.async { [weak self] in
            self?.stopInternal()
        }
    }

    public func answerCall() { sendCommand(slc.commandAnswer()) }
    public func hangUpCall() { sendCommand(slc.commandHangUp()) }
    public func dial(number: String) { sendCommand(slc.commandDial(number)) }
    public func setSpeakerVolume(_ level: Int) { sendCommand(slc.commandSetSpeakerVolume(level)) }
    public func setMicVolume(_ level: Int) { sendCommand(slc.commandSetMicVolume(level)) }

    private func publishHandsFreeRecord() {
        if CBCentralManager.authorization == .denied || CBCentralManager.authorization == .restricted {
            let s = HfpConnectionState.blocked(reason: "Bluetooth permission denied")
            currentState = s
            delegate?.hfpDidUpdateState(s)
            return
        }

        let hfUUID = IOBluetoothSDPUUID(uuid16: Self.hfpHandsFreeUUID16)
        let audioUUID = IOBluetoothSDPUUID(uuid16: Self.genericAudioUUID16)
        let l2capUUID = IOBluetoothSDPUUID(uuid16: 0x0100)
        let rfcommUUID = IOBluetoothSDPUUID(uuid16: 0x0003)

        var published: IOBluetoothSDPServiceRecord?
        for candidateChannel in 9...16 {
            let dict: [String: Any] = [
                "0001 - ServiceClassIDList": [hfUUID, audioUUID],
                "0004 - ProtocolDescriptorList": [
                    [l2capUUID],
                    [rfcommUUID, NSNumber(value: candidateChannel)]
                ],
                "0009 - BluetoothProfileDescriptorList": [
                    [hfUUID, NSNumber(value: 0x0107)] // HFP 1.7
                ],
                "0100 - ServiceName*": Self.serviceName,
                "0311 - SupportedFeatures": NSNumber(value: HfpSlcStateMachine.defaultHfFeatures)
            ]
            if let record = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: dict) {
                published = record
                break
            }
        }
        self.sdpRecord = published

        var openedChannel: BluetoothRFCOMMChannelID = 9
        if let record = published {
            record.getRFCOMMChannelID(&openedChannel)
            if let notif = IOBluetoothRFCOMMChannel.register(
                forChannelOpenNotifications: self,
                selector: #selector(self.newHfpChannelOpened(_:channel:)),
                withChannelID: openedChannel,
                direction: kIOBluetoothUserNotificationChannelDirectionIncoming
            ) {
                rfcommNotifications.append(notif)
            }
            let s = HfpConnectionState.advertising(channel: openedChannel)
            currentState = s
            delegate?.hfpDidUpdateState(s)
            delegate?.hfpDidLogEvent("HFP HF SDP published on RFCOMM Ch \(openedChannel)")
        } else {
            let s = HfpConnectionState.blocked(reason: "macOS bluetoothd rejected HFP HF SDP record")
            currentState = s
            delegate?.hfpDidUpdateState(s)
            delegate?.hfpDidLogEvent("HFP HF SDP rejected by bluetoothd")
        }
    }

    private func stopInternal() {
        activeChannel?.close()
        activeChannel = nil
        for notif in rfcommNotifications {
            notif.unregister()
        }
        rfcommNotifications.removeAll()
        sdpRecord?.remove()
        sdpRecord = nil
        receiveBuffer.removeAll()
        slc.reset()
        currentState = .disconnected
    }

    private func sendCommand(_ command: String) {
        queue.async { [weak self] in
            guard let self, let channel = self.activeChannel, channel.isOpen() else { return }
            let data = Data(command.utf8)
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                let mutable = UnsafeMutableRawPointer(mutating: base)
                _ = channel.writeSync(mutable, length: UInt16(data.count))
            }
        }
    }

    @objc private func newHfpChannelOpened(_ notification: IOBluetoothUserNotification, channel: IOBluetoothRFCOMMChannel) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.activeChannel?.close()
            self.activeChannel = channel
            channel.setDelegate(self)
            self.receiveBuffer.removeAll()
            let deviceName = channel.getDevice()?.name ?? "Android Phone"
            let s = HfpConnectionState.slcNegotiating(deviceName: deviceName)
            self.currentState = s
            self.delegate?.hfpDidUpdateState(s)
            self.delegate?.hfpDidLogEvent("HFP RFCOMM connected: \(deviceName)")
            self.sendCommand(self.slc.startHandshake())
        }
    }
}

extension HfpHandsFreeServer: IOBluetoothRFCOMMChannelDelegate {
    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard dataLength > 0, let ptr = dataPointer else { return }
        let chunk = Data(bytes: ptr, count: dataLength)
        queue.async { [weak self] in
            guard let self else { return }
            self.receiveBuffer.append(chunk)
            while let crRange = self.receiveBuffer.firstRange(of: Data([0x0D])) {
                let lineData = self.receiveBuffer.subdata(in: 0..<crRange.lowerBound)
                var dropEnd = crRange.upperBound
                if dropEnd < self.receiveBuffer.count, self.receiveBuffer[dropEnd] == 0x0A {
                    dropEnd += 1
                }
                self.receiveBuffer.removeSubrange(0..<dropEnd)
                guard let line = String(data: lineData, encoding: .utf8) else { continue }
                let previousReady = self.slc.isSlcReady
                let previousCall = self.slc.callState
                let responses = self.slc.handleLine(line)
                for resp in responses {
                    self.sendCommand(resp)
                }
                if !previousReady && self.slc.isSlcReady {
                    let deviceName = rfcommChannel.getDevice()?.name ?? "Android Phone"
                    let s = HfpConnectionState.slcReady(deviceName: deviceName, codec: self.slc.negotiatedCodec)
                    self.currentState = s
                    self.delegate?.hfpDidUpdateState(s)
                    self.delegate?.hfpDidLogEvent("HFP SLC ready (\(self.slc.negotiatedCodec.rawValue))")
                }
                if self.slc.callState != previousCall {
                    self.delegate?.hfpDidUpdateCallState(self.slc.callState)
                }
                if line.hasPrefix("+VGS:") || line.hasPrefix("+VGM:") {
                    self.delegate?.hfpDidUpdateRemoteVolume(speaker: self.slc.speakerVolume, mic: self.slc.micVolume)
                }
            }
        }
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.activeChannel === rfcommChannel {
                self.activeChannel = nil
                self.slc.reset()
                self.currentState = .disconnected
                self.delegate?.hfpDidUpdateState(.disconnected)
                self.delegate?.hfpDidUpdateCallState(.idle)
            }
        }
    }
}
