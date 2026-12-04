import SwiftUI
import UIKit
import FamilyControls
import ManagedSettings

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var pose: DuckPose?
    @State private var replayBeat = false
    private var settledPose: DuckPose { pose ?? restingPose }
    @State private var playback = 0
    @State private var previousEdit: (field: String, index: Int, from: Int)?
    @State private var showPicker = false
    @State private var timeMenu: TimeMenu?
    @State private var showCustomTime = false
    @State private var customTimeMinutes = ScrollPolicy.defaultUsage
    @State private var customTimeTitle = ""
    @State private var customTimeToken: ApplicationToken?
    @State private var customTimeIcon: UIImage?
    @State private var applyCustomTime: ((Int) -> Void)?
    @Environment(\.dynamicTypeSize) private var sizeCategory
    private enum TimerOwner: Hashable {
        case app(ApplicationToken)
        case example(Int)
    }
    @State private var expandedTimers: [TimerOwner] = []
    @State private var notesOwners: Set<TimerOwner> = []
    @State private var openedUsageThisVisit = false
    @State private var displayTime = Date()
    #if DEBUG && targetEnvironment(simulator)
    @State private var exampleClock = Date()
    #endif
    @State private var order: [ApplicationToken] = []
    private var tokens: [ApplicationToken] { order.filter { model.selection.applicationTokens.contains($0) } }
    #if DEBUG && targetEnvironment(simulator)
    @State private var exampleLimit = ProcessInfo.processInfo.arguments.contains("--qa-ruler-55")
        ? [55,55,4,15,5,30,10,5,20]
        : [ProcessInfo.processInfo.arguments.contains("--qa-first-selection") ? 20 : 5,10,20,15,5,30,10,5,20]
    private var sampleCount: Int {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--qa-multi-lock") { return 4 }
        if args.contains("--qa-first-selection") { return 1 }
        if args.contains("--qa-nine") { return 9 }
        if args.contains("--qa-store-market") {
            return min(9, max(1, UserDefaults.standard.integer(forKey: "qaStoreExampleCount")))
        }
        return args.contains("--qa-three") ? 3 : 2
    }
    @State private var exampleRest = [ProcessInfo.processInfo.arguments.contains("--qa-reset-three") ? 3 : 15,5,15,10,5,15,5,10,5]
    private var exampleNames: [String] {
        if ProcessInfo.processInfo.arguments.contains("--qa-multi-lock") { return ["rednote", "Instagram", "YouTube", "Netflix"] }
        if ProcessInfo.processInfo.arguments.contains("--qa-instagram-first") { return ["Instagram", "rednote"] }
        let fallback = ["rednote","Instagram","Discord","Drums","Photos","Maps","Notes","Reminders","Calendar"]
        guard ProcessInfo.processInfo.arguments.contains("--qa-store-market") else { return fallback }
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let data = try? Data(contentsOf: folder.appendingPathComponent("qa-app-names.json")),
              let names = try? JSONDecoder().decode([String].self, from: data), names.count == fallback.count else { return fallback }
        return names
    }
    #endif
    private var sample: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("--qa-limits")
        #else
        return false
        #endif
    }
    private var hasSelection: Bool { sample || !model.selection.applicationTokens.isEmpty }
    private var needsAccess: Bool { !model.authorized && !sample }
    var body: some View {
        VStack(spacing: 0) {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    HStack(alignment: .bottom, spacing: 0) {
                        Text(model.voice("YOUR LIMITS.", "你的限度。").replacingOccurrences(of: "YOUR LIMITS.", with: "YOUR\nLIMITS."))
                            .font(TypeStyle.headline(57)).lineSpacing(-13).lineLimit(3).minimumScaleFactor(0.55)
                            .accessibilityAddTraits(.isHeader).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 22).padding(.bottom, 8)
                        Button {
                            playback += 1
                        } label: {
                            Image((replayBeat && !reduceMotion ? (settledPose == .look ? .specs : .look) : settledPose).rawValue)
                                .resizable().scaledToFit().frame(maxWidth: 158)
                                .contentShape(Rectangle())
                        }.disabled(reduceMotion)
                            .opacity(showCustomTime ? 0 : 1)
                            .accessibilityLabel(model.voice("Replay duck reaction", "重播鸭子表情"))
                            .accessibilityIdentifier("setup.replayDuck")
                    }
                    Rectangle().fill(Color.ink).frame(height: 3)
                    if needsAccess || !hasSelection {
                        Text(needsAccess
                             ? model.voice("Screen Time lets the duck pause the apps you pick.", "授权屏幕使用时间，鸭子就能在到点时拦住你选的 App。")
                             : model.voice("Pick the apps you lose time to.", "选出那些让你一刷就忘了时间的 App。"))
                            .font(.custom("AvenirNextCondensed-DemiBold", size: 22, relativeTo: .body))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 24).padding(.vertical, 22)
                    } else {
                        Section {
                            configuredApps
                            #if DEBUG && targetEnvironment(simulator)
                            if sample { exampleApps }
                            #endif
                        } header: { headings }
                    }
                }
            }
            .overlayPreferenceValue(UsageGuideAnchors.self) { anchors in
                GeometryReader { bounds in
                    if let heading = anchors[.heading], let label = anchors[.label], let name = anchors[.appName] {
                        let header = bounds[heading]
                        let caption = bounds[label]
                        let target = bounds[name]
                        if target.midY > header.maxY, target.midY < bounds.size.height {
                            usageHint
                                .frame(width: caption.width, height: caption.height, alignment: .leading)
                                .position(x: caption.midX, y: caption.midY)
                            usageArrow(label: caption, name: target)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .onAppear {
                if !sample { model.refresh() }
                syncOrder()
                if let rule = model.rules.first(where: { $0.id == model.openTimerRuleID && tokens.contains($0.token) }) {
                    expandedTimers = [.app(rule.token)]
                    openedUsageThisVisit = true
                    reader.scrollTo(rule.token, anchor: .center)
                } else if let focus = model.focusedToken { reader.scrollTo(focus, anchor: .center) }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                var nextRefresh = Date.distantPast
                while !Task.isCancelled {
                    let now = Date()
                    if now >= nextRefresh, !sample, !model.isRehearsal {
                        model.refreshUsageIfChanged()
                        nextRefresh = now.addingTimeInterval(2)
                    }
                    displayTime = now
                    do { try await Task.sleep(for: .seconds(1)) }
                    catch { return }
                }
            }
            .onChange(of: model.selection.applicationTokens) { _, _ in
                previousEdit = nil
                pose = nil
                syncOrder()
            }
        }
            VStack(spacing: 8) {
                InkRule(variant: 2, weight: 1.15).padding(.horizontal, 22)
                if !hasSelection || needsAccess {
                    InkButton(title: hasSelection ? model.voice("Allow Screen Time", "允许屏幕使用时间") : model.voice("Select apps", "选择 App"), disabled: model.authorizing) {
                        Task {
                            if needsAccess { await model.requestAccess() }
                            if model.authorized && !hasSelection { showPicker = true }
                        }
                    }.padding(.horizontal, 24).padding(.bottom, 8)
                        .accessibilityIdentifier(hasSelection ? "setup.authorize" : "setup.selectApp")
                } else {
                    HStack(spacing: 18) {
                        Button { showPicker = true } label: {
                            Text(model.voice("Change apps", "增删 App"))
                                .font(.custom("AvenirNextCondensed-DemiBold", size: 20))
                                .padding(.bottom, 4)
                                .overlay(alignment: .bottom) {
                                    Underline(tapered: true).fill(Color.ink)
                                        .frame(height: 4).accessibilityHidden(true)
                                }
                                .frame(minHeight: 44)
                        }.disabled(!model.authorized && !sample).accessibilityIdentifier("setup.selectApp")
                        Button { model.save() } label: {
                            HStack(spacing: 8) {
                                Text(model.saving ? model.voice("Starting…", "启动中…") : ((model.enabled || sample) && model.onboarded ? model.voice("Save changes", "保存修改") : model.voice("Put the duck on duty", "让鸭子上班")))
                                    .multilineTextAlignment(.center)
                                Image(systemName: "arrow.right").font(.body)
                            }.font(TypeStyle.headline(22)).padding(.horizontal, 16)
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .foregroundStyle(Color.paper).background(Color.ink, in: RoundedRectangle(cornerRadius: 7))
                        }.accessibilityIdentifier("setup.save").disabled(!sample && (!model.authorized || tokens.isEmpty))
                    }.padding(.horizontal, 24).padding(.bottom, 8)
                }
            }.background(Color.paper).fixedSize(horizontal: false, vertical: true)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack { Spacer(); CloseButton { dismiss() }
                .opacity(showCustomTime ? 0 : 1)
                .allowsHitTesting(!showCustomTime)
            }.padding(.trailing, 12).background(Color.paper)
        }
        .accessibilityHidden(timeMenu != nil || showCustomTime)
        .overlayPreferenceValue(TimeChipBounds.self) { anchors in
            if let menu = timeMenu, let anchor = anchors[menu.id] {
                GeometryReader { geometry in
                    timeDropdown(menu, anchor: geometry[anchor], size: geometry.size)
                }
            }
        }
        .buttonStyle(.plain).background { Paper() }.foregroundStyle(Color.ink)
        .blur(radius: showCustomTime ? 5 : 0)
        .disabled(model.saving).interactiveDismissDisabled(model.saving || showCustomTime)
            .task(id: playback) {
                guard playback > 0, !reduceMotion else { return }
                replayBeat = true
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    replayBeat = false
                } catch { return }
            }
            .overlay {
                if showCustomTime {
                    NegotiationTimeView(title: customTimeTitle, initialMinutes: customTimeMinutes,
                                        token: customTimeToken, exampleIcon: customTimeIcon, cancel: {
                        showCustomTime = false
                        applyCustomTime = nil
                    }) { minutes in
                        applyCustomTime?(minutes)
                        showCustomTime = false
                        applyCustomTime = nil
                    }
                }
            }
            .duckAppPicker(voice: model.voice, isPresented: $showPicker, selection: $model.selection)
            .onChange(of: model.selection) { _, _ in
                // The picker can publish its final selection after dismissing.
                if !showPicker { finishPicking() }
            }
            .onChange(of: showPicker) { _, open in
                if !open { finishPicking() }
            }
            .alert(model.voice("Check your selection", "检查所选项目"), isPresented: Binding(
                get: { model.selectionIssue != nil },
                set: { if !$0 { model.selectionIssue = nil } }
            ), presenting: model.selectionIssue) { issue in
                if issue == .unsupportedItems && !model.selection.applicationTokens.isEmpty {
                    Button(model.voice("Keep selected apps", "保留已选 App")) { model.keepSelectedApps() }
                }
                Button(model.voice("Change apps", "增删 App")) { showPicker = true }
                Button(model.voice("Cancel", "取消"), role: .cancel) {}
            } message: { issue in
                Text(issue.message(model.voice))
            }
            .alert(model.voice("Something didn’t stick.", "刚才没设好。"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button(model.voice("Got it", "知道了"), role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
    private func finishPicking() {
        guard model.checkSelection() else { return }
        // With no rows there is no Save button: commit an explicit clear now.
        model.saveEmptySelectionIfNeeded()
    }
    // A persistent expression follows current settings, including previously saved rules.
    private var restingPose: DuckPose {
        #if DEBUG && targetEnvironment(simulator)
        if sample {
            return (0..<sampleCount).contains { DuckPose.isLenient(use: exampleLimit[$0], rest: exampleRest[$0]) } ? .look : .writing
        }
        #endif
        return model.selection.applicationTokens.contains { token in
            DuckPose.isLenient(use: model.limits[token] ?? ScrollPolicy.defaultUsage, rest: model.breaks[token] ?? ScrollPolicy.defaultBreak)
        } ? .look : .writing
    }
    private let chipWidth: CGFloat = 84
    private let chipSpacing: CGFloat = 12
    private var usageTitle: String { model.voice("Use for", "使用上限") }
    private var restTitle: String { model.voice("Break for", "休息时长") }

    // Pick once in list order, with active restrictions taking precedence over usage.
    private var hintOwner: TimerOwner? {
        guard !openedUsageThisVisit else { return nil }
        #if DEBUG && targetEnvironment(simulator)
        if sample {
            let indices = 0..<sampleCount
            let target = indices.first { (exampleState(at: $0).cooldownUntil ?? .distantPast) > displayTime }
                ?? indices.first { exampleState(at: $0).countedUsageMinutes(at: displayTime) > 0 }
            return target.map(TimerOwner.example)
        }
        #endif
        let focus = model.focusSession
        let target = tokens.first { token in
            model.state(for: token).isResting(at: displayTime) ||
                ((focus?.deadline ?? .distantPast) > displayTime && focus?.apps.contains(token) == true)
        } ?? tokens.first { (model.countedUsageMinutes(for: model.state(for: $0), at: displayTime) ?? 0) > 0 }
        return target.map(TimerOwner.app)
    }

    private var configuredApps: some View {
        let target = hintOwner
        return ForEach(Array(tokens.enumerated()), id: \.element) { index, token in
            let state = model.state(for: token)
            let rule = model.rules.first { $0.token == token }
            let focus = model.focusSession.flatMap { $0.apps.contains(token) ? $0 : nil }
            let usage = Binding(get: { model.limits[token] ?? ScrollPolicy.defaultUsage }, set: { model.limits[token] = $0 })
            let rest = Binding(get: { model.breaks[token] ?? ScrollPolicy.defaultBreak }, set: { model.breaks[token] = $0 })
            row(index, owner: .app(token), state: state, monitoring: model.countedUsageMinutes(for: state, at: Date()) != nil,
                savedLimit: rule?.limit, savedRest: rule?.restMinutes,
                focusStart: focus?.startsAt, focusEnd: focus?.deadline, hint: target == .app(token),
                usage: usage, rest: rest) {
                Label(token).labelStyle(.iconOnly).fixedSize().scaleEffect(1.2)
            } name: {
                if let name = Application(token: token).localizedDisplayName, !name.isEmpty {
                    Text(name)
                } else {
                    Label(token).labelStyle(.titleOnly).frame(height: 28).clipped()
                }
            }.id(token)
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    private func exampleState(at index: Int) -> SessionState {
        let args = ProcessInfo.processInfo.arguments
        let count = args.contains("--qa-usage-last") ? (index == sampleCount - 1 ? 3 : 0)
            : args.contains("--qa-ruler-55") && index < 3 ? [27,54,2][index] : (args.contains("--qa-usage-progress") ? max(0, 4 - 2 * index) : 0)
        let locked = (index == 0 && args.contains("--qa-locked")) || ([0, 2, 3].contains(index) && args.contains("--qa-multi-lock"))
        return SessionState(cooldownUntil: locked ? exampleClock.addingTimeInterval(138) : nil,
                            usageRun: count > 0 ? UsageRun(minutes: count, lastDelivery: args.contains("--qa-reset-three") ? exampleClock.addingTimeInterval(-120) : exampleClock) : nil,
                            lastInterruptionAt: locked ? exampleClock.addingTimeInterval(138 - 900) : nil)
    }

    private var exampleApps: some View {
        let iconPrefix = ProcessInfo.processInfo.arguments.contains("--qa-multi-lock") ? "qa-lock-icon-" : "qa-icon-"
        let target = hintOwner
        return ForEach(0..<sampleCount, id: \.self) { i in
            row(i, owner: .example(i), state: exampleState(at: i), monitoring: true, savedLimit: exampleLimit[i],
                savedRest: exampleRest[i],
                focusStart: exampleClock.addingTimeInterval(-60), focusEnd: i == 0 && ProcessInfo.processInfo.arguments.contains("--qa-multi-lock") ? exampleClock.addingTimeInterval(240) : nil,
                hint: target == .example(i), usage: $exampleLimit[i], rest: $exampleRest[i]) {
                if let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
                   let img = UIImage(contentsOfFile: url.appendingPathComponent("\(iconPrefix)\(i).png").path) {
                    Image(uiImage: img).resizable().frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            } name: {
                Text(exampleNames[i])
            }
        }
    }
    #endif

    private func appName(_ name: some View, used: Int, limit: Int?) -> some View {
        name.font(.system(size: 20, weight: .semibold))
            // Screen Time can supply the title in its own rendered view.
            .shadow(color: .ink, radius: 0, x: 0.3, y: 0)
            .shadow(color: .ink, radius: 0, x: -0.2, y: 0)
            .overlay(alignment: .leading) {
                GeometryReader { bounds in
                    if used > 0, let limit, limit > 0 {
                        segments(count: limit, fraction: Double(used) / Double(limit), compact: true)
                            .frame(width: min(52, bounds.size.width))
                            .rotationEffect(.degrees(-1), anchor: .leading)
                    } else {
                        let width = min(42, bounds.size.width)
                        Path { pen in
                            pen.move(to: CGPoint(x: 0.7, y: 1.8))
                            pen.addQuadCurve(to: CGPoint(x: width, y: 1.0),
                                             control: CGPoint(x: width * 0.72, y: -0.4))
                            pen.addQuadCurve(to: CGPoint(x: 0.9, y: 3.5),
                                             control: CGPoint(x: width * 0.64, y: 1.5))
                            pen.addQuadCurve(to: CGPoint(x: 0.7, y: 1.8),
                                             control: CGPoint(x: -0.3, y: 3))
                            pen.closeSubpath()
                        }.fill(Color.ink)
                    }
                }.frame(height: 4).offset(y: 14).accessibilityHidden(true)
            }
    }

    private var headings: some View {
        HStack(spacing: 0) {
            Text(model.voice("Apps", "App")).font(TypeStyle.headline(23)).fixedSize()
            // Keep the same column geometry when the hint is dismissed or scrolls out of view.
            usageHint.hidden().accessibilityHidden(true)
                .anchorPreference(key: UsageGuideAnchors.self, value: .bounds) { [.label: $0] }
                .padding(.leading, 7)
            Spacer(minLength: 2)
            if !sizeCategory.isAccessibilitySize {
                HStack(spacing: chipSpacing) {
                    ForEach([usageTitle, restTitle], id: \.self) { title in
                        Text(title).frame(width: chipWidth).multilineTextAlignment(.center)
                    }
                }.font(.custom("AvenirNextCondensed-Bold", size: 19))
            }
        }.padding(.vertical, 14).overlay(alignment: .bottom) { InkRule(variant: 0, weight: 1.35) }
            .padding(.horizontal, 22).background(Color.paper)
            .transformAnchorPreference(key: UsageGuideAnchors.self, value: .bounds) { $0[.heading] = $1 }
    }

    private var usageHint: some View {
        Text(model.voice("Tap for usage", "点名称看用时"))
            .font(.custom("BradleyHandITCTT-Bold", size: 14, relativeTo: .footnote))
            .foregroundStyle(Color.mutedInk)
            .rotationEffect(.degrees(-3))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("setup.usageHint")
    }

    private enum GuidePart: Hashable { case heading, label, appName }

    private struct UsageGuideAnchors: PreferenceKey {
        static var defaultValue: [GuidePart: Anchor<CGRect>] { [:] }
        static func reduce(value: inout [GuidePart: Anchor<CGRect>], nextValue: () -> [GuidePart: Anchor<CGRect>]) {
            value.merge(nextValue()) { _, newest in newest }
        }
    }

    private func usageArrow(label: CGRect, name: CGRect) -> some View {
        let start = CGPoint(x: label.minX + min(24, label.width * 0.35), y: label.maxY + 1)
        let tip = CGPoint(x: name.midX, y: name.minY - 2)
        let drop = tip.y - start.y
        return Path { pen in
            pen.move(to: start)
            pen.addCurve(to: tip,
                         control1: CGPoint(x: start.x + min(12, drop * 0.09), y: start.y + drop * 0.38),
                         control2: CGPoint(x: tip.x + min(32, drop * 0.45), y: tip.y - min(26, drop * 0.32)))
            pen.move(to: CGPoint(x: tip.x + 2, y: tip.y - 7))
            pen.addLine(to: tip)
            pen.addLine(to: CGPoint(x: tip.x + 8, y: tip.y - 1))
        }.stroke(Color.mutedInk, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            .accessibilityHidden(true)
    }

    private func row(_ index: Int, owner: TimerOwner, state: SessionState, monitoring: Bool,
                     savedLimit: Int?, savedRest: Int?, focusStart: Date?, focusEnd: Date?, hint: Bool, usage: Binding<Int>, rest: Binding<Int>,
                     @ViewBuilder icon: () -> some View, @ViewBuilder name: () -> some View) -> some View {
        let unlockAt = max(state.cooldownUntil ?? .distantPast, focusEnd ?? .distantPast)
        let locked = unlockAt > displayTime
        let used = monitoring && !locked && savedLimit != nil ? state.countedUsageMinutes(at: displayTime) : 0
        let usageValue = used > 0 ? String(format: model.voice("%@ used", "已用 %@"), model.voice.duration(used)) : ""
        let stacked = sizeCategory.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        let expanded = expandedTimers.contains(owner)
        let toggleDetails = {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if expanded {
                    expandedTimers.removeAll { $0 == owner }
                    notesOwners.remove(owner)
                } else {
                    if locked || used > 0 {
                        openedUsageThisVisit = true
                    }
                    expandedTimers.append(owner)
                }
                if case let .app(token)? = expandedTimers.last {
                    model.openTimerRuleID = model.rules.first { $0.token == token }?.id ?? ""
                } else {
                    model.openTimerRuleID = ""
                }
            }
        }
        return VStack(alignment: .leading, spacing: 0) {
            layout {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: toggleDetails) {
                        HStack(spacing: 8) {
                            icon().frame(width: 29, height: 28)
                                .overlay(alignment: .bottomTrailing) {
                                    if locked { AppLockMark().offset(x: 3, y: 3) }
                                }
                            appName(name(), used: used, limit: savedLimit)
                                .anchorPreference(key: UsageGuideAnchors.self, value: .bounds) { hint ? [.appName: $0] : [:] }
                        }
                            .lineLimit(1)
                            .allowsHitTesting(false)
                            .font(.custom("AvenirNextCondensed-DemiBold", size: 20, relativeTo: .body))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityValue(locked ? model.voice("Locked", "已锁定") : usageValue)
                        .accessibilityHint(expanded ? model.voice("Hide timer details", "收起计时详情") : model.voice("Show timer details", "展开计时详情"))
                        .accessibilityIdentifier("setup.timerDetails.\(index)")
                }
                HStack(spacing: chipSpacing) {
                    timeChip(usageTitle, id: "usage", index: index, value: usage, choices: ScrollPolicy.minuteOptions)
                    timeChip(restTitle, id: "rest", index: index, value: rest, choices: ScrollPolicy.breakOptions)

                }
            }.padding(.vertical, 10).frame(minHeight: 72)
            if expanded {
                if locked {
                    let start = focusEnd == unlockAt ? focusStart : state.lastInterruptionAt
                    let duration = start.map { unlockAt.timeIntervalSince($0) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(unlockLabel(at: unlockAt))
                            .font(.custom("AvenirNextCondensed-DemiBold", size: 16, relativeTo: .subheadline))
                            .foregroundStyle(Color.mutedInk)
                            .accessibilityIdentifier("timer.unlocksIn")
                        segments(count: 5, fraction: duration.flatMap { $0 > 0 ? 1 - unlockAt.timeIntervalSince(displayTime) / $0 : nil })
                    }
                    .padding(.leading, 37).padding(.trailing, 2)
                    .padding(.top, stacked ? 0 : -9).padding(.bottom, 12)
                } else {
                    timerDetails(owner: owner, index: index, state: state, monitoring: monitoring, limit: savedLimit, rest: savedRest, now: displayTime)
                        .padding(.horizontal, 14).padding(.bottom, 14)
                }
            }
        }.overlay(alignment: .bottom) { InkRule(variant: index + 1, weight: 0.9) }.padding(.horizontal, 22)
    }

    private func unlockLabel(at deadline: Date) -> AttributedString {
        let time = clockText(ceil(deadline.timeIntervalSince(displayTime)))
        var label = AttributedString(String(format: model.voice("Unlocks in %@", "%@ 后解锁"), time))
        if let range = label.range(of: time) {
            label[range].font = .custom("AvenirNextCondensed-Bold", size: 19, relativeTo: .body).monospacedDigit()
            label[range].foregroundColor = .ink
        }
        return label
    }

    @ViewBuilder private func timerDetails(owner: TimerOwner, index: Int, state: SessionState, monitoring: Bool, limit: Int?, rest: Int?, now: Date) -> some View {
        let voice = model.voice
        VStack(alignment: .leading, spacing: 6) {
            if let limit, let rest, monitoring {
                let used = state.countedUsageMinutes(at: now)
                let hasUpdate = state.usageRun?.lastDelivery.map { $0 <= now && Calendar.current.isDate($0, inSameDayAs: now) } ?? false
                ruler(left: used == 0 ? voice("<1 min logged", "已记录不足 1 分钟") : String(format: voice("%@ used", "已用 %@"), voice.duration(used)),
                      right: String(format: used == 0 ? voice("%@ left", "剩 %@") : voice("~%@ left", "约剩 %@"),
                                    voice.duration(max(0, limit - used))),
                      minutes: limit, fraction: Double(used) / Double(max(1, limit)), owner: owner, index: index, hasUpdate: hasUpdate)
                if scenePhase == .active, let remaining = state.minutesToReset(observedSince: model.activeSince, rest: rest, at: now) {
                    Text(String(format: voice("~%@ to reset", "约 %@ 后清零"), voice.duration(remaining)))
                        .accessibilityIdentifier("timer.resetEstimate")
                }
                if notesOwners.contains(owner), hasUpdate, let last = state.usageRun?.lastDelivery {
                    timerLine(voice("Since last update", "距上次用量更新"), clockText(now.timeIntervalSince(last)))
                    if let gap = state.usageRun?.estimatedGapAtResetMinutes {
                        timerLine(voice("Gap that reset use (est.)", "上次清零时的离开时长（估算）"), voice.duration(gap))
                    }
                }
            } else if limit == nil {
                Text(voice("Save to start this timer.", "保存后开始计时。"))
            } else if !model.enabled {
                Text(voice("Off duty", "已下班"))
            } else {
                Text(voice("Usage timer unavailable.", "暂时无法读取用时。"))
            }
        }.font(.custom("AvenirNextCondensed-DemiBold", size: 16, relativeTo: .subheadline))
            .foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
    }

    private func ruler(left: String, right: String, minutes: Int, fraction: Double?, owner: TimerOwner, index: Int, hasUpdate: Bool) -> some View {
        Button {
            if !notesOwners.insert(owner).inserted { notesOwners.remove(owner) }
        } label: {
            VStack(spacing: 7) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        rulerLabel(left)
                        Spacer(minLength: 0)
                        rulerLabel(right)
                    }.fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 2) {
                        rulerLabel(left)
                        rulerLabel(right)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if let fraction {
                    segments(count: minutes, fraction: fraction)
                }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .disabled(!hasUpdate)
            .accessibilityLabel(left).accessibilityValue(right)
            .accessibilityHint(!hasUpdate ? "" : notesOwners.contains(owner) ? model.voice("Hide timer details", "收起计时详情") : model.voice("Show timer details", "展开计时详情"))
            .accessibilityIdentifier("timer.ruler.\(index)")
    }

    private func segments(count requestedCount: Int, fraction: Double?, compact: Bool = false) -> some View {
        let count = min(5, max(1, requestedCount))
        return HStack(spacing: compact ? 2 : 3) {
            ForEach(0..<count, id: \.self) { index in
                let fill = min(1, max(0, (fraction ?? 0) * Double(count) - Double(index)))
                GeometryReader { cell in
                    let paintedCell = ZStack(alignment: .leading) {
                        (compact ? Color(red: 201/255, green: 193/255, blue: 173/255) : Color(red: 227/255, green: 221/255, blue: 205/255))
                        Color(red: 37/255, green: 35/255, blue: 29/255)
                            .frame(width: cell.size.width * fill)
                    }
                    if compact {
                        paintedCell.mask { InkDash(index: index) }
                    } else {
                        paintedCell
                    }
                }
            }
        }.frame(height: compact ? 5 : 12).accessibilityHidden(true)
    }

    private func rulerLabel(_ text: String) -> some View {
        var styled = AttributedString(text)
        for match in text.matches(of: #/[:\p{Nd}]+/#) {
            let range = match.range
            if let run = Range(range, in: styled) { styled[run].font = TypeStyle.headline(29).monospacedDigit() }
        }
        return Text(styled).font(.custom("AvenirNextCondensed-DemiBold", size: 17, relativeTo: .body))
            .fixedSize(horizontal: true, vertical: true)
    }

    private func timerLine(_ title: String, _ value: String) -> some View {
        LabeledContent(title) { Text(value).monospacedDigit().fontWeight(.bold) }
            .foregroundStyle(Color.ink)
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(value)
            .accessibilityIdentifier("timer." + title)
    }

    private func clockText(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func timeChip(_ field: String, id: String, index: Int, value: Binding<Int>, choices: [Int]) -> some View {
        let historyKey = "limits.duration.recent." + id
        let recent = UserDefaults.standard.array(forKey: historyKey) as? [Int] ?? []
        let formatted = model.voice.duration(value.wrappedValue)
        let styled = durationLabel(value.wrappedValue, numberSize: value.wrappedValue >= 60 ? 22 : 26, unitSize: 15)
        let update: (Int) -> Void = { next in
                    UserDefaults.standard.set(Array(([next] + recent.filter { $0 != next }).prefix(3)), forKey: historyKey)
                    let old = value.wrappedValue
                    guard next != old else { return }
                    let wasLenient = restingPose == .look
                    let before = settledPose
                    value.wrappedValue = next
                    let undoing = previousEdit?.field == id && previousEdit?.index == index && previousEdit?.from == next
                    replayBeat = false
                    playback = 0
                    if restingPose == .look {
                        // Keep eye contact, but acknowledge every new choice with a different still.
                        pose = before == .look ? .specs : .look
                    } else if wasLenient {
                        pose = .writing
                    } else {
                        pose = before.next(change: next - old, usage: id == "usage", undoing: undoing)
                    }
                    previousEdit = (id, index, old)
        }
        let availableChoices = recent + Array(Set(choices + [value.wrappedValue]).subtracting(recent)).sorted()
        return VStack(spacing: 2) {
            if sizeCategory.isAccessibilitySize { Text(field).font(.caption) }
            let chipID = "setup." + id + ".\(index)"
            Button {
                timeMenu = TimeMenu(id: chipID, title: field, selected: value.wrappedValue, choices: availableChoices) { minutes in
                    timeMenu = nil
                    update(minutes)
                } custom: {
                    timeMenu = nil
                    customTimeTitle = field
                    customTimeToken = tokens.indices.contains(index) ? tokens[index] : nil
                    customTimeIcon = nil
                    #if DEBUG && targetEnvironment(simulator)
                    if sample, let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                        customTimeIcon = UIImage(contentsOfFile: folder.appendingPathComponent("qa-icon-\(index).png").path)
                    }
                    #endif
                    customTimeMinutes = value.wrappedValue
                    applyCustomTime = update
                    showCustomTime = true
                }
            } label: {
                HStack(spacing: 4) {
                    Text(styled).font(.custom("AvenirNextCondensed-DemiBold", size: 15)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                }.frame(width: chipWidth, height: 37)
                    .limitsTimeKey()
                    .frame(minHeight: 46)
            }
            .accessibilityLabel(field).accessibilityValue(formatted).accessibilityIdentifier(chipID)
            .anchorPreference(key: TimeChipBounds.self, value: .bounds) { [chipID: $0] }
        }
    }

    private func durationLabel(_ minutes: Int, numberSize: CGFloat, unitSize: CGFloat) -> AttributedString {
        var label = AttributedString()
        for character in model.voice.duration(minutes) {
            var part = AttributedString(String(character))
            part.font = character.isNumber ? TypeStyle.headline(numberSize)
                : .custom("AvenirNextCondensed-DemiBold", size: unitSize)
            label += part
        }
        return label
    }

    private func timeDropdown(_ menu: TimeMenu, anchor: CGRect, size: CGSize) -> some View {
        let margin: CGFloat = 12
        let gap: CGFloat = 6
        let width = min(size.width - 2 * margin, sizeCategory.isAccessibilitySize ? 270 : 184)
        let availableHeight = max(0, size.height - 2 * margin)
        let x = max(margin, min(anchor.maxX - width, size.width - margin - width))
        let rowHeight: CGFloat = sizeCategory.isAccessibilitySize ? 60 : 44
        let desiredHeight = CGFloat(menu.choices.count) * rowHeight + 96
        let height = min(desiredHeight, availableHeight)
        let below = anchor.maxY + gap
        let above = anchor.minY - gap - height
        let y = below + height <= size.height - margin ? below
            : above >= margin ? above
            : max(margin, min(below, size.height - margin - height))

        return ZStack(alignment: .topLeading) {
            Color.ink.opacity(0.12)
                .ignoresSafeArea()
                .onTapGesture { timeMenu = nil }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                Text(menu.title)
                    .font(TypeStyle.label(12))
                    .foregroundStyle(Color.mutedInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 10)
                    .accessibilityAddTraits(.isHeader)
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(menu.choices, id: \.self) { minutes in
                                let selected = minutes == menu.selected
                                Button { menu.select(minutes) } label: {
                                    HStack {
                                        Text(durationLabel(minutes, numberSize: 23, unitSize: 16))
                                        Spacer(minLength: 6)
                                        if selected {
                                            Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy))
                                        }
                                    }
                                    .padding(.horizontal, 10).frame(minHeight: rowHeight)
                                    .background {
                                        if selected {
                                            RoundedRectangle(cornerRadius: 3).fill(Color.duckYellow)
                                                .padding(.vertical, 4)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .id(minutes)
                            }
                        }
                    }
                    .onAppear { reader.scrollTo(menu.selected, anchor: .center) }
                }
                InkRule(variant: 2, weight: 1)
                Button(action: menu.custom) {
                    HStack(spacing: 8) {
                        Image(systemName: "pencil").font(.system(size: 15, weight: .semibold))
                            .accessibilityHidden(true)
                        Text(model.voice("Custom", "自定义"))
                            .font(.custom("AvenirNextCondensed-DemiBold", size: 19, relativeTo: .body))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
            .padding(6)
            .frame(width: width, height: height)
            .background {
                RoundedRectangle(cornerRadius: 6).fill(Color.paper)
                    .shadow(color: .ink, radius: 0, x: 3, y: 3)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.ink, lineWidth: 1.6))
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { timeMenu = nil }
            .offset(x: x, y: y)
        }
    }

    private func syncOrder() {
        let selected = model.selection.applicationTokens
        let removed = Set(order).subtracting(selected).map(TimerOwner.app)
        expandedTimers.removeAll { removed.contains($0) }
        notesOwners.subtract(removed)
        order = order.filter { selected.contains($0) }
        for rule in model.rules where selected.contains(rule.token) && !order.contains(rule.token) { order.append(rule.token) }
        for token in selected where !order.contains(token) { order.append(token) }
    }
}


private struct TimeMenu {
    let id: String
    let title: String
    let selected: Int
    let choices: [Int]
    let select: (Int) -> Void
    let custom: () -> Void
}

private struct TimeChipBounds: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private enum DuckPose: String {
    case writing = "LimitsDuck", specs = "LimitsSpecs", approve = "LimitsApprove"
    case look = "DuckLibrary03", erase = "LimitsErase"

    static func isLenient(use: Int, rest: Int) -> Bool {
        use >= 30 || (use >= 20 && rest <= 5)
    }

    func next(change: Int, usage: Bool, undoing: Bool) -> Self {
        if undoing { return self == .erase ? .specs : .erase }
        let extraScroll = usage ? change : -change
        if extraScroll >= 30 { return self == .erase ? .look : .erase }
        if extraScroll >= 15 { return self == .look ? .specs : .look }
        if extraScroll > 0 { return self == .specs ? .look : .specs }
        return self == .approve ? .specs : .approve
    }
}

/// Draft-only editor: Deal updates the limits form; its Save changes still commits the rules.
struct NegotiationTimeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let initialMinutes: Int
    let token: ApplicationToken?
    let exampleIcon: UIImage?
    let idPrefix: String
    let cancel: () -> Void
    let apply: (Int) -> Void
    @AppStorage("customTimeNextFoldedPose") private var nextFoldedPose = false
    @State private var duckAsset: String?
    @State private var hours = 0
    @State private var minutes = 0
    @State private var inputError: String?
    @State private var dismissMotion = CardDismissMotion()

    init(title: String, initialMinutes: Int, token: ApplicationToken? = nil, exampleIcon: UIImage? = nil,
         idPrefix: String = "customTime", cancel: @escaping () -> Void, apply: @escaping (Int) -> Void) {
        self.title = title
        self.initialMinutes = initialMinutes
        self.token = token
        self.exampleIcon = exampleIcon
        self.idPrefix = idPrefix
        self.cancel = cancel
        self.apply = apply
    }

    private var total: Int { hours * 60 + minutes }
    var body: some View {
        GeometryReader { geometry in
        let finishDrag: (CGSize) -> Void = { movement in
            dismissMotion.finish(movement, travel: geometry.size.height + 48, reduceMotion: reduceMotion, close: cancel)
        }
        ZStack {
            Color.ink.opacity(0.32).ignoresSafeArea()
                .onTapGesture(perform: cancel)
                .cardDismissDrag(track: trackDismissDrag, finish: finishDrag)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                Spacer(minLength: 6)
                if geometry.size.height > 450 {
                Image(duckAsset ?? "CustomDuckThinking")
                    .resizable().scaledToFit()
                    .frame(width: min(geometry.size.width * 0.60, geometry.size.height * 0.32),
                           height: min(geometry.size.width * 0.60, geometry.size.height * 0.32), alignment: .bottom)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, -25)
                    .zIndex(1)
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if let token {
                        Label(token).labelStyle(.iconOnly).fixedSize().frame(width: 28, height: 28)
                    } else if let exampleIcon {
                        Image(uiImage: exampleIcon).resizable().scaledToFit()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                    }
                    Text(title).lineLimit(1).minimumScaleFactor(0.8)
                }.font(.custom("AvenirNextCondensed-DemiBold", size: 21))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .overlay {
                        NegotiationHeaderPan(track: trackDismissDrag, finish: finishDrag) {
                            dismissMotion.reset(reduceMotion: reduceMotion)
                        }.padding(.trailing, 54).accessibilityHidden(true)
                    }
                    .overlay(alignment: .trailing) {
                    Button(action: cancel) {
                        Image(systemName: "xmark").font(.system(size: 20, weight: .heavy))
                            .frame(width: 52, height: 48).contentShape(Rectangle())
                    }.accessibilityLabel(model.voice("Cancel", "取消"))
                        .accessibilityIdentifier(idPrefix + ".cancel")
                }

                PaperDurationWheels(hours: $hours, minutes: $minutes, idPrefix: idPrefix, compact: geometry.size.height <= 450)

                VStack(spacing: 8) {
                    if let inputError {
                        Text(inputError).font(.custom("AvenirNextCondensed-DemiBold", size: 16))
                            .foregroundStyle(Color(red: 0.65, green: 0.16, blue: 0.12))
                            .accessibilityIdentifier(idPrefix + ".error")
                    }
                    Button {
                        guard ScrollPolicy.minuteRange.contains(total) else {
                            inputError = model.voice("Choose 1 minute to 24 hours.", "请选择 1 分钟至 24 小时。")
                            return
                        }
                        apply(total)
                    } label: {
                        HStack(spacing: 7) {
                            Text(model.voice("Deal", "成交")).font(TypeStyle.headline(24))
                            DuckFootSignature()
                                .frame(width: 26, height: 26).rotationEffect(.degrees(-10))
                                .accessibilityHidden(true)
                        }.padding(.horizontal, 16)
                            .frame(minWidth: 135, minHeight: 50)
                            .foregroundStyle(Color.paper)
                            .background(Color.ink, in: RoundedRectangle(cornerRadius: 6))
                    }.accessibilityLabel(model.voice("Deal", "成交"))
                        .accessibilityIdentifier(idPrefix + ".deal")
                }.padding(.top, 12)
            }
            .padding(.horizontal, 18).padding(.bottom, 18).padding(.top, 20)
            .background {
                RoundedRectangle(cornerRadius: 9).fill(Color.paper)
                    .onTapGesture {}
                    .accessibilityHidden(true)
            }
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.ink, lineWidth: 1.7).allowsHitTesting(false))
            .background {
                RoundedRectangle(cornerRadius: 9).fill(Color.ink).offset(x: 1, y: 3)
            }
                Spacer(minLength: 6)
            }
            .frame(maxWidth: 490)
            .padding(.horizontal, 15).padding(.bottom, 10)
            .offset(y: dismissMotion.offset)
            .disabled(dismissMotion.isClosing)
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .foregroundStyle(Color.ink).buttonStyle(.plain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, cancel)
        .onAppear {
            DurationOrientation.set("wheel", visible: true)
            guard duckAsset == nil else { return }
            duckAsset = nextFoldedPose ? "CustomDuckFolded" : "CustomDuckThinking"
            nextFoldedPose.toggle()
            hours = initialMinutes / 60
            minutes = initialMinutes % 60
        }
        .onDisappear { DurationOrientation.set("wheel", visible: false) }
        .onChange(of: total) { _, _ in inputError = nil }
    }

    private func trackDismissDrag(_ movement: CGSize) {
        dismissMotion.track(movement, reduceMotion: reduceMotion)
    }
}

// Recognize alongside the system sheet's pan without covering the duration wheels.
private struct NegotiationHeaderPan: UIViewRepresentable {
    let track: (CGSize) -> Void
    let finish: (CGSize) -> Void
    let reset: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UIView {
        let surface = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        pan.delegate = context.coordinator
        surface.addGestureRecognizer(pan)
        return surface
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: NegotiationHeaderPan
        init(parent: NegotiationHeaderPan) { self.parent = parent }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func handle(_ pan: UIPanGestureRecognizer) {
            let movement = pan.translation(in: pan.view?.window)
            let translation = CGSize(width: movement.x, height: movement.y)
            switch pan.state {
            case .changed: parent.track(translation)
            case .ended: parent.finish(translation)
            case .cancelled, .failed: parent.reset()
            default: break
            }
        }
    }
}

struct PaperDurationWheels: View {
    @EnvironmentObject private var model: AppModel
    @Binding var hours: Int
    @Binding var minutes: Int
    let idPrefix: String
    var compact = false

    var body: some View {
        let hoursLabel = model.voice("Hours", "小时")
        let minutesLabel = model.voice("Minutes", "分钟")
        let maximumHours = ScrollPolicy.minuteRange.upperBound / 60
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text(hoursLabel).frame(maxWidth: .infinity)
                Text(minutesLabel).frame(maxWidth: .infinity)
            }
            .font(.custom("AvenirNextCondensed-DemiBold", size: 18))
            .padding(.horizontal, 20).padding(.top, 4)

            HStack(spacing: 16) {
                PaperTimeWheel(value: $hours, values: 0...maximumHours,
                               label: hoursLabel, identifier: "\(idPrefix).hours")
                PaperTimeWheel(value: $minutes, values: 0...59,
                               label: minutesLabel, identifier: "\(idPrefix).minutes")
                    .disabled(hours == maximumHours).opacity(hours == maximumHours ? 0.35 : 1)
            }
            .frame(height: compact ? 144 : 240).clipped()
            .padding(.horizontal, 20)
            .background(alignment: .center) {
                RoundedRectangle(cornerRadius: 4).fill(Color.duckYellow).frame(height: 52)
                    .overlay(alignment: .top) { InkRule(variant: 1, weight: 1) }
                    .overlay(alignment: .bottom) { InkRule(variant: 2, weight: 1) }
            }
        }
        .onChange(of: hours) { _, next in
            if next == maximumHours { minutes = 0 }
        }
    }
}

