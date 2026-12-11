import XCTest
@testable import FitnessTracker

final class TrackerModelTests: XCTestCase {
    func testSnapshotRoundTrip() throws {
        let e = Exercise(name: "Fixture")
        var snapshot = TrackerSnapshot()
        snapshot.exercises = [e]
        snapshot.sessions = [TrainingSession(sets: [TrainingSet(exerciseID: e.id, weight: nil, reps: 6, note: "")])]
        XCTAssertEqual(try SnapshotEnvelope.decode(SnapshotEnvelope.encode(snapshot)), snapshot)
    }
    func testIndependentMerge() throws {
        var a = TrackerSnapshot(), b = TrackerSnapshot()
        a.exercises = [Exercise(name: "A")]
        b.exercises = [Exercise(name: "B")]
        XCTAssertEqual(try a.merging(b).exercises.count, 2)
        XCTAssertEqual(try a.merging(a), a)
        b.exercises = a.exercises
        b.exercises[0].name = "Conflict"
        XCTAssertThrowsError(try a.merging(b))
    }
    func testInvalidReference() throws {
        var a = TrackerSnapshot()
        a.sessions = [TrainingSession(sets: [TrainingSet(exerciseID: UUID(), weight: nil, reps: 6, note: "")])]
        XCTAssertThrowsError(try SnapshotEnvelope.encode(a))
    }
    func testNumberInput() {
        XCTAssertEqual(InputRules.decimal("2,5"), 2.5)
        for value in ["-3", "12abc", "1e2", "NaN", ""] { XCTAssertNil(InputRules.decimal(value)) }
    }
}
