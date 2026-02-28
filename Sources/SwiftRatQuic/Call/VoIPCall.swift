#if canImport(AVFAudio) && canImport(CallKit)
import AVFAudio
import CallKit
import Foundation

/// The main VoIP call orchestrator.
///
/// ``VoIPCall`` coordinates three independent subsystems — QUIC transport,
/// CallKit, and audio engine — with maximum parallelism for minimal latency.
///
/// ## Lifecycle
///
/// The call lifecycle has three explicit phases:
///
/// 1. **``connect(configuration:)``** — Establishes the QUIC connection and
///    configures audio in parallel. Can be called early (prewarming).
///
/// 2. **``startCall()``** — Reports the call to CallKit and begins the audio
///    pipeline once CallKit activates the session. If not yet connected, this
///    will connect first.
///
/// 3. **``endCall()``** — Tears everything down: ends the CallKit call, stops
///    audio, and disconnects QUIC.
///
/// ## Data
///
/// SwiftRatQuic is not opinionated about what you send over the QUIC transport.
/// Use ``send(_:)`` and ``onDataReceived`` to move raw bytes. Your RPC layer,
/// protobuf, JSON, or custom codec is your business.
public final class VoIPCall: @unchecked Sendable {

    // MARK: - Public types

    public enum CallState: Sendable, Equatable {
        case idle
        case connecting
        case connected        // QUIC connected, call not yet started
        case ringing          // CallKit notified, waiting for audio activation
        case active           // Fully active: QUIC + CallKit + audio
        case ending
        case ended
        case failed(String)
    }

    // MARK: - Public properties

    public let uuid: UUID
    public private(set) var callState: CallState = .idle {
        didSet { onCallStateChanged?(callState) }
    }

    /// Called whenever the call state changes.
    public var onCallStateChanged: (@Sendable (CallState) -> Void)?

    /// Called when raw data arrives from the remote side.
    /// Not opinionated — bytes are yours to decode.
    public var onDataReceived: (@Sendable (Data) -> Void)?

    /// Called with captured microphone audio buffers.
    /// Encode and send these over the QUIC transport via ``send(_:)``.
    public var onCapturedAudio: ((_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) -> Void)?

    /// The underlying connection, exposed for advanced stream management.
    public let connection: QuicConnection

    /// The audio engine, exposed for advanced playback control.
    public let audioEngine: AudioEngineManager

    /// The CallKit manager, exposed for custom provider configuration.
    public let callManager: CallManager

    // MARK: - Internals

    private var configuration: CallConfiguration?
    private let prewarmer: Prewarmer

    // MARK: - Init

    /// Create a new VoIP call.
    ///
    /// - Parameters:
    ///   - uuid: Unique identifier for this call. Defaults to a new UUID.
    ///   - transport: The QUIC transport to use. Defaults to ``MockQuicTransport``.
    ///   - providerConfiguration: Custom CallKit provider configuration, or nil.
    public init(
        uuid: UUID = UUID(),
        transport: QuicTransport = MockQuicTransport(),
        providerConfiguration: CXProviderConfiguration? = nil
    ) {
        self.uuid = uuid
        self.connection = QuicConnection(transport: transport)
        self.audioEngine = AudioEngineManager()
        self.callManager = CallManager(providerConfiguration: providerConfiguration)
        self.prewarmer = Prewarmer(audioEngine: audioEngine)

        wireCallbacks()
    }

    // MARK: - Phase 1: Connect

    /// Establish the QUIC connection and prepare audio — in parallel.
    ///
    /// Call this as early as possible. For example, when the user taps "Call",
    /// immediately call ``connect`` while the UI shows a connecting state.
    /// Connection and audio preparation happen concurrently.
    ///
    /// Idempotent if already connected.
    public func connect(configuration: CallConfiguration) async throws {
        guard callState == .idle || callState == .connected else { return }
        self.configuration = configuration
        callState = .connecting

        // Run QUIC connection and audio preparation in parallel
        try await withThrowingTaskGroup(of: Void.self) { group in
            // Task 1: Establish QUIC connection
            group.addTask {
                let connConfig = QuicConnection.Configuration(
                    host: configuration.host,
                    port: configuration.port,
                    autoReconnect: configuration.autoReconnect,
                    maxReconnectAttempts: configuration.maxReconnectAttempts
                )
                try await self.connection.connect(configuration: connConfig)
            }

            // Task 2: Configure audio session + prewarm engine
            group.addTask {
                try AudioSessionConfigurator.configure(mode: .voiceCall)
                try self.audioEngine.prewarm()
            }

            try await group.waitForAll()
        }

        callState = .connected
    }

    // MARK: - Phase 2: Start Call

