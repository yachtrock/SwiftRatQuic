import Foundation

/// High-level connection state exposed to consumers.
public enum ConnectionState: Sendable, Equatable {
    case idle
    case connecting
    case connected
    case reconnecting(attempt: Int)
    case disconnected
    case failed(String)

    public static func == (lhs: ConnectionState, rhs: ConnectionState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle),
             (.connecting, .connecting),
             (.connected, .connected),
             (.disconnected, .disconnected):
            return true
        case let (.reconnecting(a), .reconnecting(b)):
            return a == b
        case let (.failed(a), .failed(b)):
            return a == b
        default:
            return false
        }
    }

    var isTerminal: Bool {
        switch self {
        case .disconnected, .failed: return true
        default: return false
        }
    }
}
