import XCTest

final class FitnessTrackerRecordingTests: XCTestCase {
    func testRecordedWalkthrough() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let name = "Demo Bankdrücken " + String(UUID().uuidString.prefix(6))
        app.launch()

        func hit(_ element: XCUIElement, _ context: String) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), context)
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 10), .completed, context)
            element.tap()
        }
        func shot(_ title: String) {
            let item = XCTAttachment(screenshot: app.screenshot())
            item.name = title
            item.lifetime = .keepAlways
            add(item)
        }
        func show(_ title: String) {
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "Keyboard obstructs tab " + title)
            hit(app.tabBars.buttons[title], "Tab " + title)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "Destination " + title)
            shot(title)
        }

        show("Training")
        show("Plan")
        let field = app.textFields["Neue Übung"]
        hit(field, "Exercise name")
        field.typeText(name)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Regression precondition: keyboard visible")
        hit(app.buttons["Übung hinzufügen"], "Add exercise")
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "UI01: successful add must dismiss keyboard")
        shot("Exercise saved")
        show("Training")
        hit(app.buttons["Neue Trainingseinheit"], "Start training")

        let picker = app.descendants(matching: .any).matching(identifier: "trainingExercisePicker").firstMatch
        hit(picker, "Exercise picker")
        let exerciseOption = app.buttons[name].firstMatch
        if exerciseOption.waitForExistence(timeout: 5) { hit(exerciseOption, "Select exercise") }
        else { hit(app.staticTexts[name].firstMatch, "Select exercise") }
        let weight = app.textFields["setWeight"]
        hit(weight, "Weight")
        weight.typeText("42")
        hit(app.buttons["trainingKeyboardDone"], "Dismiss decimal pad")
        let reps = app.textFields["setReps"]
        hit(reps, "Repetitions")
        reps.typeText("8")
        hit(app.buttons["trainingKeyboardDone"], "Dismiss number pad")
        hit(app.buttons["Satz speichern"], "Save set")
        XCTAssertTrue(app.staticTexts["8 Wdh. · 42 kg"].waitForExistence(timeout: 10), "Set visible")
        shot("Set saved")

        show("Journal")
        show("Verlauf")
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 10), "Set in history")
        shot("History")
        show("Einstellungen")
        XCTAssertTrue(app.buttons["Sicherungsordner auswählen"].exists || app.buttons["Sicherungsordner ändern"].exists)
        app.terminate()
        app.launch()
        show("Plan")
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 10), "Exercise persisted")
        show("Verlauf")
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 10), "Set persisted")
        shot("Persisted after relaunch")
    }
}
