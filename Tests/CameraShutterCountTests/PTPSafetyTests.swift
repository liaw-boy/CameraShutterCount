import XCTest
@testable import CameraShutterCore

final class PTPSafetyTests: XCTestCase {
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
        try PTPSafety.validate(packet: packet(code: 0x1015, params: [0xD1AC]), outData: nil)
        try PTPSafety.validate(packet: packet(code: 0x1001), outData: nil)
        try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 0]), outData: factoryPayload("MonOpen"))
        try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 1]), outData: factoryPayload("MonReadAndGetData"))
        try PTPSafety.validate(packet: packet(code: 0x9053, params: [0, 0, 1]), outData: nil)
    }
    
    func testSetDevicePropValueIsRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x1016, params: [0xD100]), outData: Data([1, 2, 3, 4])))
    }
    
    func testOtherWriteLikeOpcodesAreRefused() {
        for code: UInt16 in [0x100A, 0x100B, 0x100D, 0x1010, 0x9050, 0x9051, 0x9054] {
            XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: code), outData: nil), String(format: "0x%04X", code))
        }
    }
    
    func testFactoryNameVariantsAreRefused() {
        for name in ["MonWrite", "monopen", "MonOpenX", "MonWriteX", "FA_SetProperty", "MonCall", ""] {
            XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052, params: [0, 0]), outData: factoryPayload(name)), name)
        }
    }
    
    func testFactorySendWithoutPayloadOrTerminatorIsRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052), outData: nil))
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x9052), outData: Data("MonOpen".utf8)))
    }
    
    func testMalformedPacketsAreRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: Data([1, 2, 3]), outData: nil))
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x1015, type: 2), outData: nil))
    }
    
    func testReadCommandWithUnexpectedDataPhaseIsRefused() {
        XCTAssertThrowsError(try PTPSafety.validate(packet: packet(code: 0x1015, params: [0xD100]), outData: Data([0])))
    }
    
    func testFactoryBuilderUsesAllowlist() {
        XCTAssertThrowsError(try CanonFactoryPayload.buildCommand(name: "MonWriteX"))
        XCTAssertThrowsError(try CanonFactoryPayload.buildCommand(name: "monopen"))
        XCTAssertNoThrow(try CanonFactoryPayload.buildCommand(name: "MonClose"))
    }
}
