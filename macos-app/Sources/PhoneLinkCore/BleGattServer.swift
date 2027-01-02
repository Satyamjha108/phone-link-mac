import Foundation
import CoreBluetooth

public protocol BleGattServerDelegate: AnyObject, Sendable {
    func bleDidUpdateStatus(_ status: String)
    func bleDidConnect(deviceName: String)
    func bleDidDisconnect()
    func bleDidReceiveLine(_ lineData: Data)
}

public final class BleGattServer: NSObject, @unchecked Sendable {
    public static let serviceUUID = CBUUID(string: "8CE255C0-200A-11E0-AC64-0800200C9A66")
    public static let rxCharUUID = CBUUID(string: "8CE255C1-200A-11E0-AC64-0800200C9A66")
    public static let txCharUUID = CBUUID(string: "8CE255C2-200A-11E0-AC64-0800200C9A66")

    private let queue = DispatchQueue(label: "com.phonelink.mac.ble")
    private var peripheralManager: CBPeripheralManager?
    private var rxCharacteristic: CBMutableCharacteristic?
    private var txCharacteristic: CBMutableCharacteristic?
    private var subscribedCentrals: [CBCentral] = []
    private var receiveBuffer = Data()
    private var sendQueue: [Data] = []
    private var isAdvertising = false

    public weak var delegate: BleGattServerDelegate?

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            if self.peripheralManager == nil {
                self.peripheralManager = CBPeripheralManager(delegate: self, queue: self.queue)
            } else if self.peripheralManager?.state == .poweredOn && !self.isAdvertising {
                self.setupServiceAndAdvertise()
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.peripheralManager?.stopAdvertising()
            self.peripheralManager?.removeAllServices()
            self.isAdvertising = false
            self.subscribedCentrals.removeAll()
            self.sendQueue.removeAll()
            self.receiveBuffer.removeAll()
        }
    }

    public func sendLine(_ data: Data) {
        queue.async { [weak self] in
            guard let self, let tx = self.txCharacteristic, !self.subscribedCentrals.isEmpty else { return }
            let mtu = self.subscribedCentrals.map { max(20, min($0.maximumUpdateValueLength, 240)) }.min() ?? 180
            var offset = 0
            while offset < data.count {
                let end = min(offset + mtu, data.count)
                self.sendQueue.append(data.subdata(in: offset..<end))
                offset = end
            }
            self.drainSendQueue(tx: tx)
        }
    }

    private func drainSendQueue(tx: CBMutableCharacteristic) {
        guard let pm = peripheralManager else { return }
        while !sendQueue.isEmpty {
            let chunk = sendQueue[0]
            let ok = pm.updateValue(chunk, for: tx, onSubscribedCentrals: subscribedCentrals)
            if ok {
                sendQueue.removeFirst()
            } else {
                break // Wait for peripheralManagerIsReady(toUpdateSubscribers:)
            }
        }
    }

    private func setupServiceAndAdvertise() {
        guard let pm = peripheralManager else { return }
        pm.removeAllServices()
        pm.stopAdvertising()

        let rx = CBMutableCharacteristic(
            type: Self.rxCharUUID,
            properties: [.write, .writeWithoutResponse],
            value: nil,
            permissions: [.writeable]
        )
        let tx = CBMutableCharacteristic(
            type: Self.txCharUUID,
            properties: [.notify],
            value: nil,
            permissions: [.readable]
        )
        self.rxCharacteristic = rx
        self.txCharacteristic = tx

        let service = CBMutableService(type: Self.serviceUUID, primary: true)
        service.characteristics = [rx, tx]
        pm.add(service)
    }
}

extension BleGattServer: CBPeripheralManagerDelegate {
    public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            setupServiceAndAdvertise()
        case .unauthorized:
            delegate?.bleDidUpdateStatus("BT Denied (Allow in System Settings -> Bluetooth)")
        case .poweredOff:
            isAdvertising = false
            delegate?.bleDidUpdateStatus("Bluetooth is Off")
        default:
            break
        }
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            delegate?.bleDidUpdateStatus("BLE Error: \(error.localizedDescription)")
            return
        }
        let localName = Host.current().localizedName ?? "PhoneLinkMac"
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID],
            CBAdvertisementDataLocalNameKey: String(localName.prefix(20))
        ])
        isAdvertising = true
        delegate?.bleDidUpdateStatus("Bluetooth BLE Ready")
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        if !subscribedCentrals.contains(where: { $0.identifier == central.identifier }) {
            subscribedCentrals.append(central)
        }
        receiveBuffer.removeAll()
        delegate?.bleDidConnect(deviceName: "Android (BLE)")
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscribedCentrals.removeAll { $0.identifier == central.identifier }
        if subscribedCentrals.isEmpty {
            sendQueue.removeAll()
            receiveBuffer.removeAll()
            delegate?.bleDidDisconnect()
        }
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        for req in requests {
            if let data = req.value, !data.isEmpty {
                if receiveBuffer.count + data.count > 4 * 1024 * 1024 {
                    receiveBuffer.removeAll()
                }
                receiveBuffer.append(data)
                while let nl = receiveBuffer.firstRange(of: Data([0x0A])) {
                    let line = receiveBuffer.subdata(in: 0..<nl.lowerBound)
                    receiveBuffer.removeSubrange(0..<nl.upperBound)
                    if !line.isEmpty {
                        delegate?.bleDidReceiveLine(line)
                    }
                }
            }
        }
        // CoreBluetooth expects a single response per didReceiveWrite batch.
        if first.characteristic.properties.contains(.write) {
            peripheral.respond(to: first, withResult: .success)
        }
    }

    public func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        if let tx = txCharacteristic {
            drainSendQueue(tx: tx)
        }
    }
}
