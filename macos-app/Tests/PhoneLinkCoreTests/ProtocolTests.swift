import XCTest
@testable import PhoneLinkCore

final class ProtocolTests: XCTestCase {
    func testDecodeNotification() throws {
        let json = """
        {"type":"notification","timestamp":1765896000000,"payload":{"id":"n1","package_name":"com.whatsapp","app_name":"WhatsApp","title":"Alex","text":"On my way!","category":"message","phone_number":"+15550101"}}
        """
        let msg = try WireCodec.decode(lineData: Data(json.utf8))
        guard case .notification(let ts, let payload) = msg else {
            XCTFail("Expected notification")
            return
        }
        XCTAssertEqual(ts, 1765896000000)
        XCTAssertEqual(payload.id, "n1")
        XCTAssertEqual(payload.appName, "WhatsApp")
        XCTAssertEqual(payload.category, .message)
        XCTAssertEqual(payload.phoneNumber, "+15550101")
    }

    func testDecodeCallEvent() throws {
        let json = """
        {"type":"call_event","timestamp":1765896001000,"payload":{"call_id":"c1","state":"ringing","phone_number":"+15550199","contact_name":"Mom"}}
        """
        let msg = try WireCodec.decode(lineData: Data(json.utf8))
        guard case .callEvent(_, let payload) = msg else {
            XCTFail("Expected callEvent")
            return
        }
        XCTAssertEqual(payload.callId, "c1")
        XCTAssertEqual(payload.state, .ringing)
        XCTAssertEqual(payload.contactName, "Mom")
    }

    @MainActor
    func testStoreHandlesNotificationsAndCalls() {
        let store = PhoneLinkStore(autoStart: false)
        store.handleIncomingMessage(.deviceStatus(timestamp: 1000, payload: DeviceStatusPayload(deviceName: "Pixel 8", batteryLevel: 88, isCharging: true)))
        XCTAssertEqual(store.deviceName, "Pixel 8")
        XCTAssertEqual(store.batteryLevel, 88)
        XCTAssertTrue(store.isCharging)

        store.handleIncomingMessage(.callEvent(timestamp: 2000, payload: CallEventPayload(callId: "c1", state: .ringing, phoneNumber: "12345", contactName: "Sam")))
        XCTAssertEqual(store.activeCall?.displayCaller, "Sam")
        XCTAssertEqual(store.callHistory.count, 1)

        store.handleIncomingMessage(.callEvent(timestamp: 3000, payload: CallEventPayload(callId: "c1", state: .idle, phoneNumber: "12345", contactName: "Sam")))
        XCTAssertNil(store.activeCall)
    }
}