struct PaperTimeWheel: View {
    @Binding var value: Int
    let values: ClosedRange<Int>
    let label: String
    let identifier: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        PaperWheelScroll(value: $value, values: values)
            .frame(height: PaperWheelScrollView.rowHeight * 5)
            .sensoryFeedback(.selection, trigger: value)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label).accessibilityValue(String(value))
            .accessibilityIdentifier(identifier)
            .accessibilityAdjustableAction { direction in
                guard isEnabled else { return }
                switch direction {
                case .increment: value = min(values.upperBound, value + 1)
                case .decrement: value = max(values.lowerBound, value - 1)
                @unknown default: break
                }
            }
    }
}

private struct PaperWheelScroll: UIViewRepresentable {
    @Binding var value: Int
    let values: ClosedRange<Int>
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PaperWheelScrollView {
        let wheel = PaperWheelScrollView(values: values)
        wheel.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.require(toFail: wheel.panGestureRecognizer)
        wheel.addGestureRecognizer(tap)
        return wheel
    }

    func updateUIView(_ wheel: PaperWheelScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.control = self
        wheel.isUserInteractionEnabled = isEnabled

        // The wheel owns its position throughout a drag and its deceleration.
        // Only external selection changes should reposition it here.
        if coordinator.selection != value {
            let animate = coordinator.selection != nil && isEnabled && !reduceMotion
            coordinator.selection = value
            wheel.setContentOffset(CGPoint(x: 0, y: wheel.offset(for: value)), animated: animate)
            wheel.updateAppearance()
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var control: PaperWheelScroll
        var selection: Int?

        init(_ control: PaperWheelScroll) { self.control = control }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            (scrollView as? PaperWheelScrollView)?.updateAppearance()
        }

        func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                       targetContentOffset: UnsafeMutablePointer<CGPoint>) {
            guard let wheel = scrollView as? PaperWheelScrollView, control.isEnabled else { return }
            let current = wheel.contentOffset.y
            let target = targetContentOffset.pointee.y
            let number = wheel.number(at: control.reduceMotion ? current : target)
            targetContentOffset.pointee.y = wheel.offset(for: number)
            commit(number)
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { settle(scrollView) }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            settle(scrollView)
        }

