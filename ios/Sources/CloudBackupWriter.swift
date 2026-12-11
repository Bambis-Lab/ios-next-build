import Foundation

actor CloudBackupWriter {
    func write(snapshot: TrackerSnapshot, bookmark: Data) throws {
        try Task.checkCancellation()
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, folder.startAccessingSecurityScopedResource() else { throw TrackerError.unavailable }
        defer { folder.stopAccessingSecurityScopedResource() }
        let data = try SnapshotEnvelope.encode(snapshot)
        guard data.count <= 20_000_000 else { throw TrackerError.oversized }
        let target = folder.appendingPathComponent("FitnessTracker-" + LocalStorage.digest(data) + ".json")
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<Void, Error> = .failure(TrackerError.unavailable)
        coordinator.coordinate(writingItemAt: target, options: [], error: &coordinationError) { url in
            result = Result {
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: url.path) {
                    let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                    guard info.isRegularFile == true, info.isSymbolicLink != true, info.fileSize == data.count,
                          try Data(contentsOf: url) == data else { throw TrackerError.conflict }
                } else {
                    // A dangling symbolic link must not be followed.
                    if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil { throw TrackerError.conflict }
                    try data.write(to: url, options: [.atomic])
                }
                guard try Data(contentsOf: url) == data else { throw TrackerError.integrity }
            }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }
}
