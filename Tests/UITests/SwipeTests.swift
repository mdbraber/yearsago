import XCTest

/// Swipes through the years like a person would, in the Simulator's sample
/// library (scripts/stamp-photo.swift): 8 items last year, then 2, 3, 5, 7
/// and 11 years ago.
@MainActor
final class SwipeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// The day the sample library's photos were taken on, in earlier years,
    /// so the tests see the same photos whatever day they run.
    private static let sampleDay = "2026-12-27"
    private static let sampleDate = DateComponents(calendar: .current, year: 2026, month: 12, day: 27).date!

    private func open(_ link: String) {
        app.launchArguments = ["-YALink", link, "-YADate", Self.sampleDay]
        app.launch()
    }

    /// The element on screen whose label contains `text`.
    private func onScreen(_ text: String, timeout: TimeInterval = 5) -> Bool {
        let element = app.descendants(matching: .any)
            // "3 of 8" is the year label's value (for VoiceOver), not a label.
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
            .firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.isHittable { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    func testLastYearPhotosThenOlderYears() {
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of 8", timeout: 15), "starts on last year's first photo")
        for n in 2...8 {
            app.swipeLeft()
            XCTAssertTrue(onScreen("\(n) of 8"), "photo \(n) after swiping left")
        }
        app.swipeLeft()
        XCTAssertTrue(onScreen("2 years ago"), "older years follow last year's photos")
        XCTAssertTrue(onScreen("1 of "), "one at a time, from its first photo")
        app.swipeRight()
        XCTAssertTrue(onScreen("8 of 8"), "swiping back returns to last year's last photo")
        // Swiping down shows last year's grid, and from there the start screen.
        app.swipeDown()
        XCTAssertFalse(onScreen("Then & Now", timeout: 2), "no single photo any more")
        XCTAssertTrue(onScreen("1 year ago"), "last year's grid")
        app.swipeDown()
        XCTAssertTrue(onScreen("Watch everything"), "swiping down on a grid goes back to the start screen")
    }

    func testOpensOnOlderYearAndSwipesOn() {
        open("yearsago://year/5")
        XCTAssertTrue(onScreen("5 years ago", timeout: 15), "opens on the chosen year")
        app.swipeLeft()
        XCTAssertTrue(onScreen("7 years ago"))
        app.swipeLeft()
        XCTAssertTrue(onScreen("11 years ago"))
        app.swipeRight()
        app.swipeRight()
        XCTAssertTrue(onScreen("5 years ago"))
    }

    func testOlderYearPhotosSwipeWithinTheYear() {
        open("yearsago://year/7")
        XCTAssertTrue(onScreen("7 years ago", timeout: 15))
        // Neighbouring pages are loaded too; tap the first photo that's on screen.
        let tiles = app.buttons.matching(NSPredicate(format: "label == 'Photo'"))
        let visible = (0..<tiles.count).map { tiles.element(boundBy: $0) }.first { $0.isHittable }
        XCTAssertNotNil(visible, "a photo in the grid")
        visible?.tap()
        XCTAssertTrue(onScreen("1 of 8"), "one at a time")
        app.swipeLeft()
        XCTAssertTrue(onScreen("2 of 8"), "swiping sideways goes through this year's photos")
        app.swipeRight()
        XCTAssertTrue(onScreen("1 of 8"), "and back")
        // Tapping the photo goes back to the grid (a tap while the photos
        // are still sliding first settles on a whole photo).
        sleep(1)
        app.tap()
        XCTAssertTrue(onScreen("7 photos"), "back to the grid")
        app.swipeLeft()
        XCTAssertTrue(onScreen("11 years ago"), "from the grid, swiping moves to the next year")
    }

    func testSinglePhotosGoOnIntoTheNextYear() {
        // yearsago://year/7/7 opens the last of that year's 8 photos one at a time.
        open("yearsago://year/7/7")
        XCTAssertTrue(onScreen("8 of 8", timeout: 15), "the last photo of 7 years ago")
        app.swipeLeft()
        XCTAssertTrue(onScreen("11 years ago"), "swiping on goes to the next year")
        XCTAssertTrue(onScreen("1 of "), "its first photo, still one at a time")
        app.swipeRight()
        XCTAssertTrue(onScreen("8 of 8"), "and back into the year before")
    }

    func testSwipingFromStartScreenAndBack() {
        open("yearsago://today")
        XCTAssertTrue(onScreen("Watch everything", timeout: 15), "start screen")
        app.swipeLeft()
        XCTAssertTrue(onScreen("1 of 8"), "swiping forward on the start screen opens the photos")
        app.swipeRight()
        XCTAssertTrue(onScreen("Watch everything"), "swiping back from the first photo returns to the start screen")
    }

    func testShareCardWithMessage() {
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of 8", timeout: 15))
        app.buttons["Share"].firstMatch.tap()
        app.buttons["Share as a card"].firstMatch.tap()
        let message = app.textFields["Message"].firstMatch.exists ? app.textFields["Message"].firstMatch : app.textViews["Message"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10), "message field on the card preview")
        message.tap()
        message.typeText("Fun day out!")
        XCTAssertTrue(app.buttons["Card options"].exists, "options next to the message field")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "share-card"
        shot.lifetime = .keepAlways
        add(shot)

        // The message can go on the photo or below it instead.
        app.buttons["Done"].firstMatch.tap()
        for place in ["On the photo", "Below the photo", "Above the photo"] {
            app.buttons["Card options"].tap()
            app.buttons["Message"].firstMatch.tap()
            let choice = app.buttons[place].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 3), "\(place) in the card options")
            choice.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let placed = XCTAttachment(screenshot: app.screenshot())
            placed.name = "share-card-\(place)"
            placed.lifetime = .keepAlways
            add(placed)
        }

        // Each look as the card's style.
        for style in ["Sunset", "Midnight", "Bold outlines", "Same as the app"] {
            app.buttons["Card options"].tap()
            app.buttons["Style"].firstMatch.tap()
            let choice = app.buttons[style].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 3), "\(style) in the card styles")
            choice.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let styled = XCTAttachment(screenshot: app.screenshot())
            styled.name = "style-\(style)"
            styled.lifetime = .keepAlways
            add(styled)
        }
    }

    func testSwipingDownOnAPhotoGoesBackToTheGrid() {
        open("yearsago://year/7/2")
        XCTAssertTrue(onScreen("3 of 8", timeout: 15), "a photo from 7 years ago, one at a time")
        app.swipeUp()
        XCTAssertTrue(onScreen("3 of 8"), "swiping up does nothing")
        app.swipeDown()
        XCTAssertFalse(onScreen("Then & Now", timeout: 2), "no single photo any more")
        XCTAssertTrue(onScreen("7 years ago"), "still on that year, now its grid")
    }

    func testTappingPhotosOnStartScreenOpensThem() {
        open("yearsago://today")
        let photos = app.buttons["Show the photos"]
        XCTAssertTrue(photos.waitForExistence(timeout: 15))
        photos.tap()
        // The front photo is a random one of the day: a single photo opens,
        // and the year label tells which ("3 of 8").
        XCTAssertTrue(onScreen(" of "), "opens the front photo")
    }

    func testEveryYearHasItsOwnButton() {
        open("yearsago://today")
        // Year buttons are labelled "N years ago, M memories", one per year,
        // in a row that scrolls sideways.
        XCTAssertTrue(onScreen("1 year ago,", timeout: 15), "newest year shown")
        XCTAssertTrue(onScreen("3 years ago,"), "years in between shown too")
        let oldest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "11 years ago,")).firstMatch
        XCTAssertTrue(oldest.waitForExistence(timeout: 5), "oldest year has a button")
        // Scroll the row until the oldest year is on screen.
        let newest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "1 year ago,")).firstMatch
        for _ in 0..<3 where oldest.frame.maxX > app.frame.maxX {
            newest.exists ? newest.swipeLeft() : oldest.swipeLeft()
        }
        oldest.tap()
        XCTAssertTrue(onScreen("11 years ago"), "opens that year")
    }

    func testTappingTheYearShowsAllYears() {
        open("yearsago://year/3")
        XCTAssertTrue(onScreen("3 years ago", timeout: 15))
        app.buttons.matching(NSPredicate(format: "label CONTAINS '3 years ago'")).firstMatch.tap()
        let start = app.buttons["Start screen"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 3), "the list of years opens")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "year-chooser"; shot.lifetime = .keepAlways; add(shot)
        // Tap where it is on screen.
        // The wheel shows the year and its photo count.
        let eleven = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '2015'")).firstMatch
        eleven.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Start screen"].waitForNonExistence(timeout: 3), "the list closes")
        XCTAssertTrue(onScreen("11 years ago"), "on the chosen year")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS '11 years ago'")).firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 3), "opens again on the new year")
        // Tapping beside the labels closes the list.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 3), "a tap beside the labels closes it")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '11 years ago'")).firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        // The wheel opens on 11 years ago; scroll up to the start screen.
        app.swipeDown()
        app.swipeDown()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(onScreen("Watch everything"), "back on the start screen")
    }

    func testCalendarShowsOpenedDays() {
        // Looking at a photo for a second counts as opening today.
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of ", timeout: 15))
        sleep(2)
        app.terminate()
        open("yearsago://today")
        app.buttons["Pick a date"].firstMatch.tap()
        XCTAssertTrue(onScreen("days opened", timeout: 5), "the month's count")
        let today = Self.sampleDate.formatted(.dateTime.day().month(.wide))
        // The day's cell, not the header above ("27 December, 2026").
        let cell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@",
                                                    "\(today), ", " watched")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 15), "today shows it watched, in part or all")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "calendar"
        shot.lifetime = .keepAlways
        add(shot)
        // Only the past: no next month, and tomorrow is greyed out.
        XCTAssertFalse(app.buttons["Next month"].isEnabled, "no months ahead")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Self.sampleDate)!
        let tomorrowName = tomorrow.formatted(.dateTime.day().month(.wide))
        if Calendar.current.isDate(tomorrow, equalTo: Self.sampleDate, toGranularity: .month) {
            XCTAssertFalse(app.buttons[tomorrowName].firstMatch.isEnabled, "tomorrow can't be picked")
        }
        // Tapping a day opens it at once.
        app.buttons["Previous month"].tap()
        let lastMonth = Calendar.current.date(byAdding: .month, value: -1, to: Self.sampleDate)!
        var parts = Calendar.current.dateComponents([.year, .month], from: lastMonth)
        parts.day = 15
        let pick = Calendar.current.date(from: parts)!
        let pickName = pick.formatted(.dateTime.day().month(.wide))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", pickName)).firstMatch.tap()
        XCTAssertTrue(onScreen(pickName, timeout: 15), "the start screen shows that day")
    }

    func testTappingThePlaceShowsAMap() {
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of ", timeout: 15))
        // Find a photo with a place.
        let pill = app.buttons["PlacePill"].firstMatch
        for _ in 0..<8 where !pill.waitForExistence(timeout: 3) { app.swipeLeft() }
        XCTAssertTrue(pill.exists, "a photo with a place")
        pill.tap()
        XCTAssertTrue(onScreen("Open in Maps", timeout: 10), "a map of where it was taken")
        sleep(4)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "photo-map"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(onScreen(" of "), "back on the photo")
    }

    func testFirstTapOnTheHeartCounts() {
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of ", timeout: 15))
        sleep(2)
        let add = app.buttons["Add to favourites"].firstMatch
        let remove = app.buttons["Remove from favourites"].firstMatch
        // Start from a photo that isn't a favourite.
        if remove.exists { remove.tap(); XCTAssertTrue(add.waitForExistence(timeout: 5)) ; sleep(3) }
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 2), "the first tap makes it a favourite")
        sleep(4)
        XCTAssertTrue(remove.exists, "and it stays a favourite")
        remove.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 2), "the next tap undoes it")
        sleep(4)
        XCTAssertTrue(add.exists, "and that stays too")
    }

    func testTappingTheSidesAndMiddleOfAPhoto() {
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of 8", timeout: 15))
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)).tap()
        XCTAssertTrue(onScreen("2 of 8"), "the right side goes on")
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.45)).tap()
        XCTAssertTrue(onScreen("1 of 8"), "the left side goes back")
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertFalse(onScreen("Then & Now", timeout: 2), "the middle goes back to the grid, like swiping down")
        XCTAssertTrue(onScreen("1 year ago"), "last year's grid")
    }

    func testWalkthroughFromSettings() {
        open("yearsago://settings")
        let button = app.buttons["Show the walkthrough"].firstMatch
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        button.tap()
        XCTAssertTrue(onScreen("This day, years ago", timeout: 5), "first page")
        for n in 1...6 {
            sleep(2)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "walkthrough-\(n)"
            shot.lifetime = .keepAlways
            add(shot)
            if n < 6 { app.buttons["Next"].tap() }
        }
        app.buttons["Get started"].tap()
        XCTAssertTrue(onScreen("Show the walkthrough"), "back in Settings")
    }

    func testTappingQuicklyThroughAYearFillsItsCircle() {
        open("yearsago://year/1")
        XCTAssertTrue(onScreen("1 of 8", timeout: 15))
        // Every photo, about half a second each.
        for _ in 1..<8 {
            usleep(600_000)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)).tap()
        }
        XCTAssertTrue(onScreen("8 of 8"))
        sleep(1)
        // The other years through their grids.
        app.swipeDown()
        for _ in 0..<6 { app.swipeLeft(); sleep(1) }
        app.terminate()
        open("yearsago://calendar")
        let today = Self.sampleDate.formatted(.dateTime.day().month(.wide))
        XCTAssertTrue(onScreen("\(today), all watched", timeout: 15), "a full circle for today")
    }

    func testEveryTileInAGridOpensItsOwnPhoto() {
        open("yearsago://year/7")
        XCTAssertTrue(onScreen("7 years ago", timeout: 15))
        sleep(1)
        // The tiles of this page only (neighbouring pages lie off screen).
        let screen = app.frame
        let frames = app.buttons.matching(NSPredicate(format: "label == 'Photo' OR label BEGINSWITH 'Video'"))
            .allElementsBoundByIndex.map(\.frame)
            .filter { $0.minX >= 0 && $0.maxX <= screen.width && $0.minY > 100 && $0.maxY <= screen.height }
        XCTAssertGreaterThan(frames.count, 2, "tiles on screen")
        for (n, frame) in frames.enumerated() {
            // Near the left edge, where the tile before it could reach.
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.minX + frame.width * 0.12, dy: frame.midY)).tap()
            XCTAssertTrue(onScreen("\(n + 1) of 8"), "tile \(n + 1) opens its own photo")
            app.swipeDown()
            sleep(1)
        }
    }
}
