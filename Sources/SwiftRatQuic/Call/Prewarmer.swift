#if canImport(AVFAudio) && canImport(CallKit)
import AVFAudio
import Foundation

/// Prewarms subsystems in parallel to minimize call setup latency.
///
/// Prewarming performs these operations concurrently:
/// 1. Configure the audio session for VoIP
/// 2. Prepare the audio engine graph (attach nodes, connect, prepare)
/// 3. Optionally pre-connect the QUIC transport to a known server
///
/// Call ``prewarm()`` as early as possible — for example, when the app launches
/// or when the user navigates to a calling screen. The subsystems become
/// ready to start instantly once the call is initiated.
public actor Prewarmer {

    public enum SubsystemState: Sendable {
        case idle
        case prewarming
        case ready
        case failed(String)
    }

    public struct Status: Sendable {
        public var audioSession: SubsystemState = .idle
        public var audioEngine: SubsystemState = .idle
        public var quicConnection: SubsystemState = .idle
    }

    private var status = Status()
    private let audioEngine: AudioEngineManager
    private let connection: QuicConnection?
    private let connectionConfig: QuicConnection.Configuration?

    /// Initialize the prewarmer.
    ///
    /// - Parameters:
    ///   - audioEngine: The audio engine to prewarm.
    ///   - connection: Optional QUIC connection to pre-establish.
    ///   - connectionConfig: Configuration for the optional pre-connection.
    public init(
        audioEngine: AudioEngineManager,
        connection: QuicConnection? = nil,
        connectionConfig: QuicConnection.Configuration? = nil
    ) {
        self.audioEngine = audioEngine
        self.connection = connection
        self.connectionConfig = connectionConfig
    }

    /// Current prewarming status across all subsystems.
    public func getStatus() -> Status {
        status
    }

    /// Prewarm all subsystems in parallel. Idempotent — safe to call multiple times.
    ///
    /// Each subsystem prewarms independently; a failure in one does not block
    /// the others.
    public func prewarm() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.prewarmAudioSession() }
            group.addTask { await self.prewarmAudioEngine() }

            if connection != nil, connectionConfig != nil {
                group.addTask { await self.prewarmConnection() }
            }
        }
    }

    // MARK: - Individual subsystem prewarming

    private func prewarmAudioSession() {
        guard case .idle = status.audioSession else { return }
        status.audioSession = .prewarming
        do {
            try AudioSessionConfigurator.configure(mode: .voiceCall)
            status.audioSession = .ready
        } catch {
            status.audioSession = .failed(error.localizedDescription)
        }
    }

    private func prewarmAudioEngine() {
        guard case .idle = status.audioEngine else { return }
        status.audioEngine = .prewarming
        do {
            try audioEngine.prewarm()
            status.audioEngine = .ready
        } catch {
            status.audioEngine = .failed(error.localizedDescription)
        }
    }

    private func prewarmConnection() async {
        guard case .idle = status.quicConnection else { return }
        guard let connection, let config = connectionConfig else { return }
        status.quicConnection = .prewarming
        do {
            try await connection.prewarm(configuration: config)
            status.quicConnection = .ready
        } catch {
            status.quicConnection = .failed(error.localizedDescription)
        }
    }
}
#endif
