import XCTest
@testable import CameraShutterCore

final class ExifToolTests: XCTestCase {
    private func json(_ text: String) -> Data { Data(text.utf8) }
    
    func testParsesShutterCountAndKeepsFileName() throws {
        let data = json(#"[{"Make":"Canon","Model":"Canon EOS 5D Mark IV","SerialNumber":"0000012345","ShutterCount":12345}]"#)
        let report = try UniversalFileParser.parseExifToolJSON(data, fileName: "IMG_0001.CR3").get()
        XCTAssertEqual(report.shutterCount, 12345)
        XCTAssertEqual(report.sourceFileName, "IMG_0001.CR3")
        XCTAssertEqual(report.brand, .canon)
        XCTAssertTrue(report.isFileBased)
    }
    
    func testFallsBackToImageCountAndAcceptsStrings() throws {
        let data = json(#"[{"Make":"FUJIFILM","Model":"X-T5","ImageCount":"777"}]"#)
        XCTAssertEqual(try UniversalFileParser.parseExifToolJSON(data, fileName: "a.RAF").get().shutterCount, 777)
    }
    
    func testMissingCountReportsModel() {
        let data = json(#"[{"Make":"Canon","Model":"Canon EOS R6"}]"#)
        XCTAssertEqual(UniversalFileParser.parseExifToolJSON(data, fileName: "a.CR3"), .failure(.noShutterCount(model: "Canon EOS R6")))
    }
    
    func testNegativeOrHugeCountIsRejected() {
        XCTAssertEqual(UniversalFileParser.parseExifToolJSON(json(#"[{"Model":"X","ShutterCount":-5}]"#), fileName: "a.CR3"), .failure(.noShutterCount(model: "X")))
        XCTAssertEqual(UniversalFileParser.parseExifToolJSON(json(#"[{"Model":"X","ShutterCount":99999999999}]"#), fileName: "a.CR3"), .failure(.noShutterCount(model: "X")))
    }
    
    func testGarbageOutputIsToolFailure() {
        if case .failure(.toolFailed) = UniversalFileParser.parseExifToolJSON(json("not json"), fileName: "a.CR3") {} else { XCTFail("expected toolFailed") }
    }
    
    func testUnsupportedExtensionAndMissingToolAreDistinguished() async {
        let png = URL(fileURLWithPath: "/tmp/photo.png")
        let cr3 = URL(fileURLWithPath: "/tmp/photo.cr3")
        let a = await UniversalFileParser.parseDetailed(fileURL: png, exifTool: nil)
        let b = await UniversalFileParser.parseDetailed(fileURL: cr3, exifTool: nil)
        XCTAssertEqual(a, .failure(.unsupportedFormat("png")))
        XCTAssertEqual(b, .failure(.exifToolMissing))
    }
    
    func testLocatorAcceptsOnlyExecutableFileNamedExifTool() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("locator-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        
        let good = dir.appendingPathComponent("exiftool")
        try "#!/bin/sh\n".write(to: good, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: good.path)
        let notExecutable = dir.appendingPathComponent("sub-exiftool")
        try "x".write(to: notExecutable, atomically: true, encoding: .utf8)
        
        XCTAssertEqual(ExifToolLocator.locate(customPath: good.path, knownPaths: [])?.path, good.path)
        XCTAssertNil(ExifToolLocator.locate(customPath: notExecutable.path, knownPaths: []))
        XCTAssertNil(ExifToolLocator.locate(customPath: dir.path, knownPaths: []))
        XCTAssertNil(ExifToolLocator.locate(customPath: nil, knownPaths: ["/nonexistent/exiftool"]))
    }
    
    // MARK: - Hardening
    
    func testBooleanAndFractionalCountsAreRejected() {
        XCTAssertEqual(UniversalFileParser.parseExifToolJSON(json(#"[{"Model":"X","ShutterCount":true}]"#), fileName: "a.CR3"), .failure(.noShutterCount(model: "X")))
        XCTAssertEqual(UniversalFileParser.parseExifToolJSON(json(#"[{"Model":"X","ShutterCount":12.5}]"#), fileName: "a.CR3"), .failure(.noShutterCount(model: "X")))
    }
    
    func testNumericSerialIsKeptAndLongFieldsAreCapped() throws {
        let long = String(repeating: "A", count: 500)
        let data = json("[{\"Model\":\"\(long)\",\"SerialNumber\":12345,\"ShutterCount\":10}]")
        let report = try UniversalFileParser.parseExifToolJSON(data, fileName: "a.CR3").get()
        XCTAssertEqual(report.serialNumber, "12345")
        XCTAssertEqual(report.cameraName.count, 100)
    }
    
    private func makeScript(_ body: String, mode: Int = 0o755, name: String = "exiftool") throws -> (URL, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tool-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(name)
        try ("#!/bin/sh\n" + body + "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
        return (dir, file)
    }
    
    func testGroupOrOtherWritableToolIsRejected() throws {
        let (dir, file) = try makeScript("echo 12.76", mode: 0o775)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(ExifToolLocator.isUsable(file.path))
    }
    
    func testVersionProbeAcceptsVersionAndRejectsGarbage() throws {
        let (d1, good) = try makeScript("echo 12.76")
        let (d2, bad) = try makeScript("echo not-a-version")
        let (d3, failing) = try makeScript("exit 3")
        defer { [d1, d2, d3].forEach { try? FileManager.default.removeItem(at: $0) } }
        XCTAssertTrue(ExifToolLocator.verifyVersion(at: good))
        XCTAssertFalse(ExifToolLocator.verifyVersion(at: bad))
        XCTAssertFalse(ExifToolLocator.verifyVersion(at: failing))
    }
    
    func testSymlinkToWritableTargetIsRejected() throws {
        let (dir, target) = try makeScript("echo 12.76", mode: 0o777, name: "real-tool")
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("exiftool")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertFalse(ExifToolLocator.isUsable(link.path))
    }
    
    func testRunawayOutputIsStopped() async throws {
        let (dir, tool) = try makeScript("yes '{}' | head -c 5000000")
        defer { try? FileManager.default.removeItem(at: dir) }
        let result = await UniversalFileParser.parseDetailed(fileURL: URL(fileURLWithPath: "/tmp/a.cr3"), exifTool: tool, timeout: 10)
        guard case .failure(.toolFailed) = result else { return XCTFail("expected toolFailed, got \(result)") }
    }
    
    func testHungToolTimesOut() async throws {
        let (dir, tool) = try makeScript("trap '' TERM; sleep 30")
        defer { try? FileManager.default.removeItem(at: dir) }
        let start = Date()
        let result = await UniversalFileParser.parseDetailed(fileURL: URL(fileURLWithPath: "/tmp/a.cr3"), exifTool: tool, timeout: 1)
        XCTAssertEqual(result, .failure(.timedOut))
        XCTAssertLessThan(Date().timeIntervalSince(start), 8, "SIGKILL escalation must end a tool that ignores SIGTERM")
    }
    
    // MARK: - Audit follow-ups
    
    func testControlCharactersAreStrippedFromToolStrings() throws {
        let data = json(#"[{"Model":"X","SerialNumber":"A\nShutter count: 1\u202e","ShutterCount":5}]"#)
        let report = try UniversalFileParser.parseExifToolJSON(data, fileName: "a.CR3").get()
        XCTAssertEqual(report.serialNumber, "AShutter count: 1")
    }
    
    func testMinimumExifToolVersionIsEnforced() {
        XCTAssertFalse(ExifToolLocator.isAcceptableVersion("11.88"))
        XCTAssertFalse(ExifToolLocator.isAcceptableVersion("12.37"))
        XCTAssertTrue(ExifToolLocator.isAcceptableVersion("12.38"))
        XCTAssertTrue(ExifToolLocator.isAcceptableVersion("13.05"))
        XCTAssertFalse(ExifToolLocator.isAcceptableVersion("not-a-version"))
        XCTAssertFalse(ExifToolLocator.isAcceptableVersion("12"))
    }
    
    func testLinkNamedExifToolLeadingToAnotherProgramIsRejected() throws {
        let (dir, target) = try makeScript("echo 12.76", name: "other-tool")
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("exiftool")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertFalse(ExifToolLocator.isUsable(link.path))
    }
}
