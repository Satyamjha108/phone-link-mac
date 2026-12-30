import Foundation
import Network

public protocol FileTransferDelegate: AnyObject, Sendable {
    func fileTransferDidReceive(fileName: String, fileSize: Int64, localPath: String)
    func fileTransferDidSend(fileName: String, fileSize: Int64, localPath: String)
}

public final class FileTransferServer: @unchecked Sendable {
    public static let filePort: UInt16 = 48723

    private let queue = DispatchQueue(label: "com.phonelink.mac.filetransfer")
    private var listener: NWListener?
    private var peerHost: String?
    private var sessionKey: Data?
    public weak var delegate: FileTransferDelegate?

    private struct TransferHeader: Codable {
        let direction: String?
        let fileName: String
        let fileSize: Int64
        enum CodingKeys: String, CodingKey {
            case direction
            case fileName = "file_name"
            case fileSize = "file_size"
        }
    }

    public init() {}

    public func setPeerHost(_ host: String?) {
        queue.async { self.peerHost = host }
    }

    public func setSessionKey(_ key: Data?) {
        queue.async { self.sessionKey = key }
    }

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.filePort)!)
                listener.newConnectionHandler = { [weak self] conn in
                    self?.handleIncoming(conn)
                }
                listener.start(queue: self.queue)
                self.listener = listener
            } catch {
                // Ignore bind failure
            }
        }
    }

    public func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
        }
    }

    public func sendFile(url: URL) {
        queue.async { [weak self] in
            guard let self, let host = self.peerHost, !host.isEmpty else { return }
            guard let data = try? Data(contentsOf: url) else { return }
            let fileName = url.lastPathComponent
            let header = TransferHeader(direction: "push", fileName: fileName, fileSize: Int64(data.count))
            guard var headerData = try? JSONEncoder().encode(header) else { return }
            headerData.append(0x0A)

            let activeKey = self.sessionKey
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: Self.filePort)!)
            let conn = NWConnection(to: endpoint, using: .tcp)
            conn.stateUpdateHandler = { [weak self] state in
                if case .ready = state {
                    let payload: Data
                    if let activeKey, let channel = try? SecureChannel(keyData: activeKey, isServer: true) {
                        var framed = Data()
                        guard let hdrFrame = try? channel.sealFrame(headerData) else { conn.cancel(); return }
                        framed.append(hdrFrame)
                        let chunkSize = 65536
                        var offset = 0
                        while offset < data.count {
                            let end = min(offset + chunkSize, data.count)
                            guard let chunkFrame = try? channel.sealFrame(data.subdata(in: offset..<end)) else {
                                conn.cancel()
                                return
                            }
                            framed.append(chunkFrame)
                            offset = end
                        }
                        payload = framed
                    } else {
                        var raw = headerData
                        raw.append(data)
                        payload = raw
                    }
                    conn.send(content: payload, completion: .contentProcessed { _ in
                        conn.cancel()
                        self?.delegate?.fileTransferDidSend(fileName: fileName, fileSize: Int64(data.count), localPath: url.path)
                    })
                } else if case .failed = state {
                    conn.cancel()
                }
            }
            conn.start(queue: self.queue)
        }
    }

    private func handleIncoming(_ conn: NWConnection) {
        guard PeerGuard.isAllowed(conn, allowedPeerIP: peerHost) else {
            conn.cancel()
            return
        }
        let activeChannel: SecureChannel?
        if let key = self.sessionKey {
            guard let ch = try? SecureChannel(keyData: key, isServer: true) else {
                conn.cancel()
                return
            }
            activeChannel = ch
        } else {
            activeChannel = nil
        }

        var buffer = Data()
        var parsedHeader: TransferHeader?
        var outFileHandle: FileHandle?
        var outURL: URL?
        var receivedBytes: Int64 = 0

        func openTargetFile(_ hdr: TransferHeader) {
            parsedHeader = hdr
            let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
                .appendingPathComponent("PhoneLink", isDirectory: true)
            try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
            let safeName = URL(fileURLWithPath: hdr.fileName).lastPathComponent
            let target = downloadsDir.appendingPathComponent(safeName)
            FileManager.default.createFile(atPath: target.path, contents: nil)
            outURL = target
            outFileHandle = try? FileHandle(forWritingTo: target)
        }

        func receiveChunk() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data, !data.isEmpty {
                    if let activeChannel {
                        buffer.append(data)
                        while true {
                            do {
                                guard let frame = try SecureChannel.extractNextFrame(from: &buffer) else { break }
                                let plain = try activeChannel.openFrame(frame)
                                if parsedHeader == nil {
                                    guard let hdr = try? JSONDecoder().decode(TransferHeader.self, from: plain) else {
                                        conn.cancel()
                                        return
                                    }
                                    openTargetFile(hdr)
                                } else {
                                    outFileHandle?.write(plain)
                                    receivedBytes += Int64(plain.count)
                                }
                            } catch {
                                try? outFileHandle?.close()
                                conn.cancel()
                                return
                            }
                        }
                    } else if parsedHeader == nil {
                        buffer.append(data)
                        if let nl = buffer.firstRange(of: Data([0x0A])) {
                            let headerData = buffer.subdata(in: 0..<nl.lowerBound)
                            let remainder = buffer.subdata(in: nl.upperBound..<buffer.endIndex)
                            buffer.removeAll()
                            if let hdr = try? JSONDecoder().decode(TransferHeader.self, from: headerData) {
                                openTargetFile(hdr)
                                if !remainder.isEmpty {
                                    outFileHandle?.write(remainder)
                                    receivedBytes += Int64(remainder.count)
                                }
                            } else {
                                conn.cancel()
                                return
                            }
                        }
                    } else {
                        outFileHandle?.write(data)
                        receivedBytes += Int64(data.count)
                    }
                }

                if let hdr = parsedHeader, receivedBytes >= hdr.fileSize {
                    try? outFileHandle?.close()
                    conn.cancel()
                    if let url = outURL {
                        self.delegate?.fileTransferDidReceive(fileName: hdr.fileName, fileSize: hdr.fileSize, localPath: url.path)
                    }
                    return
                }

                if isComplete || error != nil {
                    try? outFileHandle?.close()
                    conn.cancel()
                    if let hdr = parsedHeader, let url = outURL, receivedBytes > 0 {
                        self.delegate?.fileTransferDidReceive(fileName: hdr.fileName, fileSize: receivedBytes, localPath: url.path)
                    }
                    return
                }

                receiveChunk()
            }
        }

        conn.stateUpdateHandler = { state in
            if case .ready = state { receiveChunk() }
        }
        conn.start(queue: queue)
    }
}
