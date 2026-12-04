import Foundation
import DeviceActivity
import ManagedSettings

struct FocusSession: Codable, Equatable {
    let activityID: String
    var deadline: Date
    let apps: [ApplicationToken]
    var blocksAll: Bool?
    var startsAt: Date?

    func remainingSeconds(at now: Date) -> Int {
        let effectiveNow = max(now, startsAt ?? now)
        return Int(ceil(max(0, deadline.timeIntervalSince(effectiveNow))))
    }
}

struct FocusExitRoll: Codable, Equatable {
    let activityID: String
    let rolledAt: Date
    let guess: Int
    let face: Int

    var won: Bool { face == guess }

    func applies(to sessionID: String, at now: Date) -> Bool {
        activityID == sessionID && (won || Calendar.current.isDate(rolledAt, inSameDayAs: now))
    }
}

/// Preferences for manual sessions. Scheduled runs never contribute to these shortcuts.
struct ManualFocusPreferences: Codable {
    private(set) var lastChoice: Int?
    private(set) var recent: [Int] = []
    private(set) var apps: [ApplicationToken]?
    var shortcuts: [Int] {
        var result: [Int] = []
        for value in Array(recent.reversed()) + FocusTimer.durations where !result.contains(value) {
            result.append(value)
            if result.count == 3 { break }
        }
        return result
    }

    mutating func choose(_ minutes: Int) {
        guard FocusTimer.minuteRange.contains(minutes) else { return }
        lastChoice = minutes
        guard !shortcuts.contains(minutes) else { return }
        recent.removeAll { $0 == minutes }
        recent = Array((recent + [minutes]).suffix(3))
    }

    mutating func record(minutes: Int, apps: [ApplicationToken]) {
        choose(minutes)
        self.apps = apps
    }

}

enum FocusTimer {
    static let durations = [15, 25, 60]
    static let defaultMinutes = 25
    static let minuteRange = ScrollPolicy.minuteRange
    private static let prefix = "focus."
    // The OS combines shields from both stores. Clearing this store cannot
    // end a mandatory break owned by the regular usage monitor.
    static var store: ManagedSettingsStore { ManagedSettingsStore(named: .init("scrollstopper.focus")) }

