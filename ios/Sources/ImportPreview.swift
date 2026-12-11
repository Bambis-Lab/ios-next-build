import Foundation
import CryptoKit

struct ImportPreview {
    let candidate: TrackerSnapshot
    let baseRevision: UInt64
    let exercises: Int
    let sessions: Int
    let journal: Int
    let warnings: [String]
    let recovering: Bool
    static func make(data: Data, state: LocalCommit, recovering: Bool) throws -> Self {
        guard data.count <= 20_000_000 else { throw TrackerError.oversized }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let incoming: TrackerSnapshot
        var warnings: [String] = []
        if root?["format"] != nil {
            incoming = try SnapshotEnvelope.decode(data)
        } else {
            (incoming, warnings) = try LegacyImport.decode(data, zone: state.snapshot.zone)
        }
        let merged = recovering ? incoming : try state.snapshot.merging(incoming)
        return Self(candidate: merged, baseRevision: state.revision, exercises: incoming.exercises.count,
                    sessions: incoming.sessions.count, journal: incoming.journal.count, warnings: warnings, recovering: recovering)
    }
}
enum LegacyImport {
    struct Source: Decodable {
        let exercises: [Item]
        let workouts: [Workout]
        let settings: Settings?
        let macros: [Macro]?
    }
    struct Item: Decodable { let id: String; let name: String; let archived: Bool? }
    struct Workout: Decodable { let date: String; let log: [String: LegacySet] }
    struct LegacySet: Decodable { let r: Int?; let reps: [Int?]?; let w: Double?; let note: String? }
    struct Settings: Decodable { let dayStart: Int? }
    struct Macro: Decodable { let date: String; let energy: Double?; let protein: Double? }
    static func id(_ value: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data(("fitness-legacy-v1:" + value).utf8)).prefix(16))
        return UUID(uuid: (bytes[0],bytes[1],bytes[2],bytes[3],bytes[4],bytes[5],bytes[6],bytes[7],bytes[8],bytes[9],bytes[10],bytes[11],bytes[12],bytes[13],bytes[14],bytes[15]))
    }
    static func decode(_ data: Data, zone: String) throws -> (TrackerSnapshot, [String]) {
        let source = try JSONDecoder().decode(Source.self, from: data)
        var snapshot = TrackerSnapshot(zone: zone), warnings: [String] = []
        if let day = source.settings?.dayStart { snapshot.dayStart = day }
        let formatter = ISO8601DateFormatter()
        func date(_ raw: String) throws -> Date {
            guard raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
                  let parsed = formatter.date(from: raw + "T12:00:00Z"),
                  formatter.string(from: parsed).hasPrefix(raw) else { throw TrackerError.invalid }
            return parsed
        }
        snapshot.exercises = source.exercises.map { Exercise(id: id("exercise:" + $0.id), name: $0.name, archived: $0.archived ?? false) }
        let ids = Set(snapshot.exercises.map(\.id))
        for workout in source.workouts {
            var session = TrainingSession(id: id("session:" + workout.date), timestamp: try date(workout.date), zone: zone)
            for key in workout.log.keys.sorted() {
                guard let entry = workout.log[key] else { continue }
                let exercise = id("exercise:" + key)
                guard ids.contains(exercise) else { warnings.append("Ein Satz verweist auf eine unbekannte Übung."); continue }
                for (index, reps) in (entry.reps ?? [entry.r]).enumerated() {
                    guard let reps, (1...999).contains(reps), TrackerSnapshot.validNumber(entry.w) else {
                        warnings.append("Ein Satz ohne gültige Wiederholungen/Gewicht wurde ausgelassen."); continue
                    }
                    session.sets.append(TrainingSet(id: id("set:" + workout.date + ":" + key + ":" + String(index)),
                                                    exerciseID: exercise, weight: entry.w, reps: reps, note: entry.note ?? ""))
                }
            }
            snapshot.sessions.append(session)
        }
        for item in source.macros ?? [] {
            snapshot.journal.append(JournalEntry(id: id("journal:" + item.date), timestamp: try date(item.date), label: "Legacy-Journal", energy: item.energy, protein: item.protein))
        }
        return (try snapshot.validated(), warnings)
    }
}
func markdownCell(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\|")
        .replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
}
func markdownExport(_ snapshot: TrackerSnapshot) -> Data {
    var rows = ["# Trainingsübersicht", "| Datum | Übung | Gewicht (kg) | Wdh. |", "|---|---|---:|---:|"]
    let names = Dictionary(uniqueKeysWithValues: snapshot.exercises.map { ($0.id, $0.name) })
    let iso = ISO8601DateFormatter()
    for session in snapshot.sessions {
        for set in session.sets {
            rows.append("| \(iso.string(from: session.timestamp)) | \(markdownCell(names[set.exerciseID] ?? "Übung")) | \(set.weight.map { String($0) } ?? "–") | \(set.reps) |")
        }
    }
    return Data(rows.joined(separator: "\n").utf8)
}
