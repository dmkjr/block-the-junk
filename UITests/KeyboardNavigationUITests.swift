import XCTest

final class KeyboardNavigationUITests: XCTestCase {
    func testReportFormCanBeCompletedAndSavedWithKeyboardOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["--skip-onboarding", "--offline"]
        app.launch()

        app.tab("Report").tap()

        let address = app.textFields["report.address"]
        scrollToElement(address, in: app)
        address.tap()
        address.typeText("8435550199")

        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["keyboard.next"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["keyboard.done"].exists)

        app.buttons["keyboard.next"].tap()
        let message = app.textFields["report.message"]
        XCTAssertTrue(message.exists)
        message.typeText("Fake warranty call")

        let save = app.buttons["report.save"]
        XCTAssertTrue(save.exists, "The primary action must remain in the keyboard-safe area")
        XCTAssertTrue(save.isHittable, "The primary action must be reachable while the keyboard is open")

        app.buttons["keyboard.next"].tap()
        let note = app.textFields["report.note"]
        XCTAssertTrue(note.exists)
        note.typeText("Automated recording")

        app.buttons["keyboard.previous"].tap()
        XCTAssertTrue(message.exists)
        app.buttons["keyboard.done"].tap()
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 1))

        save.tap()
        XCTAssertTrue(app.staticTexts["save.confirmation"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["destination.fcc"].waitForExistence(timeout: 2), "Guided destinations follow a saved call")
        XCTAssertFalse(app.buttons["destination.carrier7726"].exists, "7726 is for texts only")
        app.buttons["sheet.done"].tap()
        XCTAssertTrue(app.tab("Reports").waitForExistence(timeout: 3))
    }

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
