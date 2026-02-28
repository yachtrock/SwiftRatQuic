import Foundation

/// Configuration for a VoIP call session.
public struct CallConfiguration: Sendable {

    /// Remote endpoint for the QUIC connection.
    public var host: String

    /// Remote port.
    public var port: UInt16

    /// Display handle shown in the CallKit UI (e.g., phone number or username).
    public var handle: String

    /// Friendly name shown in the CallKit UI.
    public var displayName: String?

    /// Whether to auto-reconnect the QUIC transport on transient failures.
    public var autoReconnect: Bool

    /// Maximum reconnect attempts before giving up.
    public var maxReconnectAttempts: Int

    /// Audio sample rate.
    public var sampleRate: Double

    /// Audio channels (1 = mono, 2 = stereo). Mono is typical for voice.
    public var audioChannels: UInt32

    public init(
        host: String,
        port: UInt16,
        handle: String,
        displayName: String? = nil,
        autoReconnect: Bool = true,
        maxReconnectAttempts: Int = 5,
        sampleRate: Double = 48_000,
        audioChannels: UInt32 = 1
    ) {
        self.host = host
        self.port = port
        self.handle = handle
        self.displayName = displayName
        self.autoReconnect = autoReconnect
        self.maxReconnectAttempts = maxReconnectAttempts
        self.sampleRate = sampleRate
        self.audioChannels = audioChannels
    }
}
