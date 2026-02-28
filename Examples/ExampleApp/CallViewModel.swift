#if canImport(SwiftUI) && canImport(CallKit) && canImport(AVFAudio)
import AVFAudio
import Combine
import Foundation
import SwiftRatQuic
import SwiftUI

@MainActor
final class CallViewModel: ObservableObject {

    // MARK: - Published state

    @Published var callState: VoIPCall.CallState = .idle
    @Published var connectionState: ConnectionState = .idle
    @Published var isPrewarmed = false
    @Published var statusMessage = "Ready"
    @Published var callDuration: TimeInterval = 0

    // MARK: - Configuration

    @Published var host = "127.0.0.1"
    @Published var port = "4433"
    @Published var handle = "user@example.com"

    // MARK: - Internals

    private var call: VoIPCall?
    private var durationTimer: Timer?

    // MARK: - Init

    init() {}

    // MARK: - Prewarming

    /// Prewarm audio and engine as early as possible.
    func prewarm() async {
        statusMessage = "Prewarming..."

        // Create a call instance with mock transport for prewarming
        let call = VoIPCall(transport: MockQuicTransport())
        self.call = call
        wireCallbacks(call)

        await call.prewarm()
        isPrewarmed = true
        statusMessage = "Prewarmed — ready to call"
    }

    // MARK: - Call lifecycle

    /// Phase 1: Connect QUIC + prepare audio (parallel).
    func connect() async {
        guard let config = makeConfiguration() else { return }

        // Create a fresh call if we don't have one, or reuse prewarmed
        if call == nil {
            let newCall = VoIPCall(transport: MockQuicTransport())
            self.call = newCall
            wireCallbacks(newCall)
        }

        guard let call else { return }

        statusMessage = "Connecting..."
        do {
            try await call.connect(configuration: config)
            statusMessage = "Connected — tap Start Call"
        } catch {
            statusMessage = "Connection failed: \(error.localizedDescription)"
        }
    }

    /// Phase 2: Start CallKit session and activate audio.
    func startCall() async {
        guard let call else {
            statusMessage = "Not connected"
            return
        }

        // If not connected yet, connect + start in one go
        if callState == .idle, let config = makeConfiguration() {
            statusMessage = "Connecting & starting..."
            do {
                try await call.connect(configuration: config)
            } catch {
                statusMessage = "Failed: \(error.localizedDescription)"
                return
            }
        }

        statusMessage = "Starting call..."
        do {
            try await call.startCall()
            startDurationTimer()
            statusMessage = "Call active"
        } catch {
            statusMessage = "Start failed: \(error.localizedDescription)"
        }
    }

    /// Phase 3: End everything.
    func endCall() async {
        guard let call else { return }
        statusMessage = "Ending call..."
        do {
            try await call.endCall()
        } catch {
            statusMessage = "End failed: \(error.localizedDescription)"
        }
        stopDurationTimer()
        self.call = nil
        statusMessage = "Call ended"
    }

    /// Send a test message over the QUIC transport.
    func sendTestData() async {
        guard let call else { return }
        let message = "Hello from SwiftRatQuic!".data(using: .utf8)!
        do {
            try await call.send(message)
            statusMessage = "Sent \(message.count) bytes"
        } catch {
            statusMessage = "Send failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Helpers

    private func makeConfiguration() -> CallConfiguration? {
        guard let portNumber = UInt16(port) else {
            statusMessage = "Invalid port"
            return nil
        }
        return CallConfiguration(
            host: host,
            port: portNumber,
            handle: handle
        )
    }

    private func wireCallbacks(_ call: VoIPCall) {
        call.onCallStateChanged = { [weak self] state in
            Task { @MainActor in
                self?.callState = state
            }
        }

        call.onDataReceived = { [weak self] data in
            let text = String(data: data, encoding: .utf8) ?? "\(data.count) bytes"
            Task { @MainActor in
                self?.statusMessage = "Received: \(text)"
            }
        }

        call.connection.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.connectionState = state
            }
        }
    }

    private func startDurationTimer() {
        callDuration = 0
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.callDuration += 1
            }
        }
    }

    private func stopDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
        callDuration = 0
    }
}
#endif
