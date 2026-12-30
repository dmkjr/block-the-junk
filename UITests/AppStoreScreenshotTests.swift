import XCTest

/// Captures App Store screenshots from deterministic `-demo-data` launches.
/// Run on iPhone 17 Pro Max and iPad Pro 13-inch (M5); attachments are kept in the .xcresult.
final class AppStoreScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCaptureAppStoreScreenshots() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data"]
        app.launch()

        // 01 Log
        app.tab("Log").tap()
        let firstRow = app.buttons["report.row"].firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5))
        settle()
        snap("01-reports")

        // 03 Report detail
        firstRow.tap()
        XCTAssertTrue(app.staticTexts["detail.communityCount"].waitForExistence(timeout: 5)
            || app.descendants(matching: .any)["detail.communityCount"].waitForExistence(timeout: 2))
        settle()
        snap("03-report-detail")
        app.navigationBars.buttons.firstMatch.tap()

        // 02 New report
        app.buttons["report.open"].tap()
        let address = app.textFields["report.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 3))
        address.tap()
        address.typeText("8435550176")
        app.buttons["keyboard.next"].tap()
        app.textFields["report.message"].typeText("Final notice about your vehicle's extended warranty. Press 1 to speak to an agent now.")
        app.buttons["keyboard.done"].tap()
        settle()
        snap("02-new-report")

        // 04 Send to more places
        app.buttons["report.save"].tap()
        let fcc = app.buttons["destination.fcc"]
        app.scrollTo(fcc)
        XCTAssertTrue(fcc.isHittable)
        settle()
        snap("04-send-more-places")
        app.buttons["sheet.done"].tap()

        // 05 Where reports go
        app.tab("You").tap()
        let destinations = app.buttons["settings.destinations"]
        XCTAssertTrue(destinations.waitForExistence(timeout: 3))
        destinations.tap()
        XCTAssertTrue(app.switches["toggle.community"].waitForExistence(timeout: 3))
        settle()
        snap("05-where-reports-go")
        app.navigationBars.buttons.firstMatch.tap()

        // 06 Call Protection
        let protection = app.buttons["settings.callProtection"]
        XCTAssertTrue(protection.waitForExistence(timeout: 3))
        protection.tap()
        XCTAssertTrue(app.buttons["protection.refresh"].waitForExistence(timeout: 3))
        settle()
        snap("06-call-protection")

        // 07 Text message filter
        let filter = app.buttons["messageFilter.open"]
        app.scrollTo(filter)
        filter.tap()
        XCTAssertTrue(app.staticTexts["messageFilter.settingsPath"].waitForExistence(timeout: 3))
        settle()
        snap("07-text-filter")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        // 08 Why we built this
        let about = app.buttons["settings.about"]
        app.scrollTo(about)
        about.tap()
        XCTAssertTrue(app.staticTexts["about.goal"].waitForExistence(timeout: 3))
        settle()
        snap("08-why-we-built-this")
    }

    private func settle() {
        // Let animations and relative timestamps finish drawing.
        Thread.sleep(forTimeInterval: 1)
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