        private func settle(_ scrollView: UIScrollView) {
            guard let wheel = scrollView as? PaperWheelScrollView, control.isEnabled else { return }
            let number = wheel.number(at: wheel.contentOffset.y)
            commit(number)
            let offset = wheel.offset(for: number)
            if abs(wheel.contentOffset.y - offset) > 0.25 {
                wheel.setContentOffset(CGPoint(x: 0, y: offset), animated: !control.reduceMotion)
            }
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let wheel = tap.view as? PaperWheelScrollView, control.isEnabled else { return }
            let number = wheel.number(at: tap.location(in: wheel).y - PaperWheelScrollView.rowHeight * 2.5)
            commit(number)
            wheel.setContentOffset(CGPoint(x: 0, y: wheel.offset(for: number)), animated: !control.reduceMotion)
        }

        private func commit(_ number: Int) {
            selection = number
            if control.value != number { control.value = number }
        }
    }
}

private final class PaperWheelScrollView: UIScrollView {
    static let rowHeight: CGFloat = 48
    private let values: ClosedRange<Int>
    private let rows: [UILabel]

    init(values: ClosedRange<Int>) {
        self.values = values
        rows = values.map { number in
            let row = UILabel()
            row.text = String(number)
            row.textAlignment = .center
            row.font = UIFont(name: "AvenirNextCondensed-Heavy", size: 45) ?? .systemFont(ofSize: 45, weight: .black)
            row.textColor = UIColor(Color.ink)
            row.isAccessibilityElement = false
            return row
        }
        super.init(frame: .zero)
        contentSize = CGSize(width: 0, height: CGFloat(rows.count + 4) * Self.rowHeight)
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        bounces = false
        scrollsToTop = false
        decelerationRate = .normal
        accessibilityElementsHidden = true
        rows.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        if contentSize.width != bounds.width {
            contentSize.width = bounds.width
            for (index, row) in rows.enumerated() {
                row.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: Self.rowHeight)
                row.center = CGPoint(x: bounds.midX, y: (CGFloat(index) + 2.5) * Self.rowHeight)
            }
        }
        updateAppearance()
    }

    func offset(for number: Int) -> CGFloat {
        CGFloat(number - values.lowerBound) * Self.rowHeight
    }

    func number(at offset: CGFloat) -> Int {
        min(values.upperBound, max(values.lowerBound, values.lowerBound + Int((offset / Self.rowHeight).rounded())))
    }

    func updateAppearance() {
        let position = contentOffset.y / Self.rowHeight
        for (index, row) in rows.enumerated() {
            let distance = abs(CGFloat(index) - position)
            row.isHidden = distance >= 3
            guard !row.isHidden else { continue }
            let focus = max(0, 1 - distance)
            let scale = (30 + 15 * focus) / 45
            row.transform = CGAffineTransform(scaleX: scale, y: scale)
            row.alpha = distance < 1 ? 0.4 + 0.6 * focus : max(0.16, 0.4 - 0.24 * (distance - 1))
        }
    }
}

