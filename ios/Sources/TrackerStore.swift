import Foundation
import Combine

@MainActor
final class TrackerStore: ObservableObject {
    @Published private(set) var state = LocalCommit()
    var snapshot: TrackerSnapshot { state.snapshot }
    var revision: UInt64 { state.revision }
    @Published var message = ""
    @Published private(set) var ready = false
    @Published private(set) var cloudFolderConfigured = false
    private let storage: LocalStorage
    private let defaults: UserDefaults
    private let bookmarkKey = "fitness.tracker.backup-folder.v1"
    private let writer = CloudBackupWriter()
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var foreground = true
    init(file: URL? = nil, defaults: UserDefaults = .standard, storage: LocalStorage? = nil) {
        self.defaults = defaults
        self.storage = storage ?? LocalStorage(file: file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("fitness-tracker-v1.json"))
        cloudFolderConfigured = defaults.data(forKey: bookmarkKey) != nil
        do {
            if FileManager.default.fileExists(atPath: self.storage.file.path) { state = try self.storage.load() }
            ready = true
            if state.pendingBackupRevision != nil && cloudFolderConfigured { message = "Lokal gespeichert. Sicherung ausstehend." }
        } catch { message = "Lokale Daten nicht lesbar – Wiederherstellung erforderlich." }
    }
    @discardableResult func update(expected: UInt64? = nil, _ body: (inout TrackerSnapshot) throws -> Void) -> Bool {
        guard ready else { return false }
        do {
            let next = try state.changed(expected: expected ?? revision, mutate: body)
            try storage.save(next)
            state = next
            message = cloudFolderConfigured ? "Lokal gespeichert. Sicherung ausstehend." : "Lokal gespeichert."
            backupNow()
            return true
        } catch { message = error.localizedDescription; return false }
    }
    func chooseFolder(_ url: URL) throws {
        guard url.startAccessingSecurityScopedResource() else { throw TrackerError.unavailable }
        defer { url.stopAccessingSecurityScopedResource() }
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        cancelBackup()
        defaults.set(bookmark, forKey: bookmarkKey)
        cloudFolderConfigured = true
        backupNow(force: true)
    }
    private func cancelBackup() {
        generation = UUID(); task?.cancel(); task = nil
    }
    func disconnectFolder() {
        cancelBackup()
        defaults.removeObject(forKey: bookmarkKey); cloudFolderConfigured = false
        message = "Ordner getrennt. Bestehende Sicherungen bleiben erhalten."
    }
    func setForeground(_ active: Bool) {
        foreground = active
        if active { backupNow() } else { cancelBackup() }
    }
    func backupNow(force: Bool = false) {
        guard ready, foreground, let bookmark = defaults.data(forKey: bookmarkKey) else { return }
        if force {
            cancelBackup()
            do {
                var pending = state; pending.pendingBackupRevision = revision
                try storage.save(pending); state = pending
            } catch { message = error.localizedDescription; return }
        }
        guard task == nil, state.pendingBackupRevision != nil else { return }
        let ticket = generation
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == ticket { self.task = nil } }
            var backoff: UInt64 = 1
            while !Task.isCancelled, self.foreground, self.generation == ticket,
                  let pending = self.state.pendingBackupRevision {
                let snapshot = self.snapshot
                do {
                    try await self.writer.write(snapshot: snapshot, bookmark: bookmark)
                    guard self.generation == ticket, !Task.isCancelled else { return }
                    let next = self.state.acknowledging(pending)
                    try self.storage.save(next); self.state = next
                    self.message = next.pendingBackupRevision == nil ? "Sicherung im Ordner geprüft. Cloud-Upload wird von iOS verwaltet." : "Neuere Sicherung ausstehend."
                    backoff = 1
                } catch {
                    guard self.generation == ticket, !Task.isCancelled else { return }
                    self.message = "Lokal gespeichert. Sicherung ausstehend: Ordnerzugriff prüfen."
                    do { try await Task.sleep(nanoseconds: backoff * 1_000_000_000) } catch { return }
                    backoff = min(backoff * 2, 60)
                }
            }
        }
    }
    func prepareImport(_ data: Data) throws -> ImportPreview {
        try ImportPreview.make(data: data, state: state, recovering: !ready)
    }
    func applyImport(_ preview: ImportPreview) -> Bool {
        guard preview.baseRevision == revision else { message = TrackerError.conflict.localizedDescription; return false }
        if ready { return update(expected: preview.baseRevision) { $0 = preview.candidate } }
        do {
            try storage.preserveOriginal()
            let next = try state.changed(expected: revision) { $0 = preview.candidate }
            try storage.save(next); state = next; ready = true; message = "Wiederhergestellt. Originalkopie erhalten."
            backupNow(); return true
        } catch { message = error.localizedDescription; return false }
    }
}
