import XCTest

final class LaunchFeatureUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        return app
    }

    func testAboutPageStatesTheMission() {
        let app = launch()
        app.tab("You").tap()
        let about = app.buttons["settings.about"]
        app.scrollTo(about)
        about.tap()
        XCTAssertTrue(app.staticTexts["about.goal"].waitForExistence(timeout: 4))
        for id in ["about.source", "about.data", "about.privacy", "about.policy"] {
            let item = app.descendants(matching: .any)[id].firstMatch
            app.scrollTo(item)
            XCTAssertTrue(item.exists, id)
        }
    }

    func testTextFilterExplainsItsDecision() {
        let app = launch()
        app.buttons["reports.callProtection"].tap()
        let open = app.buttons["messageFilter.open"]
        app.scrollTo(open)
        open.tap()
        XCTAssertTrue(app.staticTexts["messageFilter.settingsPath"].waitForExistence(timeout: 4))
        let sample = app.descendants(matching: .any)["messageFilter.sample"].firstMatch
        app.scrollTo(sample)
        sample.tap()
        sample.typeText("USPS package on hold https://usps-fix.top/a")
        app.buttons["Done"].firstMatch.tap()
        let test = app.buttons["messageFilter.test"]
        app.scrollTo(test)
        test.tap()
        XCTAssertTrue(app.staticTexts["Would go to Junk"].waitForExistence(timeout: 4))
    }

    func testBlocksANumberRange() {
        let app = launch()
        app.buttons["reports.callProtection"].tap()
        let entry = app.textFields["ranges.entry"]
        app.scrollTo(entry)
        entry.tap()
        entry.typeText("843555")
        app.buttons["ranges.add"].tap()
        XCTAssertTrue(app.staticTexts["ranges.row.1843555"].waitForExistence(timeout: 4))
    }

    func testChecksANumberWithoutOpeningTheDirectory() {
        let app = launch()
        app.buttons["reports.numberSearch"].tap()
        let entry = app.textFields["numberCheck.entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        entry.tap()
        entry.typeText("2125550100")
        XCTAssertTrue(app.staticTexts["numberCheck.result"].waitForExistence(timeout: 4)
            || app.descendants(matching: .any)["numberCheck.result"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["numberSearch.openDirectory"].exists)
    }

    func testBackupScreenOffersExport() {
        let app = launch()
        app.tab("You").tap()
        let backup = app.buttons["settings.backup"]
        app.scrollTo(backup)
        backup.tap()
        XCTAssertTrue(app.buttons["backup.import"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["backup.export"].exists)
    }
}
