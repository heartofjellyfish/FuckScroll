import SwiftUI
import FamilyControls

@main
struct ScrollStopperApp: App {
    @UIApplicationDelegateAdaptor(DurationOrientation.self) private var orientation
    @StateObject private var model = AppModel()
    #if DEBUG
    init() {
        if ProcessInfo.processInfo.arguments.contains("--reset-manual-focus") {
            do {
                if let session = try SharedStore.loadProtection().focus { try FocusTimer.end(session) }
                print("Manual focus cleared:", try SharedStore.loadProtection().focus == nil)
            } catch { print("Manual focus reset failed:", error) }
        }
    }
    #endif
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model).environment(\.locale, Locale(identifier: model.language.code))
                .tint(.ink)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var reveal: DuckRevealRequest?
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var usageProbePresented = false
    #endif
    var body: some View {
        Group {
            if let reveal {
                DuckComicReveal(voice: model.voice, edition: reveal.edition) { self.reveal = nil }
            } else {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--usage-probe") { UsageProbeView() }
            else if !model.onboarded { WelcomeView() }
            else { HomeView() }
            #else
            if !model.onboarded { WelcomeView() }
            else { HomeView() }
            #endif
            }
        }
        .preferredColorScheme(reveal?.edition == 0 ? .dark : .light)
        .sheet(isPresented: $model.showSetup) { SetupView() }
        .sheet(isPresented: $model.showSettings) { SettingsView() }
        .fullScreenCover(item: $model.interruption) { mode in InterruptionView(preview: mode.preview, initialMood: mode.mood) }
        .onAppear {
            ReminderTrial.cancel()
            receiveReveal()
        }
        .onReceive(AuthorizationCenter.shared.$authorizationStatus.removeDuplicates().receive(on: DispatchQueue.main)) { _ in
            model.refresh()
            if scenePhase == .active && model.authorized { Task { await model.restoreUsageMonitoring() } }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.recordForeground(phase == .active)
            if phase == .active { ReminderTrial.cancel(); receiveReveal(); model.refresh() }
            if phase == .active && model.authorized && !model.isRehearsal {
                Task.detached { FocusSchedules.restore() }
            }
            if phase == .background { model.firstDutyThisVisit = false }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await model.restoreUsageMonitoring()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--diagnose-usage") {
                while !Task.isCancelled {
                    let status = AuthorizationCenter.shared.authorizationStatus
                    let authorized = model.authorized
                    await Task.detached { UsageProbe.exportCurrentTimers(authorized: authorized, status: status.rawValue) }.value
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                }
            }
            #endif
        }
        .onOpenURL { url in
            #if DEBUG
            if url.host == "usage-probe" { usageProbePresented = true; return }
            #endif
            model.refresh()
        }
        #if DEBUG
        .sheet(isPresented: $usageProbePresented) { UsageProbeView() }
        #endif
        .task(id: model.session.cooldownUntil) {
            guard let deadline = model.session.cooldownUntil else { return }
            let delay = max(0, deadline.timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            model.refresh()
        }
        .task(id: model.focusSession?.deadline) {
            guard let deadline = model.focusSession?.deadline else { return }
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
            catch { return }
            model.refresh()
        }
    }
    private func receiveReveal() {
        #if DEBUG && targetEnvironment(simulator)
        if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--qa-edition-") }), let n = Int(arg.suffix(1)), (0...2).contains(n) {
            reveal = DuckRevealRequest(edition: n, created: Date()); return
        }
        #endif
        guard let request = DuckRevealRequest.consume() else { return }
        model.showSettings = false
        model.showSetup = false
        model.interruption = nil
        reveal = request
    }

}

@MainActor
final class DurationOrientation: NSObject, UIApplicationDelegate {
    private static var surfaces = Set<String>()
    private static var mask: UIInterfaceOrientationMask { surfaces.isEmpty ? .portrait : .allButUpsideDown }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.mask }

    static func set(_ surface: String, visible: Bool) {
        if visible { surfaces.insert(surface) } else { surfaces.remove(surface) }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            let root = scene.keyWindow?.rootViewController
            root?.setNeedsUpdateOfSupportedInterfaceOrientations()
            root?.presentedViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if surfaces.isEmpty { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
        }
    }
}
