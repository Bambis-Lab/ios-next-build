import Foundation

func mergeUnique<T: Identifiable & Equatable>(_ local: [T], _ incoming: [T]) throws -> [T] {
    var values: [T.ID: T] = [:]
    var ordered: [T] = []
    for item in local + incoming {
        if let prior = values[item.id] {
            guard prior == item else { throw TrackerError.conflictEntity(String(describing: item.id)) }
        } else { values[item.id] = item; ordered.append(item) }
    }
    return ordered
}
enum Progression: String { case unknown = "Keine Daten", review = "Belastung prüfen", hold = "Gewicht beibehalten", increase = "Steigerung prüfen" }
func progression(reps: Int?, range: ClosedRange<Int>) -> Progression {
    guard let reps, reps > 0 else { return .unknown }
    if reps >= range.upperBound { return .increase }
    return reps < range.lowerBound ? .review : .hold
}
func trainingDay(_ date: Date, zone: TimeZone, boundary: Int) throws -> DateComponents {
    guard (0...23).contains(boundary) else { throw TrackerError.invalid }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let day = calendar.startOfDay(for: date)
    let offset = calendar.component(.hour, from: date) < boundary ? -1 : 0
    guard let effective = calendar.date(byAdding: .day, value: offset, to: day) else { throw TrackerError.invalid }
    return calendar.dateComponents([.year, .month, .day], from: effective)
}
func estimatedMax(weight: Double?, reps: Int) -> Double? {
    guard let weight, TrackerSnapshot.validNumber(weight), (1...999).contains(reps) else { return nil }
    return weight * (1 + Double(reps) / 30)
}
extension TrackerSnapshot {
    mutating func deleteSet(session: UUID, set: UUID) throws {
        guard let i = sessions.firstIndex(where: { $0.id == session }), sessions[i].sets.contains(where: { $0.id == set }) else { throw TrackerError.invalid }
        sessions[i].sets.removeAll { $0.id == set }
        markDeleted(set)
    }
    mutating func markDeleted(_ id: UUID) {
        tombstones = Set((tombstones ?? []) + [id]).sorted { $0.uuidString < $1.uuidString }
    }
    mutating func correctSet(session: UUID, value: TrainingSet) throws {
        guard let i = sessions.firstIndex(where: { $0.id == session }),
              let j = sessions[i].sets.firstIndex(where: { $0.id == value.id }) else { throw TrackerError.invalid }
        sessions[i].sets[j] = value
        corrections = (corrections ?? []) + [UUID()]
    }
}
