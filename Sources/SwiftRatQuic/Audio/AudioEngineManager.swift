#if canImport(AVFAudio)
import AVFAudio
import Foundation

/// Manages the `AVAudioEngine` lifecycle for a VoIP call.
///
/// The engine is set up during prewarming so it's ready to start the moment
/// CallKit activates the audio session. This minimizes time-to-first-audio.
///
/// Raw audio buffers are exposed via callbacks — SwiftRatQuic doesn't prescribe
/// a codec. Feed them to your encoder and push through the QUIC transport.
public final class AudioEngineManager: @unchecked Sendable {

    // MARK: - Public callbacks

    /// Called with captured microphone audio. Send this over the wire.
    public var onCapturedAudio: ((_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) -> Void)?

    // MARK: - Public state

    public private(set) var isRunning = false
    public private(set) var isPrewarmed = false

    // MARK: - Internals

    private var engine: AVAudioEngine
    private let playerNode: AVAudioPlayerNode
    private let mixerNode: AVAudioMixerNode
    private let lock = NSLock()

    // Format for the capture/playback pipeline
    private let voipFormat: AVAudioFormat

    // MARK: - Init

    public init(sampleRate: Double = 48_000, channels: UInt32 = 1) {
        self.engine = AVAudioEngine()
        self.playerNode = AVAudioPlayerNode()
        self.mixerNode = AVAudioMixerNode()
        self.voipFormat = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate,
            channels: channels
        )!
    }

    // MARK: - Prewarming

    /// Prepare the audio engine graph without starting it.
    ///
    /// Call this early (alongside QUIC connection prewarming) so the engine
    /// is ready to start instantly when the call begins. Idempotent.
    public func prewarm() throws {
        guard !isPrewarmed else { return }

        engine.attach(playerNode)
        engine.attach(mixerNode)

        // Wire: playerNode → mixerNode → mainMixerNode → output
        engine.connect(playerNode, to: mixerNode, format: voipFormat)
        engine.connect(mixerNode, to: engine.mainMixerNode, format: voipFormat)

        engine.prepare()
        isPrewarmed = true
    }

    // MARK: - Start / Stop

    /// Start the audio engine and begin capturing microphone input.
    ///
    /// Typically called in response to CallKit's audio session activation.
    /// If not prewarmed, this will prewarm first.
    public func start() throws {
        guard !isRunning else { return }

        if !isPrewarmed {
            try prewarm()
        }

        // Install tap on input for microphone capture
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) {
            [weak self] buffer, time in
            self?.onCapturedAudio?(buffer, time)
        }

        try engine.start()
        playerNode.play()
        isRunning = true
    }

    /// Stop the audio engine and clean up.
    public func stop() {
        guard isRunning else { return }

        engine.inputNode.removeTap(onBus: 0)
        playerNode.stop()
        engine.stop()
        isRunning = false
    }

    // MARK: - Playback (remote audio)

    /// Schedule a buffer of remote audio for playback.
    /// Feed decoded audio from the QUIC transport into this method.
    public func playAudio(_ buffer: AVAudioPCMBuffer) {
        guard isRunning else { return }
        playerNode.scheduleBuffer(buffer, completionHandler: nil)
    }

    // MARK: - Reconfiguration

    /// Recreate the engine after an audio route change or interruption.
    /// CallKit may require this when it deactivates/reactivates audio.
    public func reconfigure() throws {
        let wasRunning = isRunning
        stop()

        engine = AVAudioEngine()
        isPrewarmed = false

        if wasRunning {
            try start()
        }
    }
}
#endif
