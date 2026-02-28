#if canImport(AVFAudio)
import AVFAudio
import Foundation

/// Configures the shared `AVAudioSession` for VoIP calls.
///
/// This configurator is designed to be called early (during prewarming) to
/// reduce latency when the call actually starts. Configuration is idempotent.
public struct AudioSessionConfigurator: Sendable {

    public enum Mode: Sendable {
        /// Standard voice call — earpiece, echo cancellation, noise suppression.
        case voiceCall
        /// Speaker phone mode.
        case speaker
    }

    /// Configure the audio session for VoIP. Safe to call multiple times.
    ///
    /// Call this as early as possible (e.g., during prewarming) so the system
    /// has time to prepare audio routes before the call connects.
    public static func configure(mode: Mode = .voiceCall) throws {
        let session = AVAudioSession.sharedInstance()

        let category: AVAudioSession.Category = .playAndRecord
        let sessionMode: AVAudioSession.Mode = .voiceChat
        var options: AVAudioSession.CategoryOptions = [
            .allowBluetooth,
            .allowBluetoothA2DP,
        ]

        switch mode {
        case .voiceCall:
            options.insert(.duckOthers)
        case .speaker:
            options.insert(.defaultToSpeaker)
        }

        try session.setCategory(category, mode: sessionMode, options: options)
        try session.setPreferredSampleRate(48_000)
        try session.setPreferredIOBufferDuration(0.02) // 20ms — good balance
    }

    /// Activate the audio session. Call this when CallKit signals audio activation.
    public static func activate() throws {
        try AVAudioSession.sharedInstance().setActive(true, options: [])
    }

    /// Deactivate the audio session. Call after the call ends.
    public static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }
}
#endif
