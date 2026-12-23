import Foundation

/// The rules for the saved readings, kept apart from UserDefaults and the UI.
public enum HistoryStore {
    /// Reads every entry it can. `damaged` means something was unreadable, so the caller must keep the
    /// original data before saving over it.
    public static func decode(_ data: Data) -> (reports: [ShutterReport], damaged: Bool) {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return ([], true) }
        let reports = entries.compactMap(\.report)
        return (reports, reports.count < entries.count)
    }
    
    /// Newest first. Replaces the same reading of the same body. Bodies without a serial are told apart by
    /// model; with one, USB and files may spell the model differently.
    public static func adding(_ report: ShutterReport, to history: [ShutterReport], limit: Int) -> [ShutterReport] {
        let noSerial = ["", "N/A"].contains(report.serialNumber.trimmingCharacters(in: .whitespaces))
        let others = history.filter {
            !($0.serialNumber == report.serialNumber && $0.shutterCount == report.shutterCount
                && (!noSerial || $0.cameraName == report.cameraName))
        }
        return Array(([report] + others).prefix(limit))
    }
    
    private struct Entry: Decodable {
        let report: ShutterReport?
        init(from decoder: Decoder) throws { report = try? ShutterReport(from: decoder) }
    }
}
