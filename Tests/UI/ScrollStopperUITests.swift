import XCTest

final class ScrollStopperUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }
    private func launch(_ arguments: String...) {
        app.launchArguments = ["--en"] + arguments
        app.launch()
    }
    private func tap(_ id: String) {
        let element = app.buttons[id]
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Missing action: \(id)")
        for _ in 0..<8 {
            if element.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, "Cannot reach action: \(id)")
        element.tap()
    }
    private func slideFocus(to fraction: CGFloat = 0.99) {
        let slider = app.buttons["focus.start"]
        let origin = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.065, dy: 0.5))
        let end = slider.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5))
        origin.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    func testFocusSlideCancelsAndStarts() {
        launch("--qa-focus")
        tap("home.focus")
        slideFocus(to: 0.56)
        XCTAssertTrue(app.buttons["focus.start"].isHittable)
        XCTAssertFalse(app.staticTexts["focus.active"].exists)
        slideFocus()
        XCTAssertTrue(app.staticTexts["focus.celebration"].exists)
        record("focus-slide-confirmation")
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 6))
    }

    func testFocusHoldDoesNotStart() {
        launch("--qa-focus")
        tap("home.focus")
        let start = app.buttons["focus.start"]
        start.tap()
        XCTAssertTrue(start.isHittable)
        XCTAssertFalse(app.staticTexts["focus.active"].exists)
        start.press(forDuration: 1.85)
        XCTAssertTrue(start.isHittable)
        XCTAssertFalse(app.staticTexts["focus.active"].exists)
    }

    private func record(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testFocusAllPickerKeepsCardStill() throws {
        #if targetEnvironment(simulator)
        launch("--qa-focus")
        #else
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_DEVICE_SCHEDULE_CHECK"] == "1")
        app.launch()
        #endif
        tap("home.focus")
        let start = app.buttons["focus.start"]
        let duration = app.buttons["focus.duration.custom"]
        let apps = app.buttons["focus.chooseApps"]
        let startFrame = start.frame
        let durationFrame = duration.frame
        let appsFrame = apps.frame
        XCTAssertEqual(appsFrame.height, durationFrame.height, accuracy: 1)
        record("focus-app-scope-before-all")
        tap("focus.chooseApps")
        tap("focus.pickAll")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "label IN %@", ["All blockable apps", "全部可屏蔽的 App"]
        )).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isEnabled)
        XCTAssertEqual(duration.frame, durationFrame)
        XCTAssertEqual(apps.frame, appsFrame)
        XCTAssertEqual(start.frame, startFrame)
        record("focus-all-apps")
    }

    func testFocusAppScopeLayoutFromOneToTen() throws {
        #if targetEnvironment(simulator)
        var baseline: CGRect?
        for count in 1...10 {
            app.launchEnvironment["DUCK_QA_FOCUS_APP_COUNT"] = String(count)
            app.launchEnvironment["DUCK_QA_FOCUS_APP_NAME"] = "rednote"
            launch("--qa-focus", "--qa-home-version", "4")
            tap("home.focus")
            let scope = app.buttons["focus.chooseApps"]
            let duration = app.buttons["focus.duration.custom"]
            let slider = app.buttons["focus.start"]
            XCTAssertTrue(scope.isHittable && slider.isHittable)
            XCTAssertEqual(scope.frame.height, duration.frame.height, accuracy: 1)
            if let baseline { XCTAssertEqual(slider.frame, baseline) }
            else { baseline = slider.frame }
            if count == 1 { XCTAssertTrue(scope.label.contains("rednote"), scope.label) }
            if count > 3 { XCTAssertTrue(scope.label.contains("+\(count - 3)"), scope.label) }
            record("focus-apps-\(count)")
        }
        #else
        throw XCTSkip("Uses simulated app selections.")
        #endif
    }

    func testBlockingAllKeepsDuckOnDutyOpen() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Requires live Screen Time shields.")
        #else
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_DEVICE_SCHEDULE_CHECK"] == "1")
        app.launch()
        tap("home.focus")
        tap("focus.chooseApps")
        tap("focus.pickAll")
        defer {
            app.terminate()
            app.launchArguments = ["--reset-manual-focus"]
            app.launch()
        }
        slideFocus()
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 8))
        #endif
    }

    func testFocusNowEntryAndTicketInspector() throws {
        #if targetEnvironment(simulator)
        launch("--qa-focus", "--qa-home-version", "4")
        #else
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_DEVICE_SCHEDULE_CHECK"] == "1")
        app.launch()
        try XCTSkipUnless(app.buttons["home.schedules"].waitForExistence(timeout: 5), "Home must be available.")
        #endif
        let focus = app.buttons["home.focus"]
        let schedules = app.buttons["home.schedules"]
        let settings = app.buttons["home.settings"]
        XCTAssertTrue(schedules.waitForExistence(timeout: 5) && focus.exists && settings.exists)
        XCTAssertEqual(schedules.frame.midY, focus.frame.midY, accuracy: 1)
        XCTAssertEqual(schedules.frame.midY, settings.frame.midY, accuracy: 1)
        XCTAssertLessThanOrEqual(focus.frame.maxX, schedules.frame.minX)
        XCTAssertLessThanOrEqual(schedules.frame.maxX, settings.frame.minX)
        XCTAssertGreaterThanOrEqual(schedules.frame.width, 44)
        XCTAssertGreaterThanOrEqual(schedules.frame.height, 44)
        record("home-schedule-entry")
        tap("home.schedules")
        XCTAssertTrue(app.buttons["schedules.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["focus.start"].exists)
        record("focus-schedules")
        if !app.buttons["schedule.template.0"].exists {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH '+' OR label BEGINSWITH '＋'")).firstMatch.tap()
        }
        tap("schedule.template.0")
        XCTAssertTrue(app.buttons["schedule.time"].isHittable)
        record("ticket-inspector")
        tap("schedule.back")
        if app.buttons["schedule.close"].exists { tap("schedule.close") }
        tap("schedules.close")

        tap("home.focus")
        XCTAssertTrue(app.buttons["focus.start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["focus.schedules"].exists)
        XCTAssertLessThan(app.buttons["focus.chooseApps"].frame.midY, app.buttons["focus.start"].frame.midY)
        record("focus-now-entry")
        tap("focus.duration.custom")
        let close = app.buttons["focus.custom.cancel"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    }

    func testScheduledFocusTemplates() {
        launch("--qa-focus")
        tap("home.schedules")
        for index in 0..<3 {
            let ticket = app.buttons["schedule.template.\(index)"]
            XCTAssertTrue(ticket.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(ticket.frame.height, 82)
        }
        XCTAssertTrue(app.staticTexts["Choose a template"].exists)
        XCTAssertTrue(app.staticTexts["Pick one, then edit and enable it."].exists)
        record("new-schedule-template-tickets")
        tap("schedule.template.1")
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Name"].value as? String, "Bedtime")
        let name = app.textFields["Name"]
        let pencil = app.buttons["schedule.rename"]
        XCTAssertTrue(pencil.isHittable)
        XCTAssertGreaterThanOrEqual(pencil.frame.minX, name.frame.maxX)
        XCTAssertLessThanOrEqual(pencil.frame.minX - name.frame.maxX, 8)
        XCTAssertLessThan(pencil.frame.midX, app.frame.midX)
        XCTAssertEqual(app.buttons["schedule.save"].label, "Enable schedule")
        XCTAssertFalse(app.buttons["schedule.close"].exists)
        XCTAssertFalse(app.buttons["schedule.more"].exists)
        tap("schedule.back")
        XCTAssertTrue(app.staticTexts["Choose a template"].exists)
        tap("schedule.template.1")
        record("bedtime-ticket")
        tap("schedule.time")
        record("schedule-both-times")
        let wheelsPerClock = app.pickerWheels.count / 2
        XCTAssertTrue([2, 3].contains(wheelsPerClock))
        app.pickerWheels.element(boundBy: wheelsPerClock + 1).adjust(toPickerWheelValue: "15")
        tap("schedule.time")
        XCTAssertTrue(app.buttons["schedule.time"].label.contains("15"))
        tap("schedule.repeat")
        for day in 1...7 { XCTAssertTrue(app.buttons["schedule.day.\(day)"].exists) }
        tap("schedule.day.2")
        XCTAssertFalse(app.buttons["schedule.day.2"].isSelected)
        record("repeat-weekday-dots")
        tap("Weekends")
        XCTAssertFalse(app.buttons["schedule.day.2"].exists)
        XCTAssertTrue(app.buttons["schedule.repeat"].label.contains("Weekends"))
        tap("schedule.repeat")
        tap("schedule.day.2")
        XCTAssertTrue(app.buttons["schedule.repeat.done"].isHittable)
        tap("schedule.repeat.done")
        XCTAssertFalse(app.buttons["schedule.day.2"].exists)
        XCTAssertTrue(app.buttons["schedule.repeat"].label.contains("Mon"))
        XCTAssertTrue(app.buttons["schedule.access"].exists)
        XCTAssertFalse(app.buttons["schedule.mode"].exists)
        XCTAssertFalse(app.buttons["Allow only selected apps"].exists)
    }

    func testScheduleClockSwipeAndCollapse() throws {
        #if targetEnvironment(simulator)
        launch("--qa-focus")
        #else
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_DEVICE_SCHEDULE_CHECK"] == "1")
        app.launch()
        #endif
        tap("home.schedules")
        if !app.buttons["schedule.template.0"].exists {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH '+' OR label BEGINSWITH '＋'")).firstMatch.tap()
        }
        tap("schedule.template.0")
        let ticket = app.buttons["schedule.time"]
        let before = ticket.label
        tap("schedule.time")
        let wheels = app.pickerWheels
        let minuteWheel = wheels.element(boundBy: 1)
        func drag(_ wheel: XCUIElement, up: Bool) {
            let bottom = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80))
            let top = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20))
            (up ? bottom : top).press(forDuration: 0.12, thenDragTo: up ? top : bottom)
        }
        drag(minuteWheel, up: true)
        let changed = ticket.label
        XCTAssertNotEqual(changed, before, "A real upward swipe must commit the new time")
        tap("schedule.time")
        XCTAssertEqual(wheels.count, 0)
        XCTAssertEqual(ticket.label, changed)
        tap("schedule.time")
        drag(minuteWheel, up: false)
        XCTAssertNotEqual(ticket.label, changed)
        let endWheel = wheels.element(boundBy: wheels.count / 2 + 1)
        let beforeEnd = ticket.label
        drag(endWheel, up: true)
        XCTAssertNotEqual(ticket.label, beforeEnd)
        record("ticket-clock-after-swipes")
        tap("schedule.time.done")
        XCTAssertEqual(wheels.count, 0)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let top = app.buttons["schedule.back"].frame.minY
        origin.withOffset(CGVector(dx: 28, dy: top - app.frame.minY - 30)).tap()
        XCTAssertTrue(app.buttons["schedule.template.0"].waitForExistence(timeout: 5))
    }

    #if targetEnvironment(simulator)
    func testSavedOvernightTicketShowsBothTimes() throws {
        launch("--qa-focus")
        tap("home.schedules")
        let ticket = app.buttons["schedule.ticket.92B535C6-96B0-4879-8250-E9DCB05033EC"]
        try XCTSkipUnless(ticket.waitForExistence(timeout: 4), "Needs the overnight schedule fixture.")
        XCTAssertTrue(ticket.label.contains("Bedtime") && ticket.label.contains("in 4 days"), ticket.label)
        XCTAssertTrue(ticket.label.contains("11:35") && ticket.label.contains("7:10"), ticket.label)
        record("overnight-ticket-up-next")
        ticket.swipeLeft()
        XCTAssertTrue(app.buttons["schedule.swipe.delete"].waitForExistence(timeout: 4))
        XCTAssertTrue(ticket.label.contains("Bedtime") && ticket.label.contains("in 4 days"), ticket.label)
        XCTAssertFalse(ticket.label.contains("11:35") || ticket.label.contains("7:10"), ticket.label)
        record("overnight-ticket-swiped")
    }

    func testSavedScheduleEditorFitsWithoutScrolling() throws {
        launch("--qa-focus")
        tap("home.schedules")
        let ticket = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'schedule.ticket.'")).firstMatch
        try XCTSkipUnless(ticket.waitForExistence(timeout: 3), "Needs a saved recurring schedule in the simulator.")
        let ticketID = ticket.identifier
        if ticketID == "schedule.ticket.DE9373C1-F5D1-4252-BD67-E89FAB2A0F1A" {
            XCTAssertTrue(ticket.label.contains("9:00") && ticket.label.contains("9:45"), ticket.label)
            XCTAssertTrue(ticket.label.contains("Blocks 4 apps"), ticket.label)
            XCTAssertLessThan(ticket.frame.height, 99)
        }
        record("saved-ticket-up-next")
        ticket.swipeLeft()
        let swipeDelete = app.buttons["schedule.swipe.delete"]
        XCTAssertTrue(swipeDelete.waitForExistence(timeout: 4) && swipeDelete.isHittable)
        XCTAssertTrue(app.buttons["schedule.swipe.skip"].isHittable)
        XCTAssertFalse(app.buttons["schedule.save"].exists)
        if ticketID == "schedule.ticket.DE9373C1-F5D1-4252-BD67-E89FAB2A0F1A" {
            XCTAssertTrue(ticket.label.contains("Deep work") && ticket.label.contains("Blocks 4 apps"), ticket.label)
            XCTAssertFalse(ticket.label.contains("9:00") || ticket.label.contains("9:45"), ticket.label)
        }
        record("saved-ticket-swiped")
        swipeDelete.tap()
        XCTAssertTrue(app.staticTexts["Delete this schedule?"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Deep work"].exists)
        record("schedule-delete-from-list")
        tap("schedule.delete.cancel")
        XCTAssertTrue(ticket.isHittable)
        ticket.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.50)).tap()
        let save = app.buttons["schedule.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertEqual(save.label, "Save changes")
        let back = app.buttons["schedule.back"]
        let more = app.buttons["schedule.more"]
        XCTAssertTrue(back.isHittable && more.isHittable)
        XCTAssertFalse(app.buttons["schedule.close"].exists)
        XCTAssertEqual(back.frame.midY, more.frame.midY, accuracy: 1)
        XCTAssertLessThan(app.frame.maxX - more.frame.midX, 70)
        let menuButtonBottom = more.frame.maxY
        let delete = app.buttons["schedule.menu.delete"]
        let enabled = app.descendants(matching: .any).matching(identifier: "schedule.enabled").firstMatch
        XCTAssertTrue(enabled.isHittable)
        XCTAssertGreaterThanOrEqual(save.frame.minY, enabled.frame.maxY - 1)
        let art = app.images["schedule.editor.duck"]
        XCTAssertTrue(art.exists)
        let artOrigin = art.frame.origin
        let titleOrigin = app.textFields["Name"].frame.origin
        let saveY = save.frame.midY
        XCTAssertFalse(delete.exists)
        let repeatRow = app.buttons["schedule.repeat"]
        let originalY = repeatRow.frame.midY
        app.buttons["schedule.access"].swipeUp(velocity: .slow)
        XCTAssertEqual(repeatRow.frame.midY, originalY, accuracy: 1)
        record("saved-schedule-one-page")
        tap("schedule.more")
        let skip = app.buttons["schedule.menu.skip"]
        XCTAssertTrue(delete.isHittable && skip.isHittable)
        XCTAssertEqual(skip.frame.minY, menuButtonBottom, accuracy: 14)
        record("saved-schedule-editor-menu")
        tap("schedule.menu.skip")
        tap("schedule.more")
        XCTAssertTrue(app.buttons["schedule.menu.skip"].label.contains("Undo skip"))
        tap("schedule.menu.skip")
        tap("schedule.more")
        tap("schedule.menu.delete")
        XCTAssertTrue(app.staticTexts["Delete this schedule?"].waitForExistence(timeout: 4))
        record("schedule-delete-from-editor")
        tap("schedule.delete.cancel")

        tap("schedule.time")
        XCTAssertTrue(save.isHittable && app.buttons["schedule.more"].isHittable && app.buttons["schedule.time.done"].isHittable)
        XCTAssertEqual(save.frame.midY, saveY, accuracy: 1)
        XCTAssertLessThanOrEqual(save.frame.maxY, app.frame.maxY)
        record("saved-schedule-time-one-page")
        tap("schedule.time.done")
        tap("schedule.repeat")
        for day in 1...7 { XCTAssertTrue(app.buttons["schedule.day.\(day)"].isHittable) }
        XCTAssertTrue(app.buttons["Weekends"].isHittable && save.isHittable)
        XCTAssertEqual(art.frame.origin, artOrigin)
        XCTAssertEqual(app.textFields["Name"].frame.origin, titleOrigin)
        XCTAssertEqual(save.frame.midY, saveY, accuracy: 1)
        record("saved-schedule-repeat-one-page")
        tap("schedule.time")
        XCTAssertFalse(app.buttons["schedule.day.2"].exists)
        XCTAssertTrue(app.buttons["schedule.time.done"].isHittable)
        tap("schedule.repeat")
        XCTAssertEqual(app.pickerWheels.count, 0)
        tap("Once")
        XCTAssertTrue(app.datePickers.firstMatch.isHittable && save.isHittable)
        XCTAssertEqual(art.frame.origin, artOrigin)
        XCTAssertEqual(save.frame.midY, saveY, accuracy: 1)
        record("saved-schedule-once-one-page")
        tap("schedule.repeat.done")
        XCTAssertFalse(app.datePickers.firstMatch.exists)
        record("saved-schedule-after-repeat-done")

        if ticketID == "schedule.ticket.DE9373C1-F5D1-4252-BD67-E89FAB2A0F1A" {
            enabled.tap()
            tap("schedule.save")
            XCTAssertTrue(ticket.waitForExistence(timeout: 5) && ticket.label.contains("Paused"))
            tap("+ New schedule")
            tap("schedule.template.0")
            tap("schedule.back")
            XCTAssertTrue(app.staticTexts["Choose a template"].isHittable)
            tap("schedule.close")
            ticket.swipeLeft()
            tap("schedule.swipe.delete")
            tap("schedule.delete.confirm")
            XCTAssertTrue(app.staticTexts["Choose a template"].waitForExistence(timeout: 5))
        }
    }

    func testScheduleTicketKeepsHeightWhenSwiped() throws {
        launch("--qa-focus")
        tap("home.schedules")
        let ticket = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'schedule.ticket.'")).firstMatch
        try XCTSkipUnless(ticket.waitForExistence(timeout: 4), "Needs a saved recurring schedule fixture.")
        let pendingSkip = ticket.label.contains("Skipping")
        let full = ticket.frame
        let newScheduleY = app.buttons["+ New schedule"].frame.minY
        record("ticket-full-height")
        ticket.swipeLeft()

        let skip = app.buttons["schedule.swipe.skip"]
        let delete = app.buttons["schedule.swipe.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 4) && delete.isHittable)
        record("ticket-swiped-same-height")
        XCTAssertTrue(skip.label.contains(pendingSkip ? "Undo skip" : "Skip next"), skip.label)
        XCTAssertLessThan(skip.frame.minX, full.maxX)
        XCTAssertFalse(ticket.label.contains("9:45"), ticket.label)
        for frame in [ticket.frame, skip.frame, delete.frame] {
            XCTAssertEqual(frame.minY, full.minY, accuracy: 1)
            XCTAssertEqual(frame.maxY, full.maxY, accuracy: 1)
        }
        XCTAssertEqual(app.buttons["+ New schedule"].frame.minY, newScheduleY, accuracy: 1)
        ticket.swipeRight()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 4))
        XCTAssertEqual(ticket.frame.height, full.height, accuracy: 1)
        XCTAssertEqual(ticket.frame.width, full.width, accuracy: 1)
    }

    func testFirstScheduleEnableAndReopen() throws {
        launch("--qa-focus")
        tap("home.schedules")
        tap("schedule.template.1")
        let save = app.buttons["schedule.save"]
        try XCTSkipUnless(save.isEnabled, "Needs a selected app in the simulator’s Your limits.")
        tap("schedule.back")
        XCTAssertTrue(app.staticTexts["Choose a template"].exists)
        tap("schedule.template.1")
        tap("schedule.save")
        let tickets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'schedule.ticket.'"))
        if !tickets.firstMatch.waitForExistence(timeout: 5) {
            // CoreSimulator lacks Screen Time authorization. Failed registration
            // must leave the draft editable and must never create an enabled ticket.
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'not been authorized'")).firstMatch.exists, app.debugDescription)
            XCTAssertTrue(save.isEnabled)
            tap("schedule.back")
            tap("schedules.close")
            tap("home.schedules")
            XCTAssertTrue(app.staticTexts["Choose a template"].waitForExistence(timeout: 5))
            return
        }
        XCTAssertEqual(tickets.count, 1)
        let ticket = tickets.firstMatch
        XCTAssertTrue(ticket.label.contains("Bedtime") && ticket.label.contains("Blocks"))
        tap("schedules.close")
        tap("home.schedules")
        XCTAssertTrue(ticket.waitForExistence(timeout: 5))
        record("first-enabled-ticket")
        ticket.tap()
        XCTAssertEqual(save.label, "Save changes")
        tap("schedule.more")
        tap("schedule.menu.delete")
        tap("Delete")
        XCTAssertTrue(app.staticTexts["Choose a template"].waitForExistence(timeout: 5))
    }

    func testScheduleEditorReturnsToTemplateChooser() throws {
        launch("--qa-focus")
        tap("home.schedules")
        try XCTSkipUnless(app.buttons["+ New schedule"].waitForExistence(timeout: 4), "Needs a saved schedule fixture.")
        tap("+ New schedule")
        tap("schedule.template.0")
        let back = app.buttons["schedule.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        record("schedule-editor-over-templates")
        tap("schedule.back")
        XCTAssertTrue(app.buttons["schedule.template.0"].isHittable)
        XCTAssertFalse(app.buttons["schedule.save"].exists)
    }

    func testOverlappingScheduleTickets() throws {
        launch("--qa-focus")
        tap("home.schedules")
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'View all schedules'")).firstMatch
        if all.waitForExistence(timeout: 2) { all.tap() }
        let tickets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'schedule.ticket.'"))
        try XCTSkipUnless(tickets.matching(NSPredicate(format: "label BEGINSWITH 'QA Reading'")).firstMatch.exists,
                          "Needs the overlapping schedule fixture.")
        let rows = tickets.allElementsBoundByIndex
        XCTAssertEqual(rows.count, 4, rows.map { "\($0.identifier) \($0.label) \($0.frame)" }.joined(separator: "\n"))
        XCTAssertTrue(rows[0].label.contains("QA Reading") && rows[0].label.contains("On now") && rows[0].label.contains("Blocks"))
        XCTAssertTrue(rows[1].label.contains("QA Writing") && rows[1].label.contains("On now") && rows[1].label.contains("Allows only"))
        XCTAssertTrue(rows[2].label.contains("QA Next") && !rows[2].label.contains("On now") && !rows[2].label.contains("Paused"))
        XCTAssertTrue(rows[3].label.contains("Paused"))
        record("overlapping-and-upcoming-schedules")
    }
    #else
    func testEnabledTicketOnPairedPhone() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_DEVICE_SCHEDULE_CHECK"] == "1")
        app.launch()
        tap("home.schedules")
        let tickets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'schedule.ticket.'"))
        let original = Set(tickets.allElementsBoundByIndex.map(\.identifier))
        let hour = Calendar.current.component(.hour, from: Date())
        let template = "schedule.template." + ((8...21).contains(hour) ? "1" : "0")
        func startDraft() {
            if !original.isEmpty {
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH '+' OR label BEGINSWITH '＋'")).firstMatch.tap()
            }
            tap(template)
        }
        startDraft()
        tap("schedule.back")
        if app.buttons["schedule.close"].exists { tap("schedule.close") }
        tap("schedules.close")
        tap("home.schedules")
        XCTAssertEqual(Set(tickets.allElementsBoundByIndex.map(\.identifier)), original)
        startDraft()
        XCTAssertTrue(app.buttons["schedule.save"].isEnabled, "Select an app in Your limits before the hardware check.")
        tap("schedule.save")
        let newTickets = tickets.matching(NSPredicate(format: "NOT (identifier IN %@)", Array(original)))
        XCTAssertTrue(newTickets.firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        let id = newTickets.firstMatch.identifier
        tap("schedules.close")
        tap("home.schedules")
        XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5))
        record("enabled-schedule-on-iphone")
        tap(id)
        tap("schedule.more")
        tap("schedule.menu.delete")
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Delete","删除","刪除"])).firstMatch.tap()
        XCTAssertTrue(app.buttons[id].waitForNonExistence(timeout: 5))
        XCTAssertEqual(Set(tickets.allElementsBoundByIndex.map(\.identifier)), original)
    }
    #endif

    func testFocusKeepsLosingRollAndTheJokeDoesNotExit() {
        launch("--qa-focus", "--qa-home-version", "1")
        let focus = app.buttons["home.focus"]
        let settings = app.buttons["home.settings"]
        XCTAssertTrue(focus.waitForExistence(timeout: 5) && settings.exists)
        XCTAssertEqual(focus.label, "Focus time")
        XCTAssertEqual(focus.frame.midY, settings.frame.midY, accuracy: 1)
        XCTAssertLessThanOrEqual(focus.frame.maxX, settings.frame.minX)
        XCTAssertGreaterThanOrEqual(focus.frame.width, 44)
        XCTAssertGreaterThanOrEqual(focus.frame.height, 44)
        record("focus-home")
        tap("home.focus")
        XCTAssertFalse(app.staticTexts["One roll to leave early."].exists)
        XCTAssertTrue(app.buttons["focus.duration.custom"].label.contains("25"))
        record("focus-setup")
        slideFocus()
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 6))
        XCTAssertNotNil(app.staticTexts["focus.countdown"].label.range(of: #"^(25:00|24:[0-5][0-9])$"#, options: .regularExpression))
        record("focus-running")
        tap("focus.end")
        let firstDie = app.buttons["focus.guess.1"]
        XCTAssertTrue(firstDie.exists)
        XCTAssertEqual(app.staticTexts["focus.exitHeading"].label, "Pick a number.")
        XCTAssertEqual(app.staticTexts["focus.rollOdds"].label, "Match to leave · 1 in 6 · Once a day")
        XCTAssertEqual(firstDie.label, "1")
        var previousDie = firstDie
        for number in 2...6 {
            let die = app.buttons["focus.guess.\(number)"]
            XCTAssertTrue(die.isHittable)
            XCTAssertGreaterThanOrEqual(die.frame.width, 44)
            XCTAssertEqual(firstDie.frame.midY, die.frame.midY, accuracy: 1)
            XCTAssertGreaterThan(die.frame.midX, previousDie.frame.midX)
            previousDie = die
        }
        XCTAssertFalse(app.buttons["focus.roll"].isEnabled)
        tap("focus.forceExit")
        XCTAssertEqual(app.staticTexts["focus.dialogue"].label, "You asked me to hold the line. I’m holding it.")
        tap("focus.keepFocusing")
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 5))
        tap("focus.end")
        XCTAssertTrue(app.buttons["focus.roll"].exists)
        let four = app.buttons["focus.guess.4"]
        let two = app.buttons["focus.guess.2"]
        let fourSlot = four.frame
        let twoSlot = two.frame
        func verifyReturn(_ die: XCUIElement, to slot: CGRect) {
            let settled = NSPredicate { _, _ in
                let frame = die.frame
                return abs(frame.midX - slot.midX) < 0.5 && abs(frame.midY - slot.midY) < 0.5
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: die)],
                                          timeout: 2), .completed)
        }
        tap("focus.guess.4")
        XCTAssertEqual(app.buttons.matching(identifier: "focus.guess.4").count, 1)
        XCTAssertTrue(four.isSelected)
        XCTAssertLessThan(four.frame.midY, fourSlot.midY - 44)
        XCTAssertEqual(two.frame, twoSlot)

        tap("focus.guess.4")
        verifyReturn(four, to: fourSlot)
        XCTAssertFalse(four.isSelected)
        XCTAssertFalse(app.buttons["focus.roll"].isEnabled)

        tap("focus.guess.4")
        tap("focus.guess.2")
        XCTAssertTrue(two.isSelected)
        XCTAssertLessThan(two.frame.midY, twoSlot.midY - 44)
        verifyReturn(four, to: fourSlot)
        XCTAssertFalse(four.isSelected)

        tap("focus.guess.4")
        verifyReturn(two, to: twoSlot)
        record("focus-pick-number")
        tap("focus.roll")
        XCTAssertTrue(app.staticTexts["focus.rollResult"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["focus.rollResult"].label, "Rejected")
        XCTAssertEqual(app.staticTexts["focus.rollNumbers"].label, "You picked 4. I rolled 5.")
        XCTAssertFalse(app.buttons["focus.roll"].exists)
        record("focus-roll")
        tap("focus.forceExit")
        XCTAssertTrue(app.staticTexts["focus.dialogue"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.buttons["focus.keepFocusing"].isHittable)
        record("focus-dialogue-promise")
        tap("focus.dialogueReply")
        XCTAssertEqual(app.staticTexts["focus.dialogue"].label, "This is the hard part. I’m staying with you.")
        XCTAssertTrue(app.buttons["focus.keepFocusing"].isHittable)
        record("focus-dialogue-hard-part")
        tap("focus.dialogueReply")
        XCTAssertEqual(app.staticTexts["focus.dialogue"].label, "Go delete me.")
        XCTAssertFalse(app.buttons["focus.dialogueReply"].exists)
        XCTAssertTrue(app.buttons["focus.keepFocusing"].isHittable)
        record("focus-dialogue-goodbye")
        tap("focus.keepFocusing")
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 5))
        tap("focus.end")
        XCTAssertEqual(app.staticTexts["focus.rollNumbers"].label, "You picked 4. I rolled 5.")
        XCTAssertFalse(app.buttons["focus.claimRoll"].exists)
        XCTAssertFalse(app.buttons["focus.roll"].exists)
        XCTAssertFalse(app.buttons["focus.resetExit"].exists)
    }
    func testMatchingFocusRollCanEndAndSpendsTodayChance() {
        launch("--qa-focus", "--qa-winning-roll", "--rehearsal-paused")
        XCTAssertTrue(app.staticTexts["OFF DUTY"].waitForExistence(timeout: 5))
        tap("home.focus")
        slideFocus()
        tap("focus.end")
        tap("focus.guess.3")
        tap("focus.roll")
        XCTAssertTrue(app.staticTexts["focus.rollResult"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["focus.rollResult"].label, "Approved")
        XCTAssertEqual(app.staticTexts["focus.rollNumbers"].label, "You picked 3. I rolled 3.")
        record("focus-roll-match")
        tap("focus.claimRoll")
        XCTAssertTrue(app.staticTexts["OFF DUTY"].waitForExistence(timeout: 5))
        tap("home.focus")
        XCTAssertTrue(app.buttons["focus.chooseApps"].exists)
        XCTAssertFalse(app.staticTexts["No early exit today."].exists)
        XCTAssertFalse(app.buttons["focus.resetExit"].exists)
        record("focus-setup-used")
        slideFocus()
        tap("focus.end")
        XCTAssertEqual(app.staticTexts["focus.exitUnavailable"].label, "No early exit today.")
        XCTAssertTrue(app.staticTexts["focus.exitCountdown"].exists)
        XCTAssertTrue(app.buttons["focus.keepFocusing"].isHittable)
        XCTAssertFalse(app.buttons["focus.roll"].exists)
        record("focus-exit-used")
        tap("focus.keepFocusing")
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 5))
    }
    func testMixedHourShortcuts() {
        launch("--qa-focus")
        tap("home.focus")
        for (target, increments) in [(85, 1), (745, 11)] {
            tap("focus.duration.custom")
            let hours = app.descendants(matching: .any).matching(identifier: "focus.custom.hours").firstMatch
            for _ in 0..<increments {
                hours.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
            }
            tap("focus.custom.deal")
            XCTAssertTrue(app.buttons["focus.duration.custom"].label.contains(String(target / 60)))
            XCTAssertTrue(app.buttons["focus.duration.custom"].label.contains("25"))
        }
    }
    func testLandscapeDurationAndClose() {
        launch("--qa-focus")
        tap("home.focus")
        tap("focus.duration.custom")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["focus.custom.deal"].isHittable)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        tap("focus.custom.cancel")
        tap("focus.duration.custom")
        tap("focus.custom.deal")
        XCTAssertTrue(app.buttons["focus.duration.custom"].label.contains("25"))
    }
    func testCustomFocusDurationUsesPaperWheels() {
        launch("--qa-focus")
        tap("home.focus")
        tap("focus.duration.custom")
        let hours = app.descendants(matching: .any).matching(identifier: "focus.custom.hours").firstMatch
        let minutes = app.descendants(matching: .any).matching(identifier: "focus.custom.minutes").firstMatch
        XCTAssertTrue(minutes.waitForExistence(timeout: 5))
        XCTAssertEqual(hours.value as? String, "0")
        XCTAssertEqual(minutes.value as? String, "25")
        hours.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        let newHour = NSPredicate(format: "value == %@", "1")
        let changed = XCTNSPredicateExpectation(predicate: newHour, object: hours)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        let center = minutes.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let upOne = center.withOffset(CGVector(dx: 0, dy: -48))
        let downOne = center.withOffset(CGVector(dx: 0, dy: 48))
        for (destination, expected) in [(upOne, "26"), (upOne, "27"), (downOne, "26")] {
            center.press(forDuration: 0.05, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertEqual(minutes.value as? String, expected)
            XCTAssertEqual(hours.value as? String, "1")
        }
        tap("focus.custom.deal")
        XCTAssertTrue(app.buttons["focus.duration.custom"].label.contains("26"))
        record("focus-custom-selected")
        tap("focus.duration.custom")
        XCTAssertEqual(hours.value as? String, "1")
        XCTAssertEqual(minutes.value as? String, "26")
        Thread.sleep(forTimeInterval: 0.5)
        record("focus-custom-duration")
        tap("focus.custom.deal")
        slideFocus()
        XCTAssertTrue(app.staticTexts["focus.active"].waitForExistence(timeout: 6))
        XCTAssertNotNil(app.staticTexts["focus.countdown"].label.range(of: #"^\d+:\d{2}:\d{2}$"#, options: .regularExpression))
    }
    // Opt-in physical check. Capture only an already-active Screen Time shield.
    func testRednoteShieldAppearanceOnDevice() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_CAPTURE_REDNOTE_SHIELD"] == "1")
        let rednote = XCUIApplication(bundleIdentifier: "com.xingin.discover")
        rednote.activate()
        let shieldTitle = NSPredicate(format: "label IN %@", ["再刷一条？", "One more?"])
        let title = rednote.staticTexts.matching(shieldTitle).firstMatch
        let systemTitle = XCUIApplication(bundleIdentifier: "com.apple.springboard").staticTexts.matching(shieldTitle).firstMatch
        try XCTSkipUnless(title.waitForExistence(timeout: 4) || systemTitle.exists, "No identifiable active shield")
        let evidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        evidence.name = "physical-rednote-shield"
        evidence.lifetime = .keepAlways
        add(evidence)
    }
    func testSettingsCanPreviewRealShieldOnDevice() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUCK_CAPTURE_REDNOTE_SHIELD"] == "1")
        app.launch()
        tap("home.settings")
        tap("settings.reminder")
        record("physical-edit-break-screen")
        tap("settings.preview")
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "trial.app."))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5))
        let rednoteChoice = choices.matching(NSPredicate(format: "label CONTAINS[cd] %@ OR label CONTAINS %@", "rednote", "小红书")).firstMatch
        // Screen Time can redact token labels from accessibility. The operator
        // can supply the row identifier after visually verifying its icon.
        let verifiedID = ProcessInfo.processInfo.environment["DUCK_REDNOTE_PREVIEW_RULE"] ?? ""
        let verified = app.buttons["trial.app." + verifiedID]
        try XCTSkipUnless(rednoteChoice.exists || (!verifiedID.isEmpty && verified.exists), "No verified rednote row")
        (rednoteChoice.exists ? rednoteChoice : verified).tap()
        let opened = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["Open this app now", "现在打开这个 App"])).firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 8))
        record("physical-preview-armed")
        do {
            let rednote = XCUIApplication(bundleIdentifier: "com.xingin.discover")
            rednote.activate()
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let title = NSPredicate(format: "label IN %@", ["再刷一条？", "One more?"])
            XCTAssertTrue(system.staticTexts.matching(title).firstMatch.waitForExistence(timeout: 5) ||
                          rednote.staticTexts.matching(title).firstMatch.exists)
            let proof = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            proof.name = "physical-preview-shield"
            proof.lifetime = .keepAlways
            add(proof)
        }
        app.activate()
        if opened.exists { app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "关闭"])).firstMatch.tap() }
    }
    func testBreakTicketCounts() {
        var baseline: CGRect?
        for count in 1...9 {
            launch("--rehearsal-rest", "--qa-home-version", "1", "-rehearsalCount", String(count))
            let entry = app.buttons["home.rules"]
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            let first = app.descendants(matching: .any)["break.cell.0"].firstMatch
            XCTAssertTrue(first.exists)
            for index in 0..<count {
                let cell = app.descendants(matching: .any)["break.cell." + String(index)].firstMatch
                XCTAssertTrue(cell.exists)
                let secondRow = count > 5 && index >= (count + 1) / 2
                XCTAssertEqual(cell.frame.midY, first.frame.midY + (count == 9 ? CGFloat(index / 3) * 32 : (secondRow ? 36 : 0)), accuracy: 1)
                if index == count - 1 && secondRow && count < 9 {
                    let left = app.descendants(matching: .any)["break.cell." + String((count + 1) / 2)].firstMatch
                    XCTAssertEqual((left.frame.minX + cell.frame.maxX) / 2, app.frame.midX, accuracy: 1)
                }
            }
            let title = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "ALGORITHM VS. DUCK.")).firstMatch
            XCTAssertTrue(title.exists)
            let bounds = CGRect(x: entry.frame.midX, y: title.frame.maxY, width: entry.frame.width, height: entry.frame.minY - title.frame.maxY)
            if let baseline { XCTAssertEqual(baseline, bounds) } else { baseline = bounds }
            XCTAssertEqual(entry.frame.midX, app.frame.midX, accuracy: 1)
            record("break-count-" + String(count))
        }
    }
    func testUsageProbeRequiresAnExplicitSingleAppSelection() {
        launch("--usage-probe")
        XCTAssertTrue(app.staticTexts["Use the selected app directly on your iPhone for 2 minutes, then return here."].waitForExistence(timeout: 5))
        tap("3. Start recording")
        XCTAssertTrue(app.staticTexts["Choose exactly one app, no categories or websites."].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Selected: 0 app(s)"].exists)
    }
    func testSwitchingUsageKeepsTappedAppInPlace() {
        launch("--qa-limits", "--qa-instagram-first", "--qa-usage-progress")
        let instagram = app.buttons["setup.timerDetails.0"]
        let rednote = app.buttons["setup.timerDetails.1"]
        XCTAssertTrue(instagram.waitForExistence(timeout: 5))
        instagram.tap()
        app.buttons["timer.ruler.0"].tap()
        let y = rednote.frame.midY
        rednote.tap()
        XCTAssertEqual(rednote.frame.midY, y, accuracy: 1)
        XCTAssertEqual(app.buttons["timer.ruler.0"].label, "4 min used")
        XCTAssertEqual(app.buttons["timer.ruler.1"].label, "2 min used")
        rednote.tap()
        XCTAssertTrue(app.buttons["timer.ruler.0"].exists)
        XCTAssertFalse(app.buttons["timer.ruler.1"].exists)
    }
    func testResetEstimateWithAnOlderUsageDelivery() {
        launch("--qa-limits", "--qa-reset-three", "--qa-usage-progress")
        tap("setup.timerDetails.0")
        let estimate = app.staticTexts["timer.resetEstimate"]
        XCTAssertFalse(estimate.exists)
        XCTAssertTrue(estimate.waitForExistence(timeout: 68))
        XCTAssertEqual(estimate.label, "~2 min to reset")
        record("observed-reset")
    }
    func testLimitsShowPerAppUsageAndKeepTheBreakLabel() throws {
        launch("--qa-limits", "--qa-three", "--qa-ruler-55")
        var ruler = app.buttons["timer.ruler.0"]
        XCTAssertFalse(ruler.exists)
        tap("setup.timerDetails.0")
        XCTAssertEqual(ruler.label, "27 min used")
        XCTAssertEqual(ruler.value as? String, "~28 min left")
        record("ruler-55-mid")
        ruler.tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer.Since last update"].exists)
        tap("setup.timerDetails.1")
        ruler = app.buttons["timer.ruler.1"]
        XCTAssertEqual(ruler.label, "54 min used")
        XCTAssertEqual(ruler.value as? String, "~1 min left")
        record("ruler-55-end")
        tap("setup.timerDetails.2")
        ruler = app.buttons["timer.ruler.2"]
        XCTAssertEqual(ruler.label, "2 min used")
        XCTAssertEqual(ruler.value as? String, "~2 min left")
        record("ruler-four")
        tap("setup.timerDetails.2")
        XCTAssertFalse(ruler.exists)

        launch("--qa-limits", "--qa-locked")
        tap("setup.timerDetails.1")
        ruler = app.buttons["timer.ruler.1"]
        XCTAssertEqual(ruler.value as? String, "10 min left")
        XCTAssertEqual(ruler.label, "<1 min logged")
        tap("setup.timerDetails.0")
        let countdown = app.staticTexts["timer.unlocksIn"]
        let original = countdown.label
        XCTAssertTrue(original.hasPrefix("Unlocks in "))
        let changed = NSPredicate { _, _ in
            countdown.label.hasPrefix("Unlocks in ") && countdown.label < original
        }
        expectation(for: changed, evaluatedWith: countdown)
        waitForExpectations(timeout: 5)
        record("ruler-locked")
    }

    func testFirstRunDoesNotPretendToHavePermission() {
        launch("--welcome")
        XCTAssertTrue(app.buttons["welcome.setup"].waitForExistence(timeout: 5))
        record("first-welcome")
        tap("welcome.setup")
        XCTAssertTrue(app.buttons["setup.selectApp"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup.save"].exists)
        XCTAssertEqual(app.buttons["setup.selectApp"].label, "Select apps")
        XCTAssertFalse(app.buttons["Change apps"].exists)
        XCTAssertFalse(app.staticTexts["Tap for usage"].exists)
        record("first-permission")
        tap("setup.selectApp")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "real iPhone")).firstMatch.exists)
        app.alerts.buttons["Got it"].tap()
        XCTAssertEqual(app.buttons["setup.selectApp"].label, "Select apps")
        record("01-permission-is-honest")
    }
    func testUsageHintAppearsOnlyWhenThereIsUsageOrACountdown() {
        let hint = app.staticTexts["setup.usageHint"]
        launch("--qa-limits", "--qa-first-selection")
        XCTAssertTrue(app.buttons["setup.timerDetails.0"].waitForExistence(timeout: 5))
        XCTAssertFalse(hint.exists)

        launch("--qa-limits", "--qa-nine", "--qa-usage-last")
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        let appsHeading = app.staticTexts["Apps"]
        XCTAssertGreaterThan(hint.frame.minX, appsHeading.frame.maxX)
        XCTAssertEqual(hint.frame.midY, appsHeading.frame.midY, accuracy: 3)
        record("usage-header-last")
        tap("setup.timerDetails.8")
        XCTAssertEqual(app.buttons["timer.ruler.8"].label, "3 min used")
        XCTAssertFalse(hint.exists)

        launch("--qa-limits", "--qa-multi-lock", "--qa-usage-progress")
        XCTAssertTrue(app.buttons["setup.timerDetails.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "setup.usageHint").count, 1)
        for i in 0..<4 {
            let row = app.buttons["setup.timerDetails.\(i)"]
            XCTAssertEqual(row.value as? String == "Locked", i != 1)
        }
        XCTAssertEqual(hint.frame.midY, appsHeading.frame.midY, accuracy: 3)
        XCTAssertEqual(app.buttons["setup.timerDetails.1"].value as? String, "2 min used")
        record("lock-overview")
        let chip = app.buttons["setup.rest.0"]
        let before = chip.frame
        tap("setup.timerDetails.0")
        XCTAssertFalse(hint.exists)
        XCTAssertTrue(app.staticTexts["timer.unlocksIn"].label.hasPrefix("Unlocks in 3:"))
        XCTAssertEqual(chip.frame.midX, before.midX, accuracy: 1)
        XCTAssertEqual(chip.frame.midY, before.midY, accuracy: 1)
        record("lock-expanded")
    }
    func testFirstSelectionAndDutyConfirmationScreens() {
        launch("--qa-limits", "--qa-first-selection")
        XCTAssertTrue(app.buttons["setup.save"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["setup.save"].label.contains("Put the duck on duty"))
        XCTAssertEqual(app.buttons["setup.usage.0"].value as? String, "20 min")
        XCTAssertEqual(app.buttons["setup.rest.0"].value as? String, "15 min")
        XCTAssertEqual(app.buttons["setup.selectApp"].label, "Change apps")
        record("first-selected")
        launch("--rehearsal-paused", "--qa-first-duty", "--qa-home-version", "1")
        tap("home.wake")
        XCTAssertTrue(app.staticTexts["ON DUTY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Close the duck. Limits still work."].exists)
        XCTAssertTrue(app.staticTexts["ALGORITHM VS. DUCK."].exists)
        XCTAssertTrue(app.staticTexts["They have billions. You have me."].exists)
        record("first-ready")
    }
    func testPutPhoneDownTakesOneAction() {
        launch("--welcome", "--preview")
        XCTAssertTrue(app.buttons["interruption.putDown"].isHittable, "The primary exit must be visible without scrolling at the default text size")
        tap("interruption.putDown")
        XCTAssertTrue(app.buttons["welcome.setup"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["alternatives.done"].exists)
        record("02-one-action-exit")
    }
    func testOptionalAlternativeCanSelectWater() {
        launch("--welcome", "--preview")
        tap("interruption.alternatives")
        tap("alternatives.option.1")
        XCTAssertTrue(app.buttons["alternatives.option.1"].isSelected)
        tap("alternatives.done")
        XCTAssertTrue(app.buttons["goodbye.close"].waitForExistence(timeout: 5))
        record("03-water-goodbye")
        tap("goodbye.close")
        XCTAssertTrue(app.buttons["welcome.setup"].waitForExistence(timeout: 5))
    }
    func testPreviewEscalatesThenCalmsDown() {
        launch("--welcome", "--preview")
        tap("interruption.escalate")
        tap("interruption.escalate")
        XCTAssertTrue(app.buttons["interruption.escalate"].label.contains("Chill."))
        record("04-rage")
        tap("interruption.escalate")
        XCTAssertTrue(app.buttons["interruption.escalate"].label.contains("Still scrolling?"))
    }
    func testUnavailableDutyDoesNotImpersonateOffOrResumePausedRules() {
        launch("--rehearsal-paused", "--qa-unreadable")
        XCTAssertTrue(app.staticTexts["CHECK DUTY"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["OFF DUTY"].exists)
        tap("home.settings")
        tap("settings.retryDuty")
        XCTAssertTrue(app.switches["settings.pause"].exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["OFF DUTY"].waitForExistence(timeout: 5))
        tap("home.wake")
        XCTAssertTrue(app.staticTexts["ON DUTY"].waitForExistence(timeout: 5))
    }
    func testOffDutyHomeCanWakeWithoutOpeningLimits() {
        launch("--rehearsal-paused", "--qa-home-version", "19")
        XCTAssertTrue(app.staticTexts["OFF DUTY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["OFF DUTY. STILL ADORABLE."].exists)
        XCTAssertFalse(app.buttons["home.rules"].exists)
        XCTAssertTrue(app.buttons["home.connect"].isHittable)
        record("home-paused")
        tap("home.wake")
        XCTAssertTrue(app.staticTexts["ON DUTY"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup.save"].exists)
        XCTAssertFalse(app.buttons["home.wake"].exists)
        tap("home.settings")
        app.switches["settings.pause"].tap()
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["home.wake"].waitForExistence(timeout: 5))
    }
    func testBreakHomeShowsLimitsAndDutySettings() {
        launch("--rehearsal-rest")
        XCTAssertTrue(app.descendants(matching: .any)["break.cell.0"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.rules"].exists)
        XCTAssertFalse(app.buttons["home.preview"].exists)
        XCTAssertFalse(app.buttons["home.connect"].exists)
        XCTAssertFalse(app.buttons["interruption.putDown"].exists)
        record("05-simplified-break")
        tap("home.settings")
        XCTAssertTrue(app.switches["settings.pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["settings.pause"].isEnabled)
        XCTAssertFalse(app.buttons["settings.rules"].exists)
    }
    func testBreakExpiresWithoutReopeningTheApp() {
        launch("--rehearsal-rest", "--short-rest")
        let status = app.descendants(matching: .any)["break.cell.0"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 15), .completed)
        tap("home.settings")
        XCTAssertTrue(app.switches["settings.pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["settings.pause"].isEnabled)
        record("06-expiry-without-extra-page")
    }
    func testSettingsToRulesOpensTheCorrectSheet() {
        launch("--home")
        XCTAssertEqual(app.buttons["home.connect"].label, "Select apps")
        XCTAssertFalse(app.buttons["home.rules"].exists)
        record("home-no-apps")
        tap("home.connect")
        XCTAssertTrue(app.buttons["setup.selectApp"].waitForExistence(timeout: 5))
        record("07-simple-setup")
    }
    func testSetupUsesCumulativeTimeWithoutShortcuts() {
        launch("--home", "--setup")
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(app.staticTexts["Time away counts toward a fresh start. Stay off an app for its break length."].exists)
        XCTAssertFalse(app.buttons["setup.save"].exists)
        XCTAssertTrue(app.buttons["setup.selectApp"].exists)
        XCTAssertFalse(app.staticTexts["Connect session detection"].exists)
        record("08-cumulative-setup")
    }
    func testCustomNegotiationTime() {
        launch("--qa-limits", "--en")
        let use = app.buttons["setup.usage.0"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        use.tap()
        app.buttons["Custom"].tap()
        let hours = app.descendants(matching: .any).matching(identifier: "customTime.hours").firstMatch
        let minutes = app.descendants(matching: .any).matching(identifier: "customTime.minutes").firstMatch
        XCTAssertTrue(minutes.waitForExistence(timeout: 5))
        XCTAssertEqual(hours.value as? String, "0")
        XCTAssertEqual(minutes.value as? String, "5")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        record("custom-paper-wheels")
        hours.swipeUp(velocity: .slow)
        minutes.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
        let h = Int(hours.value as? String ?? "")!
        let m = Int(minutes.value as? String ?? "")!
        XCTAssertGreaterThan(h, 0)
        XCTAssertGreaterThan(m, 5)
        XCTAssertTrue(app.buttons["customTime.deal"].isHittable)
        record("custom-paper-wheels-scrolled")
        app.buttons["customTime.deal"].tap()
        let duration = m == 0 ? "\(h) hour\(h == 1 ? "" : "s")" : "\(h) hour\(h == 1 ? "" : "s") \(m) min"
        XCTAssertEqual(use.value as? String, duration)
        use.tap(); app.buttons["Custom"].tap()
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        XCTAssertEqual(hours.value as? String, String(h))
        XCTAssertEqual(minutes.value as? String, String(m))
        record("custom-alternate-pose")
        XCTAssertEqual(app.buttons["customTime.deal"].label, "Deal")
        minutes.swipeDown(velocity: .slow)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        XCTAssertFalse(app.buttons["customTime.deal"].exists)
        XCTAssertEqual(use.value as? String, duration)

        use.tap(); app.buttons["Custom"].tap()
        let customHeader = app.staticTexts.matching(identifier: "Use for").allElementsBoundByIndex.last!
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        customHeader.press(forDuration: 0.05, thenDragTo: customHeader.withOffset(CGVector(dx: 0, dy: 100)))
        XCTAssertFalse(app.buttons["customTime.deal"].exists)
        XCTAssertEqual(use.value as? String, duration)
    }

    func testTappingOutsideFocusCardsClosesOneLevel() {
        launch("--qa-focus")
        tap("home.focus")
        tap("focus.duration.custom")
        let backdrop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.16))
        XCTAssertTrue(app.buttons["focus.custom.deal"].exists)
        backdrop.tap()
        XCTAssertFalse(app.buttons["focus.custom.deal"].exists)
        XCTAssertTrue(app.buttons["focus.start"].exists)
        backdrop.tap()
        XCTAssertFalse(app.buttons["focus.start"].exists)
        XCTAssertTrue(app.buttons["home.focus"].isHittable)

        tap("home.focus")
        tap("focus.duration.custom")
        let customHeader = app.buttons["focus.custom.cancel"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: -120, dy: 0))
        let deal = app.buttons["focus.custom.deal"]
        let restingY = deal.frame.minY
        customHeader.press(forDuration: 0.05, thenDragTo: customHeader.withOffset(CGVector(dx: 0, dy: 35)))
        XCTAssertTrue(deal.exists)
        XCTAssertEqual(deal.frame.minY, restingY, accuracy: 1)
        customHeader.press(forDuration: 0.05, thenDragTo: customHeader.withOffset(CGVector(dx: 0, dy: 100)))
        XCTAssertTrue(deal.waitForNonExistence(timeout: 3))
        let focusHeader = app.staticTexts["FOCUS TIME."].coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        focusHeader.press(forDuration: 0.05, thenDragTo: focusHeader.withOffset(CGVector(dx: 0, dy: 100)))
        XCTAssertTrue(app.buttons["focus.start"].waitForNonExistence(timeout: 3))
    }
    func testLocalizedCustomActionsFitAndSave() {
        let variants = [("fr", "Sur mesure", "D’accord"), ("de", "Eigener Wert", "Abgemacht"),
                        ("ja", "カスタム", "決まり"), ("ko", "직접 설정", "좋아")]
        for (locale, customTitle, dealTitle) in variants {
            launch("--qa-limits", "--locale-" + locale)
            let use = app.buttons["setup.usage.0"]
            XCTAssertTrue(use.waitForExistence(timeout: 5))
            use.tap()
            app.buttons[customTitle].tap()
            let deal = app.buttons["customTime.deal"]
            XCTAssertTrue(deal.waitForExistence(timeout: 5))
            XCTAssertEqual(deal.label, dealTitle)
            XCTAssertTrue(deal.isHittable)
            if locale == "de" { XCTAssertGreaterThan(deal.frame.width, 135) }
            record("localized-custom-" + locale)
            deal.tap()
            XCTAssertTrue(use.isHittable)
            XCTAssertFalse(deal.exists)
        }
    }
    func testCustomMaximumDisablesMinutes() {
        launch("--qa-limits", "--en")
        app.buttons["setup.usage.0"].tap()
        app.buttons["Custom"].tap()
        let hours = app.descendants(matching: .any).matching(identifier: "customTime.hours").firstMatch
        let minutes = app.descendants(matching: .any).matching(identifier: "customTime.minutes").firstMatch
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        for _ in 0..<18 {
            if hours.value as? String == "24" { break }
            hours.swipeUp(velocity: .fast)
        }
        XCTAssertEqual(hours.value as? String, "24")
        XCTAssertEqual(minutes.value as? String, "0")
        XCTAssertFalse(minutes.isEnabled)
        record("custom-24-hours")
        hours.swipeDown(velocity: .slow)
        XCTAssertTrue(minutes.isEnabled)
        app.buttons["customTime.cancel"].tap()
    }
    func testGlanceKeepsLimitsLayout() {
        launch("--qa-limits")
        let use = app.buttons["setup.usage.0"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        let initial = use.frame
        record("duck-before")
        use.tap()
        record("time-dropdown")
        app.buttons["30 min"].tap()
        record("duck-during")
        XCTAssertEqual(initial, use.frame)
        XCTAssertEqual(use.value as? String, "30 min")
        Thread.sleep(forTimeInterval: 3)
        record("duck-after")
        let replay = app.buttons["setup.replayDuck"]
        for _ in 0..<2 {
            replay.tap()
            XCTAssertEqual(use.value as? String, "30 min")
            XCTAssertEqual(initial, use.frame)
        }
        record("duck-replayed")
    }
    func testLenientGlancePersistsUntilTightened() {
        launch("--qa-limits")
        let use = app.buttons["setup.usage.0"]
        let duck = app.buttons["setup.replayDuck"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        let writing = duck.screenshot().pngRepresentation
        use.tap()
        app.buttons["30 min"].tap()
        Thread.sleep(forTimeInterval: 3)
        let watching = duck.screenshot().pngRepresentation
        XCTAssertNotEqual(writing, watching)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(watching, duck.screenshot().pngRepresentation)
        use.tap()
        app.buttons["5 min"].tap()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(writing, duck.screenshot().pngRepresentation)
    }
    func testDuckReactsWhenAnotherAppAlreadyHasALenientLimit() {
        launch("--qa-limits", "--qa-nine")
        let duck = app.buttons["setup.replayDuck"]
        let use = app.buttons["setup.usage.0"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        var previous = duck.screenshot().pngRepresentation
        for (field, minutes) in [(use, "10 min"), (app.buttons["setup.rest.0"], "30 min")] {
            field.tap()
            app.buttons[minutes].tap()
            XCTAssertEqual(field.value as? String, minutes)
            let current = duck.screenshot().pngRepresentation
            XCTAssertNotEqual(current, previous, "An existing 30-minute rule masked another app's edit")
            previous = current
        }
        record("nine-updated-duck")
    }
    func testRuleSummaryUsesSelectedTimes() {
        launch("--qa-limits")
        let use = app.buttons["setup.usage.0"]
        let rest = app.buttons["setup.rest.0"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        XCTAssertEqual(use.value as? String, "5 min")
        use.tap()
        app.buttons["20 min"].tap()
        XCTAssertEqual(use.value as? String, "20 min")
        XCTAssertEqual(rest.value as? String, "15 min")
        rest.tap()
        app.buttons["10 min"].tap()
        XCTAssertEqual(rest.value as? String, "10 min")
        XCTAssertEqual(use.value as? String, "20 min")
    }
    func testThreeAppsPinFooterAndHoldPose() {
        launch("--qa-limits", "--qa-three")
        let last = app.buttons["setup.usage.2"]
        let change = app.buttons["setup.selectApp"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(change.frame.minY, last.frame.maxY)
        XCTAssertLessThan(app.frame.maxY - change.frame.maxY, 85)
        record("three-limits")
        let duck = app.buttons["setup.replayDuck"]
        let before = duck.screenshot().pngRepresentation
        app.buttons["setup.usage.0"].tap()
        app.buttons["10 min"].tap()
        let after = duck.screenshot().pngRepresentation
        XCTAssertNotEqual(before, after)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(after, duck.screenshot().pngRepresentation)
    }
    func testNineAppsKeepFooterWhileScrolling() {
        launch("--qa-limits", "--qa-nine", "--qa-usage-progress")
        let save = app.buttons["setup.save"]
        let change = app.buttons["setup.selectApp"]
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        let footerY = change.frame.midY
        record("nine-top")
        let last = app.buttons["setup.usage.8"]
        app.scrollViews.firstMatch.swipeUp()
        if !last.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(app.staticTexts["Calendar"].isHittable)
        XCTAssertTrue(app.staticTexts["Use for"].isHittable)
        XCTAssertEqual(footerY, change.frame.midY, accuracy: 1)
        last.tap()
        XCTAssertTrue(app.buttons["Custom"].isHittable)
        record("nine-apps-time-dropdown")
        app.buttons["1 hour"].tap()
        XCTAssertEqual(last.value as? String, "1 hour")
        XCTAssertEqual(app.buttons["setup.rest.8"].value as? String, "5 min")
        record("nine-bottom")
        // Sample rows have no Screen Time tokens. Verify the footer after editing and scrolling.
        XCTAssertTrue(save.isEnabled && save.isHittable)
        XCTAssertEqual(change.frame.midY, footerY, accuracy: 1)
    }
    func testUsageLimitIsEditableDuringBreak() {
        launch("--qa-limits", "--qa-locked")
        XCTAssertTrue(app.buttons["setup.timerDetails.0"].waitForExistence(timeout: 5))
        let use = app.buttons["setup.usage.0"]
        use.tap()
        app.buttons["30 min"].tap()
        XCTAssertEqual(use.value as? String, "30 min")
        XCTAssertTrue(app.buttons["setup.save"].isEnabled)
    }
    func testChineseOptionalFlow() {
        app.launchArguments = ["--zh", "--welcome", "--preview"]
        app.launch()
        tap("interruption.alternatives")
        tap("alternatives.option.1")
        XCTAssertEqual(app.buttons["alternatives.option.1"].label, "喝点水。")
        XCTAssertTrue(app.buttons["alternatives.option.1"].isSelected)
        tap("alternatives.done")
        XCTAssertTrue(app.buttons["goodbye.close"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["goodbye.close"].label, "走了，鸭。")
        record("10-chinese-water-flow")
        tap("goodbye.close")
        XCTAssertTrue(app.buttons["welcome.setup"].waitForExistence(timeout: 5))
    }
    func testReminderAnnotationLengths() {
        let samples = [
            ("en", "Pause.", "Go", "short"),
            ("en", "Your thumb could use a coffee break too.", "Drop the phone!!", "long"),
            ("zh-Hans", "刷完这一条就放下手机吧，今晚还有更值得你花时间去做的事。", "把手机轻轻放下现在给自己一点时间", "wrapped")
        ]
        for (locale, message, action, name) in samples {
            launch("--settings", "--locale-" + locale, "-customReminder", message, "-customReminderAction", action)
            tap("settings.reminder")
            let button = app.buttons["settings.editAction"]
            XCTAssertTrue(button.waitForExistence(timeout: 4))
            XCTAssertTrue(button.label.contains(action))
            record("annotations-" + name)
        }
    }
    func testNativeDutySwitchReportsBothPositions() {
        launch("--settings", "--rehearsal-paused")
        let control = app.switches["settings.pause"]
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        XCTAssertEqual(control.value as? String, "0")
        record("switch-off")
        control.tap()
        XCTAssertEqual(control.value as? String, "1")
        record("switch-on")
        control.tap()
        XCTAssertEqual(control.value as? String, "0")
    }
    func testGroundRulesLanguageDisclosure() {
        launch("--settings", "--rehearsal-rest")
        let language = app.buttons["settings.language"]
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(language.frame.midY, app.buttons["settings.reminder"].frame.midY)
        XCTAssertEqual(language.value as? String, "Collapsed")
        record("ground-rules-on")
        language.tap()
        XCTAssertEqual(language.value as? String, "Expanded")
        app.buttons["简体中文"].tap()
        XCTAssertEqual(language.value as? String, "已收起")
        XCTAssertTrue(app.buttons["settings.help"].label.contains("使用说明"))
        launch("--settings", "--rehearsal-paused")
        XCTAssertTrue(app.switches["settings.pause"].waitForExistence(timeout: 5))
        record("ground-rules-off")
    }
    func testGroundRulesAndReminderAction() {
        launch("--settings")
        record("ground-rules-header")
        app.buttons["settings.help"].tap()
        XCTAssertTrue(app.staticTexts["Each app adds up visits and locks at its limit."].exists)
        XCTAssertTrue(app.staticTexts["Close the duck. Limits still work."].exists)
        record("ground-rules-expanded")
        app.buttons["settings.help"].tap()
        tap("settings.reminder")
        record("miniature")
        tap("settings.editMessage")
        let field = app.textFields["settings.reminderText"]
        let example = "Your thumb could use a coffee break too."
        field.typeKey("a", modifierFlags: .command)
        field.typeText(example + "XX\n")
        tap("settings.editAction")
        let action = app.textFields["settings.actionText"]
        action.typeKey("a", modifierFlags: .command)
        action.typeText("Drop the phone!!EXTRA")
        XCTAssertEqual(action.value as? String, "Drop the phone!!")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        let aboveKeyboard = NSPredicate { _, _ in action.frame.maxY <= keyboard.frame.minY }
        expectation(for: aboveKeyboard, evaluatedWith: action)
        waitForExpectations(timeout: 3)
        record("custom-action-typing")
        action.typeText("\n")
        record("custom-reminder-editor")
        tap("settings.preview")
        XCTAssertTrue(app.staticTexts[example].exists)
        record("reminder-action")
        XCTAssertTrue(app.buttons["preview.proceed"].label.contains("Drop the phone!!"))
        app.buttons["preview.proceed"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["preview.proceed"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        tap("settings.editAction")
        action.typeKey("a", modifierFlags: .command)
        action.typeText(XCUIKeyboardKey.delete.rawValue + "\n")
        tap("settings.editMessage")
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeKey("a", modifierFlags: .command)
        field.typeText(XCUIKeyboardKey.delete.rawValue + "\n")
    }
    func testLargeTextStillHasAReachableExit() {
        app.launchArguments = ["--en", "--welcome", "--preview", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        record("11-large-text-before-scroll")
        tap("interruption.putDown")
        XCTAssertTrue(app.buttons["welcome.setup"].waitForExistence(timeout: 5))
    }
}
