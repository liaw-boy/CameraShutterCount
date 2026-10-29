import Foundation

/// Finds the user-installed exiftool. The app is launched by Finder with a minimal PATH,
/// so well-known install locations are checked explicitly.
public enum ExifToolLocator {
    public static let knownPaths = [
        "/opt/homebrew/bin/exiftool",
        "/usr/local/bin/exiftool",
        "/usr/bin/exiftool"
    ]
    
    public static let installCommand = "brew install exiftool"
    /// Older releases have known code-execution flaws (e.g. CVE-2021-22204, CVE-2022-23935).
    public static let minimumVersion = (major: 12, minor: 38)
    public static let downloadPage = "https://exiftool.org"
    
    /// Returns the first usable exiftool: the user-chosen path first, then the known locations.
    public static func locate(customPath: String? = nil, knownPaths: [String] = ExifToolLocator.knownPaths) -> URL? {
        let candidates = ([customPath].compactMap { $0 }) + knownPaths
        for path in candidates where isUsable(path) {
            return URL(fileURLWithPath: path).resolvingSymlinksInPath()   // run what was checked
        }
        return nil
    }
    
    /// Must be an executable regular file literally named "exiftool", whose resolved target is not
    /// writable by group/other and does not sit in a world-writable (non-sticky) directory.
    public static func isUsable(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        guard url.lastPathComponent == "exiftool" else { return false }
        let resolved = url.resolvingSymlinksInPath()
        guard resolved.lastPathComponent == "exiftool" else { return false }   // a link must not lead to another program
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir), !isDir.boolValue else { return false }
        guard FileManager.default.isExecutableFile(atPath: resolved.path) else { return false }
        guard let mode = posixMode(resolved.path), mode & 0o022 == 0 else { return false }
        if let dirMode = posixMode(resolved.deletingLastPathComponent().path), dirMode & 0o002 != 0, dirMode & 0o1000 == 0 {
            return false
        }
        return true
    }
    
    /// Runs `exiftool -ver` and checks the output looks like a version number (e.g. "12.76").
    public static func verifyVersion(at url: URL, timeout: TimeInterval = 5) -> Bool {
        guard isUsable(url.path) else { return false }
        let resolved = url.resolvingSymlinksInPath()
        guard case .success(let data) = ProcessRunner.run(resolved, arguments: ["-ver"], timeout: timeout, maxOutputBytes: 64) else { return false }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return isAcceptableVersion(text)
    }
    
    /// "12.76" or "12.76.1" with at least the minimum version.
    public static func isAcceptableVersion(_ text: String) -> Bool {
        guard text.range(of: #"^[0-9]+\.[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil else { return false }
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 2 else { return false }
        return (parts[0], parts[1]) >= (minimumVersion.major, minimumVersion.minor)
    }
    
    private static func posixMode(_ path: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int
    }
}

/// SIGTERM first, SIGKILL if the child ignores it.
enum ProcessKiller {
    static func terminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }
}
