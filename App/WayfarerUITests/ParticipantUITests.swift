import XCTest

/// AT17: every view change (spec §4.5) completes when released past two thirds or flicked, springs
/// back otherwise, returns to the view it came from, and logs one `view` event. The events are
/// read from the on-screen log that `-WFUITestLog` shows.
@MainActor
final class ParticipantUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-WFPasscode", "000000", "-WFInstallPack", "oslo-dev", "-WFAutoSim", "A-out", "1",
                               "-WFRenderer", "plain", "-WFUITestLog"]
        app.launch()
        XCTAssertTrue(screen(.overview).waitForExistence(timeout: 15), "the walk starts in the overview")
    }

    // MARK: Overview ⇄ next turns (T2)

    func testBubbleTapAndBackButton() {
        nextTurnBubble().tap()
        expectView(.nextTurns, log: ["overview>next_turns:tap"])
        app.buttons["back-btn"].tap()
        expectView(.overview, log: ["overview>next_turns:tap", "next_turns>overview:back"])
    }

    func testSwipeUpPastTwoThirdsReturnsToTheOverview() {
        openNextTurnsFromOverview()
        drag(from: 0.80, to: 0.36, flick: false)   // 0.44 of the height: past ⅔ of the half-screen swipe
        expectView(.overview, log: ["overview>next_turns:tap", "next_turns>overview:swipe"])
    }

    func testShortSwipeUpSpringsBackAndLogsNothing() {
        openNextTurnsFromOverview()
        drag(from: 0.80, to: 0.65, flick: false)   // 0.15 of the height: under ⅔ of the swipe
        expectStays(.nextTurns, log: ["overview>next_turns:tap"])
    }

    func testFlickUpReturnsToTheOverview() {
        openNextTurnsFromOverview()
        // 0.2 of the height: under ⅔ of the swipe, but long enough for XCUITest to reach flick speed.
        drag(from: 0.80, to: 0.60, flick: true)
        expectView(.overview, log: ["overview>next_turns:tap", "next_turns>overview:swipe"])
    }

    // MARK: Overview ⇄ compass mode, compass ⇄ next turns (T3)

    func testCompassButtonOpensAndClosesCompassMode() {
        app.buttons["compass-btn"].tap()
        expectView(.compass, log: ["overview>compass:tap"])
        XCTAssertTrue(app.descendants(matching: .any)["compass.arrow"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["compass.sheet"].exists)
        app.buttons["compass-btn"].tap()
        expectView(.overview, log: ["overview>compass:tap", "compass>overview:tap"])
    }

    #if targetEnvironment(simulator)
    /// The Simulator has no compass: the Debug slider turns compass mode instead (build plan).
    func testHeadingSliderTurnsCompassMode() {
        openCompass()
        let slider = app.sliders["debug.heading"]
        XCTAssertTrue(slider.isHittable, "slider at \(slider.frame) on a \(app.frame) screen")
        // XCUITest's adjust lands near the position, not on it.
        slider.adjust(toNormalizedSliderPosition: 0.25)
        let readout = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Heading '")).firstMatch
        XCTAssertTrue(readout.waitForExistence(timeout: 2))
        let degrees = Int(readout.label.dropFirst("Heading ".count).dropLast()) ?? -1
        XCTAssertTrue((70 ... 110).contains(degrees), "heading \(readout.label) after moving the slider a quarter")
    }
    #endif

    func testPullPastTwoThirdsOpensNextTurnsAndBackReturnsToCompass() {
        openCompass()
        drag(from: 0.20, to: 0.62, flick: false)   // 0.42 of the height: past ⅔ of the pull
        expectView(.nextTurns, log: ["overview>compass:tap", "compass>next_turns:pull"])
        app.buttons["back-btn"].tap()
        expectView(.compass, log: ["overview>compass:tap", "compass>next_turns:pull", "next_turns>compass:back"])
    }

    func testShortPullSpringsBackAndLogsNothing() {
        openCompass()
        drag(from: 0.20, to: 0.36, flick: false)
        expectStays(.compass, log: ["overview>compass:tap"])
    }

    func testFlickDownOpensNextTurnsAndSwipeUpReturnsToCompass() {
        openCompass()
        // 0.18 of the height: under ⅔ of the pull, but long enough to reach flick speed.
        drag(from: 0.20, to: 0.38, flick: true)
        expectView(.nextTurns, log: ["overview>compass:tap", "compass>next_turns:pull"])
        drag(from: 0.80, to: 0.36, flick: false)
        expectView(.compass, log: ["overview>compass:tap", "compass>next_turns:pull", "next_turns>compass:swipe"])
    }

    func testDraggingTheMapDoesNothing() {
        // Only the pull from the sheet and the swipe up in the next turns change views.
        drag(from: 0.30, to: 0.75, flick: false)
        drag(from: 0.75, to: 0.30, flick: true)
        expectStays(.overview, log: [])
    }

    // MARK: Helpers

    private enum View: String {
        case overview, nextTurns = "next_turns", compass
    }

    private func screen(_ view: View) -> XCUIElement {
        app.descendants(matching: .any)["participant.\(view.rawValue)"]
    }

    /// The upcoming decision point's bubble: the biggest one.
    private func nextTurnBubble() -> XCUIElement {
        let bubbles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bubble.'"))
        XCTAssertTrue(bubbles.firstMatch.waitForExistence(timeout: 10))
        return bubbles.allElementsBoundByIndex.max { $0.frame.width < $1.frame.width }!
    }

    private func openNextTurnsFromOverview() {
        nextTurnBubble().tap()
        expectView(.nextTurns, log: ["overview>next_turns:tap"])
    }

    private func openCompass() {
        app.buttons["compass-btn"].tap()
        expectView(.compass, log: ["overview>compass:tap"])
        #if targetEnvironment(simulator)
        XCTAssertTrue(app.sliders["debug.heading"].exists, "the Simulator's stand-in for the compass")
        #endif
    }

    /// A vertical drag in the middle of the screen, from and to fractions of its height. Slow drags
    /// pause before letting go, so they end slowly; flicks let go moving fast. XCUITest's drags
    /// arrive at well under the speed asked for, so the flick asks for a lot.
    private func drag(from: CGFloat, to: CGFloat, flick: Bool) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to))
        if flick {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(6000), thenHoldForDuration: 0)
        } else {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0.4)
        }
    }

    private var viewLog: [String] {
        let log = app.staticTexts["debug.viewLog"]
        guard log.exists else { return [] }
        return log.label.split(separator: " ").map(String.init)
    }

    private func expectView(_ view: View, log: [String], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(screen(view).waitForExistence(timeout: 5), "now in \(view)", file: file, line: line)
        let deadline = Date().addingTimeInterval(5)
        while viewLog != log && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        XCTAssertEqual(viewLog, log, file: file, line: line)
    }

    /// After a spring-back: still in the same view, and nothing more logged.
    private func expectStays(_ view: View, log: [String], file: StaticString = #filePath, line: UInt = #line) {
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertTrue(screen(view).exists, "still in \(view)", file: file, line: line)
        XCTAssertEqual(viewLog, log, file: file, line: line)
    }
}
