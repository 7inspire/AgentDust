import Foundation

public struct Root: Codable, Hashable, Sendable {
    public let path: String
    public let source: String
    public init(_ path: String, _ source: String) {
        self.path = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        self.source = source
    }

    public static let custom = "自选项目"
    public static func defaults(home: String = NSHomeDirectory()) -> [Root] {
        let groups: [(String,[String])] = [
            ("Codex", [".codex", "Library/Application Support/Codex", "Library/Caches/Codex", "Library/Logs/com.openai.codex"]),
            ("Claude Code", [".claude", ".local/share/claude", ".cache/claude", "Library/Caches/claude-cli-nodejs"]),
            ("Cursor", [".cursor", "Library/Application Support/Cursor", "Library/Caches/Cursor"]),
            ("Antigravity", [".gemini/antigravity", ".gemini/antigravity-ide", ".gemini/antigravity-backup",
                             ".gemini/antigravity-browser-profile", "Library/Application Support/Antigravity"]),
            ("Gemini CLI", [".gemini/tmp", ".gemini/history", ".gemini/sandbox"]),
            ("OpenCode", [".opencode", ".local/share/opencode", ".cache/opencode", ".config/opencode"]),
            ("T3 Code", [".t3", ".t3code", "Library/Application Support/T3 Code"])
        ]
        return groups.flatMap { name, paths in paths.map { Root(home + "/" + $0, name) } }
    }
}

public struct Entry: Codable, Identifiable, Sendable {
    public let path: String
    public let source: String
    public let bytes: Int64
    public let files: Int
    public let directory: Bool
    public let workspace: Bool
    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    public var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

public struct Snapshot: Codable, Sendable {
    public let date: Date
    public let roots: [Root]
    public let entries: [Entry]
    public let warnings: [String]
    public let skipped: Int
    public var total: Int64 { entries.reduce(0) { $0 + $1.bytes } }
    public var complete: Bool { warnings.isEmpty }
    public init(date: Date, roots: [Root], entries: [Entry], warnings: [String], skipped: Int) {
        self.date = date
        self.roots = roots
        self.entries = entries
        self.warnings = warnings
        self.skipped = skipped
    }
}

public struct Change: Identifiable {
    public let entry: Entry
    public let delta: Int64?
    public let removed: Bool
    public var id: String { entry.path }
    public var bytes: Int64 { removed ? 0 : entry.bytes }
    public static func rows(_ latest: Snapshot, _ baseline: Snapshot?) -> [Change] {
        guard let baseline, latest.roots == baseline.roots, latest.complete, baseline.complete else {
            return latest.entries.map { Change(entry: $0, delta: nil, removed: false) }
        }
        var old = Dictionary(uniqueKeysWithValues: baseline.entries.map { ($0.id, $0) })
        var rows = latest.entries.map {
            Change(entry: $0, delta: $0.bytes - (old.removeValue(forKey: $0.id)?.bytes ?? 0), removed: false)
        }
        rows += old.values.map { Change(entry: $0, delta: -$0.bytes, removed: true) }
        return rows
    }
}

public struct History: Codable {
    public private(set) var samples: [Snapshot] = []
    public init() {}
    public var latest: Snapshot? { samples.last }
    public func baseline(day: Bool) -> Snapshot? {
        guard let last = latest, last.complete else { return nil }
        let valid = samples.dropLast().filter { $0.complete && $0.roots == last.roots }
        guard day else { return valid.last }
        let target = last.date.addingTimeInterval(-86400)
        return valid.min { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }
    }
    public mutating func record(_ sample: Snapshot) {
        if sample.roots != latest?.roots { samples.removeAll() }
        // Keep a roughly hourly series plus the two latest scans.
        if samples.count >= 3, samples[samples.count-2].date.timeIntervalSince(samples[samples.count-3].date) < 3600 {
            samples.remove(at: samples.count-2)
        }
        samples.append(sample)
        samples = Array(samples.filter { sample.date.timeIntervalSince($0.date) <= 7 * 86400 }.suffix(175))
    }
}
