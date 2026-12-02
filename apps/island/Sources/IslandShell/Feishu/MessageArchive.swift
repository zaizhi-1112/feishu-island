import Foundation

struct MessageRetention: Codable, Equatable {
    var days = 7
    var cleanupMinute = 3 * 60
    static let choices = [0, 1, 3, 7, 14, 30]
    var valid: Bool { Self.choices.contains(days) && (0..<1440).contains(cleanupMinute) }
    func cleanupSlot(now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let candidate = calendar.date(byAdding: .minute, value: cleanupMinute, to: today)!
        return candidate <= now ? candidate : calendar.date(byAdding: .day, value: -1, to: candidate)!
    }
}

struct MessageArchiveSnapshot: Codable {
    var schema = 1
    var generation: UUID?
    var accountKey: String
    var startedAt: Date
    var messages: [FeishuMessage] = []
    var pending: Set<String> = []
    var checkpoints: [String: Date] = [:]
    var lastCleanup = Date.distantPast
    mutating func prune(days: Int, now: Date) {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        messages.removeAll { $0.created < cutoff }
        pending.formIntersection(Set(messages.map(\.id)))
        checkpoints = checkpoints.mapValues { max($0, cutoff) }
        startedAt = max(startedAt, cutoff)
        lastCleanup = now
    }
}

/// User-requested local history. No API, credentials or diagnostic body logging.
/// The filename is an account hash; all files remain inside a private app directory.
final class MessageArchive {
    let key: String
    let file: URL
    let checkpointFile: URL
    // Cleanup may run on a different worker while the current account is saving.
    // Keep an entire read/prune/replace operation together inside this process.
    private static let diskLock = NSRecursiveLock()
    private var generation: UUID?
    private var baseFileNumber: UInt64?
    private struct Progress: Codable {
        let accountKey: String
        let generation: UUID
        let checkpoints: [String: Date]
    }
    init(root: URL, key: String) {
        precondition(key.count == 64 && key.allSatisfy { $0.isHexDigit })
        self.key = key
        file = root.appendingPathComponent(key + ".json")
        checkpointFile = root.appendingPathComponent(key + ".progress")
    }
    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FeishuIsland/MessageHistory", isDirectory: true)
    }
    func load(days: Int, now: Date) throws -> MessageArchiveSnapshot {
        Self.diskLock.lock(); defer { Self.diskLock.unlock() }
        generation = nil
        baseFileNumber = nil
        guard days > 0, FileManager.default.fileExists(atPath: file.path) else {
            return MessageArchiveSnapshot(accountKey: key, startedAt: now.addingTimeInterval(days > 0 ? -86400 : 0))
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.size] as? NSNumber)?.intValue ?? Int.max <= 100_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        var snapshot = try JSONDecoder().decode(MessageArchiveSnapshot.self, from: Data(contentsOf: file))
        guard snapshot.schema == 1, snapshot.accountKey == key else { throw CocoaError(.fileReadCorruptFile) }
        generation = snapshot.generation
        baseFileNumber = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value
        // A missing or damaged sidecar replays from the complete, durable snapshot.
        if let generation, let progress = try? loadProgress(), progress.accountKey == key, progress.generation == generation {
            snapshot.checkpoints = progress.checkpoints
        }
        snapshot.prune(days: days, now: now)
        return snapshot
    }
    private func loadProgress() throws -> Progress {
        let attributes = try FileManager.default.attributesOfItem(atPath: checkpointFile.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.size] as? NSNumber)?.intValue ?? Int.max <= 100_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(Progress.self, from: Data(contentsOf: checkpointFile))
    }
    static func expireAll(root: URL, days: Int, now: Date, excluding activeKey: String? = nil) throws {
        diskLock.lock(); defer { diskLock.unlock() }
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return }
        guard try fm.attributesOfItem(atPath: root.path)[.type] as? FileAttributeType == .typeDirectory else { throw CocoaError(.fileReadCorruptFile) }
        for file in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
            let key = file.deletingPathExtension().lastPathComponent
            guard key != activeKey, key.count == 64, key.allSatisfy({ $0.isHexDigit }) else { continue }
            let archive = MessageArchive(root: root, key: key)
            let snapshot = try archive.load(days: days, now: now)
            try archive.save(snapshot)
        }
    }
    func save(_ snapshot: MessageArchiveSnapshot) throws {
        Self.diskLock.lock(); defer { Self.diskLock.unlock() }
        guard snapshot.accountKey == key else { throw CocoaError(.fileWriteInvalidFileName) }
        var complete = snapshot
        let next = UUID()
        complete.generation = next
        try write(complete, to: file)
        generation = next
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        baseFileNumber = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        // Retention off also clears previously persisted conversation progress.
        if complete.checkpoints.isEmpty && FileManager.default.fileExists(atPath: checkpointFile.path) {
            try saveCheckpoints([:])
        }
    }
    func saveCheckpoints(_ checkpoints: [String: Date]) throws {
        Self.diskLock.lock(); defer { Self.diskLock.unlock() }
        let base = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let generation, let baseFileNumber, base[.type] as? FileAttributeType == .typeRegular,
              (base[.systemFileNumber] as? NSNumber)?.uint64Value == baseFileNumber else { throw CocoaError(.fileWriteUnknown) }
        try write(Progress(accountKey: key, generation: generation, checkpoints: checkpoints), to: checkpointFile)
    }
    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        let fm = FileManager.default, parent = url.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try fm.attributesOfItem(atPath: parent.path)[.type] as? FileAttributeType == .typeDirectory else { throw CocoaError(.fileWriteInvalidFileName) }
        if let attributes = try? fm.attributesOfItem(atPath: url.path), attributes[.type] as? FileAttributeType != .typeRegular {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
        let data = try JSONEncoder().encode(value)
        guard data.count <= 100_000_000 else { throw CocoaError(.fileWriteOutOfSpace) }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
