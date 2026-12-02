import Foundation

let fm = FileManager.default
let key = String(repeating: "a", count: 64)
let otherKey = String(repeating: "b", count: 64)
let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
let chatCount = 105
let isolated = fm.temporaryDirectory.appendingPathComponent("island-archive-check-" + UUID().uuidString, isDirectory: true)

struct CheckFailure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func check(_ condition: @autoclosure () throws -> Bool, _ description: String) throws {
    guard try condition() else { throw CheckFailure(description) }
}

func chat(_ index: Int) -> String { String(format: "oc_synthetic_%032d", index % chatCount) }

func fixture(count: Int, account: String = key) throws -> LegacyMessageArchiveSnapshot {
    let rows: [FeishuMessage] = try (0..<count).map { index in
        let phrase = "合成记录，仅用于比较本地保存操作。"
        let text = String(repeating: phrase, count: index % 10 == 0 ? 8 : 1 + index % 3)
        let body = try JSONEncoder().encode(["text": text + " #\(index)"])
        var row = FeishuMessage(raw: [
            "message_id": "om_synthetic_\(index)", "msg_type": "text",
            "create_time": String(Int(now.timeIntervalSince1970) - index),
            "sender": ["id": "ou_synthetic_\(index % 41)", "sender_name": "合成成员\(index % 41)"],
            "mentions": index % 13 == 0 ? [["id": "ou_synthetic_me"]] : [],
            "body": ["content": String(decoding: body, as: UTF8.self)]
        ], chatID: chat(index), chatName: "合成会话\(index % chatCount)", chatKind: index % 2 == 0 ? "group" : "p2p", ownID: "ou_synthetic_me")
        row.viewed = index % 3 == 0
        row.reminded = index % 17 == 0
        row.remindAt = index % 23 == 0 ? now.addingTimeInterval(3600) : nil
        row.imageKeys = index % 7 == 0 ? ["img_fixture_\(index)"] : []
        return row
    }
    let progress = Dictionary(uniqueKeysWithValues: (0..<chatCount).map { (chat($0), now.addingTimeInterval(-Double($0 + 1))) })
    return LegacyMessageArchiveSnapshot(accountKey: account, startedAt: now.addingTimeInterval(-86400), messages: rows,
        pending: Set(rows.suffix(5).map(\.id)), checkpoints: progress, lastCleanup: now)
}

func fileMode(_ file: URL) throws -> Int? {
    (try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue
}

func regressions() throws {
    let root = isolated.appendingPathComponent("recovery")
    let original = try fixture(count: 17)
    let legacy = LegacyMessageArchive(root: root, key: key)
    try legacy.save(original)
    let archive = MessageArchive(root: root, key: key)
    func restart() throws -> MessageArchiveSnapshot { try MessageArchive(root: root, key: key).load(days: 7, now: now) }
    var snap = try archive.load(days: 7, now: now)
    try check(snap.messages == original.messages && snap.pending == original.pending && snap.checkpoints == original.checkpoints, "legacy v1 failed to open")
    try archive.save(snap)
    let base = try Data(contentsOf: archive.file)
    var advanced = snap.checkpoints
    advanced[chat(1)] = now.addingTimeInterval(90)
    try archive.saveCheckpoints(advanced)
    let side = try Data(contentsOf: archive.checkpointFile)
    try check(try Data(contentsOf: archive.file) == base, "checkpoint-only save rewrote the body")
    try check(try fileMode(archive.file) == 0o600 && fileMode(archive.checkpointFile) == 0o600 && fileMode(root) == 0o700, "archive permissions")
    let recovered = try restart()
    try check(recovered.messages == original.messages && recovered.pending == original.pending && recovered.checkpoints == advanced, "restart lost message fields, pending delivery or progress")
    let fields = try JSONSerialization.jsonObject(with: side) as? [String: Any]
    try check(fields != nil && fields?["messages"] == nil && fields?["pending"] == nil && !String(decoding: side, as: UTF8.self).contains("合成记录"), "checkpoint file contains history")

    // Crash states on either side of the atomic full save, including a stale sidecar
    // that is newer in clock time than the new, deliberately rewound base.
    snap.pending.removeAll()
    snap.messages[0].viewed.toggle()
    try archive.save(snap)
    try side.write(to: archive.checkpointFile, options: .atomic)
    let swapped = try restart()
    try check(swapped.checkpoints == snap.checkpoints && swapped.pending.isEmpty && swapped.messages == snap.messages, "old generation overrode newer body")
    try Data([0xff]).write(to: archive.checkpointFile, options: .atomic)
    try check(try restart().checkpoints == snap.checkpoints, "truncated sidecar prevents safe replay")
    try fm.moveItem(at: archive.checkpointFile, to: root.appendingPathComponent("damaged-kept-for-test"))
    try check(try restart().checkpoints == snap.checkpoints, "missing sidecar lost base progress")

    let other = MessageArchive(root: root, key: otherKey)
    try side.write(to: other.checkpointFile, options: .atomic)
    try check(try other.load(days: 7, now: now).messages.isEmpty && other.load(days: 7, now: now).checkpoints.isEmpty, "orphan imported history from another account")
    let otherLegacy = LegacyMessageArchive(root: root, key: otherKey)
    try otherLegacy.save(fixture(count: 1, account: otherKey))
    let own = try other.load(days: 7, now: now)
    try other.save(own)
    try other.saveCheckpoints([chat(4): now])
    // Even with a matching generation, account mismatch must invalidate progress.
    let validOther = try Data(contentsOf: other.checkpointFile)
    var mismatched = try JSONSerialization.jsonObject(with: validOther) as! [String: Any]
    mismatched["accountKey"] = key
    try JSONSerialization.data(withJSONObject: mismatched).write(to: other.checkpointFile, options: .atomic)
    try check(try other.load(days: 7, now: now).checkpoints == own.checkpoints, "mismatched sidecar account overrode base")
    // A concurrent cleanup can publish another complete base. Its old writer must fail
    // before it can replace that base's still-valid progress file.
    let stale = MessageArchive(root: root, key: key)
    _ = try stale.load(days: 7, now: now)
    try archive.save(snap)
    try archive.saveCheckpoints(advanced)
    let currentSide = try Data(contentsOf: archive.checkpointFile)
    do {
        try stale.saveCheckpoints([chat(8): now])
        throw CheckFailure("writer accepted a replaced base")
    } catch is CocoaError {}
    try check(try Data(contentsOf: archive.checkpointFile) == currentSide, "stale writer changed current progress")

    // A blocked destination must leave the full base readable and allow a safe retry.
    let heldSide = root.appendingPathComponent("preserved-progress")
    try fm.moveItem(at: archive.checkpointFile, to: heldSide)
    try fm.createDirectory(at: archive.checkpointFile, withIntermediateDirectories: false)
    do {
        try archive.saveCheckpoints(advanced)
        throw CheckFailure("checkpoint write reported success on a directory")
    } catch is CocoaError {}
    try check(try restart().messages == snap.messages, "failed progress write lost durable history")
    try fm.moveItem(at: archive.checkpointFile, to: root.appendingPathComponent("blocked-test-directory"))
    try archive.saveCheckpoints(advanced)
    try check(try restart().checkpoints == advanced, "progress retry after a failed write did not recover")
    let dayZero = try archive.load(days: 0, now: now)
    try check(dayZero.messages.isEmpty && dayZero.pending.isEmpty && dayZero.checkpoints.isEmpty, "session-only restored old data")
    try MessageArchive.expireAll(root: root, days: 0, now: now)
    let disabled = try restart()
    try check(disabled.messages.isEmpty && disabled.pending.isEmpty && disabled.checkpoints.isEmpty, "retention off leaves recoverable old data after re-enabling")
    try check(try other.load(days: 7, now: now).messages.isEmpty, "retention off failed to expire the second account")
    print("PASS legacy migration, full fields, pending, progress restart, permissions, crash states, account isolation, retention off")
}

func size(_ url: URL) throws -> Int {
    try url.resourceValues(forKeys: [.fileSizeKey]).fileSize!
}

func timed(_ action: () throws -> Void) rethrows -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    try action()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}

