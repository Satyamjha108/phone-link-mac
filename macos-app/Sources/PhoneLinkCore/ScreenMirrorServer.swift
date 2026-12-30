import Foundation
import Network
import AppKit

public protocol ScreenMirrorDelegate: AnyObject, Sendable {
    func screenMirrorDidReceiveFrame(_ image: NSImage)
    func screenMirrorDidDisconnect()
}

public final class ScreenMirrorServer: @unchecked Sendable {
    public static let mirrorPort: UInt16 = 48724

    private let queue = DispatchQueue(label: "com.phonelink.mac.screenmirror")
    private var listener: NWListener?
    private var activeConnection: NWConnection?
    private var buffer = Data()
    private var allowedPeerIP: String?
    private var sessionKey: Data?
    private var activeChannel: SecureChannel?
    public weak var delegate: ScreenMirrorDelegate?

    public init() {}

    public func setAllowedPeerIP(_ ip: String?) {
        queue.async { self.allowedPeerIP = ip }
    }

    public func setSessionKey(_ key: Data?) {
        queue.async {
            self.sessionKey = key
            self.activeChannel = nil
            self.buffer.removeAll()
        }
    }

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            do {
                let tcpOptions = NWProtocolTCP.Options()
                tcpOptions.noDelay = true
                tcpOptions.enableKeepalive = true
                tcpOptions.keepaliveIdle = 10
                tcpOptions.keepaliveInterval = 3
                tcpOptions.keepaliveCount = 3
                let params = NWParameters(tls: nil, tcp: tcpOptions)
                params.allowLocalEndpointReuse = true
                let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.mirrorPort)!)
                listener.newConnectionHandler = { [weak self] conn in
                    self?.handleConnection(conn)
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
            self.activeConnection?.cancel()
            self.activeConnection = nil
            self.listener?.cancel()
            self.listener = nil
            self.buffer.removeAll()
        }
    }

    private func handleConnection(_ conn: NWConnection) {
        guard PeerGuard.isAllowed(conn, allowedPeerIP: allowedPeerIP) else {
            conn.cancel()
            return
        }
        activeConnection?.cancel()
        activeConnection = conn
        buffer.removeAll()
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
            guard let self else { return }
            switch state {
            case .ready:
                self.receiveNext(on: conn)
            case .failed, .cancelled:
                if self.activeConnection === conn {
                    self.activeConnection = nil
                    self.delegate?.screenMirrorDidDisconnect()
                }
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func receiveNext(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 131072) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                if !self.drainFrames() {
                    conn.cancel()
                    return
                }
            }
            if isComplete || error != nil {
                conn.cancel()
                return
            }
            self.receiveNext(on: conn)
        }
    }

    /// Extracts the newest complete JPEG frame from `buffer`, dropping any older
    /// complete frames to avoid queueing lag during 5G/cellular jitter bursts.
    static func extractLatestFrame(from buffer: inout Data) -> Data? {
        var latestFrame: Data?
        while buffer.count >= 4 {
            let length = buffer.prefix(4).withUnsafeBytes { raw -> UInt32 in
                raw.loadUnaligned(as: UInt32.self).bigEndian
            }
            let frameLen = Int(length)
            guard frameLen > 0, frameLen < 10_000_000 else {
                buffer.removeAll()
                return nil
            }
            guard buffer.count >= 4 + frameLen else { break }
            latestFrame = buffer.subdata(in: 4..<(4 + frameLen))
            buffer.removeSubrange(0..<(4 + frameLen))
        }
        return latestFrame
    }

    private func drainFrames() -> Bool {
        if let ch = activeChannel {
            var latestPlain: Data?
            while true {
                do {
                    guard let frame = try SecureChannel.extractNextFrame(from: &buffer) else { break }
                    latestPlain = try ch.openFrame(frame)
                } catch {
                    return false
                }
            }
            if let jpegData = latestPlain, let image = NSImage(data: jpegData) {
                delegate?.screenMirrorDidReceiveFrame(image)
            }
            return true
        }
        if let jpegData = Self.extractLatestFrame(from: &buffer),
           let image = NSImage(data: jpegData) {
            delegate?.screenMirrorDidReceiveFrame(image)
        }
        return true
    }
}
