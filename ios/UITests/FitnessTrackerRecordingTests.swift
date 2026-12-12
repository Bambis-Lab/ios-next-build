import XCTest

final class FitnessTrackerRecordingTests: XCTestCase {
    func testRecordedWalkthrough() {
        let app = XCUIApplication()
        app.launch()
        let tabs = app.tabBars
        XCTAssertTrue(tabs.buttons["Training"].waitForExistence(timeout: 20))
        func show(_ title: String) {
            let button = tabs.buttons[title]
            XCTAssertTrue(button.waitForExistence(timeout: 10), title)
            button.tap()
            sleep(3)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = title
            shot.lifetime = .keepAlways
            add(shot)
        }
        show("Training")
        show("Plan")
        let name = "Demo Bankdrücken"
        let field = app.textFields["Neue Übung"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText(name)
        sleep(2)
        app.buttons["Übung hinzufügen"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
        sleep(3)
        show("Training")
        let start = app.buttons["Neue Trainingseinheit"]
        XCTAssertTrue(start.waitForExistence(timeout: 10)); start.tap()
        sleep(3)
        show("Journal")
        show("Verlauf")
        show("Einstellungen")
        app.terminate()
        app.launch()
        show("Plan")
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
        sleep(3)
    }
}
