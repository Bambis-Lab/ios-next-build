import Foundation
import CryptoKit

struct LocalCommit: Codable, Equatable {
    var schema = 2
    var revision: UInt64 = 0
    var snapshot = TrackerSnapshot()
    var pendingBackupRevision: UInt64?
    func changed(expected: UInt64, mutate: (inout TrackerSnapshot) throws -> Void) throws -> Self {
        guard expected == revision, revision < UInt64.max else { throw TrackerError.conflict }
        var next = self
        try mutate(&next.snapshot)
        next.snapshot = try next.snapshot.validated()
        next.revision += 1
        next.pendingBackupRevision = next.revision
        return next
    }
    func acknowledging(_ revision: UInt64) -> Self {
        var next = self
        if next.pendingBackupRevision == revision { next.pendingBackupRevision = nil }
        return next
    }
}
struct LocalStorage {
    let file: URL
    var read: (URL) throws -> Data = { url in
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= 30_000_000 else { throw TrackerError.oversized }
        return try Data(contentsOf: url)
    }
    var write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: [.atomic, .completeFileProtection]) }
    private struct Container: Codable { let format: String; let payload: Data; let digest: String }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    func load() throws -> LocalCommit {
        let data = try read(file)
        guard data.count <= 30_000_000 else { throw TrackerError.oversized }
        if let container = try? JSONDecoder().decode(Container.self, from: data), container.format == "fitness-local-v2" {
            guard container.format == "fitness-local-v2", Self.digest(container.payload) == container.digest else { throw TrackerError.integrity }
            let state = try JSONDecoder().decode(LocalCommit.self, from: container.payload)
            guard state.schema == 2, state.pendingBackupRevision == nil || state.pendingBackupRevision == state.revision else { throw TrackerError.invalid }
            _ = try state.snapshot.validated()
            return state
        }
        return LocalCommit(snapshot: try SnapshotEnvelope.decode(data))
    }
    func save(_ state: LocalCommit) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        _ = try SnapshotEnvelope.encode(state.snapshot)
        let payload = try encoder.encode(state)
        let data = try encoder.encode(Container(format: "fitness-local-v2", payload: payload, digest: Self.digest(payload)))
        guard data.count <= 30_000_000 else { throw TrackerError.oversized }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(data, file)
    }
    func preserveOriginal() throws {
        let destination = file.deletingLastPathComponent().appendingPathComponent("recovery-" + UUID().uuidString + ".json")
        try FileManager.default.copyItem(at: file, to: destination)
    }
}
