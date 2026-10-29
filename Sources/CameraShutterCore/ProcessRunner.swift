import Foundation

/// Runs an external program with a hard time limit and an output size cap.
/// Output goes to a private temp file instead of a pipe, so a child process that outlives the
/// killed program cannot keep us blocked on the pipe.
enum ProcessRunner {
    enum Failure: Error, Equatable {
        case launch
        case timedOut
        case tooLarge
        case exit(Int32)
    }
    
    static func run(_ executable: URL, arguments: [String], timeout: TimeInterval, maxOutputBytes: Int) -> Result<Data, Failure> {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("csc-\(UUID().uuidString).out")
        guard FileManager.default.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let out = try? FileHandle(forWritingTo: tmp) else { return .failure(.launch) }
        defer {
            try? out.close()
            try? FileManager.default.removeItem(at: tmp)
        }
        
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments  // no shell involved
        process.environment = ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return .failure(.launch) }
        
        let start = Date()
        var verdict: Failure?
        while process.isRunning {
            if Date().timeIntervalSince(start) > timeout { verdict = .timedOut; ProcessKiller.terminate(process); break }
            if let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path))?[.size] as? Int, size > maxOutputBytes {
                verdict = .tooLarge; ProcessKiller.terminate(process); break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        process.waitUntilExit()  // SIGTERM first, ProcessKiller escalates to SIGKILL after 2 s
        
        if let verdict = verdict { return .failure(verdict) }
        guard process.terminationStatus == 0 else { return .failure(.exit(process.terminationStatus)) }
        guard let reader = try? FileHandle(forReadingFrom: tmp) else { return .failure(.launch) }
        defer { try? reader.close() }
        let data = reader.readData(ofLength: maxOutputBytes + 1)
        return data.count > maxOutputBytes ? .failure(.tooLarge) : .success(data)
    }
}
