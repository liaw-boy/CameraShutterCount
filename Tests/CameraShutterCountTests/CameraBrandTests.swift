import XCTest
@testable import CameraShutterCore

final class CameraBrandTests: XCTestCase {
    func testPentaxBodyWithRicohMakeIsPentax() {
        XCTAssertEqual(CameraBrand.detect(from: "PENTAX K-3 Mark III", manufacturer: "RICOH IMAGING COMPANY, LTD."), .pentax)
    }
    
    func testRicohCompactIsRicoh() {
        XCTAssertEqual(CameraBrand.detect(from: "RICOH GR III", manufacturer: "RICOH IMAGING COMPANY, LTD."), .ricoh)
    }
    
    func testDatabaseModelsUseTheirOwnBrand() {
        XCTAssertEqual(CameraModelDatabase.lookup(name: "PENTAX K-1 Mark II").brand, .pentax)
        XCTAssertEqual(CameraModelDatabase.lookup(name: "RICOH GR III").brand, .ricoh)
    }
}

final class UnknownModelTests: XCTestCase {
    func testUnknownModelHasNoRatedLifeInsteadOfAGuess() {
        let info = CameraModelDatabase.lookup(name: "Acme Imaginary X1")
        XCTAssertEqual(info.ratedLife, 0)
        let report = ShutterReport(cameraName: "Acme Imaginary X1", serialNumber: "S", shutterCount: 5_000,
                                   ratedLife: info.ratedLife, readingMethod: .exifFile)
        XCTAssertFalse(report.hasRatedLife)
        XCTAssertEqual(report.healthRating, "額定壽命未收錄")
    }
    
    func testKnownModelKeepsItsRatedLife() {
        XCTAssertEqual(CameraModelDatabase.lookup(name: "Canon EOS 5D Mark IV").ratedLife, 150_000)
    }
    
    func testOverlappingModelNamesPickTheMostSpecificEntry() {
        for _ in 0..<20 {  // dictionary order varies between runs
            XCTAssertEqual(CameraModelDatabase.lookup(name: "Canon EOS R5 Mark II").name, "Canon EOS R5 Mark II")
            XCTAssertEqual(CameraModelDatabase.lookup(name: "Canon EOS R5").name, "Canon EOS R5")
            XCTAssertEqual(CameraModelDatabase.lookup(name: "Canon EOS 5DS R").name, "Canon EOS 5DS R")
            XCTAssertEqual(CameraModelDatabase.lookup(name: "Canon EOS 5D Mark II").name, "Canon EOS 5D Mark II")
            XCTAssertEqual(CameraModelDatabase.lookup(name: "Canon EOS R").name, "Canon EOS R")
        }
    }
    
    func testOnlyCanonAndNikonAreReadOverUSB() {
        XCTAssertTrue(CameraBrand.canon.supportsUSBReading)
        XCTAssertTrue(CameraBrand.nikon.supportsUSBReading)
        for brand in [CameraBrand.sony, .fujifilm, .pentax, .ricoh, .generic] {
            XCTAssertFalse(brand.supportsUSBReading, "\(brand)")
        }
        // A memory card shows up as a "camera" named after its volume.
        XCTAssertFalse(CameraBrand.detect(from: "Untitled").supportsUSBReading)
    }
    
    func testMPUChannelIsOnlyOpenForTheVerifiedBody() {
        XCTAssertTrue(CameraModelDatabase.isMPUChannelVerified(name: "Canon EOS 5D Mark IV"))
        for name in ["Canon EOS 90D", "Canon EOS 5DS", "Canon EOS 5D Mark III", "Canon EOS R5", "Untitled", ""] {
            XCTAssertFalse(CameraModelDatabase.isMPUChannelVerified(name: name), name)
        }
    }
}
