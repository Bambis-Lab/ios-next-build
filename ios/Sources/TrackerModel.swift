import Foundation
import Combine
import CryptoKit

struct Exercise: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var archived = false
}
enum SetKind: String, Codable, CaseIterable { case warmup, working }
struct TrainingSet: Codable, Identifiable, Equatable {
    var id = UUID()
    var exerciseID: UUID
    var weight: Double?
    var reps: Int
    var note: String
    var kind: SetKind? = nil // v1 decodes as working
    var effectiveKind: SetKind { kind ?? .working }
}
struct TrainingSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var timestamp = Date()
    var zone = TimeZone.current.identifier
    var sets: [TrainingSet] = []
    var planID: UUID? = nil
    var planName: String? = nil
    var planMinReps: Int? = nil
    var planMaxReps: Int? = nil
}
struct TrainingPlan: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var exerciseIDs: [UUID] = []
    var weekdays: [Int] = []
    var minReps = 4
    var maxReps = 8
}
struct JournalEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var timestamp = Date()
    var label: String
    var energy: Double?
    var protein: Double?
}
enum TrackerError: LocalizedError {
    case invalid, conflict, conflictEntity(String), unavailable, integrity, oversized
    var errorDescription: String? {
        switch self {
        case .invalid: return "Ungültige oder nicht unterstützte Daten."
        case .conflict: return "Abweichende Version desselben Eintrags. Es wurde nichts überschrieben."
        case .conflictEntity(let id): return "Konflikt bei Eintrag " + id + ". Es wurde nichts überschrieben."
        case .unavailable: return "Speicher nicht erreichbar. Lokale Daten bleiben erhalten."
        case .integrity: return "Prüfsumme der Sicherung stimmt nicht."
        case .oversized: return "Sicherungsdatei zu groß."
        }
    }
}
struct TrackerSnapshot: Codable, Equatable {
    var version = 2
    var tombstones: [UUID]? = nil
    var corrections: [UUID]? = nil
    var exercises: [Exercise] = []
    var sessions: [TrainingSession] = []
    var plans: [TrainingPlan] = []
    var journal: [JournalEntry] = []
    var dayStart = 4
    var zone = TimeZone.current.identifier
    func validated() throws -> Self {
        guard (1...2).contains(version), (0...23).contains(dayStart), TimeZone(identifier: zone) != nil else { throw TrackerError.invalid }
        let exerciseIDs = Set(exercises.map(\.id))
        let deleted = Set(tombstones ?? [])
        var liveIDs = exercises.map(\.id)
        liveIDs += sessions.map(\.id)
        liveIDs += sessions.flatMap { $0.sets.map(\.id) }
        liveIDs += plans.map(\.id)
        liveIDs += journal.map(\.id)
        guard Set(liveIDs).count == liveIDs.count, deleted.isDisjoint(with: liveIDs) else { throw TrackerError.invalid }
        guard exerciseIDs.count == exercises.count, Set(sessions.map(\.id)).count == sessions.count,
              Set(plans.map(\.id)).count == plans.count, Set(journal.map(\.id)).count == journal.count,
              exercises.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 120 }),
              Set(sessions.flatMap { $0.sets.map(\.id) }).count == sessions.flatMap(\.sets).count,
              sessions.allSatisfy({ session in
                  guard TimeZone(identifier: session.zone) != nil, session.timestamp.timeIntervalSinceReferenceDate.isFinite else { return false }
                  if session.planMinReps != nil || session.planMaxReps != nil {
                      guard let min = session.planMinReps, let max = session.planMaxReps, (1...999).contains(min), (min...999).contains(max) else { return false }
                  }
                  return session.sets.allSatisfy { set in exerciseIDs.contains(set.exerciseID) && (1...999).contains(set.reps) && Self.validNumber(set.weight) && set.note.count <= 500 }
              }),
              plans.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 120 && Set($0.exerciseIDs).count == $0.exerciseIDs.count && Set($0.weekdays).count == $0.weekdays.count && $0.exerciseIDs.allSatisfy(exerciseIDs.contains) && $0.weekdays.allSatisfy { (1...7).contains($0) } && (1...999).contains($0.minReps) && ($0.minReps...999).contains($0.maxReps) }),
              journal.allSatisfy({ !$0.label.isEmpty && $0.label.count <= 200 && Self.validNumber($0.energy) && Self.validNumber($0.protein) }) else { throw TrackerError.invalid }
        return self
    }
    static func validNumber(_ value: Double?) -> Bool {
        guard let value else { return true }
        return value.isFinite && value >= 0 && value <= 100_000
    }
    func merging(_ other: Self) throws -> Self {
        _ = try validated(); _ = try other.validated()
        var result = self
        let deleted = Set(tombstones ?? []).union(other.tombstones ?? [])
        result.tombstones = deleted.isEmpty ? nil : deleted.sorted { $0.uuidString < $1.uuidString }
        let edits = Array(Set((corrections ?? []) + (other.corrections ?? []))).sorted { $0.uuidString < $1.uuidString }
        result.corrections = edits.isEmpty ? nil : edits
        result.exercises = try mergeUnique(exercises, other.exercises)
        result.plans = try mergeUnique(plans.filter { !deleted.contains($0.id) }, other.plans.filter { !deleted.contains($0.id) })
        result.journal = try mergeUnique(journal.filter { !deleted.contains($0.id) }, other.journal.filter { !deleted.contains($0.id) })
        result.sessions = sessions.filter { !deleted.contains($0.id) }
        for item in other.sessions where !deleted.contains(item.id) {
            if let i = result.sessions.firstIndex(where: { $0.id == item.id }) {
                var a = result.sessions[i], b = item
                let left = a.sets, right = b.sets
                a.sets = []; b.sets = []
                guard a == b else { throw TrackerError.conflictEntity(item.id.uuidString) }
                result.sessions[i].sets = try mergeUnique(left.filter { !deleted.contains($0.id) }, right.filter { !deleted.contains($0.id) })
            } else { result.sessions.append(item) }
        }
        for i in result.sessions.indices { result.sessions[i].sets.removeAll { deleted.contains($0.id) } }
        result.version = 2
        // Keep this device's settings on merge; restore settings only when local data is empty.
        if exercises.isEmpty && sessions.isEmpty && plans.isEmpty && journal.isEmpty {
            result.zone = other.zone; result.dayStart = other.dayStart
        }
        return try result.validated()
    }
}
struct SnapshotEnvelope: Codable {
    let format: String
    let digest: String
    let payload: Data
    static func encode(_ snapshot: TrackerSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(snapshot.validated())
        let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let data = try encoder.encode(Self(format: "fitness-tracker-ios-v2", digest: digest, payload: payload))
        guard data.count <= 20_000_000 else { throw TrackerError.oversized }
        return data
    }
    static func decode(_ data: Data) throws -> TrackerSnapshot {
        guard data.count <= 20_000_000 else { throw TrackerError.oversized }
        let envelope = try JSONDecoder().decode(Self.self, from: data)
        guard ["fitness-tracker-ios-v1", "fitness-tracker-ios-v2"].contains(envelope.format),
              SHA256.hash(data: envelope.payload).map({ String(format: "%02x", $0) }).joined() == envelope.digest else { throw TrackerError.integrity }
        var snapshot = try JSONDecoder().decode(TrackerSnapshot.self, from: envelope.payload).validated()
        snapshot.version = 2
        return snapshot
    }
}
