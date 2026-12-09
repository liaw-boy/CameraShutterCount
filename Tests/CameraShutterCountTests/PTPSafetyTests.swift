import XCTest
@testable import CameraShutterCore

final class PTPSafetyTests: XCTestCase {
    private let verified = "Canon EOS 5D Mark IV"
    
    private func packet(code: UInt16, type: UInt16 = 1, params: [UInt32] = []) -> Data {
        var d = Data()
        var length = UInt32(12 + params.count * 4).littleEndian
        var t = type.littleEndian
        var c = code.littleEndian
        var tx = UInt32(1).littleEndian
        withUnsafeBytes(of: &length) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: &t) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: &c) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: &tx) { d.append(contentsOf: $0) }
        for p in params { var v = p.littleEndian; withUnsafeBytes(of: &v) { d.append(contentsOf: $0) } }
        return d
    }
    
    private func factoryPayload(_ name: String) -> Data {
        var d = Data(name.utf8); d.append(0); d.append(Data(repeating: 0, count: 28)); return d
    }
    
    func testReadCommandsPass() throws {
        try PTPSafety.validate(packet: packet(code: 0x1015, params: [0xD1AC]), outData: nil, deviceName: verified)
        try PTPSafety.validate(packet: packet(code: 0x1001), outData: nil, deviceName: verified)
        try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 0]), outData: factoryPayload("MonOpen"), deviceName: verified)
        try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 1]), outData: factoryPayload("MonReadAndGetData"), deviceName: verified)
        try PTPSafety.validate(packet: packet(code: 0x9053, params: [0, 0, 1]), outData: nil, deviceName: verified)
    }
    
    func testSetDevicePropValueIsRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x1016, params: [0xD100]), outData: Data([1, 2, 3, 4]), deviceName: verified))
    }
    
    func testOtherWriteLikeOpcodesAreRefused() {
        for code: UInt16 in [0x100A, 0x100B, 0x100D, 0x1010, 0x9050, 0x9051, 0x9054] {
            XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: code), outData: nil, deviceName: verified), String(format: "0x%04X", code))
        }
    }
    
    func testFactoryNameVariantsAreRefused() {
        for name in ["MonWrite", "monopen", "MonOpenX", "MonWriteX", "FA_SetProperty", "MonCall", ""] {
            XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 0]), outData: factoryPayload(name), deviceName: verified), name)
        }
    }
    
    func testFactorySendWithoutPayloadOrTerminatorIsRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052), outData: nil, deviceName: verified))
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052), outData: Data("MonOpen".utf8), deviceName: verified))
    }
    
    func testMalformedPacketsAreRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: Data([1, 2, 3]), outData: nil, deviceName: verified))
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x1015, type: 2), outData: nil, deviceName: verified))
    }
    
    func testReadCommandWithUnexpectedDataPhaseIsRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x1015, params: [0xD100]), outData: Data([0]), deviceName: verified))
    }
    
    func testFactoryBuilderUsesAllowlist() {
        XCTAssertThrowsError(try CanonFactoryPayload.buildCommand(name: "MonWriteX"))
        XCTAssertThrowsError(try CanonFactoryPayload.buildCommand(name: "monopen"))
        XCTAssertNoThrow(try CanonFactoryPayload.buildCommand(name: "MonClose"))
    }
    
    func testFactoryChannelRefusedForUnverifiedBodies() {
        for name in ["Canon EOS 90D", "Canon EOS R6", "Canon EOS 5D Mark III", "Untitled", ""] {
            XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 0]), outData: factoryPayload("MonOpen"), deviceName: name), name)
            XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9053, params: [0, 0, 1]), outData: nil, deviceName: name), name)
        }
        // Plain read opcodes stay available to every body.
        XCTAssertNoThrow(try PTPSafety.validate(packet: packet(code: 0x1015, params: [0xD1AC]), outData: nil, deviceName: "Canon EOS 90D"))
    }
    
    func testFactoryChannelOpenForVerifiedBody() {
        XCTAssertNoThrow(try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 0]), outData: factoryPayload("MonOpen"), deviceName: "Canon EOS 5D Mark IV"))
    }
}
