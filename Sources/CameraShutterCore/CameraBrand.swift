import Foundation

public enum CameraBrand: String, CaseIterable, Identifiable, Codable, Sendable {
    case canon = "Canon"
    case nikon = "Nikon"
    case sony = "Sony"
    case fujifilm = "Fujifilm"
    case pentax = "Pentax"
    case ricoh = "Ricoh"
    case panasonic = "Panasonic"
    case generic = "Universal"
    
    public var id: String { rawValue }
    
    public static func detect(from deviceName: String, manufacturer: String? = nil) -> CameraBrand {
        let combined = "\(deviceName) \(manufacturer ?? "")".lowercased()
        
        if combined.contains("canon") { return .canon }
        if combined.contains("nikon") { return .nikon }
        if combined.contains("sony") { return .sony }
        if combined.contains("fuji") { return .fujifilm }
        // Pentax bodies often report "RICOH IMAGING" as the make, so check the model name for Pentax first.
        if combined.contains("pentax") { return .pentax }
        if combined.contains("ricoh") { return .ricoh }
        if combined.contains("panasonic") || combined.contains("lumix") { return .panasonic }
        
        return .generic
    }
}

extension CameraBrand {
    /// Brands that have a USB reader (see CameraDriverRegistry). Sony is file-only, and a card reader or any
    /// unknown device must never get a session or a command.
    public var supportsUSBReading: Bool { self == .canon || self == .nikon }
}
