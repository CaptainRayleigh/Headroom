import Foundation

/// One local day of Claude Code usage.
struct LocalDayUsage: Codable, Hashable {
    var day: String
    var input: Int64 = 0
    var output: Int64 = 0
    var cache_read: Int64 = 0
    var cache_write: Int64 = 0
    var requests: Int64 = 0
}

/// Reads Claude Code's session logs (~/.claude/projects/**/*.jsonl) and adds
/// up the token usage of each reply, per local day. Nothing leaves the Mac
/// except the daily totals.
///
/// Files are read incrementally: only bytes added since the last scan are
/// parsed, so large logs cost nothing after the first pass.
actor ClaudeCodeLogs {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects", isDirectory: true)

    private struct FileState {
        var offset: UInt64 = 0
        var modified: Date = .distantPast
        var seen = Set<String>()
        var days: [String: LocalDayUsage] = [:]
    }

    private var files: [String: FileState] = [:]
    /// Replies already counted in any file. Resumed sessions copy earlier
    /// replies into a new log, so the same reply can appear in two files.
    private var claimed = Set<String>()

    var isAvailable: Bool { FileManager.default.fileExists(atPath: Self.root.path) }

    /// Totals per local day, newest first, for days on or after `since`.
    func scan(since: Date) -> [LocalDayUsage] {
        guard let walker = FileManager.default.enumerator(
            at: Self.root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return [] }

        var present = Set<String>()
        for case let url as URL in walker where url.pathExtension == "jsonl" {
            present.insert(url.path)
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let modified = values?.contentModificationDate ?? .distantPast
            let size = UInt64(values?.fileSize ?? 0)
            // Skip files untouched since before the window and never read.
            if files[url.path] == nil && modified < since { continue }
            var state = files[url.path] ?? FileState()
            if size < state.offset { // rewritten
                claimed.subtract(state.seen)
                state = FileState()
            }
            if size == state.offset && modified == state.modified { continue }
            read(url, into: &state)
            state.modified = modified
            files[url.path] = state
        }
        for (path, state) in files where !present.contains(path) { claimed.subtract(state.seen) }
        files = files.filter { present.contains($0.key) }

        let cutoff = Self.dayString(since)
        var merged: [String: LocalDayUsage] = [:]
        for state in files.values {
            for (day, u) in state.days where day >= cutoff {
                var m = merged[day] ?? LocalDayUsage(day: day)
                m.input += u.input
                m.output += u.output
                m.cache_read += u.cache_read
                m.cache_write += u.cache_write
                m.requests += u.requests
                merged[day] = m
            }
        }
        return merged.values.sorted { $0.day > $1.day }
    }

    private func read(_ url: URL, into state: inout FileState) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        try? handle.seek(toOffset: state.offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }
        // Only parse whole lines; a line still being written waits for next time.
        guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return }
        let complete = data[data.startIndex...lastNewline]
        state.offset += UInt64(complete.count)

        let marker = Data("\"usage\"".utf8)
        for line in complete.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
            guard let entry = try? JSONDecoder().decode(LogLine.self, from: Data(line)),
                  entry.type == "assistant", let message = entry.message, let u = message.usage,
                  let stamp = entry.timestamp, let date = Self.parse(stamp) else { continue }
            // Streaming writes the same reply more than once; count it once.
            let key = message.id.map { "\($0)|\(entry.requestId ?? "")" } ?? entry.uuid ?? stamp
            guard claimed.insert(key).inserted else { continue }
            state.seen.insert(key)
            let day = Self.dayString(date)
            var d = state.days[day] ?? LocalDayUsage(day: day)
            d.input += u.input_tokens ?? 0
            d.output += u.output_tokens ?? 0
            d.cache_read += u.cache_read_input_tokens ?? 0
            d.cache_write += u.cache_creation_input_tokens ?? 0
            d.requests += 1
            state.days[day] = d
        }
    }

    private struct LogLine: Decodable {
        struct Usage: Decodable {
            var input_tokens: Int64?
            var output_tokens: Int64?
            var cache_read_input_tokens: Int64?
            var cache_creation_input_tokens: Int64?
        }
        struct Message: Decodable {
            var id: String?
            var usage: Usage?
        }
        var type: String?
        var uuid: String?
        var requestId: String?
        var timestamp: String?
        var message: Message?
    }

    private static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// yyyy-MM-dd in the Mac's own time zone.
    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
