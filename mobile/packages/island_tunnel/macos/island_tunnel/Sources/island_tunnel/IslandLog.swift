import Foundation
import os
import Security

enum IslandLog {
    enum Category: String {
        case tunnel
        case follow
        case watchdog
    }

    static let subsystem = "org.purplenoodlesoop.island"
    static let limit: off_t = 1_000_000
    static let queue = DispatchQueue(label: "org.purplenoodlesoop.island.log", qos: .utility)
    static let loggers: [Category: Logger] = [
        .tunnel: Logger(subsystem: subsystem, category: Category.tunnel.rawValue),
        .follow: Logger(subsystem: subsystem, category: Category.follow.rawValue),
        .watchdog: Logger(subsystem: subsystem, category: Category.watchdog.rawValue),
    ]
    static let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        return formatter
    }()
    static let folder: URL? = {
        if let task = SecTaskCreateFromSelf(nil),
           let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String],
           let group = groups.first,
           let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return shared
        }
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let own = support.appendingPathComponent("org.purplenoodlesoop.island", isDirectory: true)
        try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return own
    }()

    static func record(_ category: Category, _ message: String, error: Bool = false, from origin: String = "app") {
        let logger = loggers[category] ?? Logger(subsystem: subsystem, category: category.rawValue)
        if error {
            logger.error("\(message, privacy: .public)")
        } else {
            logger.notice("\(message, privacy: .public)")
        }
        let line = "\(stamp.string(from: Date())) \(origin) \(category.rawValue)\(error ? " error" : ""): \(message)\n"
        queue.async { append(line) }
    }

    static func read() -> String {
        guard let folder else {
            return ""
        }
        return queue.sync {
            let path = folder.appendingPathComponent("island.log").path
            let lock = open(folder.appendingPathComponent("island.log.lock").path, O_CREAT | O_RDWR, 0o600)
            if lock >= 0 {
                flock(lock, LOCK_EX)
            }
            defer {
                if lock >= 0 {
                    flock(lock, LOCK_UN)
                    close(lock)
                }
            }
            return [path + ".1", path]
                .compactMap { FileManager.default.contents(atPath: $0) }
                .map { String(decoding: $0, as: UTF8.self) }
                .joined()
        }
    }

    /// The end of a log, from the first line that is not older than `since` on. It reads backwards and
    /// so only that end: reading the date of every line of a full log takes more than a second, and
    /// the log is shipped after each burst of lines.
    static func tail(_ text: String, since: Date?) -> String {
        guard let since else {
            return text
        }
        let bytes = text.utf8
        var start = bytes.endIndex
        var end = bytes.endIndex
        while end > bytes.startIndex {
            let before = bytes.index(before: end)
            let first = bytes[..<before].lastIndex(of: 10).map { bytes.index(after: $0) } ?? bytes.startIndex
            if let space = bytes[first..<end].firstIndex(of: 32), let at = stamp.date(from: String(text[first..<space])) {
                guard at >= since else {
                    break
                }
                start = first
            }
            end = first
        }
        return String(text[start...])
    }

    static func merged(_ own: String, _ tunnel: String) -> String {
        guard !tunnel.isEmpty else {
            return own
        }
        let left = entries(own)
        let right = entries(tunnel)
        var result: [Substring] = []
        result.reserveCapacity(left.count + right.count)
        var i = 0
        var j = 0
        while i < left.count || j < right.count {
            if j >= right.count || (i < left.count && left[i].stamp <= right[j].stamp) {
                result.append(left[i].text)
                i += 1
            } else {
                result.append(right[j].text)
                j += 1
            }
        }
        return result.joined(separator: "\n") + "\n"
    }

    private static func entries(_ text: String) -> [(stamp: Date, text: Substring)] {
        var last = Date.distantPast
        return text.split(separator: "\n").map { line in
            if let space = line.firstIndex(of: " "), let at = stamp.date(from: String(line[..<space])) {
                last = at
            }
            return (last, line)
        }
    }

    private static func append(_ line: String) {
        guard let folder else {
            return
        }
        let path = folder.appendingPathComponent("island.log").path
        let lock = open(folder.appendingPathComponent("island.log.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else {
            return
        }
        defer { close(lock) }
        flock(lock, LOCK_EX)
        defer { flock(lock, LOCK_UN) }
        var info = stat()
        if stat(path, &info) == 0, info.st_size >= limit {
            rename(path, path + ".1")
        }
        let file = open(path, O_CREAT | O_WRONLY | O_APPEND, 0o600)
        guard file >= 0 else {
            return
        }
        defer { close(file) }
        let bytes = Array(line.utf8)
        _ = bytes.withUnsafeBufferPointer { write(file, $0.baseAddress, $0.count) }
    }
}
