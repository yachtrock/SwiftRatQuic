import Foundation

// MARK: - RatQuic Transport Abstraction
//
// This protocol defines the interface SwiftRatQuic expects from the underlying
// QUIC transport. Conform your RatQuic types to this protocol (or use the
// default QuicTransportAdapter) to plug into the call stack.
//
// SwiftRatQuic is not opinionated about what you send over the wire — it passes
// raw Data. Your RPC layer, codec, or serialization is your business.

/// State of the underlying QUIC connection.
public enum QuicTransportState: Sendable {
    case idle
    case connecting
    case connected
    case disconnecting
    case disconnected
    case failed(Error)
}

/// Events emitted by the QUIC transport.
public enum QuicTransportEvent: Sendable {
    case stateChanged(QuicTransportState)
    case dataReceived(Data)
    case streamOpened(streamId: UInt64)
    case streamClosed(streamId: UInt64)
}

/// The contract SwiftRatQuic requires from a QUIC transport implementation.
///
/// Conform your RatQuic client to this protocol. The library will call these
/// methods during call lifecycle management.
public protocol QuicTransport: AnyObject, Sendable {

    /// Current connection state.
    var state: QuicTransportState { get }

    /// Connect to a remote endpoint.
    func connect(to host: String, port: UInt16) async throws

    /// Disconnect gracefully.
    func disconnect() async

    /// Send raw data over the default bidirectional stream.
    /// SwiftRatQuic is not opinionated about what `data` contains.
    func send(_ data: Data) async throws

    /// Send raw data on a specific stream.
    func send(_ data: Data, on streamId: UInt64) async throws

    /// Open a new bidirectional stream. Returns the stream id.
    func openStream() async throws -> UInt64

    /// Close a specific stream.
    func closeStream(_ streamId: UInt64) async throws

    /// Set the handler that receives transport events.
    /// The implementation must call this handler from any thread; the library
    /// will hop to the appropriate context.
    func setEventHandler(_ handler: @escaping @Sendable (QuicTransportEvent) -> Void)
}

// MARK: - Default In-Process Mock Transport

/// A mock transport for testing and development.
/// Replace with your real RatQuic conformance for production.
public final class MockQuicTransport: QuicTransport, @unchecked Sendable {

    private let lock = NSLock()
    private var _state: QuicTransportState = .idle
    private var eventHandler: (@Sendable (QuicTransportEvent) -> Void)?
    private var nextStreamId: UInt64 = 1

    public var state: QuicTransportState {
        lock.withLock { _state }
    }

    public init() {}

    public func connect(to host: String, port: UInt16) async throws {
        transition(to: .connecting)
        // Simulate handshake latency
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms
        transition(to: .connected)
    }

    public func disconnect() async {
        transition(to: .disconnecting)
        transition(to: .disconnected)
    }

    public func send(_ data: Data) async throws {
        guard case .connected = state else {
            throw QuicTransportError.notConnected
        }
        // Echo back for testing
        eventHandler?(.dataReceived(data))
    }

    public func send(_ data: Data, on streamId: UInt64) async throws {
        try await send(data)
    }

    public func openStream() async throws -> UInt64 {
        let id = lock.withLock { () -> UInt64 in
            let id = nextStreamId
            nextStreamId += 1
            return id
        }
        eventHandler?(.streamOpened(streamId: id))
        return id
    }

    public func closeStream(_ streamId: UInt64) async throws {
        eventHandler?(.streamClosed(streamId: streamId))
    }

    public func setEventHandler(_ handler: @escaping @Sendable (QuicTransportEvent) -> Void) {
        lock.withLock { eventHandler = handler }
    }

    /// Simulate receiving data from the remote side (for testing).
    public func simulateIncomingData(_ data: Data) {
        eventHandler?(.dataReceived(data))
    }

    private func transition(to newState: QuicTransportState) {
        lock.withLock { _state = newState }
        eventHandler?(.stateChanged(newState))
    }
}

public enum QuicTransportError: Error, Sendable {
    case notConnected
    case connectionFailed(underlying: Error)
    case streamError(streamId: UInt64)
    case timeout
}
