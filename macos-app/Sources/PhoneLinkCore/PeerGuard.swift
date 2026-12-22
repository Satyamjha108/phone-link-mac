import Foundation
import Network

enum PeerGuard {
    /// Extracts the normalized remote IPv4/IPv6 string from a `NWConnection`.
    static func remoteIP(of connection: NWConnection) -> String? {
        guard case .hostPort(let host, _) = connection.endpoint else { return nil }
        return "\(host)".components(separatedBy: "%").first
    }

    /// Allows loopback (`127.0.0.1` / `::1`) for local tests/simulators, or an exact
    /// match to the peer IP authenticated on control port 48721.
    static func isAllowed(_ connection: NWConnection, allowedPeerIP: String?) -> Bool {
        guard let ip = remoteIP(of: connection) else { return false }
        if ip == "127.0.0.1" || ip == "::1" || ip == "::ffff:127.0.0.1" {
            return true
        }
        guard let allowedPeerIP, !allowedPeerIP.isEmpty else {
            return false
        }
        let normalizedAllowed = allowedPeerIP.components(separatedBy: "%").first ?? allowedPeerIP
        return ip == normalizedAllowed
    }
}
