import Foundation
import XCTest
@testable import FitnessTracker

final class ExecutionTests: XCTestCase {
    func testStaleACKAndCAS() throws {
        let a = LocalCommit(revision: 1, pendingBackupRevision: 1)
        let b = try a.changed(expected: 1) { _ in }
        XCTAssertEqual(b.acknowledging(1).pendingBackupRevision, 2)
        XCTAssertNil(b.acknowledging(2).pendingBackupRevision)
        XCTAssertThrowsError(try b.changed(expected: 1) { _ in })
    }
    func testLocalCommitReloadAndFailedWrite() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var storage = LocalStorage(file: folder.appendingPathComponent("state.json"))
        let a = try LocalCommit().changed(expected: 0) { $0.exercises.append(Exercise(name: "Fixture")) }
        try storage.save(a)
        XCTAssertEqual(try storage.load(), a)
        storage.write = { _, _ in throw TrackerError.unavailable }
        XCTAssertThrowsError(try storage.save(a.acknowledging(1)))
        XCTAssertEqual(try storage.load(), a)
    }
    func testVersionOneEnvelopeLoad() throws {
        var old = TrackerSnapshot(); old.version = 1
        let payload = try JSONEncoder().encode(old)
        let envelope = SnapshotEnvelope(format: "fitness-tracker-ios-v1", digest: LocalStorage.digest(payload), payload: payload)
        var storage = LocalStorage(file: URL(fileURLWithPath: "/test-fixture"))
        let data = try JSONEncoder().encode(envelope)
        storage.read = { _ in data }
        XCTAssertEqual(try storage.load().snapshot.version, 2)
        storage.read = { _ in Data("broken".utf8) }
        XCTAssertThrowsError(try storage.load())
    }
    func testSameSessionMergeAndDelete() throws {
        let exercise = Exercise(name: "Fixture")
        var a = TrackerSnapshot(); a.exercises = [exercise]
        a.sessions = [TrainingSession(sets: [TrainingSet(exerciseID: exercise.id, weight: nil, reps: 6, note: "")])]
        var b = a
        b.sessions[0].sets.append(TrainingSet(exerciseID: exercise.id, weight: 0, reps: 8, note: ""))
        let merged = try a.merging(b)
        XCTAssertEqual(merged.sessions[0].sets.count, 2)
        XCTAssertEqual(try merged.merging(b), merged)
        try a.deleteSet(session: a.sessions[0].id, set: a.sessions[0].sets[0].id)
        XCTAssertEqual(try a.merging(b).sessions[0].sets.count, 1)
    }
    func testProgressionAndDST() throws {
        XCTAssertEqual(progression(reps: 7, range: 4...8), .hold)
        XCTAssertEqual(progression(reps: 8, range: 4...8), .increase)
        XCTAssertNil(estimatedMax(weight: nil, reps: 8))
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-29T02:30:00Z"))
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        XCTAssertEqual(try trainingDay(date, zone: zone, boundary: 4).day, 29)
    }
    func testPreviewLegacyIdempotenceAndNoMutation() throws {
        let data = Data(#"{"exercises":[{"id":"a","name":"Fixture"}],"workouts":[{"date":"2026-01-01","log":{"a":{"reps":[6,8,null],"w":null}}}]}"#.utf8)
        let initial = LocalCommit()
        let preview = try ImportPreview.make(data: data, state: initial, recovering: false)
        XCTAssertEqual(initial.snapshot.sessions.count, 0)
        XCTAssertEqual(preview.candidate.sessions[0].sets.count, 2)
        XCTAssertEqual(preview.warnings.count, 1)
        let committed = try initial.changed(expected: 0) { $0 = preview.candidate }
        XCTAssertEqual(try ImportPreview.make(data: data, state: committed, recovering: false).candidate, committed.snapshot)
    }
    func testMarkdownEscapesAndIntegrity() throws {
        XCTAssertEqual(markdownCell("x|y\nz"), "x\\|y z")
        let data = try SnapshotEnvelope.encode(TrackerSnapshot())
        let envelope = try JSONDecoder().decode(SnapshotEnvelope.self, from: data)
        let bad = SnapshotEnvelope(format: envelope.format, digest: "bad", payload: envelope.payload)
        XCTAssertThrowsError(try SnapshotEnvelope.decode(JSONEncoder().encode(bad)))
    }
}