private struct AppLockMark: View {
    var body: some View {
        Canvas { ink, _ in
            var shackle = Path()
            shackle.move(to: CGPoint(x: 4, y: 8))
            shackle.addLine(to: CGPoint(x: 4, y: 5.5))
            shackle.addCurve(to: CGPoint(x: 11, y: 5.5),
                             control1: CGPoint(x: 4, y: 0.5), control2: CGPoint(x: 11, y: 0.5))
            shackle.addLine(to: CGPoint(x: 11, y: 8))
            let body = Path(roundedRect: CGRect(x: 1.5, y: 6.6, width: 12, height: 8.2), cornerRadius: 1.6)
            ink.stroke(shackle, with: .color(.ink), lineWidth: 2)
            ink.fill(body, with: .color(.ink))
            var beak = Path()
            beak.move(to: CGPoint(x: 4.5, y: 10.6))
            beak.addQuadCurve(to: CGPoint(x: 10.4, y: 10.2), control: CGPoint(x: 6.4, y: 8.6))
            beak.addQuadCurve(to: CGPoint(x: 4.5, y: 11.9), control: CGPoint(x: 8.6, y: 12))
            beak.closeSubpath()
            ink.fill(beak, with: .color(.duckYellow))
        }
        .frame(width: 15, height: 16).rotationEffect(.degrees(-5))
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

extension View {
    func duckAppPicker(voice: Voice, isPresented: Binding<Bool>, selection: Binding<FamilyActivitySelection>) -> some View {
        familyActivityPicker(headerText: voice("Open a category and pick individual apps.", "展开分类，逐个选择 App。"),
                             isPresented: isPresented, selection: selection)
    }
}
