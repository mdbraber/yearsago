import XCTest

/// Screenshots for yearsago.org of things a link can't open: the share card
/// and the widget on the Home Screen. Runs only when asked for:
///   TEST_RUNNER_YA_WEB_SHOTS=1 xcodebuild test ... -only-testing:YearsagoUITests/WebsiteShots
@MainActor
final class WebsiteShots: XCTestCase {
    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["YA_WEB_SHOTS"] != nil, "website screenshots only")
        continueAfterFailure = false
    }

    private func keep(_ name: String, _ screenshot: XCUIScreenshot) {
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testShareCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
                               "-YADate", "2026-12-27", "-YALink", "yearsago://year/1/0"]
        app.launch()
        let share = app.buttons["Share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 20))
        share.tap()
        app.buttons["Share as a card"].firstMatch.tap()
        let field = app.textFields["Message"].firstMatch.exists ? app.textFields["Message"].firstMatch : app.textViews["Message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("First snow of the year!\n")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        keep("share-card", app.screenshot())
    }

    func testWidgetOnHomeScreen() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        // Edit mode: long press an empty spot, then Edit > Add Widget.
        let search = springboard.searchFields.firstMatch
        for _ in 0..<4 where !search.exists {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 2)
            let edit = springboard.buttons["Edit"].firstMatch
            if edit.waitForExistence(timeout: 3) { edit.tap() }
            let add = springboard.buttons["Add Widget"].firstMatch
            if add.waitForExistence(timeout: 3) { add.tap() }
            _ = search.waitForExistence(timeout: 3)
        }
        keep("gallery", springboard.screenshot())
        XCTAssertTrue(search.waitForExistence(timeout: 5), "widget gallery search")
        search.tap()
        search.typeText("YearsAgo")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        keep("search", springboard.screenshot())
        let result = springboard.cells.containing(NSPredicate(format: "label CONTAINS[c] 'YearsAgo'")).firstMatch
        let resultOther = springboard.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] 'YearsAgo'")).element(boundBy: 0)
        if result.waitForExistence(timeout: 3) { result.tap() } else { resultOther.tap() }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        // Sizes are pages: small, medium, large. YA_WIDGET_PAGE picks one.
        let page = Int(ProcessInfo.processInfo.environment["YA_WIDGET_PAGE"] ?? "") ?? 1
        for _ in 0..<page { springboard.swipeLeft(); RunLoop.current.run(until: Date().addingTimeInterval(0.6)) }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        keep("sizes", springboard.screenshot())
        // Its label starts with a space (" Add Widget").
        let addWidget = springboard.buttons.matching(NSPredicate(format: "label ENDSWITH 'Add Widget' AND label BEGINSWITH ' '")).firstMatch
        XCTAssertTrue(addWidget.waitForExistence(timeout: 5))
        addWidget.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 3) { done.tap() }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCUIDevice.shared.press(.home)   // to the first page
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        keep("home-widget", springboard.screenshot())
    }

    func testPlacesYearPills() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
                               "-YADate", "2026-12-27", "-YALink", "yearsago://places"]
        app.launch()
        let pill = app.buttons["2019"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 20), "year pills in the places list")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        keep("places", app.screenshot())
        pill.tap()
        let year = app.buttons.matching(NSPredicate(format: "label CONTAINS '7 years ago'")).firstMatch
        XCTAssertTrue(year.waitForExistence(timeout: 5), "opens 2019")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        keep("places-opened", app.screenshot())
    }

    func testThenNowLayouts() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
                               "-YADate", "2026-12-27", "-YALink", "yearsago://thennow/1/3/4"]
        app.launch()
        let layout = app.buttons["Layout"].firstMatch
        XCTAssertTrue(layout.waitForExistence(timeout: 20))
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        keep("layout-0", app.screenshot())
        // Drag the old photo (left half) to the left: its right side shows.
        let thenSpot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4))
        thenSpot.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        keep("layout-panned", app.screenshot())
        for n in 1...3 {
            layout.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            keep("layout-\(n)", app.screenshot())
        }
    }

    /// Tapping a reminder opens the app (it used to crash). The test runner
    /// sends the notification with `xcrun simctl push` while this waits.
    func testTappingAReminder() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-YALink", "yearsago://settings"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Turn on the reminder and allow notifications.
        let toggle = app.switches["Notify me on days with memories"].firstMatch
        if toggle.waitForExistence(timeout: 15), (toggle.value as? String) == "0" {
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            let allow = springboard.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'On this day'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "the reminder shows")
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "the app opens")
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        XCTAssertEqual(app.state, .runningForeground, "and keeps running")
        keep("after-reminder", app.screenshot())
    }
}
