import Foundation

public enum DebugLog {
    private static let path: String = {
        #if os(macOS)
        // ~/Library/Logs, not /tmp: /tmp is shared by every user on the Mac. The file is
        // created owner-only (see write).
        let directory = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/ClaudeUsageMonitor", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        return directory.appendingPathComponent("debug.log").path
        #else
        let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.identifier)
        let directory = containerURL ?? FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first!
        return directory.appendingPathComponent("claude_usage_monitor_debug.log").path
        #endif
    }()

    public static func write(_ message: String) {
        let line = "\(Date()): \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: path) {
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            }
        } else {
            FileManager.default.createFile(
                atPath: path, contents: data, attributes: [.posixPermissions: 0o600])
        }
    }
}
