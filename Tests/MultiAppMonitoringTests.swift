import Foundation
import ManagedSettings
import DeviceActivity

@main struct MultiAppMonitoringTests {
    static var checks = 0
    static func expect(_ value: @autoclosure () -> Bool, _ why: String) {
        checks += 1
        if !value() { fatalError("FAIL: " + why) }
    }
    static func current(_ id: String) -> SessionState { SharedStore.protection.sessions.values[id]! }
    static func fire(_ id: String) {
        let name = DeviceActivityName(current(id).activeMonitor!)
        DeviceActivityCenter.delivering = name
        let limit = SharedStore.rules.first { $0.id == id }!.limit
        let now = Date()
        for minute in Monitoring.marks(for: limit) {
            Monitoring.reachedThreshold(event: Monitoring.eventName(minute: minute, limit: limit), activity: name,
                                        at: now.addingTimeInterval(Double(minute - limit) * 60))
        }
        DeviceActivityCenter.delivering = nil
    }
    static func expire(_ id: String) {
        var value = SharedStore.protection
        value.sessions.values[id]?.cooldownUntil = Date().addingTimeInterval(-1)
        SharedStore.persist(value)
        let name = DeviceActivityName(current(id).cooldownMonitor!)
        DeviceActivityCenter.delivering = name
        Monitoring.finishRest(activity: name)
        DeviceActivityCenter.delivering = nil
    }
    static func main() throws {
        // The delivery fixtures count backwards from now. Keep those samples on
        // one local day; midnight rollover is exercised separately below.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let hourUTC = utc.component(.hour, from: Date())
        NSTimeZone.default = TimeZone(secondsFromGMT: (12 - hourUTC) * 3600)!
        let lateStart = Date(timeIntervalSince1970: 1794614340)
        let fullDay = Monitoring.window(start: lateStart, minutes: 1440)
        expect(Calendar.current.date(from: fullDay.start) == lateStart, "release schedule retains absolute start date")
        expect(Calendar.current.date(from: fullDay.end) == lateStart.addingTimeInterval(86400), "24-hour release schedule retains next-day date")
        expect(!fullDay.repeats, "long rest release is one-shot")
        expect(Monitoring.marks(for: 1440).last == 1440, "full-day usage threshold is retained")

        let a = AppRule(id: "A", token: ApplicationToken("rednote"), limit: 2, restMinutes: 5)
        let b = AppRule(id: "B", token: ApplicationToken("instagram"), limit: 5)
        try Monitoring.configure([a, b])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let migrated = try SharedStore.readProtection(at: file) { SharedStore.protection }
        expect(migrated.enabled && migrated.rules.count == 2, "absent v3 file may migrate legacy data")
        var oldJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(migrated)) as! [String: Any]
        var oldRules = oldJSON["rules"] as! [[String: Any]]
        oldRules[0].removeValue(forKey: "restMinutes")
        oldJSON["rules"] = oldRules
        try JSONSerialization.data(withJSONObject: oldJSON).write(to: file)
        let oldRulesRead = try SharedStore.readProtection(at: file) { fatalError("discarded current file") }
        expect(oldRulesRead.enabled && oldRulesRead.rules[0].restMinutes == 15, "older rule without per-app break retains duty")
        try Data("{".utf8).write(to: file)
        do {
            _ = try SharedStore.readProtection(at: file) { fatalError("invented OFF DUTY during a read failure") }
            fatalError("accepted unreadable state")
        } catch is DecodingError { expect(true, "unreadable current state stays unknown") }
        let originalA = current("A").activeMonitor!
        let originalB = current("B").activeMonitor!
        expect(originalA != originalB, "each app owns a separate monitor")
        let events = DeviceActivityCenter.registrations.values.flatMap { $0.events.values }
        expect(events.count == 7 && events.allSatisfy { $0.applications.count == 1 && !$0.includesPastActivity }, "no pooled token budgets or past-usage leakage")
        expect(Set(events.compactMap { $0.threshold.minute }) == [1, 2, 3, 4, 5], "fresh per-app milestones passed to system")
        let c = AppRule(id: "C", token: ApplicationToken("youtube"), limit: 10)
        try Monitoring.configure([a, b, c])
        expect(current("A").activeMonitor == originalA && current("B").activeMonitor == originalB, "adding app preserves existing counters")
        fire("A")
        expect(SharedStore.shieldStore.shield.applications == [a.token], "A threshold only blocks A")
        expect(current("B").activeMonitor == originalB && !current("B").isResting(at: Date()), "A threshold does not touch B")
        let schedule = DeviceActivityCenter.registrations[DeviceActivityName(current("A").cooldownMonitor!)]!.schedule
        let end = schedule.end.date!
        expect(end.timeIntervalSince(schedule.start.date!) == 900, "five-minute break registers a full fifteen-minute monitoring interval")
        expect(end == current("A").cooldownUntil && (298...302).contains(end.timeIntervalSinceNow), "release deadline is five minutes away")
        let deadlineA = current("A").cooldownUntil
        Monitoring.reachedThreshold(event: Monitoring.threshold, activity: .init(originalA))
        expect(current("A").cooldownUntil == deadlineA, "duplicate threshold cannot extend rest")
        do { try Monitoring.configure([b, c]); fatalError("removed resting A") } catch Monitoring.ConfigurationError.resting {}
        expect(SharedStore.rules.count == 3, "removing resting app is rejected before mutation")
        var editedB = b; editedB.limit = 20
        try Monitoring.configure([a, editedB, c])
        expect(current("A").cooldownUntil == deadlineA, "editing B preserves A rest")
        expect(current("B").activeMonitor != originalB, "only edited B receives new budget")
        Monitoring.reachedThreshold(event: Monitoring.threshold, activity: .init(originalB))
        expect(!current("B").isResting(at: Date()), "stale B callback ignored")
        fire("B")
        expect(SharedStore.shieldStore.shield.applications == [a.token, b.token], "simultaneous rests shield both apps")
        let priorA = current("A")
        let baselineRules = SharedStore.protection
        let originalMonitors = Set(DeviceActivityCenter.registrations.keys)
        let previewNow = Date()
        let expires = try ReminderTrial.start(c, now: previewNow)
        let firstTrial = Set(DeviceActivityCenter.registrations.keys).subtracting(originalMonitors).first!
        expect((60...61).contains(expires.timeIntervalSince(previewNow)), "preview expires after one minute")
        expect(ReminderTrial.store.shield.applications == [c.token] && SharedStore.shieldStore.shield.applications == [a.token,b.token], "preview overlays one app independently")
        _ = try ReminderTrial.start(a)
        let replacementTrial = Set(DeviceActivityCenter.registrations.keys).subtracting(originalMonitors).first!
        expect(ReminderTrial.intervalEnded(firstTrial) && ReminderTrial.store.shield.applications == [a.token], "retired preview callback cannot end a newer preview")
        DeviceActivityCenter.delivering = replacementTrial
        expect(ReminderTrial.intervalEnded(replacementTrial) && ReminderTrial.store.shield.applications == nil, "extension releases the trial without foregrounding")
        DeviceActivityCenter.delivering = nil
        ReminderTrial.cancel()
        expect(Set(DeviceActivityCenter.registrations.keys) == originalMonitors, "preview monitor is cleaned up")
        expect(current("A") == priorA && SharedStore.protection.sessions == baselineRules.sessions && SharedStore.shieldStore.shield.applications == [a.token,b.token], "preview preserves real shields and rule progress")
        DeviceActivityCenter.failNext = true
        do { _ = try ReminderTrial.start(c); fatalError("expected failed trial registration") }
        catch { expect(ReminderTrial.store.shield.applications == nil, "failed preview never shields an app") }
        let beforeEdit = current("A")
        let existingMonitors = Set(DeviceActivityCenter.registrations.keys)
        var nextA = a
        nextA.limit = 10
        try Monitoring.configure([nextA, editedB, c])
        nextA.limit = 5
        try Monitoring.configure([nextA, editedB, c])
        expect(current("A") == beforeEdit && Set(DeviceActivityCenter.registrations.keys) == existingMonitors,
               "edits during a break preserve the deadline and release monitor")
        expect(SharedStore.shieldStore.shield.applications == [a.token, b.token], "editing a future limit leaves both breaks enforced")
        let deadlineB = current("B").cooldownUntil
        expire("A")
        expect(SharedStore.shieldStore.shield.applications == [b.token], "A release cannot release B")
        expect(current("B").cooldownUntil == deadlineB, "A release cannot shorten B timer")
        expect(current("A").activeMonitor != nil, "A rearmed independently")
        let nextEvents = DeviceActivityCenter.registrations[.init(current("A").activeMonitor!)]?.events
        expect(nextEvents?[Monitoring.threshold]?.threshold.minute == 5, "release uses the last saved limit")
        try Monitoring.configure([a, editedB, c])
        Monitoring.disable()
        expect(SharedStore.enabled, "global pause cannot skip B break")
        DeviceActivityCenter.failNext = true
        expire("B")
        expect(SharedStore.shieldStore.shield.applications == nil, "rearm error cannot trap user behind shield")
        expect(current("B").monitoringError != nil, "rearm failure is visible")
        let activeA = current("A").activeMonitor
        try Monitoring.configure([a, editedB, c])
        expect(current("B").monitoringError == nil && current("A").activeMonitor == activeA, "retry failed B without resetting A")
        var editions: [Int] = []
        for _ in 0..<24 {
            fire("A")
            editions.append(current("A").shieldEdition ?? -1)
            expire("A")
        }
        expect(!editions.contains(0), "repeats from the same two apps never trigger the loud duck")
        var moods = ProtectionState()
        moods.rules = [a,b,c]
        let now = Date()
        expect(moods.edition(for: a.id, at: now) == 2, "gentle first break")
        moods.sessions.values[a.id] = SessionState()
        moods.sessions.values[a.id]?.lastInterruptionAt = now
        expect(moods.edition(for: b.id, at: now) == 1, "second distinct app is a raised eyebrow")
        moods.sessions.values[b.id] = SessionState()
        moods.sessions.values[b.id]?.lastInterruptionAt = now.addingTimeInterval(-1800)
        expect(moods.edition(for: c.id, at: now) == 1, "stale app is outside rolling window")
        moods.sessions.values[b.id]?.lastInterruptionAt = now
        expect(moods.edition(for: c.id, at: now) == 0, "third distinct app unlocks the theatrical pose")
        expect(moods.edition(for: c.id, at: now) == 1, "the loud pose rests for four hours")
        expect(moods.edition(for: c.id, at: now.addingTimeInterval(14400)) == 2, "a quiet period restores the relaxed duck")
        expect(DeviceActivityCenter.registrations.count <= 6, "repeated cycles clean old monitors")
        expect(!DeviceActivityCenter.cancelledOwnCallback, "never cancels the monitor delivering a callback")
        let encoded = try JSONEncoder().encode(SharedStore.protection)
        let restored = try JSONDecoder().decode(ProtectionState.self, from: encoded)
        expect(restored.sessions == SharedStore.protection.sessions && restored.rules.count == 3, "per-app ownership survives restart")
        let oldC = current("C").activeMonitor!
        try Monitoring.configure([a, editedB])
        expect(SharedStore.protection.sessions.values["C"] == nil, "removing C deletes only C state")
        Monitoring.reachedThreshold(event: Monitoring.threshold, activity: .init(oldC))
        expect(SharedStore.shieldStore.shield.applications == nil, "removed-app callback cannot block anything")
        DeviceActivityCenter.failNext = true
        fire("A")
        expect(SharedStore.shieldStore.shield.applications == nil, "failed release registration never applies shield")
        Monitoring.disable()
        expect(!SharedStore.enabled && DeviceActivityCenter.registrations.isEmpty, "pause cleans inactive protection")
        let nine = (0..<9).map { AppRule(id: "rule-\($0)", token: ApplicationToken("app-\($0)"), limit: 2 + $0) }
        try Monitoring.configure(nine)
        for rule in nine { fire(rule.id) }
        expect(SharedStore.shieldStore.shield.applications?.count == 9, "nine simultaneous breaks fit system monitor budget")
        try FocusTimer.start(minutes: 25, apps: nine.map(\.token))
        let fullFocus = SharedStore.protection.focus!
        expect(DeviceActivityCenter.registrations.count == 19, "one focus timer fits alongside nine mandatory breaks")
        for rule in nine { expire(rule.id) }
        expect(SharedStore.shieldStore.shield.applications == nil && FocusTimer.store.shield.applications?.count == 9,
               "mandatory breaks ending never unshield the active focus session")
        try FocusTimer.end(fullFocus)
        for rule in nine { fire(rule.id); expire(rule.id) }
        expect(DeviceActivityCenter.registrations.count <= 18, "nine rules continue across repeated cycles without monitor leakage")
        expect(!DeviceActivityCenter.cancelledOwnCallback, "capacity cleanup never cancels own callback")
        Monitoring.disable()
        try Monitoring.configure([a, b])
        fire("A")
        let originalDeadline = current("A").cooldownUntil
        var longer = a
        longer.restMinutes = 30
        try Monitoring.configure([longer, b])
        expect(current("A").cooldownUntil == originalDeadline, "changing next break preserves current deadline")
        try Monitoring.pauseNewMonitoring()
        expect(!SharedStore.enabled && SharedStore.shieldStore.shield.applications == [a.token], "off duty preserves active shield")
        expire("A")
        expect(current("A").activeMonitor == nil && SharedStore.shieldStore.shield.applications == nil, "paused break releases without rearming")
        try Monitoring.configure([a,b])
        let five = current("B").activeMonitor!
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(6 * 3600)
        func report(_ name: String, _ minute: Int, _ time: TimeInterval) {
            DeviceActivityCenter.delivering = .init(name)
            Monitoring.reachedThreshold(event: Monitoring.eventName(minute: minute, limit: 5), activity: .init(name),
                                        at: start.addingTimeInterval(time))
            DeviceActivityCenter.delivering = nil
        }
        for m in 1...4 { report(five, m, Double(m * 60)) }
        let other = current("A").activeMonitor
        report(five, 5, 4 * 60 + 6 * 3600 + 60)
        expect(current("B").cooldownUntil == nil && current("B").usageRun?.minutes == 1, "four minutes then six hours away then one minute: one fresh minute, no break")
        expect((current("B").usageRun?.estimatedGapAtResetMinutes ?? 0) >= 350, "a long observed gap is available as a retrospective reset estimate")
        expect(current("A").activeMonitor == other && current("A").usageRun == nil, "a voluntary break only resets its own app")
        let renewed = current("B").activeMonitor!
        expect(renewed != five, "an exhausted system counter rolls to a fresh generation")
        report(five, 5, 22000)
        expect(current("B").usageRun?.minutes == 1, "late old-generation callbacks ignored")
        for m in 1...4 { report(renewed, m, 4 * 60 + 6 * 3600 + 60 + Double(m * 60)) }
        expect(current("B").cooldownUntil != nil, "four more minutes after returning complete a fresh five")
        expect(current("B").usageAtBreakMinutes == 5, "rest keeps the triggering count after the usage run is cleared")
        expect(!DeviceActivityCenter.cancelledOwnCallback, "rollover never cancels its own callback")
        var run = UsageRun()
        for m in 1...4 { _ = run.record(mark: m, at: start.addingTimeInterval(Double(m * 60)), breakMinutes: 15) }
        _ = run.record(mark: 5, at: start.addingTimeInterval(5 * 60 + 60), breakMinutes: 15)
        expect(run.minutes == 5, "a one-minute interruption still accumulates")
        var edge = UsageRun()
        _ = edge.record(mark: 1, at: start, breakMinutes: 15)
        _ = edge.record(mark: 2, at: start.addingTimeInterval(16 * 60), breakMinutes: 15)
        expect(edge.minutes == 1, "a complete voluntary 15-minute rest clears the previous use")
        for m in 3...5 { _ = edge.record(mark: m, at: start.addingTimeInterval(16 * 60), breakMinutes: 15) }
        expect(edge.minutes == 1, "batch delivery cannot instantly charge several minutes")
        _ = edge.record(mark: 2, at: start.addingTimeInterval(18 * 60), breakMinutes: 15)
        expect(edge.lastMark == 5, "out-of-order markers cannot rewind evidence")
        _ = edge.record(mark: 1, at: start.addingTimeInterval(86400), breakMinutes: 15)
        expect(edge.lastMark == 1 && edge.minutes == 1, "new daily interval resets the local counter")
        expect(edge.estimatedGapAtResetMinutes == nil, "an estimate from yesterday is cleared in the next day’s run")
        var old = SharedStore.protection
        old.sessions.values["A"]?.activeMonitor = "usage.legacy"
        SharedStore.persist(old)
        let existingEnd = current("B").cooldownUntil
        Monitoring.migrateIfNeeded()
        expect(current("A").activeMonitor != "usage.legacy" && current("B").cooldownUntil == existingEnd,
               "upgrade starts fresh for legacy use while preserving an enforced break")
        let vanishedMonitor = current("A").activeMonitor!
        DeviceActivityCenter.registrations.removeValue(forKey: .init(vanishedMonitor))
        Monitoring.restoreMissingUsageMonitors()
        let restoredMonitor = current("A").activeMonitor!
        expect(restoredMonitor != vanishedMonitor && DeviceActivityCenter.registrations[.init(restoredMonitor)] != nil,
               "foreground recovery replaces a saved timer that the system lost")
        Monitoring.restoreMissingUsageMonitors()
        expect(current("A").activeMonitor == restoredMonitor && current("B").cooldownUntil == existingEnd,
               "repeated recovery preserves valid timers and active breaks")
        fire("A")
        let enforcedEnd = current("A").cooldownUntil
        let beforeClear = SharedStore.protection
        let beforeClearMonitors = Set(DeviceActivityCenter.registrations.keys)
        do { try Monitoring.configure([]); fatalError("cleared an enforced break") }
        catch Monitoring.ConfigurationError.resting {}
        expect(current("A").cooldownUntil == enforcedEnd && current("A").isResting(at: Date()) && SharedStore.rules.count == 2 &&
               Set(DeviceActivityCenter.registrations.keys) == beforeClearMonitors,
               "clear-all during a mandatory break is rejected without changing rules or release")
        expire("A")
        expire("B")
        Monitoring.finishRest()
        let discardedMonitors = Set(DeviceActivityCenter.registrations.keys)
        try Monitoring.configure([])
        expect(SharedStore.rules.isEmpty && !SharedStore.enabled && SharedStore.protection.sessions.values.isEmpty,
               "clearing the final apps persists an empty disabled configuration")
        expect(DeviceActivityCenter.registrations.isEmpty && SharedStore.shieldStore.shield.applications == nil,
               "clear-all cancels old monitors and clears stale shielding")
        try JSONEncoder().encode(SharedStore.protection).write(to: file)
        let emptyOnRestart = try SharedStore.readProtection(at: file) { beforeClear }
        expect(emptyOnRestart.rules.isEmpty && !emptyOnRestart.enabled,
               "an intentionally empty saved list survives restart without reviving legacy apps")
        for monitor in discardedMonitors {
            Monitoring.reachedThreshold(event: Monitoring.threshold, activity: monitor)
            Monitoring.finishRest(activity: monitor)
        }
        expect(SharedStore.rules.isEmpty && SharedStore.shieldStore.shield.applications == nil && DeviceActivityCenter.registrations.isEmpty,
               "late callbacks from cleared apps cannot restore a rule or a shield")
        try Monitoring.configure([a])
        expect(SharedStore.enabled && SharedStore.rules.count == 1 && current("A").activeMonitor != nil,
               "apps can be selected and monitored again after clearing everything")
        Monitoring.disable()
        try checkFocus(a: a, b: b)
        try checkUsageAndEarlyExit()
        try checkScheduledFocus()
        print("PASS: \(checks) multi-app checks against production Monitoring with fake system delivery")
    }

    static func checkUsageAndEarlyExit() throws {
        let app = AppRule(id: "rednote-audit", token: ApplicationToken("rednote"), limit: 15, restMinutes: 10)
        try Monitoring.configure(app)
        let monitor = DeviceActivityName(current(app.id).activeMonitor!)
        let marks = DeviceActivityCenter.registrations[monitor]!.events
        expect(Set(marks.values.compactMap { $0.threshold.minute }) == Set(1...15),
               "a 15-minute limit requests a callback at each minute, including minute three")
        expect(Monitoring.marks(for: 1440).contains(3) && Monitoring.marks(for: 1440).count < 30,
               "long limits include minute three without thousands of callbacks")
        expect(current(app.id).usageMonitorStartedAt != nil, "a new registration stores its observation start")
        // Keep the clock off the midnight boundary regardless of when this test runs.
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: Date()))!
        let start = day.addingTimeInterval(12 * 3600)
        var initial = SharedStore.protection
        initial.sessions.values[app.id]?.usageMonitorStartedAt = start
        SharedStore.persist(initial)
        let three = start.addingTimeInterval(180)
        Monitoring.reachedThreshold(event: .init("minute.3"), activity: monitor, at: three)
        expect(current(app.id).countedUsageMinutes(at: three) == 3,
               "a recent monitor receiving minute three first reports three used, twelve left")
        Monitoring.reachedThreshold(event: .init("minute.1"), activity: monitor, at: three.addingTimeInterval(-1))
        expect(current(app.id).countedUsageMinutes(at: three) == 3, "a late lower mark cannot rewind the count")
        try FocusTimer.start(minutes: 25, apps: [app.token], now: three)
        let session = SharedStore.protection.focus!
        let exit = three.addingTimeInterval(120)
        try FocusTimer.rollToExit(session, guess: 3, at: exit, roll: { 3 })
        expect(SharedStore.protection.focus == session, "winning the roll alone does not end focus")
        try FocusTimer.endEarly(session, at: exit)
        expect(SharedStore.protection.focus == nil && current(app.id).activeMonitor == monitor.rawValue
               && current(app.id).countedUsageMinutes(at: exit) == 3,
               "two minutes of focus and a winning exit preserve three used and twelve left")
        for mark in 4...15 {
            Monitoring.reachedThreshold(event: Monitoring.eventName(minute: mark, limit: 15), activity: monitor,
                                        at: exit.addingTimeInterval(Double(mark - 3) * 60))
            expect((current(app.id).cooldownUntil != nil) == (mark == 15), "block at fifteen, never early")
        }
        expire(app.id)
        let midnight = calendar.dateInterval(of: .day, for: start)!.end
        try FocusTimer.start(minutes: 15, apps: [app.token], now: midnight.addingTimeInterval(-120))
        let overnight = SharedStore.protection.focus!
        // Seed yesterday's loss to exercise the very same session after midnight.
        var value = SharedStore.protection
        value.focusExitRoll = FocusExitRoll(activityID: overnight.activityID, rolledAt: midnight.addingTimeInterval(-60), guess: 1, face: 2)
        SharedStore.persist(value)
        try FocusTimer.rollToExit(overnight, guess: 4, at: midnight, roll: { 4 })
        try FocusTimer.endEarly(overnight, at: midnight)
        expect(SharedStore.protection.focus == nil && SharedStore.protection.focusExitRoll?.rolledAt == midnight,
               "a loss before midnight permits a new roll in the same session on the next local day")
        expect(current(app.id).countedUsageMinutes(at: midnight) == 0,
               "focus with no prior app use leaves the full app allowance")
        var batch = UsageRun()
        for mark in 1...3 { _ = batch.record(mark: mark, at: three, breakMinutes: 10, monitorStart: start) }
        expect(batch.minutes == 3, "a three-minute batch in a known three-minute window counts all three")
        var unbounded = UsageRun()
        _ = unbounded.record(mark: 3, at: three, breakMinutes: 10, monitorStart: start.addingTimeInterval(-3600))
        expect(unbounded.minutes == 1, "a first batch across an hour cannot prove three uninterrupted minutes")
        Monitoring.disable()
    }

    static func checkFocus(a: AppRule, b: AppRule) throws {
        try Monitoring.configure([a, b])
        fire(a.id)
        let restDeadline = current(a.id).cooldownUntil
        let usageMonitor = current(b.id).activeMonitor
        let selection = [a.token, b.token]
        DeviceActivityCenter.failNext = true
        do {
            try FocusTimer.start(minutes: 25, apps: selection)
            fatalError("focus started without a registered release")
        } catch DeviceActivityCenter.Failure.injected {}
        expect(SharedStore.protection.focus == nil && FocusTimer.store.shield.applications == nil,
               "registration failure never leaves an active focus shield")

        do {
            try FocusTimer.start(minutes: 15, apps: [a.token])
            fatalError("started with a stale app list")
        } catch FocusTimer.Failure.selection {}
        expect(DeviceActivityCenter.registrations.keys.allSatisfy { !$0.rawValue.hasPrefix("focus.") },
               "an app list changed since preview cancels the unused registration")

        try FocusTimer.start(minutes: 45, apps: [b.token], inheritsLimits: false)
        let manual = SharedStore.protection.focus!
        expect(manual.apps == [b.token] && FocusTimer.store.shield.applications == [b.token],
               "an explicit manual selection shields only the previewed apps")
        try FocusTimer.end(manual)
        var preferences = ManualFocusPreferences()
        expect(preferences.shortcuts == [15,25,60], "first focus presets")
        for minutes in [1,85,745,1440,85] { preferences.choose(minutes) }
        expect(preferences.shortcuts == [1440,745,85] && preferences.lastChoice == 85, "selecting the third shortcut preserves every position")
        preferences.record(minutes: 1, apps: [a.token])
        let restored = try JSONDecoder().decode(ManualFocusPreferences.self, from: JSONEncoder().encode(preferences))
        expect(restored.shortcuts == [1,1440,745] && restored.apps == [a.token], "one-minute choice survives reload")
        for count in [0,1,3,50] {
            let tokens = (0..<count).map { ApplicationToken("manual-" + String($0)) }
            if count == 0 {
                do { try FocusTimer.start(minutes: 1, apps: [], inheritsLimits: false); fatalError("empty focus started") }
                catch FocusTimer.Failure.selection {}
            } else {
                let scoped = try FocusTimer.start(minutes: 1, apps: tokens, inheritsLimits: false)
                expect(FocusTimer.store.shield.applications == Set(tokens), "manual shield matches count")
                try FocusTimer.end(scoped)
            }
        }
        let all = try FocusTimer.start(minutes: 1, apps: [], inheritsLimits: false, blocksAll: true)
        try FocusTimer.reconcile(authorized: true)
        expect(FocusTimer.blocks(a.token) && FocusTimer.store.shield.applicationCategories == .all(except: []), "all mode survives reconcile")
        try FocusTimer.end(all)
        expect(FocusTimer.store.shield.applicationCategories == nil, "all shield clears")

        try FocusTimer.start(minutes: 15, apps: selection)
        let first = SharedStore.protection.focus!
        let firstName = DeviceActivityName(first.activityID)
        let calendar = Calendar.current
        let registration = DeviceActivityCenter.registrations[firstName]!
        expect(calendar.date(from: registration.schedule.start)?.addingTimeInterval(900) == first.deadline &&
               calendar.date(from: registration.schedule.end) == first.deadline && !registration.schedule.repeats &&
               registration.events.isEmpty, "focus uses a single wall-clock interval without usage thresholds")
        expect(FocusTimer.store.shield.applications == Set(selection) && current(b.id).activeMonitor == usageMonitor,
               "focus immediately shields the previewed apps without replacing regular monitoring")
        try Monitoring.pauseNewMonitoring()
        expect(!SharedStore.enabled && SharedStore.protection.sessions.values[b.id] == nil &&
               SharedStore.protection.focus == first && DeviceActivityCenter.registrations[firstName] != nil &&
               FocusTimer.store.shield.applications == Set(selection) && current(a.id).cooldownUntil == restDeadline,
               "pausing ordinary limits preserves the focus registration and an existing mandatory break")
        try Monitoring.configure([a, b])
        expect(SharedStore.enabled && current(b.id).activeMonitor != nil &&
               SharedStore.protection.focus == first && DeviceActivityCenter.registrations[firstName] != nil &&
               FocusTimer.store.shield.applications == Set(selection),
               "resuming ordinary limits cannot replace or release a running focus")
        let saved = try JSONDecoder().decode(ProtectionState.self, from: JSONEncoder().encode(SharedStore.protection))
        expect(saved.focus == first, "the next process can recover the same selection and deadline")
        do {
            try FocusTimer.start(minutes: 60, apps: selection)
            fatalError("a second focus replaced a running focus")
        } catch FocusTimer.Failure.alreadyRunning {}
        let earlyCallback = FocusTimer.intervalEnded(firstName, at: first.deadline.addingTimeInterval(-1))
        expect(earlyCallback && FocusTimer.blocks(b.token) && FocusTimer.store.shield.applications == Set(selection),
               "an early callback cannot unlock a live focus session")
        let usedAt = Date()
        do {
            try FocusTimer.rollToExit(first, guess: 7, at: usedAt, roll: { fatalError("rolled without a valid guess") })
            fatalError("an invalid guess used the daily roll")
        } catch FocusTimer.Failure.invalidGuess {}
        try FocusTimer.rollToExit(first, guess: 4, at: usedAt, roll: { 2 })
        try FocusTimer.rollToExit(first, guess: 2, at: usedAt, roll: { fatalError("rerolled the same session") })
        do {
            try FocusTimer.endEarly(first, at: usedAt)
            fatalError("a losing roll allowed exit")
        } catch FocusTimer.Failure.noWinningRoll {}
        expect(SharedStore.protection.focusExitRoll?.face == 2 && SharedStore.protection.focusExitRoll?.guess == 4 &&
               SharedStore.protection.focus == first,
               "a losing roll keeps the original guess, face and deadline")
        try FocusTimer.reconcile(authorized: true, at: first.deadline)
        expect(FocusTimer.store.shield.applications == nil && SharedStore.shieldStore.shield.applications == [a.token]
               && current(a.id).cooldownUntil == restDeadline && DeviceActivityCenter.registrations[firstName] == nil,
               "focus expiry releases only focus and preserves the original break deadline")
        let afterFirstExit = try JSONDecoder().decode(ProtectionState.self, from: JSONEncoder().encode(SharedStore.protection))
        expect(afterFirstExit.focusExitRoll?.rolledAt == usedAt &&
               !FocusTimer.dailyChanceAvailable(lastUsed: afterFirstExit.focusExitRoll?.rolledAt, at: usedAt),
               "the daily roll is spent and survives a restart")

        try FocusTimer.start(minutes: 25, apps: selection, now: usedAt)
        let second = SharedStore.protection.focus!
        _ = FocusTimer.intervalEnded(firstName, at: second.deadline)
        try FocusTimer.endEarly(first, at: usedAt)
        expect(FocusTimer.store.shield.applications == Set(selection), "stale shutdowns cannot clear a newer session")
        do {
            try FocusTimer.rollToExit(second, guess: 2, at: usedAt, roll: { fatalError("rerolled the same day") })
            fatalError("a second daily roll was allowed")
        } catch FocusTimer.Failure.earlyExitUsed {}
        expect(SharedStore.protection.focus == second && FocusTimer.store.shield.applications == Set(selection),
               "rejecting an early exit preserves the active focus and its deadline")
        let secondName = DeviceActivityName(second.activityID)
        DeviceActivityCenter.delivering = secondName
        _ = FocusTimer.intervalEnded(secondName, at: second.deadline)
        DeviceActivityCenter.delivering = nil
        expect(FocusTimer.store.shield.applications == nil && SharedStore.shieldStore.shield.applications == [a.token]
               && !DeviceActivityCenter.cancelledOwnCallback, "background expiry does not need a main app launch and keeps mandatory rest")
        try FocusTimer.reconcile(authorized: true, at: second.deadline)
        expect(SharedStore.protection.focus == nil && DeviceActivityCenter.registrations[secondName] == nil,
               "resume retires the completed one-shot registration")
        expect(SharedStore.protection.focusExitRoll?.rolledAt == usedAt, "natural expiry does not move the daily roll")
        try Monitoring.pauseNewMonitoring()
        let tomorrow = calendar.dateInterval(of: .day, for: usedAt)!.end
        try FocusTimer.start(minutes: 15, apps: selection, now: tomorrow)
        let nextDay = SharedStore.protection.focus!
        expect(!SharedStore.enabled && SharedStore.protection.sessions.values[b.id] == nil &&
               FocusTimer.store.shield.applications == Set(selection),
               "focus can start while ordinary limits are paused")
        try FocusTimer.rollToExit(nextDay, guess: 4, at: tomorrow, roll: { 4 })
        try FocusTimer.endEarly(nextDay, at: tomorrow)
        expect(!SharedStore.enabled && SharedStore.protection.sessions.values[b.id] == nil &&
               SharedStore.protection.focus == nil && SharedStore.protection.focusExitRoll?.rolledAt == tomorrow &&
               SharedStore.shieldStore.shield.applications == [a.token],
               "local midnight restores one roll and a matching guess leaves ordinary limits paused")

        try FocusTimer.start(minutes: 60, apps: selection)
        let lost = SharedStore.protection.focus!
        DeviceActivityCenter().stopMonitoring([.init(lost.activityID)])
        try FocusTimer.reconcile(authorized: true)
        expect(SharedStore.protection.focus == nil && FocusTimer.store.shield.applications == nil,
               "if iOS loses the release timer the app recovers instead of keeping an indefinite shield")

        let shortStart = calendar.dateInterval(of: .day, for: tomorrow)!.end
        try FocusTimer.start(minutes: 1, apps: selection, now: shortStart)
        let short = SharedStore.protection.focus!
        let shortName = DeviceActivityName(short.activityID)
        let schedule = DeviceActivityCenter.registrations[shortName]!.schedule
        let opening = short.startsAt!
        expect(opening == shortStart.addingTimeInterval(1) &&
               short.deadline == opening.addingTimeInterval(60) &&
               calendar.date(from: schedule.start)?.addingTimeInterval(900) == short.deadline &&
               calendar.date(from: schedule.end) == short.deadline,
               "a one-minute focus uses a 15-minute system window that ends at the one-minute deadline")
        expect(short.remainingSeconds(at: shortStart) == 60 &&
               short.remainingSeconds(at: opening.addingTimeInterval(0.99)) == 60 &&
               short.remainingSeconds(at: opening.addingTimeInterval(1)) == 59 &&
               short.remainingSeconds(at: short.deadline) == 0,
               "the countdown shows the chosen duration through its opening second and ends at the system deadline")
        try FocusTimer.rollToExit(short, guess: 4, at: shortStart, roll: { 2 })
        expect(SharedStore.protection.focusExitRoll?.face == 2 && SharedStore.protection.focus == short &&
               FocusTimer.store.shield.applications == Set(selection) && current(a.id).cooldownUntil == restDeadline,
               "a new local day allows a roll and a mismatch preserves both shields")
        _ = FocusTimer.intervalEnded(shortName, at: short.deadline)
        expect(FocusTimer.store.shield.applications == nil && !SharedStore.enabled &&
               SharedStore.shieldStore.shield.applications == [a.token],
               "short focus expiry leaves ordinary limits paused and the existing break shield in place")
        try FocusTimer.reconcile(authorized: true, at: short.deadline)

        for invalid in [0, 1441] {
            do {
                try FocusTimer.start(minutes: invalid, apps: selection)
                fatalError("an out-of-range manual duration was accepted")
            } catch FocusTimer.Failure.selection {}
        }
        try FocusTimer.start(minutes: 1440, apps: selection)
        let fullDay = SharedStore.protection.focus!
        let fullDaySchedule = DeviceActivityCenter.registrations[.init(fullDay.activityID)]!.schedule
        expect(calendar.date(from: fullDaySchedule.start)?.addingTimeInterval(86400) == fullDay.deadline,
               "a maximum-length custom focus keeps the full requested duration")
        expire(a.id)
        expect(SharedStore.shieldStore.shield.applications == nil && FocusTimer.store.shield.applications == Set(selection) &&
               SharedStore.protection.focus == fullDay && !SharedStore.enabled,
               "a mandatory break can end during focus without releasing focus or resuming ordinary limits")
        try FocusTimer.end(fullDay)
        Monitoring.disable()
    }
}
