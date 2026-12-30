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

    func testChecksANumberAndEditsProtectionWithNoReports() {
        let app = XCUIApplication()
        app.launchArguments = ["--offline", "--skip-onboarding"]
        app.launch()

        XCTAssertTrue(app.tab("Protect").exists)
        XCTAssertTrue(app.tab("Log").exists)
        XCTAssertTrue(app.tab("You").exists)
        app.buttons["protect.numberCheck"].tap()
        let entry = app.textFields["numberCheck.entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        entry.tap()
        entry.typeText("2125550100")
        app.buttons["numberCheck.test"].tap()
        let result = app.descendants(matching: .any)["numberCheck.result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["numberCheck.setup"].firstMatch.exists)
        XCTAssertFalse(app.buttons["numberSearch.openDirectory"].exists)

        let block = app.buttons["numberCheck.block"]
        app.scrollTo(block)
        block.tap()
        let removeBlock = app.buttons["numberCheck.removeBlock"]
        XCTAssertTrue(removeBlock.waitForExistence(timeout: 4))
        let allow = app.buttons["numberCheck.allow"]
        app.scrollTo(allow)
        allow.tap()
        XCTAssertTrue(app.buttons["numberCheck.removeAllow"].waitForExistence(timeout: 4))
        let online = app.buttons["numberCheck.directory"]
        app.scrollTo(online)
        online.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["numberCheck.directoryResult"].exists)
        online.tap()
        app.alerts.buttons["Look up"].tap()
        XCTAssertEqual(app.staticTexts["numberCheck.directoryResult"].label, "No match in the published directory.")
    }

    func testPrivateReportStaysPrivateUntilConfirmed() {
        let app = launch()
        app.tab("Log").tap()
        app.buttons["reports.privateReview"].tap()
        let row = app.buttons["privateReport.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()

        let share = app.buttons["receipt.share"]
        app.scrollTo(share)
        share.tap()
        app.alerts.buttons["Keep private"].tap()
        XCTAssertTrue(share.isHittable)
        share.tap()
        app.alerts.buttons["Share this report"].tap()
        let status = app.descendants(matching: .any)["receipt.community"].firstMatch
        let shared = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "SHARED"),
            object: status
        )
        wait(for: [shared], timeout: 4)
    }

    func testLocalEraseCanBeCancelledAndClearsDemoLogOnlyAfterConfirmation() {
        let app = launch()
        app.tab("Log").tap()
        XCTAssertTrue(app.buttons["reports.privateReview"].waitForExistence(timeout: 4))
        app.tab("You").tap()
        let privacy = app.buttons["settings.privacy"]
        app.scrollTo(privacy)
        privacy.tap()
        let erase = app.buttons["privacy.eraseLocalData"]
        app.scrollTo(erase)
        erase.tap()
        let confirm = app.buttons["Delete from this iPhone"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        app.buttons["Cancel"].firstMatch.tap()
        app.tab("Log").tap()
        XCTAssertTrue(app.buttons["reports.privateReview"].waitForExistence(timeout: 4))

        app.tab("You").tap()
        if privacy.isHittable { privacy.tap() }
        app.scrollTo(erase)
        erase.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        let notice = app.staticTexts["Local data was deleted from this iPhone."]
        app.scrollTo(notice)
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        app.tab("Log").tap()
        XCTAssertFalse(app.buttons["reports.privateReview"].exists)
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
