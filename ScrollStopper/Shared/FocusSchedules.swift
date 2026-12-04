import Foundation
import DeviceActivity
import ManagedSettings
import FamilyControls

struct FocusPlan: Identifiable, Codable {
    var id = UUID()
    var name: String
    var start: Int
    var end: Int
    var weekdays: Set<Int>
    var once: Date?
    var skippedStartDay: Date?
    var enabled = true
    var allowOnly = false
    var apps: Set<ApplicationToken>
    var registration = UUID()
    var bedtimeArt: Bool? // Optional for schedules created before ticket artwork.

    var duration: Int { (end - start + 1440) % 1440 }
    var activity: DeviceActivityName { .init(FocusSchedules.prefix + registration.uuidString) }


    func interval(on day: Date, calendar: Calendar) -> DateInterval? {
        if let skippedStartDay, calendar.isDate(day, inSameDayAs: skippedStartDay) { return nil }
        if let once {
            guard calendar.isDate(day, inSameDayAs: once) else { return nil }
        } else if !weekdays.contains(calendar.component(.weekday, from: day)) { return nil }
        let midnight = calendar.startOfDay(for: day)
        guard let lastDay = calendar.date(byAdding: .day, value: end < start ? 1 : 0, to: midnight),
              let from = calendar.date(bySettingHour: start / 60, minute: start % 60, second: 0, of: midnight),
              let until = calendar.date(bySettingHour: end / 60, minute: end % 60, second: 0, of: lastDay),
              until > from else { return nil }
        return DateInterval(start: from, end: until)
    }

    func upcoming(at now: Date, calendar: Calendar = .current) -> DateInterval? {
        guard enabled else { return nil }
        if let once {
            guard let window = interval(on: once, calendar: calendar), window.end > now else { return nil }
            return window
        }
        for offset in -1...14 {
            if let day = calendar.date(byAdding: .day, value: offset, to: now),
               let window = interval(on: day, calendar: calendar), window.end > now { return window }
        }
        return nil
    }

    func nextStart(after now: Date) -> Date? {
        guard let window = upcoming(at: now) else { return nil }
        if window.start > now { return window.start }
        return upcoming(at: window.end)?.start
    }

    func pendingSkip(at now: Date, calendar: Calendar = .current) -> Date? {
        guard let skippedStartDay else { return nil }
        var unskipped = self
        unskipped.skippedStartDay = nil
        guard let window = unskipped.interval(on: skippedStartDay, calendar: calendar),
              window.end > now else { return nil }
        return window.start
    }

    func oneTimeWindowEnded(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let once, let window = interval(on: once, calendar: calendar) else { return false }
        return window.end <= now
    }

    var schedule: DeviceActivitySchedule {
        if let once, let window = interval(on: once, calendar: .current) {
            let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute]
            return .init(intervalStart: Calendar.current.dateComponents(fields, from: window.start),
                         intervalEnd: Calendar.current.dateComponents(fields, from: window.end), repeats: false)
        }
        return .init(intervalStart: .init(hour: start/60, minute: start%60),
                     intervalEnd: .init(hour: end/60, minute: end%60), repeats: true)
    }

}

enum FocusSchedules {
    static let prefix = "duck.schedule."
    static var store: ManagedSettingsStore { .init(named: .init("scrollstopper.plans")) }
    private static let writer = NSLock()

    static func ordered(_ plans: [FocusPlan], at now: Date) -> [FocusPlan] {
        let entries = plans.map { plan in
            let window = plan.upcoming(at: now)
            let active = window.map { $0.start <= now } == true
            return (plan: plan, group: active ? 0 : (window == nil ? 2 : 1),
                    date: (active ? window?.end : window?.start) ?? .distantFuture)
        }
        return entries.sorted {
            if $0.group != $1.group { return $0.group < $1.group }
            if $0.date != $1.date { return $0.date < $1.date }
            let order = $0.plan.name.localizedStandardCompare($1.plan.name)
            return order == .orderedSame ? $0.plan.id.uuidString < $1.plan.id.uuidString : order == .orderedAscending
        }.map(\.plan)
    }

