import XCTest

/// The researcher gate (spec §8, a first slice of AT13).
@MainActor
final class GateUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-WFPasscode", "000000"]
        app.launch()
        return app
    }

    func testStartScreenShowsNoResearcherControls() {
        let app = launch()
        XCTAssertTrue(app.otherElements["start.logo"].waitForExistence(timeout: 5) || app.images["start.logo"].exists)
        XCTAssertFalse(app.buttons["researcher.diagnostics"].exists)
        XCTAssertFalse(app.navigationBars["Researcher"].exists)
    }

    func testShortPressDoesNotOpenThePasscode() {
        let app = launch()
        let logo = app.descendants(matching: .any)["start.logo"]
        XCTAssertTrue(logo.waitForExistence(timeout: 5))
        logo.press(forDuration: 1.0)
        XCTAssertFalse(app.staticTexts["passcode.title"].waitForExistence(timeout: 2))
    }

    func testWrongPasscodeStaysOut() {
        let app = launch()
        openPasscode(app)
        enter("123456", in: app)
        XCTAssertTrue(app.staticTexts["Wrong passcode"].waitForExistence(timeout: 3))
        app.buttons["passcode.cancel"].tap()
        XCTAssertFalse(app.navigationBars["Researcher"].exists)
    }

    func testRightPasscodeOpensResearcherMode() {
        let app = launch()
        openPasscode(app)
        enter("000000", in: app)
        XCTAssertTrue(app.navigationBars["Researcher"].waitForExistence(timeout: 5))
        app.buttons["researcher.diagnostics"].tap()
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["researcher.lock"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["start.logo"].waitForExistence(timeout: 5))
    }

    private func openPasscode(_ app: XCUIApplication) {
        let logo = app.descendants(matching: .any)["start.logo"]
        XCTAssertTrue(logo.waitForExistence(timeout: 5))
        logo.press(forDuration: 3.3)
        XCTAssertTrue(app.staticTexts["passcode.title"].waitForExistence(timeout: 3))
    }

    private func enter(_ code: String, in app: XCUIApplication) {
        for digit in code {
            app.buttons["passcode.key.\(digit)"].tap()
        }
    }
}
