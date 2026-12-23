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
    
    func testSimilarModelIsNeverTakenForAnother() {
        for name in ["NIKON D5300", "NIKON D5600", "Canon EOS R1", "Canon EOS R100", "Canon EOS R6 Mark III", "Canon EOS R5 C",
                     "ILCE-1M2", "ILCE-7CM2", "RICOH GR IIIx", "NIKON Z5_2"] {
            XCTAssertEqual(CameraModelDatabase.lookup(name: name).ratedLife, 0, name)
        }
    }
    
    func testSpellingsFoundInFilesMatchTheDatabase() {
        for (spelling, name) in [
            ("NIKON Z 8", "Nikon Z8"), ("NIKON Z 6_2", "Nikon Z6 II"), ("NIKON Z6_3", "Nikon Z6 III"), ("NIKON Z f", "Nikon Zf"),
            ("NIKON D850", "Nikon D850"), ("NIKON DSC D850", "Nikon D850"), ("Canon EOS R6m2", "Canon EOS R6 Mark II"),
            ("Canon EOS-1D X Mark II", "Canon EOS 1D X Mark II"), ("GFX100S", "Fujifilm GFX 100S"), ("X-T5", "Fujifilm X-T5"),
            ("ILCE-7M4", "Sony Alpha 7 IV"), ("PENTAX K-3 Mark III", "Pentax K-3 Mark III")
        ] { XCTAssertEqual(CameraModelDatabase.lookup(name: spelling).name, name) }
        for (key, info) in CameraModelDatabase.knownModels { XCTAssertEqual(CameraModelDatabase.lookup(name: key).name, info.name) }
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
        for name in ["Canon EOS 90D", "Canon EOS 5DS", "Canon EOS 5D Mark III", "Canon EOS R5", "Canon EOS 5Dm4", "Canon EOS 5D Mark IV X", "Untitled", ""] {
            XCTAssertFalse(CameraModelDatabase.isMPUChannelVerified(name: name), name)
        }
    }
}
