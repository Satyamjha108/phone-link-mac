import Foundation
import IOBluetooth
import CoreBluetooth

public protocol BluetoothServerDelegate: AnyObject, Sendable {
    func bluetoothDidUpdateStatus(_ status: String)
    func bluetoothDidConnect(deviceName: String)
    func bluetoothDidDisconnect()
    func bluetoothDidReceiveLine(_ lineData: Data)
}

public final class BluetoothServer: NSObject, @unchecked Sendable {
    public static let customServiceName = "PhoneLinkMac"

    private var centralManager: CBCentralManager?
    private var sdpServiceRecord: IOBluetoothSDPServiceRecord?
    private var rfcommNotifications: [IOBluetoothUserNotification] = []
    private var activeChannel: IOBluetoothRFCOMMChannel?
    private var receiveBuffer = Data()
    private let queue = DispatchQueue(label: "com.phonelink.mac.bluetooth")

    public weak var delegate: BluetoothServerDelegate?

    public func start() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stopInternal()
            // Trigger macOS Bluetooth TCC permission prompt if needed
            if self.centralManager == nil {
                self.centralManager = CBCentralManager(delegate: self, queue: .main)
            }
            self.startRFCOMM()
        }
    }

    private func startRFCOMM() {
        if CBCentralManager.authorization == .denied || CBCentralManager.authorization == .restricted {
            delegate?.bluetoothDidUpdateStatus("BT Denied (Enable in System Settings -> Privacy -> Bluetooth)")
            return
        }

        let uuidBytes: [UInt8] = [
            0x8c, 0xe2, 0x55, 0xc0, 0x20, 0x0a, 0x11, 0xe0,
            0xac, 0x64, 0x08, 0x00, 0x20, 0x0c, 0x9a, 0x66
        ]
        let customUUID = uuidBytes.withUnsafeBytes { IOBluetoothSDPUUID(bytes: $0.baseAddress, length: 16) }
        let sppUUID = IOBluetoothSDPUUID(uuid16: 0x1101)
        let l2capUUID = IOBluetoothSDPUUID(uuid16: 0x0100)
        let rfcommUUID = IOBluetoothSDPUUID(uuid16: 0x0003)

        var publishedRecord: IOBluetoothSDPServiceRecord?
        for candidateChannel in 1...8 {
            let serviceDict: [String: Any] = [
                "0001 - ServiceClassIDList": [customUUID, sppUUID],
                "0004 - ProtocolDescriptorList": [
                    [l2capUUID],
                    [rfcommUUID, NSNumber(value: candidateChannel)]
                ],
                "0100 - ServiceName*": Self.customServiceName
            ]
            if let record = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: serviceDict) {
                publishedRecord = record
                break
            }
        }
        self.sdpServiceRecord = publishedRecord

        var openedChannel: BluetoothRFCOMMChannelID = 1
        if let record = publishedRecord {
            record.getRFCOMMChannelID(&openedChannel)
            if let notif = IOBluetoothRFCOMMChannel.register(
                forChannelOpenNotifications: self,
                selector: #selector(self.newRFCOMMChannelOpened(_:channel:)),
                withChannelID: openedChannel,
                direction: kIOBluetoothUserNotificationChannelDirectionIncoming
            ) {
                self.rfcommNotifications.append(notif)
            }
        } else {
            // Even if SDP publishing fails, register direct RFCOMM listeners on channels 1..4
            for ch: BluetoothRFCOMMChannelID in 1...4 {
                if let notif = IOBluetoothRFCOMMChannel.register(
                    forChannelOpenNotifications: self,
                    selector: #selector(self.newRFCOMMChannelOpened(_:channel:)),
                    withChannelID: ch,
                    direction: kIOBluetoothUserNotificationChannelDirectionIncoming
                ) {
                    self.rfcommNotifications.append(notif)
                }
            }
        }

        if publishedRecord != nil && !rfcommNotifications.isEmpty {
            delegate?.bluetoothDidUpdateStatus("BT RFCOMM Ready (Ch \(openedChannel))")
        } else if !rfcommNotifications.isEmpty {
            delegate?.bluetoothDidUpdateStatus("BT Direct RFCOMM Ready (Ch 1-4)")
        } else {
            delegate?.bluetoothDidUpdateStatus("BT Blocked (Check System Settings -> Bluetooth)")
        }
    }

    public func stop() {
        DispatchQueue.main.async { [weak self] in
            self?.stopInternal()
        }
    }

    private func stopInternal() {
        activeChannel?.close()
        activeChannel = nil
        for notif in rfcommNotifications {
            notif.unregister()
        }
        rfcommNotifications.removeAll()
        sdpServiceRecord?.remove()
        sdpServiceRecord = nil
        receiveBuffer.removeAll()
    }

    public func sendLine(_ data: Data) {
        DispatchQueue.main.async { [weak self] in
            guard let channel = self?.activeChannel, channel.isOpen() else { return }
            let mtu = max(64, Int(channel.getMTU()))
            var offset = 0
            while offset < data.count {
                let end = min(offset + mtu, data.count)
                let slice = data.subdata(in: offset..<end)
                slice.withUnsafeBytes { raw in
                    guard let ptr = raw.baseAddress else { return }
                    let mutablePtr = UnsafeMutableRawPointer(mutating: ptr)
                    channel.writeSync(mutablePtr, length: UInt16(slice.count))
                }
                offset = end
            }
        }
    }

    @objc private func newRFCOMMChannelOpened(_ notification: IOBluetoothUserNotification, channel: IOBluetoothRFCOMMChannel) {
        activeChannel?.setDelegate(nil)
        activeChannel?.close()
        activeChannel = channel
        receiveBuffer.removeAll()
        channel.setDelegate(self)
        let name = channel.getDevice()?.name ?? "Android (Bluetooth)"
        delegate?.bluetoothDidConnect(deviceName: name)
    }
}

extension BluetoothServer: IOBluetoothRFCOMMChannelDelegate {
    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard dataLength > 0, let ptr = dataPointer else { return }
        let chunk = Data(bytes: ptr, count: dataLength)
        queue.async { [weak self] in
            guard let self else { return }
            self.receiveBuffer.append(chunk)
            while let nl = self.receiveBuffer.firstRange(of: Data([0x0A])) {
                let line = self.receiveBuffer.subdata(in: 0..<nl.lowerBound)
                self.receiveBuffer.removeSubrange(0..<nl.upperBound)
                if !line.isEmpty {
                    self.delegate?.bluetoothDidReceiveLine(line)
                }
            }
        }
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        if activeChannel === rfcommChannel {
            activeChannel = nil
            delegate?.bluetoothDidDisconnect()
        }
    }
}

extension BluetoothServer: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn && sdpServiceRecord == nil {
            stopInternal()
            startRFCOMM()
        }
    }
}
