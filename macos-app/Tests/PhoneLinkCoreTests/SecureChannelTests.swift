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
}
