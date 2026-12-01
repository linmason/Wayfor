import XCTest

/// Researcher-mode acceptance tests on the Simulator: AT1 (UI), AT12 and AT13 (build plan, Phase 3).
@MainActor
final class ResearcherFlowUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-WFPasscode", "000000"] + extra
        app.launch()
        return app
    }

    private func enterPasscode(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["passcode.title"].waitForExistence(timeout: 5))
        for _ in 0 ..< 6 { app.buttons["passcode.key.0"].tap() }
    }

    /// Scrolls until the element is on screen: lists don't create rows that are off it.
    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = false) -> XCUIElement {
        for _ in 0 ..< 6 where !(element.exists && element.isHittable) {
            up ? app.swipeDown() : app.swipeUp()
        }
        return element
    }

    private func openResearcher(_ app: XCUIApplication) {
        let logo = app.descendants(matching: .any)["start.logo"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10))
        logo.press(forDuration: 3.5)
        enterPasscode(app)
        XCTAssertTrue(app.navigationBars["Researcher"].waitForExistence(timeout: 5))
    }

    // MARK: AT1, in the app

    func testPackValidationMessages() {
        let cases: [(pack: String, name: String, code: String?)] = [
            ("oslo-dev", "Oslo development site", nil),
            ("broken/no-main", "Broken pack: no-main (expects E-NO-MAIN)", "E-NO-MAIN"),
            ("broken/no-rejoin", "Broken pack: no-rejoin (expects E-NO-REJOIN)", "E-NO-REJOIN"),
            ("broken/dp-beyond-snap", "Broken pack: dp-beyond-snap (expects E-DP-FAR)", "E-DP-FAR"),
            ("broken/dest-far", "Broken pack: dest-far (expects E-DEST-FAR)", "E-DEST-FAR"),
            ("broken/no-decision", "Broken pack: no-decision (expects E-NO-DECISION)", "E-NO-DECISION"),
        ]
        for c in cases {
            let app = launch(["-WFInstallPack", c.pack])
            openResearcher(app)
            app.buttons["researcher.packs"].tap()
            let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", c.name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(c.pack) is listed")
            row.tap()
            if let code = c.code {
                XCTAssertTrue(app.descendants(matching: .any)["issue.\(code)"].waitForExistence(timeout: 5), "\(c.pack) shows \(code)")
                XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Blocked'")).firstMatch.exists)
                XCTAssertFalse(app.buttons["pack.activate"].exists, "a blocked pack can't be used")
            } else {
                XCTAssertTrue(app.staticTexts["Valid: no errors or warnings"].waitForExistence(timeout: 5))
            }
            app.terminate()
        }
    }

    // MARK: AT12, the leg panel

    func testEveryPanelActionLogsWozAndFlagsTheLegAssisted() {
        let app = launch(["-WFInstallPack", "oslo-dev", "-WFAutoSim", "A-out", "1", "-WFUITestGate"])
        XCTAssertTrue(app.descendants(matching: .any)["leg.simulated"].waitForExistence(timeout: 10))
        app.descendants(matching: .any)["leg.gate"].press(forDuration: 3.5)
        enterPasscode(app)
        XCTAssertTrue(app.navigationBars["Leg panel"].waitForExistence(timeout: 5))

        // The flag first: any action flags the leg, after which the flag button is disabled.
        for id in ["panel.assist", "panel.advance", "panel.line.alt-park", "panel.cue", "panel.hold", "panel.release"] {
            let button = reveal(app.buttons[id], in: app)
            XCTAssertTrue(button.exists, id)
            button.tap()
        }
        let assisted = reveal(app.descendants(matching: .any)["panel.assisted"], in: app, up: true)
        XCTAssertTrue(assisted.label.contains("Yes") || (assisted.value as? String) == "Yes", "assisted: \(assisted.label)")
        let count = reveal(app.descendants(matching: .any)["panel.wozCount"], in: app, up: true)
        XCTAssertTrue(count.label.contains("6") || (count.value as? String) == "6", "six fallback actions: \(count.label)")

        reveal(app.buttons["panel.endStopped"], in: app).tap()
        XCTAssertTrue(app.navigationBars["Researcher"].waitForExistence(timeout: 5))
        app.buttons["researcher.testRuns"].tap()
        app.cells.firstMatch.tap()
        let woz = app.descendants(matching: .any)["run.count.woz"]
        XCTAssertTrue(woz.waitForExistence(timeout: 5))
        XCTAssertTrue(woz.label.contains("6") || (woz.value as? String) == "6", "the log holds six woz lines: \(woz.label)")
        XCTAssertTrue(app.descendants(matching: .any)["run.count.leg_end"].exists)
    }

    // MARK: AT13, participant mode is closed

    func testParticipantModeHasNoWayOutWithoutThePasscode() {
        let app = launch(["-WFInstallPack", "oslo-dev", "-WFAutoSim", "B-out", "1"])
        XCTAssertTrue(app.descendants(matching: .any)["leg.simulated"].waitForExistence(timeout: 10))
        // Every button in every participant view only changes view, and none leads out.
        assertOnlyParticipantButtons(app, in: "overview")
        app.buttons["north"].tap()
        app.buttons["compass-btn"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["participant.compass"].waitForExistence(timeout: 5))
        assertOnlyParticipantButtons(app, in: "compass mode")
        app.buttons["compass-btn"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["participant.overview"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bubble.'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["participant.next_turns"].waitForExistence(timeout: 5))
        assertOnlyParticipantButtons(app, in: "the next turns")
        app.buttons["back-btn"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["participant.overview"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["passcode.title"].exists)
        XCTAssertEqual(app.textFields.count + app.searchFields.count, 0, "and no search")
        // One finger in the corner, long, does nothing without the test gate.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.1)).press(forDuration: 4)
        XCTAssertFalse(app.staticTexts["passcode.title"].waitForExistence(timeout: 2))
        // Taps and swipes anywhere don't leave the walk.
        app.swipeUp()
        app.swipeLeft()
        app.tap()
        XCTAssertTrue(app.descendants(matching: .any)["leg.simulated"].exists)
        XCTAssertFalse(app.navigationBars["Researcher"].exists)
    }

    /// Every button a participant can reach is one of the views' own: bubbles, north, compass
    /// mode and back (spec §4). Mapbox's hidden ornaments (compass, attribution) stay in the
    /// element tree but can't be touched.
    private func assertOnlyParticipantButtons(_ app: XCUIApplication, in view: String) {
        let allowed: Set<String> = ["north", "compass-btn", "back-btn"]
        for button in app.buttons.allElementsBoundByIndex where button.isHittable {
            let id = button.identifier
            XCTAssertTrue(allowed.contains(id) || id.hasPrefix("bubble."),
                          "unexpected button '\(id)' '\(button.label)' at \(button.frame) in \(view)")
        }
    }

    func testCancellingThePasscodeReturnsToTheWalk() {
        let app = launch(["-WFInstallPack", "oslo-dev", "-WFAutoSim", "B-out", "1", "-WFUITestGate"])
        XCTAssertTrue(app.descendants(matching: .any)["leg.simulated"].waitForExistence(timeout: 10))
        app.descendants(matching: .any)["leg.gate"].press(forDuration: 3.5)
        XCTAssertTrue(app.staticTexts["passcode.title"].waitForExistence(timeout: 5))
        for _ in 0 ..< 6 { app.buttons["passcode.key.1"].tap() }
        XCTAssertFalse(app.navigationBars["Leg panel"].waitForExistence(timeout: 2), "a wrong passcode opens nothing")
        app.buttons["passcode.cancel"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["leg.simulated"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Leg panel"].exists)
    }
}
