// SwiftRatQuic — A Swift wrapper around RatQuic for VoIP calls.
//
// Key types:
//   - VoIPCall:              Main call orchestrator (connect → startCall → endCall)
//   - CallConfiguration:     Settings for a call (host, port, handle, audio params)
//   - QuicTransport:         Protocol your RatQuic types conform to
//   - QuicConnection:        Higher-level connection with reconnection logic
//   - CallManager:           CallKit provider/controller wrapper
//   - AudioEngineManager:    AVAudioEngine lifecycle for capture & playback
//   - Prewarmer:             Parallel subsystem prewarming
//
// Design principles:
//   - Not opinionated about RPC contents — raw Data in/out
//   - Separate connect / startCall / endCall phases
//   - Maximum parallelization during setup
//   - Prewarm everything possible before the call starts

/// Library version.
public let swiftRatQuicVersion = "0.1.0"
