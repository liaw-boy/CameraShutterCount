import Foundation

/// Every PTP command sent to a camera passes through `validate` first.
/// Only read-oriented operations are allowed; there is deliberately no way to send a write.
public enum PTPSafety {
    /// GetDeviceInfo, GetDevicePropValue, Canon factory send / receive.
    public static let allowedOpcodes: Set<UInt16> = [0x1001, 0x1015, 0x9052, 0x9053]
    
    /// `deviceName` is the name the camera reports; the Canon MPU opcodes are refused unless it is a verified body.
    public static func validate(packet: Data, outData: Data?, deviceName: String) throws {
        // Container: length(4) type(2) code(2) txId(4) params...
        guard packet.count >= 12 else { throw refusal("truncated PTP command") }
        let type = UInt16(packet[4]) | UInt16(packet[5]) << 8
        let code = UInt16(packet[6]) | UInt16(packet[7]) << 8
        guard type == 1 else { throw refusal("not a command container") }
        guard allowedOpcodes.contains(code) else {
            throw refusal(String(format: "opcode 0x%04X is not on the read-only allowlist", code))
        }
        
        if code == 0x9052 || code == 0x9053 {
            // A 90D froze with Err 70 on MonOpen: the factory channel stays shut for unverified bodies.
            guard CameraModelDatabase.isMPUChannelVerified(name: deviceName) else {
                throw refusal("Canon factory channel is not verified for this camera model")
            }
        }
        
        if code == 0x9052 {
            // The first bytes of the payload are the NUL-terminated factory command name.
            guard let payload = outData, let end = payload.firstIndex(of: 0) else { throw refusal("missing factory command name") }
            let name = String(decoding: payload[payload.startIndex..<end], as: UTF8.self)
            guard CanonFactoryPayload.allowedCommands.contains(name) else {
                throw refusal("factory command '\(name)' is not on the read-only allowlist")
            }
        } else if outData != nil {
            throw refusal("unexpected data phase for a read command")
        }
    }
    
    private static func refusal(_ reason: String) -> NSError {
        NSError(domain: "CanonPTP", code: -100, userInfo: [NSLocalizedDescriptionKey: "Security check failed: \(reason)."])
    }
}
