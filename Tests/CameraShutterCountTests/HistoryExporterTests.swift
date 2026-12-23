import XCTest
@testable import CameraShutterCore

final class HistoryExporterTests: XCTestCase {
    private func sample(name: String = "Canon EOS 5D Mark IV", file: String? = nil) -> ShutterReport {
        ShutterReport(
            cameraName: name, brand: .canon, serialNumber: "SN-TEST-0001",
            shutterCount: 12_345, ratedLife: 150_000, readingMethod: .exifFile,
            timestamp: Date(timeIntervalSince1970: 1_700_000_000), sourceFileName: file
        )
    }
    
    func testCSVHasHeaderAndRow() {
        let lines = HistoryExporter.csv([sample(file: "IMG_0001.CR3")]).split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("timestamp,brand,camera,serial"))
        XCTAssertTrue(lines[1].contains("12345"))
        XCTAssertTrue(lines[1].hasSuffix("IMG_0001.CR3"))
    }
    
    func testCSVNeutralisesFormulaAndQuotesSpecialCharacters() {
        XCTAssertEqual(HistoryExporter.escape("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertEqual(HistoryExporter.escape("  =1+1"), "'  =1+1")
        XCTAssertEqual(HistoryExporter.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(HistoryExporter.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
    }
    
    func testJSONRoundTripKeepsFileName() throws {
        let data = try HistoryExporter.json([sample(file: "IMG_0001.CR3")])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("IMG_0001.CR3"))
        XCTAssertTrue(text.contains("2023-11-14"))
    }
    
    func testCSVLeavesWearEmptyWhenRatedLifeIsUnknown() {
        let report = ShutterReport(cameraName: "Acme X1", serialNumber: "S", shutterCount: 5, ratedLife: 0, readingMethod: .exifFile)
        XCTAssertTrue(HistoryExporter.csv([report]).contains(",S,5,,,,額定壽命未收錄,"))
    }
    
    func testOneDamagedEntryDoesNotHideTheOthers() throws {
        let good = String(decoding: try JSONEncoder().encode(sample()), as: UTF8.self)
        let result = HistoryStore.decode(Data("[\(good),{\"nonsense\":1},\(good)]".utf8))
        XCTAssertEqual(result.reports.count, 2)
        XCTAssertTrue(result.damaged)
        XCTAssertFalse(HistoryStore.decode(Data("[\(good)]".utf8)).damaged)
        XCTAssertTrue(HistoryStore.decode(Data("{broken".utf8)).damaged)
    }
    
    func testAddingReplacesOnlyTheSameReadingOfTheSameBody() {
        func reading(_ camera: String, _ count: UInt32, serial: String = "N/A") -> ShutterReport {
            ShutterReport(cameraName: camera, serialNumber: serial, shutterCount: count, ratedLife: 0, readingMethod: .exifFile)
        }
        let history = [reading("Acme X1", 100)]
        XCTAssertEqual(HistoryStore.adding(reading("Acme X1", 100), to: history, limit: 9).count, 1)
        XCTAssertEqual(HistoryStore.adding(reading("Acme X2", 100), to: history, limit: 9).map(\.cameraName), ["Acme X2", "Acme X1"])
        XCTAssertEqual(HistoryStore.adding(reading("Acme X1", 101), to: history, limit: 1).map(\.shutterCount), [101])
        let byUSB = [reading("Acme DSC X1", 100, serial: "SN-1")]
        XCTAssertEqual(HistoryStore.adding(reading("Acme X1", 100, serial: "SN-1"), to: byUSB, limit: 9).count, 1)
    }
    
    func testLegacyHistoryWithoutFileNameStillDecodes() throws {
        let legacy = """
        [{"cameraName":"X","brand":"Canon","serialNumber":"S","shutterCount":1,"ratedLife":10,
          "readingMethod":"EXIF MakerNotes Metadata","timestamp":700000000}]
        """
        let list = try JSONDecoder().decode([ShutterReport].self, from: Data(legacy.utf8))
        XCTAssertNil(list[0].sourceFileName)
        XCTAssertTrue(list[0].isFileBased)
    }
}
