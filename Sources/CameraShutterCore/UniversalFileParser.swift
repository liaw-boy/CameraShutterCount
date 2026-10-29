import Foundation

public enum FileParseError: Error, Equatable {
    case unsupportedFormat(String)
    case exifToolMissing
    case noShutterCount(model: String)
    case toolFailed(String)
    case timedOut
}

public class UniversalFileParser {
    public static let supportedExtensions: Set<String> = [
        "cr3", "cr2", "nef", "arw", "raf", "dng", "jpg", "jpeg"
    ]
    
    public static func isSupported(fileExtension: String) -> Bool {
        supportedExtensions.contains(fileExtension.lowercased())
    }
    
    /// Compatibility wrapper: nil on any failure.
    public static func parse(fileURL: URL) async -> ShutterReport? {
        if case .success(let report) = await parseDetailed(fileURL: fileURL, exifTool: ExifToolLocator.locate()) {
            return report
        }
        return nil
    }
    
    public static func parseDetailed(fileURL: URL, exifTool: URL?, timeout: TimeInterval = 15) async -> Result<ShutterReport, FileParseError> {
        let ext = fileURL.pathExtension.lowercased()
        guard isSupported(fileExtension: ext) else { return .failure(.unsupportedFormat(ext)) }
        guard let exifTool = exifTool else { return .failure(.exifToolMissing) }
        
        let output = await runExifTool(exifTool, fileURL: fileURL, timeout: timeout)
        switch output {
        case .failure(let error): return .failure(error)
        case .success(let data): return parseExifToolJSON(data, fileName: fileURL.lastPathComponent)
        }
    }
    
    /// Turns exiftool's `-j` output into a report. Separated from process handling so it can be unit-tested.
    public static func parseExifToolJSON(_ data: Data, fileName: String) -> Result<ShutterReport, FileParseError> {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = json.first else {
            return .failure(.toolFailed("無法解析 exiftool 的輸出。"))
        }
        
        let count = strictInt(first["ShutterCount"]) ?? strictInt(first["ImageCount"])
        let model = capped(first["Model"]) ?? "Unknown Camera"
        guard let countNumber = count, countNumber >= 0, countNumber <= Int(UInt32.max) else {
            return .failure(.noShutterCount(model: model))
        }
        
        let make = capped(first["Make"]) ?? ""
        let serial = capped(first["SerialNumber"]) ?? "N/A"
        let brand = CameraBrand.detect(from: model, manufacturer: make)
        let modelInfo = CanonModelDatabase.lookup(name: model)
        
        return .success(ShutterReport(
            cameraName: model,
            brand: brand,
            serialNumber: serial,
            shutterCount: UInt32(countNumber),
            mirrorCount: nil,
            totalActuations: UInt32(countNumber),
            ratedLife: modelInfo.ratedLife,
            readingMethod: .exifFile,
            timestamp: Date(),
            sourceFileName: fileName
        ))
    }
    
    /// Integers only: JSON booleans and fractional numbers are rejected; numeric strings are accepted.
    private static func strictInt(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            let d = number.doubleValue
            return d == d.rounded() && abs(d) < 1e15 ? number.intValue : nil
        }
        if let text = value as? String { return Int(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }
    
    /// Strings from the tool end up in history, exports and the clipboard: drop control characters
    /// (a newline would let a serial number forge extra lines in a certificate), bidi overrides and
    /// line separators, then bound the length.
    static func capped(_ value: Any?, limit: Int = 100) -> String? {
        let text: String?
        if let s = value as? String { text = s }
        else if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { text = n.stringValue }
        else { text = nil }
        return text.map { raw in
            let kept = raw.unicodeScalars.filter { scalar in
                switch scalar.properties.generalCategory {
                case .control, .format, .lineSeparator, .paragraphSeparator: return false
                default: return true
                }
            }
            return String(String.UnicodeScalarView(kept).prefix(limit))
        }
    }
    
    private static let maxOutputBytes = 1_000_000
    
    private static func runExifTool(_ tool: URL, fileURL: URL, timeout: TimeInterval) async -> Result<Data, FileParseError> {
        // The path may have been stored a while ago; re-check it before every run, and run the resolved target.
        guard ExifToolLocator.isUsable(tool.path) else { return .failure(.exifToolMissing) }
        let tool = tool.resolvingSymlinksInPath()
        // The file path is a single argument after "--", so a name starting with "-" is not an option.
        let arguments = ["-j", "-ShutterCount", "-ImageCount", "-Make", "-Model", "-SerialNumber", "--", fileURL.path]
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                switch ProcessRunner.run(tool, arguments: arguments, timeout: timeout, maxOutputBytes: maxOutputBytes) {
                case .success(let data): continuation.resume(returning: .success(data))
                case .failure(.timedOut): continuation.resume(returning: .failure(.timedOut))
                case .failure(.tooLarge): continuation.resume(returning: .failure(.toolFailed("exiftool 輸出異常過大，已中止。")))
                case .failure(.launch): continuation.resume(returning: .failure(.toolFailed("無法啟動 exiftool。")))
                case .failure(.exit): continuation.resume(returning: .failure(.toolFailed("exiftool 讀取此檔案時回報錯誤。")))
                }
            }
        }
    }
    
    private static func extractModelString(from data: Data) -> String? {
        let commonModels = [
            "EOS R5", "EOS R6", "EOS R8", "EOS R3", "EOS 90D",
            "Nikon Z9", "Nikon Z8", "Nikon Z6", "Nikon D850",
            "ILCE-7M4", "ILCE-7RM5", "ILCE-1"
        ]
        for m in commonModels {
            if let mData = m.data(using: .utf8), data.range(of: mData) != nil {
                return m
            }
        }
        return nil
    }
}
