#if canImport(CallKit)
import CallKit
import Foundation

/// Manages CallKit interactions: reporting calls to the system, handling
/// provider actions (answer, end, mute, hold), and coordinating with the
/// system call UI.
public final class CallManager: NSObject, @unchecked Sendable {

    // MARK: - Public types

    public enum CallAction: Sendable {
        case startCall(uuid: UUID, handle: String)
        case answerCall(uuid: UUID)
        case endCall(uuid: UUID)
        case holdCall(uuid: UUID, onHold: Bool)
        case muteCall(uuid: UUID, muted: Bool)
    }

    /// Callbacks the ``VoIPCall`` orchestrator can hook into.
    public var onAnswerCall: ((_ uuid: UUID) async -> Void)?
    public var onEndCall: ((_ uuid: UUID) async -> Void)?
    public var onMuteCall: ((_ uuid: UUID, _ muted: Bool) -> Void)?
    public var onHoldCall: ((_ uuid: UUID, _ onHold: Bool) -> Void)?
    public var onStartCall: ((_ uuid: UUID, _ handle: String) async -> Void)?

    /// Called when CallKit activates or deactivates the audio session.
    /// The audio engine should start/stop in response to this.
    public var onAudioSessionActivated: (() -> Void)?
    public var onAudioSessionDeactivated: (() -> Void)?

    // MARK: - Internals

    private let provider: CXProvider
    private let callController = CXCallController()

    // MARK: - Init

    /// Create a CallManager with a provider configuration.
    ///
    /// - Parameter providerConfiguration: Custom configuration, or nil for defaults.
    public init(providerConfiguration: CXProviderConfiguration? = nil) {
        let config = providerConfiguration ?? Self.defaultConfiguration()
        self.provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: nil)
    }

    // MARK: - Outgoing calls

    /// Request the system to start an outgoing call.
    /// Returns once CallKit has accepted the transaction.
    public func startOutgoingCall(uuid: UUID, handle: String, hasVideo: Bool = false) async throws {
        let handle = CXHandle(type: .generic, value: handle)
        let startAction = CXStartCallAction(call: uuid, handle: handle)
        startAction.isVideo = hasVideo
        let transaction = CXTransaction(action: startAction)
        try await callController.request(transaction)
    }

    /// Report to the system that the outgoing call has connected.
    public func reportOutgoingCallConnected(uuid: UUID) {
        provider.reportOutgoingCall(with: uuid, connectedAt: Date())
    }

    /// Report that the outgoing call started connecting (ringing).
    public func reportOutgoingCallStartedConnecting(uuid: UUID) {
        provider.reportOutgoingCall(with: uuid, startedConnectingAt: Date())
    }

    // MARK: - Incoming calls

    /// Report an incoming call to the system (push notification path).
    public func reportIncomingCall(
        uuid: UUID,
        handle: String,
        hasVideo: Bool = false,
        localizedCallerName: String? = nil
    ) async throws {
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: handle)
        update.hasVideo = hasVideo
        update.localizedCallerName = localizedCallerName
        try await provider.reportNewIncomingCall(with: uuid, update: update)
    }

    // MARK: - End call

    /// Request to end a call.
    public func endCall(uuid: UUID) async throws {
        let endAction = CXEndCallAction(call: uuid)
        let transaction = CXTransaction(action: endAction)
        try await callController.request(transaction)
    }

    // MARK: - Configuration

    private static func defaultConfiguration() -> CXProviderConfiguration {
        let config = CXProviderConfiguration()
        config.supportsVideo = false
        config.maximumCallsPerCallGroup = 1
        config.maximumCallGroups = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = true
        return config
    }
}

// MARK: - CXProviderDelegate

extension CallManager: CXProviderDelegate {

    public func providerDidReset(_ provider: CXProvider) {
        // Called when the provider is reset — tear down all calls.
    }

    public func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Task {
            await onStartCall?(action.callUUID, action.handle.value)
            action.fulfill()
        }
    }

    public func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        Task {
            await onAnswerCall?(action.callUUID)
            action.fulfill()
        }
    }

    public func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        Task {
            await onEndCall?(action.callUUID)
            action.fulfill()
        }
    }

    public func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        onMuteCall?(action.callUUID, action.isMuted)
        action.fulfill()
    }

    public func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        onHoldCall?(action.callUUID, action.isOnHold)
        action.fulfill()
    }

    public func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        onAudioSessionActivated?()
    }

    public func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        onAudioSessionDeactivated?()
    }
}
#endif