    static func scheduledSession(activityID: String, minutes: Int, apps: [ApplicationToken],
                                 after now: Date) -> FocusSession {
        // Leave a second for the setup sheet to clear. DeviceActivity uses whole seconds.
        let start = Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970 + 1))
        return FocusSession(activityID: activityID, deadline: start.addingTimeInterval(TimeInterval(minutes * 60)),
                            apps: apps, startsAt: start)
    }

    @discardableResult
    static func start(minutes: Int, apps: [ApplicationToken], inheritsLimits: Bool = true, blocksAll: Bool = false, now: Date = Date()) throws -> FocusSession {
        guard minuteRange.contains(minutes), (blocksAll || !apps.isEmpty) else { throw Failure.selection }
        if let previous = try SharedStore.loadProtection().focus {
            guard previous.deadline <= now else { throw Failure.alreadyRunning }
            try end(previous)
        }
        let activity = DeviceActivityName(prefix + UUID().uuidString)
        var session = scheduledSession(activityID: activity.rawValue, minutes: minutes, apps: apps, after: now)
        session.blocksAll = blocksAll
        let center = DeviceActivityCenter()
        // Register the release before applying any shield. Never wait for the
        // Screen Time daemon while holding the lock shared with its callbacks.
        let registrationBegan = Date()
        try center.startMonitoring(activity, during: Monitoring.releaseWindow(ending: session.deadline, after: minutes))
        do {
            let ready = Date()
            if (session.startsAt?.timeIntervalSince(ready) ?? 0) < 0.5 {
                // A slow registration may consume the planned opening beat.
                // Re-arm once before shielding, allowing for the measured registration time.
                let forecast = ready.addingTimeInterval(max(0, ready.timeIntervalSince(registrationBegan)))
                session = scheduledSession(activityID: activity.rawValue, minutes: minutes, apps: apps, after: forecast)
                try center.startMonitoring(activity, during: Monitoring.releaseWindow(ending: session.deadline, after: minutes))
            }
            try SharedStore.locked {
                var value = try SharedStore.loadProtection()
                guard value.focus == nil else { throw Failure.alreadyRunning }
                guard session.deadline > Date() else { throw Failure.selection }
                if inheritsLimits && Set(value.rules.map(\.token)) != Set(apps) { throw Failure.selection }
                session.blocksAll = blocksAll
                value.focus = session
                guard SharedStore.persist(value) else { throw Monitoring.ConfigurationError.storage }
                if blocksAll { store.shield.applicationCategories = .all(except: []) }
                else { store.shield.applications = Set(apps) }
            }
            return session
        } catch {
            center.stopMonitoring([activity])
            throw error
        }
    }

    static func end(_ session: FocusSession) throws {
        try end(session, when: { true })
    }

    static func dailyChanceAvailable(lastUsed lastExit: Date?, at now: Date) -> Bool {
        lastExit.map { !Calendar.current.isDate($0, inSameDayAs: now) } ?? true
    }

    static func rollToExit(_ session: FocusSession, guess: Int, at now: Date = Date(),
                           roll: () -> Int = { Int.random(in: 1...6) }) throws {
        guard (1...6).contains(guess) else { throw Failure.invalidGuess }
        try SharedStore.locked {
            var value = try SharedStore.loadProtection()
            guard let active = value.focus, active.activityID == session.activityID,
                  active.deadline > now else { return }
            if value.focusExitRoll?.applies(to: active.activityID, at: now) == true { return }
            guard dailyChanceAvailable(lastUsed: value.focusExitRoll?.rolledAt, at: now) else {
                throw Failure.earlyExitUsed
            }
            value.focusExitRoll = FocusExitRoll(activityID: active.activityID, rolledAt: now, guess: guess, face: roll())
            guard SharedStore.persist(value) else { throw Monitoring.ConfigurationError.storage }
        }
    }

    static func endEarly(_ session: FocusSession, at now: Date = Date()) throws {
        try end(session, claimingRollAt: now, when: { true })
    }

    private static func end(_ session: FocusSession, claimingRollAt now: Date? = nil,
                            when shouldEnd: () -> Bool) throws {
        let removed = try SharedStore.locked {
            var value = try SharedStore.loadProtection()
            guard var active = value.focus, active.activityID == session.activityID, shouldEnd() else { return false }
            if let now, active.deadline > now {
                guard let roll = value.focusExitRoll, roll.activityID == active.activityID,
                      roll.won else { throw Failure.noWinningRoll }
                // Mark the session expired before releasing the shield so a
                // foreground refresh can finish an interrupted release.
                active.deadline = now
                value.focus = active
                guard SharedStore.persist(value) else { throw Monitoring.ConfigurationError.storage }
            }
            // Release access even if the following disk write fails. The saved
            // record on its own can never restore a shield.
            store.clearAllSettings()
            value.focus = nil
            guard SharedStore.persist(value) else { throw Monitoring.ConfigurationError.storage }
            return true
        }
        if removed { DeviceActivityCenter().stopMonitoring([.init(session.activityID)]) }
    }

    static func reconcile(authorized: Bool, at now: Date = Date()) throws {
        guard let session = try SharedStore.loadProtection().focus else { return }
        if !authorized || session.deadline <= now || !DeviceActivityCenter().activities.contains(.init(session.activityID)) {
            try end(session)
        } else {
            // Read the shield after any concurrent start has finished committing it.
            try end(session, when: { session.blocksAll == true ? store.shield.applicationCategories != .all(except: []) : store.shield.applications != Set(session.apps) })
        }
    }

    static func intervalEnded(_ activity: DeviceActivityName, at now: Date = Date()) -> Bool {
        guard activity.rawValue.hasPrefix(prefix) else { return false }
        SharedStore.locked {
            guard let session = (try? SharedStore.loadProtection())?.focus,
                  session.activityID == activity.rawValue, session.deadline <= now else { return }
            // Keep the expired record until the app can retire the registration.
            // Stopping an activity inside its own callback can hang the daemon.
            store.clearAllSettings()
        }
        return true
    }

    static func blocks(_ token: ApplicationToken, at now: Date = Date()) -> Bool {
        guard let session = SharedStore.protection.focus, session.deadline > now else { return false }
        return session.blocksAll == true || session.apps.contains(token)
    }

    enum Failure: Error { case selection, alreadyRunning, earlyExitUsed, noWinningRoll, invalidGuess }
}
