import XCTest
@testable import TriggerCore

final class DevicePickerTests: XCTestCase {
    let builtIn = DeviceInfo(id: 1, name: "MacBook Pro Microphone", transport: .builtIn, inputChannels: 1)
    let webcam = DeviceInfo(id: 2, name: "Logitech BRIO", transport: .usb, inputChannels: 2)
    let airPods = DeviceInfo(id: 3, name: "AirPods Pro", transport: .bluetooth, inputChannels: 1)
    let iPhone = DeviceInfo(id: 4, name: "iPhone Microphone", transport: .continuity, inputChannels: 1)
    let zoom = DeviceInfo(id: 5, name: "ZoomAudioDevice", transport: .virtual, inputChannels: 2)
    let thunderbolt = DeviceInfo(id: 6, name: "Dock Mic", transport: .wired, inputChannels: 1)

    func testPrefersBuiltIn() {
        XCTAssertEqual(DevicePicker.pick([airPods, webcam, builtIn]), builtIn)
    }

    func testFallsBackToUSBWhenLidClosed() {
        XCTAssertEqual(DevicePicker.pick([airPods, webcam, builtIn], builtInUsable: false), webcam)
    }

    func testUSBBeforeOtherWired() {
        XCTAssertEqual(DevicePicker.pick([thunderbolt, webcam]), webcam)
        XCTAssertEqual(DevicePicker.pick([thunderbolt, airPods]), thunderbolt)
    }

    func testNeverUsesBluetoothContinuityOrVirtual() {
        XCTAssertNil(DevicePicker.pick([airPods, iPhone, zoom]))
        XCTAssertNil(DevicePicker.pick([airPods, builtIn], builtInUsable: false))
    }

    func testSkipsDevicesWithoutInputChannels() {
        let silent = DeviceInfo(id: 7, name: "Speakers", transport: .builtIn, inputChannels: 0)
        XCTAssertEqual(DevicePicker.pick([silent, webcam]), webcam)
    }

    func testTransportCodes() {
        XCTAssertEqual(Transport(coreAudio: fourCC("bltn")), .builtIn)
        XCTAssertEqual(Transport(coreAudio: fourCC("usb ")), .usb)
        XCTAssertEqual(Transport(coreAudio: fourCC("blue")), .bluetooth)
        XCTAssertEqual(Transport(coreAudio: fourCC("blea")), .bluetooth)
        XCTAssertEqual(Transport(coreAudio: fourCC("ccwl")), .continuity)
        XCTAssertEqual(Transport(coreAudio: fourCC("virt")), .virtual)
        XCTAssertEqual(Transport(coreAudio: 0), .unknown)
    }
}
