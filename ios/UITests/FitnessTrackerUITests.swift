import XCTest
final class FitnessTrackerUITests: XCTestCase {
    func testFiveTabsWithoutAccount() {
        let app = XCUIApplication()
        app.launch()
        for title in ["Training", "Plan", "Journal", "Verlauf", "Einstellungen"] {
            XCTAssertTrue(app.tabBars.buttons[title].waitForExistence(timeout: 10), title)
            app.tabBars.buttons[title].tap()
        }
        XCTAssertTrue(app.buttons["Sicherungsordner auswählen"].exists || app.buttons["Sicherungsordner ändern"].exists)
    }
    func testExercisePersistsAfterRelaunch() {
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["Plan"].tap()
        let field = app.textFields["Neue Übung"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let name = "Fixture-" + UUID().uuidString
        field.tap(); field.typeText(name)
        app.buttons["Übung hinzufügen"].tap()
        app.terminate(); app.launch()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
    }
}