    // Any active plan can block an app. An exception must be allowed by
    // every active allow-list and cannot override an explicit block.
    private static func apply(_ plans: [FocusPlan], at now: Date) {
        let active = plans.filter { plan in
            guard let window = plan.upcoming(at: now) else { return false }
            return window.start <= now
        }
        var blocked = Set<ApplicationToken>()
        var allowed: Set<ApplicationToken>?
        for plan in active {
            if plan.allowOnly {
                allowed = allowed?.intersection(plan.apps) ?? plan.apps
            } else {
                blocked.formUnion(plan.apps)
            }
        }
        let settings = store
        settings.shield.applications = blocked.isEmpty ? nil : blocked
        settings.shield.applicationCategories = allowed.map { .all(except: $0.subtracting(blocked)) }
    }

    private static var file: URL? {
        #if MONITOR_TESTS
        return FileManager.default.temporaryDirectory.appendingPathComponent("schedules-test-" + String(ProcessInfo.processInfo.processIdentifier))
        #else
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedStore.group)?.appendingPathComponent("focus-schedules.json")
        #endif
    }
    static func load() throws -> [FocusPlan] {
        guard let file else { throw Monitoring.ConfigurationError.storage }
        do { return try JSONDecoder().decode([FocusPlan].self, from: Data(contentsOf: file)) }
        catch let e as CocoaError where e.code == .fileReadNoSuchFile { return [] }
    }
    // App is the only writer. Register first, then atomically publish the new
    // revision. Late callbacks evaluate current plans, never retired settings.
    static func save(_ draft: FocusPlan, remove: Bool = false) throws {
        guard let file else { throw Monitoring.ConfigurationError.storage }
        writer.lock()
        defer { writer.unlock() }
        var plans = try load()
        let old = plans.first { $0.id == draft.id }
        var plan = draft
        let register = !remove && plan.enabled && (old?.enabled != true || old?.start != plan.start || old?.end != plan.end || old?.once != plan.once || !DeviceActivityCenter().activities.contains(plan.activity))
        if !remove && plan.enabled {
            guard (0..<1440).contains(plan.start), (0..<1440).contains(plan.end), plan.duration >= 15, !plan.apps.isEmpty, plan.apps.count <= 50,
                  plan.upcoming(at: Date()) != nil else { throw Monitoring.ConfigurationError.selection }
        }
        let center = DeviceActivityCenter()
        if register {
            plan.registration = UUID()
            try center.startMonitoring(plan.activity, during: plan.schedule)
        }
        do {
            plans.removeAll { $0.id == plan.id }
            if !remove { plans.append(plan) }
            try SharedStore.locked {
                try JSONEncoder().encode(plans).write(to: file, options: .atomic)
                apply(plans, at: Date())
            }
        } catch {
            if register { center.stopMonitoring([plan.activity]) }
            throw error
        }
        if let old, remove || !plan.enabled || old.activity != plan.activity {
            center.stopMonitoring([old.activity])
        }
    }

    // Called only by the app. An interrupted save can leave an unused monitor;
    // OS updates and authorization changes can also remove a registered one.
    static func restore() {
        writer.lock()
        defer { writer.unlock() }
        guard let plans = try? load() else { return }
        let center = DeviceActivityCenter()
        let now = Date()
        let expected = plans.filter { $0.upcoming(at: now) != nil }
        let registrations = Set(center.activities.filter { $0.rawValue.hasPrefix(prefix) })
        let obsolete = registrations.subtracting(expected.map(\.activity))
        if !obsolete.isEmpty { center.stopMonitoring(Array(obsolete)) }
        for plan in expected where !registrations.contains(plan.activity) {
            try? center.startMonitoring(plan.activity, during: plan.schedule)
        }
        reconcile()
    }

    static func reconcile(at now: Date = Date()) {
        SharedStore.locked { if let plans = try? load() { apply(plans, at: now) } }
    }

    static func handles(_ activity: DeviceActivityName) -> Bool {
        guard activity.rawValue.hasPrefix(prefix) else { return false }
        reconcile()
        return true
    }
}
