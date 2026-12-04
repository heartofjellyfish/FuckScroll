import Foundation
import DeviceActivity
import ManagedSettings

extension MultiAppMonitoringTests {
    static func checkScheduledFocus() throws {
        let calendar = Calendar.current
        func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let social = ApplicationToken("social")
        let reading = ApplicationToken("reading")
        let maps = ApplicationToken("maps")
        let night = FocusPlan(name: "Friday night", start: 1380, end: 420, weekdays: [6], apps: [social])
        let morning = FocusPlan(name: "Weekend morning", start: 390, end: 480, weekdays: [7,1], allowOnly: true, apps: [social, reading])
        let draftsOnly = try FocusSchedules.load()
        expect(draftsOnly.isEmpty && !DeviceActivityCenter().activities.contains(night.activity), "opening a template does not register a plan")
        try FocusSchedules.save(night)
        let firstOpen = try FocusSchedules.load()
        expect(firstOpen.count == 1 && firstOpen[0].apps == [social] && firstOpen[0].enabled &&
               DeviceActivityCenter().activities.contains(firstOpen[0].activity), "first enable persists the selected apps and registers the schedule")

        try FocusSchedules.save(morning)
        let saved = try FocusSchedules.load()
        let original = saved.first { $0.id == night.id }!
        let schedule = DeviceActivityCenter.registrations[original.activity]!.schedule
        expect(schedule.repeats && schedule.start.hour == 23 && schedule.end.hour == 7, "overnight registered with the OS")
        let shield = FocusSchedules.store.shield
        SharedStore.shieldStore.shield.applications = [maps]
        FocusTimer.store.shield.applications = [reading]
        FocusSchedules.reconcile(at: date(4,22,59))
        expect(shield.applications == nil && shield.applicationCategories == nil, "no restrictions before Friday night")
        FocusSchedules.reconcile(at: date(4,23))
        expect(shield.applications == [social], "Friday night starts at 23:00")
        FocusSchedules.reconcile(at: date(5,0))
        expect(shield.applications == [social], "Friday selection continues through Saturday midnight")
        FocusSchedules.reconcile(at: date(5,6,30))
        expect(shield.applications == [social] && shield.applicationCategories == .all(except: [reading]), "overlap applies strictest scope")
        var secondBlock = morning
        secondBlock.id = UUID()
        secondBlock.allowOnly = false
        secondBlock.apps = [social]
        try FocusSchedules.save(secondBlock)
        var paused = morning
        paused.enabled = false
        paused.id = UUID()
        var later = night
        later.start = 540
        later.end = 600
        later.weekdays = [7]
        later.id = UUID()
        let ordered = FocusSchedules.ordered([paused, later, morning, night], at: date(5,6,45))
        expect(ordered.map(\.id) == [night.id, morning.id, later.id, paused.id], "both live plans appear before the next start, then paused plans")
        FocusSchedules.reconcile(at: date(5,7))
        expect(shield.applications == [social], "shared app stays blocked after the first blocking plan ends")
        FocusSchedules.reconcile(at: date(5,8))
        expect(shield.applications == nil && shield.applicationCategories == nil, "shared app released exactly at the last plan end")
        try FocusSchedules.save(secondBlock, remove: true)
        FocusSchedules.reconcile(at: date(5,7))
        expect(shield.applications == nil && shield.applicationCategories == .all(except: [social,reading]), "first end only releases its own block")
        FocusSchedules.reconcile(at: date(5,8))
        expect(shield.applications == nil && shield.applicationCategories == nil, "last end releases schedule store")
        expect(SharedStore.shieldStore.shield.applications == [maps] && FocusTimer.store.shield.applications == [reading], "manual focus and usage cooldown survive schedule end")
        FocusSchedules.reconcile(at: date(5,23))
        expect(shield.applications == nil, "Friday-only night does not start Saturday")
        var skipped = original
        skipped.skippedStartDay = date(4,0)
        expect(skipped.upcoming(at: date(5,1))?.start == date(11,23), "skip excludes whole Friday occurrence including its overnight tail")
        expect(skipped.pendingSkip(at: date(5,1)) == date(4,23), "overnight skip still visible and reversible after midnight")
        expect(skipped.pendingSkip(at: date(5,7)) == nil, "finished skip no longer shown")
        try FocusSchedules.save(skipped)
        let storedSkip = try FocusSchedules.load().first { $0.id == skipped.id }
        expect(storedSkip?.pendingSkip(at: date(5,1)) == date(4,23), "saving a skipped night preserves it after reopening")
        try FocusSchedules.save(original)
        let restoredNight = try FocusSchedules.load().first { $0.id == original.id }
        expect(restoredNight?.pendingSkip(at: date(5,1)) == nil, "undoing skip restores original schedule")
        var once = night
        once.once = date(4,0)
        expect(!once.schedule.repeats && once.schedule.end.day == 5 && once.upcoming(at: date(5,7)) == nil, "one-time overnight ends the next day without repeating")
        expect(!once.oneTimeWindowEnded(at: date(5,6,59)) && once.oneTimeWindowEnded(at: date(5,7)), "completed state switches at the one-time window end")
        expect(original.nextStart(after: date(5,1)) == date(11,23), "skip next during an active window targets the following occurrence")
        DeviceActivityCenter().stopMonitoring([original.activity])
        FocusSchedules.restore()
        expect(DeviceActivityCenter().activities.contains(original.activity), "missing OS monitor restored from saved settings")
        var changed = original
        changed.start = 1320
        DeviceActivityCenter.failNext = true
        do { try FocusSchedules.save(changed); fatalError("unexpected registration success") }
        catch DeviceActivityCenter.Failure.injected {}
        let persisted = try FocusSchedules.load()
        expect(persisted.contains { $0.registration == original.registration && $0.start == 1380 } && DeviceActivityCenter().activities.contains(original.activity), "failed edit leaves the previous plan running")
        for plan in persisted { try FocusSchedules.save(plan, remove: true) }
        SharedStore.shieldStore.clearAllSettings()
        FocusTimer.store.clearAllSettings()
    }
}
