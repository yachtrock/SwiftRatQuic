import Foundation

/// Wraps a ``QuicTransport`` with higher-level connection management:
/// reconnection, state observation, and typed data callbacks.
///
/// This layer sits between the raw transport and the call orchestrator,
/// adding observability without imposing any RPC opinions.
public final class QuicConnection: @unchecked Sendable {

    // MARK: - Public properties

    public private(set) var state: ConnectionState = .idle {
        didSet { onStateChange?(state) }
    }

    /// Called whenever the connection state changes.
    public var onStateChange: (@Sendable (ConnectionState) -> Void)?

    /// Called when raw data arrives. Not opinionated — bytes are yours.
    public var onDataReceived: (@Sendable (Data) -> Void)?

    /// Called when a new stream opens from the remote side.
    public var onStreamOpened: (@Sendable (UInt64) -> Void)?

    // MARK: - Configuration

    public struct Configuration: Sendable {
        public var host: String
        public var port: UInt16
        public var autoReconnect: Bool
        public var maxReconnectAttempts: Int
        public var reconnectBackoffBase: TimeInterval

        public init(
            host: String,
            port: UInt16,
            autoReconnect: Bool = true,
            maxReconnectAttempts: Int = 5,
            reconnectBackoffBase: TimeInterval = 1.0
        ) {
            self.host = host
            self.port = port
            self.autoReconnect = autoReconnect
            self.maxReconnectAttempts = maxReconnectAttempts
            self.reconnectBackoffBase = reconnectBackoffBase
        }
    }

    // MARK: - Internals

    private let transport: QuicTransport
    private let lock = NSLock()
    private var reconnectAttempt = 0
    private var configuration: Configuration?

    // MARK: - Init

    public init(transport: QuicTransport) {
        self.transport = transport
        transport.setEventHandler { [weak self] event in
            self?.handleTransportEvent(event)
        }
    }

    // MARK: - Connection lifecycle

    /// Establish the QUIC connection. Call this before ``send(_:)``.
    public func connect(configuration: Configuration) async throws {
        lock.withLock {
            self.configuration = configuration
            self.reconnectAttempt = 0
        }
        state = .connecting
        do {
            try await transport.connect(to: configuration.host, port: configuration.port)
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    /// Disconnect and stop any reconnection attempts.
    public func disconnect() async {
        lock.withLock { configuration = nil }
        state = .disconnected
        await transport.disconnect()
    }

    // MARK: - Data (un-opinionated)

    /// Send raw bytes over the default stream. Encode however you like.
    public func send(_ data: Data) async throws {
        try await transport.send(data)
    }

    /// Send raw bytes on a specific stream.
    public func send(_ data: Data, on streamId: UInt64) async throws {
        try await transport.send(data, on: streamId)
    }

    /// Open a new bidirectional stream.
    public func openStream() async throws -> UInt64 {
        try await transport.openStream()
    }

    /// Close a stream.
    public func closeStream(_ streamId: UInt64) async throws {
        try await transport.closeStream(streamId)
    }

    // MARK: - Prewarming

    /// Pre-establish the connection so ``startCall`` is faster later.
    /// Idempotent if already connected.
    public func prewarm(configuration: Configuration) async throws {
        guard case .idle = state else { return }
        try await connect(configuration: configuration)
    }

    // MARK: - Event handling

    private func handleTransportEvent(_ event: QuicTransportEvent) {
        switch event {
        case .stateChanged(let transportState):
            handleTransportStateChange(transportState)
        case .dataReceived(let data):
            onDataReceived?(data)
        case .streamOpened(let streamId):
            onStreamOpened?(streamId)
        case .streamClosed:
            break
        }
    }

    private func handleTransportStateChange(_ transportState: QuicTransportState) {
        switch transportState {
        case .connected:
            state = .connected
            lock.withLock { reconnectAttempt = 0 }
        case .disconnected:
            attemptReconnectIfNeeded()
        case .failed:
            attemptReconnectIfNeeded()
        case .connecting:
            if case .reconnecting = state { break }
            else { state = .connecting }
        default:
            break
        }
    }

    private func attemptReconnectIfNeeded() {
        let (config, attempt) = lock.withLock {
            reconnectAttempt += 1
            return (configuration, reconnectAttempt)
        }

        guard let config, config.autoReconnect, attempt <= config.maxReconnectAttempts else {
            state = .failed("Connection lost")
            return
        }

        state = .reconnecting(attempt: attempt)

        Task { [weak self] in
            let delay = config.reconnectBackoffBase * pow(2.0, Double(attempt - 1))
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self else { return }
            do {
                try await self.transport.connect(to: config.host, port: config.port)
            } catch {
                // handleTransportStateChange will trigger next attempt
            }
        }
    }
}
