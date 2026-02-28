import XCTest
@testable import SwiftRatQuic

final class MockTransportTests: XCTestCase {

    func testMockTransportConnects() async throws {
        let transport = MockQuicTransport()
        XCTAssertTrue(isIdle(transport.state))

        try await transport.connect(to: "127.0.0.1", port: 4433)
        XCTAssertTrue(isConnected(transport.state))
    }

    func testMockTransportDisconnects() async throws {
        let transport = MockQuicTransport()
        try await transport.connect(to: "127.0.0.1", port: 4433)
        await transport.disconnect()
        XCTAssertTrue(isDisconnected(transport.state))
    }

    func testMockTransportEchoesData() async throws {
        let transport = MockQuicTransport()
        try await transport.connect(to: "127.0.0.1", port: 4433)

        let expectation = XCTestExpectation(description: "data received")
        let sentData = "hello".data(using: .utf8)!

        transport.setEventHandler { event in
            if case .dataReceived(let data) = event {
                XCTAssertEqual(data, sentData)
                expectation.fulfill()
            }
        }

        try await transport.send(sentData)
        await fulfillment(of: [expectation], timeout: 1)
    }

    func testMockTransportSendFailsWhenNotConnected() async {
        let transport = MockQuicTransport()
        do {
            try await transport.send("test".data(using: .utf8)!)
            XCTFail("Should have thrown")
        } catch {
            XCTAssertTrue(error is QuicTransportError)
        }
    }

    func testMockTransportOpenStream() async throws {
        let transport = MockQuicTransport()
        try await transport.connect(to: "127.0.0.1", port: 4433)

        let id1 = try await transport.openStream()
        let id2 = try await transport.openStream()
        XCTAssertNotEqual(id1, id2)
    }

    func testSimulateIncomingData() async throws {
        let transport = MockQuicTransport()
        let expectation = XCTestExpectation(description: "incoming data")
        let testData = "remote data".data(using: .utf8)!

        transport.setEventHandler { event in
            if case .dataReceived(let data) = event {
                XCTAssertEqual(data, testData)
                expectation.fulfill()
            }
        }

        transport.simulateIncomingData(testData)
        await fulfillment(of: [expectation], timeout: 1)
    }

    // MARK: - State helpers

    private func isIdle(_ state: QuicTransportState) -> Bool {
        if case .idle = state { return true }
        return false
    }

    private func isConnected(_ state: QuicTransportState) -> Bool {
        if case .connected = state { return true }
        return false
    }

    private func isDisconnected(_ state: QuicTransportState) -> Bool {
        if case .disconnected = state { return true }
        return false
    }
}

final class QuicConnectionTests: XCTestCase {

    func testConnectionLifecycle() async throws {
        let transport = MockQuicTransport()
        let conn = QuicConnection(transport: transport)

        XCTAssertEqual(conn.state, .idle)

        let config = QuicConnection.Configuration(host: "127.0.0.1", port: 4433)
        try await conn.connect(configuration: config)
        XCTAssertEqual(conn.state, .connected)

        await conn.disconnect()
        XCTAssertEqual(conn.state, .disconnected)
    }

    func testConnectionStateCallbacks() async throws {
        let transport = MockQuicTransport()
        let conn = QuicConnection(transport: transport)

        var states: [ConnectionState] = []
        conn.onStateChange = { state in
            states.append(state)
        }

        let config = QuicConnection.Configuration(host: "127.0.0.1", port: 4433)
        try await conn.connect(configuration: config)

        XCTAssertTrue(states.contains(.connecting))
        XCTAssertTrue(states.contains(.connected))
    }

    func testConnectionDataPassthrough() async throws {
        let transport = MockQuicTransport()
        let conn = QuicConnection(transport: transport)

        let expectation = XCTestExpectation(description: "data passthrough")
        let testData = "test message".data(using: .utf8)!

        conn.onDataReceived = { data in
            XCTAssertEqual(data, testData)
            expectation.fulfill()
        }

        let config = QuicConnection.Configuration(host: "127.0.0.1", port: 4433)
        try await conn.connect(configuration: config)
        try await conn.send(testData)

        await fulfillment(of: [expectation], timeout: 1)
    }

    func testPrewarmIdempotent() async throws {
        let transport = MockQuicTransport()
        let conn = QuicConnection(transport: transport)

        let config = QuicConnection.Configuration(host: "127.0.0.1", port: 4433)
        try await conn.prewarm(configuration: config)
        XCTAssertEqual(conn.state, .connected)

        // Second prewarm should be a no-op
        try await conn.prewarm(configuration: config)
        XCTAssertEqual(conn.state, .connected)
    }
}

final class ConnectionStateTests: XCTestCase {

    func testEquality() {
        XCTAssertEqual(ConnectionState.idle, ConnectionState.idle)
        XCTAssertEqual(ConnectionState.connecting, ConnectionState.connecting)
        XCTAssertEqual(ConnectionState.connected, ConnectionState.connected)
        XCTAssertEqual(ConnectionState.disconnected, ConnectionState.disconnected)
        XCTAssertEqual(ConnectionState.reconnecting(attempt: 1), ConnectionState.reconnecting(attempt: 1))
        XCTAssertNotEqual(ConnectionState.reconnecting(attempt: 1), ConnectionState.reconnecting(attempt: 2))
        XCTAssertEqual(ConnectionState.failed("err"), ConnectionState.failed("err"))
        XCTAssertNotEqual(ConnectionState.failed("a"), ConnectionState.failed("b"))
    }

    func testIsTerminal() {
        XCTAssertFalse(ConnectionState.idle.isTerminal)
        XCTAssertFalse(ConnectionState.connecting.isTerminal)
        XCTAssertFalse(ConnectionState.connected.isTerminal)
        XCTAssertTrue(ConnectionState.disconnected.isTerminal)
        XCTAssertTrue(ConnectionState.failed("err").isTerminal)
    }
}

final class CallConfigurationTests: XCTestCase {

    func testDefaults() {
        let config = CallConfiguration(host: "example.com", port: 443, handle: "user")
        XCTAssertEqual(config.host, "example.com")
        XCTAssertEqual(config.port, 443)
        XCTAssertEqual(config.handle, "user")
        XCTAssertTrue(config.autoReconnect)
        XCTAssertEqual(config.maxReconnectAttempts, 5)
        XCTAssertEqual(config.sampleRate, 48_000)
        XCTAssertEqual(config.audioChannels, 1)
        XCTAssertNil(config.displayName)
    }

    func testCustomValues() {
        let config = CallConfiguration(
            host: "10.0.0.1",
            port: 8443,
            handle: "+1234567890",
            displayName: "Alice",
            autoReconnect: false,
            maxReconnectAttempts: 3,
            sampleRate: 16_000,
            audioChannels: 2
        )
        XCTAssertEqual(config.host, "10.0.0.1")
        XCTAssertEqual(config.port, 8443)
        XCTAssertEqual(config.displayName, "Alice")
        XCTAssertFalse(config.autoReconnect)
        XCTAssertEqual(config.maxReconnectAttempts, 3)
        XCTAssertEqual(config.sampleRate, 16_000)
        XCTAssertEqual(config.audioChannels, 2)
    }
}
