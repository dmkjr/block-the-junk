import XCTest

final class FirstRunWizardUITests: XCTestCase {
    func testProtectShowsCombinedProtectionCountsWithoutCountingLabelsAsBlocks() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        let shortcut = app.buttons["reports.callProtection"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 3))
        let counts = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "2 spam labels"),
            object: shortcut
        )
        wait(for: [counts], timeout: 4)
        XCTAssertTrue(shortcut.label.contains("3 numbers to block"))
        XCTAssertTrue(shortcut.label.contains("5 total numbers"))
        shortcut.tap()
        XCTAssertTrue(app.staticTexts["5 total numbers in your protection lists"].waitForExistence(timeout: 4))
    }

    func testCallProtectionExplainsHowToEnableNativeReporting() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.buttons["reports.callProtection"].tap()
        let settings = app.staticTexts["nativeReporting.settingsPath"]
        app.scrollTo(settings)
        XCTAssertTrue(settings.exists)
        XCTAssertTrue(settings.label.contains("SMS/Call Reporting"))
        XCTAssertTrue(settings.label.contains("Block The Junk"))
    }

    func testRecentCallersCanBlockWithoutFilingAndPrefillAReport() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.buttons["reports.callProtection"].tap()
        let recent = app.buttons["recentCallers.open"]
        app.scrollTo(recent)
        recent.tap()

        let input = app.textFields["recentCallers.number"]
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("8435550181")
        let block = app.buttons["recentCallers.block.18435550181"]
        XCTAssertTrue(block.waitForExistence(timeout: 4))
        block.tap()
        XCTAssertTrue(app.staticTexts["recentCallers.blocked.18435550181"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Report saved"].exists)

        app.buttons.matching(identifier: "recentCallers.newReport.18435550181").firstMatch.tap()
        let number = app.textFields["report.address"]
        XCTAssertTrue(number.waitForExistence(timeout: 4))
        XCTAssertEqual(number.value as? String, "+18435550181")
        app.buttons["report.save"].tap()
        XCTAssertTrue(app.staticTexts["save.confirmation"].waitForExistence(timeout: 4))
        let fcc = app.buttons["destination.fcc"]
        app.scrollTo(fcc)
        XCTAssertTrue(fcc.exists)
        app.buttons["sheet.done"].tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
    }

    func testRecentCallersFromReportOpensTheExistingEvidence() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.buttons["report.open"].tap()
        let recent = app.buttons["report.recentCallers"]
        XCTAssertTrue(recent.waitForExistence(timeout: 4))
        recent.tap()
        let review = app.buttons["recentCallers.review.19125550164"]
        app.scrollTo(review)
        XCTAssertTrue(review.label.localizedCaseInsensitiveContains("Report spam"))
        review.tap()
        XCTAssertTrue(app.navigationBars["Report receipt"].waitForExistence(timeout: 4))
        let filing = app.buttons["destination.fcc"]
        app.scrollTo(filing)
        XCTAssertTrue(filing.exists)
        filing.tap()
        XCTAssertTrue(app.staticTexts["fcc.filingStatus"].waitForExistence(timeout: 4))
        app.navigationBars["FCC complaint"].buttons["Close"].tap()
    }

    func testScreenshotCallerCanSaveAReportAndOpenFilingWithoutSubmitting() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "-demo-screenshot", "--skip-onboarding"]
        app.launch()
        let report = app.buttons["screenshotImport.report.18435550181"]
        XCTAssertTrue(report.waitForExistence(timeout: 4))
        report.tap()
        XCTAssertTrue(app.navigationBars["Report junk"].waitForExistence(timeout: 4))
        let number = app.textFields["report.address"]
        XCTAssertTrue(number.waitForExistence(timeout: 4))
        XCTAssertEqual(number.value as? String, "+18435550181")
        app.buttons["report.save"].tap()
        XCTAssertTrue(app.staticTexts["save.confirmation"].waitForExistence(timeout: 4))
        let filing = app.buttons["destination.fcc"]
        app.scrollTo(filing)
        XCTAssertTrue(filing.exists)
        filing.tap()
        XCTAssertTrue(app.staticTexts["fcc.filingStatus"].waitForExistence(timeout: 4))
        app.navigationBars["FCC complaint"].buttons["Close"].tap()
    }

    func testCarrierReportShowsSendAndCopySenderActions() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("Log").tap()
        let row = app.buttons["report.row"].firstMatch
        app.scrollTo(row)
        row.tap()

        let carrier = app.buttons["destination.carrier7726"]
        app.scrollTo(carrier)
        XCTAssertTrue(carrier.label.localizedCaseInsensitiveContains("ready to send"))
        let copy = app.buttons["carrier.copySender"]
        app.scrollTo(copy)
        copy.tap()
        XCTAssertTrue(copy.label.contains("Sender copied"))
        XCTAssertFalse(app.staticTexts["carrier.sentDate"].exists)
    }

    func testCallReportCanBeAllowedWithoutRemovingTheReport() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("Log").tap()
        let call = app.buttons.matching(identifier: "report.row").element(boundBy: 1)
        app.scrollTo(call)
        XCTAssertTrue(call.isHittable)
        call.tap()
        app.buttons["detail.actions"].tap()
        app.buttons["detail.allowCaller"].tap()
        XCTAssertTrue(app.staticTexts["detail.allowedCaller"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["+18035550123"].exists)
    }

    func testCallProtectionCanSaveAndRemoveATrustedNumber() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("You").tap()
        let protection = app.buttons["settings.callProtection"]
        app.scrollTo(protection)
        protection.tap()
        let status = app.staticTexts["protection.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 3))
        XCTAssertEqual(status.label, "PROTECTION ON")
        XCTAssertTrue(app.staticTexts["protection.lastLoaded"].exists)
        let labels = app.switches["protection.suspectedLabels"]
        app.scrollTo(labels)
        XCTAssertTrue(labels.exists)
        let trusted = app.textFields["protection.allowNumber"]
        app.scrollTo(trusted)
        trusted.tap()
        trusted.typeText("8435550181")
        app.buttons["protection.addAllowed"].tap()
        let remove = app.buttons["protection.removeAllowed.18435550181"]
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        remove.tap()
        XCTAssertFalse(remove.exists)
    }

    func testPhoneDirectoryShowsValidatedProgressBeforeUnlocking() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("You").tap()
        let directory = app.buttons["settings.directory"]
        app.scrollTo(directory)
        XCTAssertTrue(directory.isHittable)
        directory.tap()
        app.buttons["numberSearch.openDirectory"].tap()
        let progress = app.staticTexts["numberSearch.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 4))
        XCTAssertEqual(progress.label, "2 of 3 validated")
        XCTAssertFalse(app.textFields["US phone number"].exists)
    }

    func testFCCAlreadyFiledUsesSeparateReportedStatus() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("Log").tap()
        let row = app.buttons["report.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        let fcc = app.buttons["destination.fcc"]
        app.scrollTo(fcc)
        fcc.tap()
        app.buttons["agency.alreadyFiled"].tap()
        app.alerts.buttons["I received confirmation"].tap()
        XCTAssertTrue(fcc.waitForExistence(timeout: 4))
        XCTAssertFalse(fcc.isEnabled)
        XCTAssertTrue(fcc.label.localizedCaseInsensitiveContains("reported filed"))
        XCTAssertFalse(fcc.label.localizedCaseInsensitiveContains("submitted"))
    }

    func testOpeningAndClosingFCCFormDoesNotMarkReportSubmitted() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("Log").tap()
        let row = app.buttons["report.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        let fcc = app.buttons["destination.fcc"]
        app.scrollTo(fcc)
        XCTAssertTrue(fcc.isEnabled)
        fcc.tap()
        XCTAssertTrue(app.staticTexts["fcc.filingStatus"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Copy & open in Safari"].exists)
        app.navigationBars["FCC complaint"].buttons["Close"].tap()
        XCTAssertTrue(fcc.waitForExistence(timeout: 4))
        XCTAssertTrue(fcc.isEnabled)
        XCTAssertFalse(fcc.staticTexts["Submitted"].exists)
    }

    func testStateComplaintShowsSavedStateAndRecordsUserConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()
        app.tab("Log").tap()
        let row = app.buttons["report.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        let stateComplaint = app.buttons["destination.stateAG"]
        app.scrollTo(stateComplaint)
        XCTAssertTrue(stateComplaint.label.localizedCaseInsensitiveContains("South Carolina"))
        stateComplaint.tap()
        XCTAssertTrue(app.staticTexts["stateComplaint.jurisdiction"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["stateComplaint.copy"].exists)
        XCTAssertEqual(app.buttons["stateComplaint.openPortal"].label, "Sign in or register in browser")
        app.buttons["stateComplaint.copy"].tap()
        XCTAssertEqual(app.buttons["stateComplaint.copy"].label, "Complaint copied")

        app.navigationBars["State complaint"].buttons["Close"].tap()
        XCTAssertTrue(stateComplaint.waitForExistence(timeout: 4))
        XCTAssertTrue(stateComplaint.isEnabled)
        stateComplaint.tap()
        app.buttons["stateComplaint.alreadyFiled"].tap()
        app.alerts.buttons["I received confirmation"].tap()
        XCTAssertTrue(stateComplaint.waitForExistence(timeout: 4))
        XCTAssertFalse(stateComplaint.isEnabled)
        XCTAssertTrue(stateComplaint.label.localizedCaseInsensitiveContains("reported filed"))
    }

    func testSwipeToHideSharedEntryRequiresConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-data", "--skip-onboarding"]
        app.launch()

        app.tab("Log").tap()
        let rows = app.buttons.matching(identifier: "report.row")
        let firstRow = rows.firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["7 total"].exists)
        firstRow.swipeLeft()
        let hide = app.buttons["Hide"]
        XCTAssertTrue(hide.waitForExistence(timeout: 4))
        hide.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["7 total"].exists)
        if !hide.exists { firstRow.swipeLeft() }
        hide.tap()
        app.alerts.buttons["Hide entry"].tap()
        XCTAssertTrue(app.staticTexts["6 total"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["+18435550199"].exists)
    }

    override func setUp() {
        continueAfterFailure = false
    }

    func testYouScreenHasNoAccountAndLinksToSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--skip-onboarding", "--offline"]
        app.launch()
        app.tab("You").tap()

        XCTAssertTrue(app.buttons["settings.destinations"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["settings.callProtection"].exists)
        XCTAssertTrue(app.buttons["settings.privacy"].exists)
        XCTAssertEqual(app.secureTextFields.count, 0, "No password fields remain")
        XCTAssertFalse(app.buttons["Create account"].exists)
        XCTAssertFalse(app.buttons["Sign in"].exists)
        XCTAssertFalse(app.textFields["Server"].exists)
    }

    func testFirstRunWizardWithProfileAndDestinations() {
        let app = XCUIApplication()
        app.launchArguments = ["--force-onboarding", "--offline"]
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

        XCTAssertTrue(app.staticTexts["Where should your reports go?"].waitForExistence(timeout: 2))
        let community = app.switches["toggle.community"]
        XCTAssertTrue(community.waitForExistence(timeout: 2))
        XCTAssertEqual(community.value as? String, "0", "Community sharing requires opt-in")
        app.buttons["wizard.continue"].tap()

        XCTAssertTrue(app.staticTexts["Stop reported junk before it rings."].waitForExistence(timeout: 2))
        XCTAssertEqual(app.staticTexts["protection.status"].label, "SETUP STATUS UNAVAILABLE")
        XCTAssertTrue(app.staticTexts["protection.extensionDirections"].exists)
        XCTAssertTrue(app.buttons["wizard.protection.settings"].exists)
        XCTAssertEqual(app.buttons["wizard.continue"].label, "Continue setup")
        app.buttons["wizard.continue"].tap()

        XCTAssertTrue(app.staticTexts["You’re ready to report junk."].waitForExistence(timeout: 5))
        app.buttons["wizard.continue"].tap()

        XCTAssertTrue(app.tab("Log").waitForExistence(timeout: 3))
    }

    func testProfileStepsCanBeSkipped() {
        let app = XCUIApplication()
        app.launchArguments = ["--force-onboarding", "--offline"]
        app.launch()

        XCTAssertTrue(app.otherElements["wizard.welcome"].waitForExistence(timeout: 3))
        app.buttons["wizard.continue"].tap()
        XCTAssertEqual(app.buttons["wizard.continue"].label, "Skip for now")
        app.buttons["wizard.continue"].tap()
        XCTAssertEqual(app.buttons["wizard.continue"].label, "Skip for now")
        app.buttons["wizard.continue"].tap()
        XCTAssertTrue(app.staticTexts["Where should your reports go?"].waitForExistence(timeout: 2))
    }

    func testProtectOffersCallProtectionSetupAndBothSettingsPaths() {
        let app = XCUIApplication()
        app.launchArguments = ["--skip-onboarding", "--offline"]
        app.launch()

        let shortcut = app.buttons["reports.callProtection"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 3))
        XCTAssertTrue(shortcut.label.contains("Set up call protection"))
        shortcut.tap()

        XCTAssertTrue(app.staticTexts["Block junk calls before they ring"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["protection.refresh"].exists)
        XCTAssertTrue(app.buttons["protection.settings"].exists)
        XCTAssertTrue(app.staticTexts["protection.extensionDirections"].label.contains("Junk Call Protection"))
        let unknown = app.staticTexts["protection.unknownCallerDirections"]
        app.scrollTo(unknown)
        XCTAssertTrue(unknown.label.contains("Ask Reason for Calling"))
        let toggle = app.switches["protection.communityToggle"]
        app.scrollTo(toggle)
        XCTAssertEqual(toggle.value as? String, "0", "Community blocking is opt-in on a fresh install")
    }

    func testPrivacyScreenLinksPolicyAndOffersReset() {
        let app = XCUIApplication()
        app.launchArguments = ["--skip-onboarding", "--offline"]
        app.launch()

        app.tab("You").tap()
        app.buttons["settings.privacy"].tap()
        let usage = app.switches["toggle.usage"]
        XCTAssertTrue(usage.waitForExistence(timeout: 3))
        XCTAssertEqual(usage.value as? String, "0", "Usage statistics require opt-in")
        usage.tap()
        XCTAssertEqual(usage.value as? String, "1")
        let reset = app.buttons["privacy.resetID"]
        app.scrollTo(reset)
        XCTAssertTrue(reset.exists)
        XCTAssertTrue(app.links["privacy.policyLink"].exists || app.buttons["privacy.policyLink"].exists)
    }

    private func fill(_ identifier: String, with value: String, in app: XCUIApplication) {
        let field = app.textFields[identifier]
        XCTAssertTrue(field.waitForExistence(timeout: 2), "Expected \(identifier) to exist")
        field.tap()
        field.typeText(value)
    }
}
