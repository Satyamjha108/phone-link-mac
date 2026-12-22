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
    public weak var delegate: ScreenMirrorDelegate?

    public init() {}

    public func setAllowedPeerIP(_ ip: String?) {
        queue.async { self.allowedPeerIP = ip }
    }

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            do {
                let params = NWParameters.tcp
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
                self.drainFrames()
            }
            if isComplete || error != nil {
                conn.cancel()
                return
            }
            self.receiveNext(on: conn)
        }
    }

    private func drainFrames() {
        while buffer.count >= 4 {
            let length = buffer.prefix(4).withUnsafeBytes { raw -> UInt32 in
                raw.loadUnaligned(as: UInt32.self).bigEndian
            }
            let frameLen = Int(length)
            guard frameLen > 0, frameLen < 10_000_000 else {
                buffer.removeAll()
                return
            }
            guard buffer.count >= 4 + frameLen else { return }
            let jpegData = buffer.subdata(in: 4..<(4 + frameLen))
            buffer.removeSubrange(0..<(4 + frameLen))
            if let image = NSImage(data: jpegData) {
                delegate?.screenMirrorDidReceiveFrame(image)
            }
        }
    }
}
