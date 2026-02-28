# SwiftRatQuic

A Swift wrapper around [RatQuic](https://github.com/yachtrock/RatQuic) for building VoIP calls with CallKit and AVAudioEngine integration.

## Design Principles

- **Not opinionated about RPC** — raw `Data` in/out. Your codec, protobuf, or serialization is your business.
- **Separate lifecycle phases** — `connect()` → `startCall()` → `endCall()` with full control.
- **Maximum parallelism** — QUIC connection and audio preparation happen concurrently.
- **Prewarming** — prepare audio session, engine, and optionally QUIC before the user taps "Call".

## Architecture

```
VoIPCall (orchestrator)
├── QuicConnection ← QuicTransport protocol (your RatQuic conformance)
├── CallManager    ← CXProvider + CXCallController
├── AudioEngineManager ← AVAudioEngine capture + playback
└── Prewarmer      ← parallel subsystem warm-up
```

## Quick Start

```swift
import SwiftRatQuic

// 1. Create a call with your QUIC transport
let call = VoIPCall(transport: myRatQuicTransport)

// 2. Prewarm (optional, but recommended for speed)
await call.prewarm()

// 3. Connect — QUIC + audio prepare in parallel
let config = CallConfiguration(
    host: "voip.example.com",
    port: 4433,
    handle: "alice@example.com"
)
try await call.connect(configuration: config)

// 4. Start the call — reports to CallKit, activates audio
try await call.startCall()

// 5. Send/receive data (your RPC layer, your rules)
call.onDataReceived = { data in
    // decode however you like
}
try await call.send(myEncodedAudioPacket)

// 6. End the call
try await call.endCall()
```

## Prewarming for Fastest Possible Startup

For the absolute fastest call setup, prewarm as early as possible:

```swift
// At app launch or when entering the calling screen:
let call = VoIPCall(transport: myTransport)
await call.prewarm()  // configures audio session + prepares engine in parallel

// When user taps "Call":
try await call.connect(configuration: config)  // QUIC connects while audio is already ready
try await call.startCall()                      // near-instant
```

Or prewarm the QUIC connection too:

```swift
try await call.connect(configuration: config)  // prewarms everything + connects QUIC
// ...later...
try await call.startCall()  // instant — everything is already hot
```

## Plugging in RatQuic

Conform your RatQuic types to the `QuicTransport` protocol:

```swift
import RatQuic
import SwiftRatQuic

extension RatQuicClient: QuicTransport {
    public var state: QuicTransportState { /* map from RatQuic state */ }
    public func connect(to host: String, port: UInt16) async throws { /* ... */ }
    public func disconnect() async { /* ... */ }
    public func send(_ data: Data) async throws { /* ... */ }
    public func send(_ data: Data, on streamId: UInt64) async throws { /* ... */ }
    public func openStream() async throws -> UInt64 { /* ... */ }
    public func closeStream(_ streamId: UInt64) async throws { /* ... */ }
    public func setEventHandler(_ handler: @escaping @Sendable (QuicTransportEvent) -> Void) { /* ... */ }
}
```

## Requirements

- iOS 16+ / macOS 13+
- Swift 5.9+