    /// Report the call to CallKit and activate audio.
    ///
    /// If ``connect(configuration:)`` hasn't been called yet, this will call it
    /// first. Once CallKit activates the audio session, the audio engine starts
    /// automatically and the call transitions to ``CallState/active``.
    public func startCall() async throws {
        guard let configuration else {
            throw VoIPCallError.notConfigured
        }

        // Connect if we haven't yet
        if callState == .idle {
            try await connect(configuration: configuration)
        }

        guard callState == .connected else {
            throw VoIPCallError.invalidState(current: "\(callState)")
        }

        callState = .ringing

        // Report to CallKit — audio engine starts when CallKit activates audio
        try await callManager.startOutgoingCall(
            uuid: uuid,
            handle: configuration.handle
        )
        callManager.reportOutgoingCallStartedConnecting(uuid: uuid)
        callManager.reportOutgoingCallConnected(uuid: uuid)
    }

    /// Handle an incoming call. Reports to CallKit and waits for user to answer.
    public func reportIncomingCall(configuration: CallConfiguration) async throws {
        self.configuration = configuration
        try await callManager.reportIncomingCall(
            uuid: uuid,
            handle: configuration.handle,
            localizedCallerName: configuration.displayName
        )
    }

    // MARK: - Phase 3: End Call

    /// End the call. Tears down CallKit, audio, and QUIC — in parallel where safe.
    public func endCall() async throws {
        guard callState != .ended && callState != .ending else { return }
        callState = .ending

        // Stop audio immediately
        audioEngine.stop()
        AudioSessionConfigurator.deactivate()

        // End CallKit + disconnect QUIC in parallel
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                try? await self.callManager.endCall(uuid: self.uuid)
            }
            group.addTask {
                await self.connection.disconnect()
            }
        }

        callState = .ended
    }

    // MARK: - Data (un-opinionated)

    /// Send raw data over the QUIC transport.
    /// Your RPC layer, codec, or serialization is your business.
    public func send(_ data: Data) async throws {
        try await connection.send(data)
    }

    /// Send data on a specific QUIC stream.
    public func send(_ data: Data, on streamId: UInt64) async throws {
        try await connection.send(data, on: streamId)
    }

    /// Open a new bidirectional QUIC stream.
    public func openStream() async throws -> UInt64 {
        try await connection.openStream()
    }

    // MARK: - Playback

    /// Schedule decoded remote audio for playback.
    public func playRemoteAudio(_ buffer: AVAudioPCMBuffer) {
        audioEngine.playAudio(buffer)
    }

    // MARK: - Prewarming

    /// Prewarm all subsystems in parallel without starting a call.
    ///
    /// Call this as early as possible — app launch, or when the user opens
    /// a calling screen. Prewarming is idempotent and non-destructive.
    ///
    /// For even more aggressive prewarming (including QUIC connection), pass
    /// a configuration:
    /// ```swift
    /// let call = VoIPCall(transport: myTransport)
    /// try await call.connect(configuration: config)
    /// // Later, when the user taps "Call":
    /// try await call.startCall()
    /// ```
    public func prewarm() async {
        await prewarmer.prewarm()
    }

    // MARK: - Wiring

    private func wireCallbacks() {
        // Connection → Call state
        connection.onDataReceived = { [weak self] data in
            self?.onDataReceived?(data)
        }

        connection.onStateChange = { [weak self] state in
            guard let self else { return }
            if case .failed(let msg) = state, self.callState == .active {
                self.callState = .failed(msg)
            }
        }

        // Audio engine → Captured audio callback
        audioEngine.onCapturedAudio = { [weak self] buffer, time in
            self?.onCapturedAudio?(buffer, time)
        }

        // CallKit audio session activation → start/stop audio engine
        callManager.onAudioSessionActivated = { [weak self] in
            guard let self else { return }
            do {
                try AudioSessionConfigurator.activate()
                try self.audioEngine.start()
                self.callState = .active
            } catch {
                self.callState = .failed("Audio activation failed: \(error.localizedDescription)")
            }
        }

        callManager.onAudioSessionDeactivated = { [weak self] in
            self?.audioEngine.stop()
            AudioSessionConfigurator.deactivate()
        }

        // CallKit end call action
        callManager.onEndCall = { [weak self] _ in
            guard let self else { return }
            try? await self.endCall()
        }

        // CallKit mute
        callManager.onMuteCall = { [weak self] _, muted in
            // Could implement by removing/reinstalling the input tap
            _ = self
            _ = muted
        }
    }
}

// MARK: - Errors

public enum VoIPCallError: Error, Sendable {
    case notConfigured
    case invalidState(current: String)
    case audioSetupFailed(underlying: Error)
}
#endif
