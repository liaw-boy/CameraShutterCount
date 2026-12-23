import Foundation

public enum HistoryExporter {
    public static let csvHeader = [
        "timestamp", "brand", "camera", "serial", "shutter_count", "mirror_count",
        "rated_life", "wear_percent", "health", "method", "source_file"
    ]
    
    public static func csv(_ reports: [ShutterReport]) -> String {
        let iso = ISO8601DateFormatter()
        var lines = [csvHeader.joined(separator: ",")]
        for r in reports {
            let cells: [String] = [
                iso.string(from: r.timestamp),
                r.brand.rawValue,
                r.cameraName,
                r.serialNumber,
                String(r.shutterCount),
                r.mirrorCount.map(String.init) ?? "",
                r.hasRatedLife ? String(r.ratedLife) : "",
                r.hasRatedLife ? String(format: "%.1f", r.lifePercentage * 100) : "",
                r.healthRating,
                r.readingMethod.rawValue,
                r.sourceFileName ?? ""
            ]
            lines.append(cells.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
    
    public static func json(_ reports: [ShutterReport]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(reports)
    }
    
    /// Quotes a cell and neutralises spreadsheet formula prefixes (CSV injection).
    static func escape(_ value: String) -> String {
        var v = value
        if let first = v.drop(while: { $0 == " " }).first, "=+-@\t\r".contains(first) {
            v = "'" + v
        }
        if v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            v = "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return v
    }
}
