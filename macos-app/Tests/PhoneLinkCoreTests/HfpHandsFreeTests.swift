import XCTest
@testable import PhoneLinkCore

final class HfpHandsFreeTests: XCTestCase {
    func testFullSlcHandshakeWithWidebandCodec() {
        let sm = HfpSlcStateMachine()
        XCTAssertEqual(sm.startHandshake(), "AT+BRSF=\(HfpSlcStateMachine.defaultHfFeatures)\r")

        // AG advertises codec negotiation (bit 9)
        XCTAssertEqual(sm.handleLine("+BRSF: \(1 << 9)"), [])
        XCTAssertEqual(sm.handleLine("OK"), ["AT+BAC=1,2\r"])
        XCTAssertEqual(sm.handleLine("OK"), ["AT+CIND=?\r"])
        XCTAssertEqual(
            sm.handleLine("+CIND: (\"service\",(0-1)),(\"call\",(0-1)),(\"callsetup\",(0-3)),(\"signal\",(0-5))"),
            []
        )
        XCTAssertEqual(sm.callIndicatorIndex, 2)
        XCTAssertEqual(sm.callSetupIndicatorIndex, 3)

        XCTAssertEqual(sm.handleLine("OK"), ["AT+CIND?\r"])
        XCTAssertEqual(sm.handleLine("OK"), ["AT+CMER=3,0,0,1\r"])
        XCTAssertEqual(sm.handleLine("OK"), ["AT+CHLD=?\r"])
        XCTAssertEqual(sm.handleLine("OK"), ["AT+CLIP=1\r", "AT+NREC=0\r"])
        XCTAssertTrue(sm.isSlcReady)

        // Wideband mSBC selection
        XCTAssertEqual(sm.handleLine("+BCS: 2"), ["AT+BCS=2\r"])
        XCTAssertEqual(sm.negotiatedCodec, .msbc)
    }

    func testIncomingCallClipAndCievTransitions() {
        let sm = HfpSlcStateMachine()
        _ = sm.startHandshake()
        _ = sm.handleLine("+BRSF: 0")
        _ = sm.handleLine("OK") // -> AT+CIND=?
        _ = sm.handleLine("+CIND: (\"call\",(0-1)),(\"callsetup\",(0-3))")
        _ = sm.handleLine("OK") // -> AT+CIND?
        _ = sm.handleLine("OK") // -> AT+CMER
        _ = sm.handleLine("OK") // -> AT+CHLD=?
        _ = sm.handleLine("OK") // -> ready

        _ = sm.handleLine("+CIEV: 2,1")
        XCTAssertEqual(sm.callState, .ringing(number: nil))

        _ = sm.handleLine("+CLIP: \"+919876543210\",145")
        XCTAssertEqual(sm.callState, .ringing(number: "+919876543210"))

        _ = sm.handleLine("+CIEV: 1,1")
        XCTAssertEqual(sm.callState, .active(number: "+919876543210"))

        _ = sm.handleLine("+CIEV: 1,0")
        XCTAssertEqual(sm.callState, .idle)
    }

    func testCallControlAndVolumeCommands() {
        let sm = HfpSlcStateMachine()
        XCTAssertEqual(sm.commandAnswer(), "ATA\r")
        XCTAssertEqual(sm.commandHangUp(), "AT+CHUP\r")
        XCTAssertEqual(sm.commandDial("+91 98765-43210"), "ATD+919876543210;\r")
        XCTAssertEqual(sm.commandSetSpeakerVolume(99), "AT+VGS=15\r")
        XCTAssertEqual(sm.commandSetMicVolume(-3), "AT+VGM=0\r")
    }
}
