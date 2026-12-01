import XCTest

extension XCUIApplication {
    /// Tab buttons live in a tab bar on iPhone and in the top tab strip on iPad.
    func tab(_ name: String) -> XCUIElement {
        let inBar = tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 2) { return inBar }
        return buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    func scrollTo(_ element: XCUIElement, attempts: Int = 6) {
        for _ in 0..<attempts where !(element.exists && element.isHittable) {
            swipeUp()
        }
    }
}