func percentile(_ samples: [Double], _ fraction: Double) -> Double {
    samples.sorted()[Int(ceil(fraction * Double(samples.count))) - 1]
}

func benchmark(count: Int) throws {
    var old = try fixture(count: count)
    let baseline = LegacyMessageArchive(root: isolated.appendingPathComponent("old-\(count)"), key: key)
    let current = MessageArchive(root: isolated.appendingPathComponent("new-\(count)"), key: key)
    try baseline.save(old)
    let converted = try JSONDecoder().decode(MessageArchiveSnapshot.self, from: Data(contentsOf: baseline.file))
    try current.save(converted)
    let contentBefore = try Data(contentsOf: current.file)
    var before = [Double](), after = [Double]()
    var oldBytes = 0, newBytes = 0
    for iteration in 0..<26 {
        old.checkpoints[chat(iteration)] = now.addingTimeInterval(Double(iteration + 1))
        var full = 0.0, progress = 0.0
        func oldPath() throws { full = try timed { try baseline.save(old) } }
        func newPath() throws { progress = try timed { try current.saveCheckpoints(old.checkpoints) } }
        if iteration.isMultiple(of: 2) {
            try oldPath(); try newPath()
        } else {
            try newPath(); try oldPath()
        }
        if iteration >= 2 {
            before.append(full); after.append(progress)
            oldBytes += try size(baseline.file); newBytes += try size(current.checkpointFile)
        }
    }
    let restored = try MessageArchive(root: current.file.deletingLastPathComponent(), key: key).load(days: 7, now: now)
    try check(restored.messages == old.messages && restored.checkpoints == old.checkpoints && restored.pending == old.pending, "benchmark state mismatch")
    try check(try Data(contentsOf: current.file) == contentBefore, "benchmark checkpoint save altered history file")
    let p50old = percentile(before, 0.5), p50new = percentile(after, 0.5)
    print(String(format: "messages=%d chats=%d samples=%d baseline_p50_ms=%.3f split_p50_ms=%.3f speedup=%.2f baseline_p95_ms=%.3f split_p95_ms=%.3f baseline_mean_bytes=%d split_mean_bytes=%d",
        count, chatCount, before.count, p50old, p50new, p50old / p50new, percentile(before, 0.95), percentile(after, 0.95), oldBytes / before.count, newBytes / after.count))
}

do {
    try regressions()
    if CommandLine.arguments.contains("--benchmark") {
        for count in [100, 1_000, 10_000] { try benchmark(count: count) }
    }
    // Preserve artifacts if Finder is unavailable (for example on a CI machine).
    let trash = Process()
    trash.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    trash.arguments = ["-e", "on run argv", "-e", "set fixture to (POSIX file (item 1 of argv)) as alias",
        "-e", "tell application \"Finder\" to delete fixture", "-e", "end run", isolated.resolvingSymlinksInPath().path]
    trash.standardOutput = FileHandle.nullDevice
    do { try trash.run(); trash.waitUntilExit() } catch {}
    if fm.fileExists(atPath: isolated.path) { print("Synthetic files retained at \(isolated.path)") }
} catch {
    fputs("FAIL: \(error.localizedDescription)\nSynthetic files retained at \(isolated.path)\n", stderr)
    exit(1)
}
