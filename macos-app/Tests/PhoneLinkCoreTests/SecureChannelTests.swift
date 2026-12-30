import XCTest
@testable import PhoneLinkCore

final class SecureChannelTests: XCTestCase {
    func testRoundTripEncryptionAcrossDirections() throws {
        let secret = Data(repeating: 0x42, count: 32)
        let key = SecureChannel.deriveChannelKey(sharedSecret: secret, pin: "123456", channel: .control)
        XCTAssertEqual(key.count, 32)

        let server = try SecureChannel(keyData: key, isServer: true)
        let client = try SecureChannel(keyData: key, isServer: false)

        let msg = Data("{\"type\":\"ping\"}".utf8)
        let frame = try server.sealFrame(msg)
        let opened = try client.openFrame(frame)
        XCTAssertEqual(opened, msg)
    }

    func testReplayFrameIsRejected() throws {
        let key = SecureChannel.deriveChannelKey(
            sharedSecret: Data(repeating: 0x11, count: 32),
            pin: "654321",
            channel: .audio
        )
        let server = try SecureChannel(keyData: key, isServer: true)
        let client = try SecureChannel(keyData: key, isServer: false)

        let frame = try server.sealFrame(Data("pcm-chunk".utf8))
        _ = try client.openFrame(frame)
        XCTAssertThrowsError(try client.openFrame(frame)) { error in
            XCTAssertEqual(error as? SecureChannelError, .replayDetected)
        }
    }

    func testTamperedCiphertextFailsAuthentication() throws {
        let key = SecureChannel.deriveChannelKey(
            sharedSecret: Data(repeating: 0xAB, count: 32),
            pin: "000111",
            channel: .files
        )
        let server = try SecureChannel(keyData: key, isServer: true)
        let client = try SecureChannel(keyData: key, isServer: false)

        var frame = try server.sealFrame(Data("secret-file-bytes".utf8))
        frame[frame.count - 1] ^= 0xFF
        XCTAssertThrowsError(try client.openFrame(frame)) { error in
            XCTAssertEqual(error as? SecureChannelError, .authenticationFailed)
        }
    }

    func testChannelKeysAreDistinct() {
        let secret = Data(repeating: 0x99, count: 32)
        let control = SecureChannel.deriveChannelKey(sharedSecret: secret, pin: "123456", channel: .control)
        let audio = SecureChannel.deriveChannelKey(sharedSecret: secret, pin: "123456", channel: .audio)
        let files = SecureChannel.deriveChannelKey(sharedSecret: secret, pin: "123456", channel: .files)
        let mirror = SecureChannel.deriveChannelKey(sharedSecret: secret, pin: "123456", channel: .mirror)
        XCTAssertEqual(Set([control, audio, files, mirror]).count, 4)
    }

    func testConstantTimeEqualsAndCsprngPin() {
        XCTAssertTrue(PhoneLinkServer.constantTimeEquals("123456", "123456"))
        XCTAssertFalse(PhoneLinkServer.constantTimeEquals("123456", "123457"))
        XCTAssertFalse(PhoneLinkServer.constantTimeEquals("123456", "12345"))
        let pin = PhoneLinkServer.generatePin()
        XCTAssertEqual(pin.count, 6)
        XCTAssertTrue(pin.allSatisfy(\.isNumber))
    }

    func testX25519KeyAgreementEndToEnd() throws {
        let macKey = SecureChannel.generateKeyPair()
        let phoneKey = SecureChannel.generateKeyPair()

        let macSecret = try SecureChannel.computeSharedSecret(
            privateKey: macKey,
            peerPublicKeyData: phoneKey.publicKey.rawRepresentation
        )
        let phoneSecret = try SecureChannel.computeSharedSecret(
            privateKey: phoneKey,
            peerPublicKeyData: macKey.publicKey.rawRepresentation
        )
        XCTAssertEqual(macSecret, phoneSecret)
        XCTAssertEqual(macSecret.count, 32)

        let macChannelKey = SecureChannel.deriveChannelKey(sharedSecret: macSecret, pin: "246810", channel: .control)
        let phoneChannelKey = SecureChannel.deriveChannelKey(sharedSecret: phoneSecret, pin: "246810", channel: .control)
        let server = try SecureChannel(keyData: macChannelKey, isServer: true)
        let client = try SecureChannel(keyData: phoneChannelKey, isServer: false)

        let frame = try server.sealFrame(Data("hello-v2".utf8))
        XCTAssertEqual(try client.openFrame(frame), Data("hello-v2".utf8))
    }

    func testDeriveAllChannelKeysAndStreamFraming() throws {
        let secret = Data(repeating: 0x77, count: 32)
        let keys = SecureChannel.deriveAllChannelKeys(sharedSecret: secret, pin: "112233")
        XCTAssertEqual(Set([keys.control, keys.audio, keys.files, keys.mirror]).count, 4)

        let client = try SecureChannel(keyData: keys.control, isServer: false)
        let server = try SecureChannel(keyData: keys.control, isServer: true)

        let f1 = try client.sealFrame(Data("first-msg".utf8))
        let f2 = try client.sealFrame(Data("second-msg".utf8))

        // Feed partial bytes first, then remainder + second frame concatenated.
        var stream = f1.prefix(10)
        XCTAssertNil(try SecureChannel.extractNextFrame(from: &stream))
        stream.append(f1.dropFirst(10))
        stream.append(f2)

        let got1 = try SecureChannel.extractNextFrame(from: &stream)
        let got2 = try SecureChannel.extractNextFrame(from: &stream)
        XCTAssertNil(try SecureChannel.extractNextFrame(from: &stream))
        XCTAssertEqual(try server.openFrame(XCTUnwrap(got1)), Data("first-msg".utf8))
        XCTAssertEqual(try server.openFrame(XCTUnwrap(got2)), Data("second-msg".utf8))

        // Reject bogus undersized length header.
        var bad = Data([0x00, 0x00, 0x00, 0x04, 0x01, 0x02, 0x03, 0x04])
        XCTAssertThrowsError(try SecureChannel.extractNextFrame(from: &bad)) { error in
            XCTAssertEqual(error as? SecureChannelError, .invalidFrameLength)
        }
    }

    func testPairRequestAndAckV2JsonRoundTrip() throws {
        let req = PairRequestPayload(
            deviceName: "TestPhone",
            deviceId: "dev-1",
            pin: "123456",
            token: nil,
            protocolVersion: 2,
            clientPubkey: Data(repeating: 0x55, count: 32).base64EncodedString()
        )
        let line = try WireCodec.encodeLine(WireEnvelope(type: .pairRequest, payload: req))
        let decoded = try WireCodec.decode(lineData: line)
        guard case .pairRequest(_, let parsed) = decoded else {
            return XCTFail("Expected pairRequest")
        }
        XCTAssertEqual(parsed.protocolVersion, 2)
        XCTAssertEqual(Data(base64Encoded: parsed.clientPubkey ?? "")?.count, 32)
    }
}
