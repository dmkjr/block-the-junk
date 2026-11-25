import XCTest

final class FirstRunWizardUITests: XCTestCase {
    func testFirstRunWizardCreatesFCCReadyProfile() {
        let app = XCUIApplication()
        app.launchArguments = ["--force-onboarding"]
        app.launch()

        XCTAssertTrue(app.otherElements["wizard.welcome"].waitForExistence(timeout: 3))
        app.buttons["wizard.continue"].tap()

        fill("wizard.first", with: "Jamie", in: app)
        fill("wizard.last", with: "Reporter", in: app)
        fill("wizard.email", with: "jamie@example.com", in: app)
        fill("wizard.phone", with: "8435550100", in: app)

        let identityContinue = app.buttons["wizard.continue"]
        XCTAssertTrue(identityContinue.isHittable, "The wizard action must remain reachable above the keyboard")
        identityContinue.tap()

        fill("wizard.street", with: "100 Main Street", in: app)
        fill("wizard.city", with: "Charleston", in: app)
        fill("wizard.state", with: "SC", in: app)
        fill("wizard.zip", with: "29401", in: app)
        app.buttons["wizard.continue"].tap()

        XCTAssertTrue(app.staticTexts["How do you want to use your reports?"].waitForExistence(timeout: 2))
        app.buttons["wizard.continue"].tap()

        XCTAssertTrue(app.staticTexts["Your complaint profile is ready."].waitForExistence(timeout: 2))
        app.buttons["wizard.continue"].tap()

        XCTAssertTrue(app.tabBars.buttons["Reports"].waitForExistence(timeout: 3))
    }

    private func fill(_ identifier: String, with value: String, in app: XCUIApplication) {
        let field = app.textFields[identifier]
        XCTAssertTrue(field.waitForExistence(timeout: 2), "Expected \(identifier) to exist")
        field.tap()
        field.typeText(value)
    }
}
