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
