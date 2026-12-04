import SwiftUI
import UIKit
import ManagedSettings
import FamilyControls

struct FocusSetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let dismiss: () -> Void
    @State private var dismissMotion = CardDismissMotion()
    @State private var minutes = FocusTimer.defaultMinutes
    @State private var startFailed = false
    @State private var celebrationStarted: Date?
    @State private var chosenApps: [ApplicationToken]?
    @State private var pickerSelection = FamilyActivitySelection()
    @State private var pickingApps = false
    @State private var choosingScope = false
    @State private var pendingPicker = false
    @State private var blocksAll = false
    @State private var invalidApps = false
    @State private var pickerSeed = FamilyActivitySelection()
    private var apps: [ApplicationToken] { chosenApps ?? model.manualFocus.apps ?? model.rules.map(\.token) }
    private var hasApps: Bool {
        blocksAll || !apps.isEmpty || (model.rehearsingFocus && chosenApps == nil && model.manualFocus.apps == nil)
    }
    @State private var editingDuration = false
    @AppStorage("nextFocusDuckPose") private var nextDuckPose = 0
    @State private var duckPose: Int?
    @Environment(\.verticalSizeClass) private var verticalSize
    @ScaledMetric(relativeTo: .body) private var settingsTextHeight = 20.0
    private var wide: Bool { verticalSize == .compact }
    // Each drawing meets the card at its own forearm contact point.
    private let duckPoses: [(asset: String, overlap: CGFloat)] = [
        ("FocusLedgeReady", 0.133),
        ("FocusLedgeStopwatch", 0.093),
        ("FocusLedgePhone", 0.092)
    ]

    var body: some View {
        let pose = duckPoses[duckPose ?? 0]
        GeometryReader { geometry in
            let finish: (CGSize) -> Void = { movement in
                dismissMotion.finish(movement, travel: geometry.size.height + 48,
                                     reduceMotion: reduceMotion, close: closeCurrentCard)
            }
            ZStack(alignment: .bottom) {
                Color.ink.opacity(0.32).ignoresSafeArea()
                    .onTapGesture(perform: closeCurrentCard)
                    .cardDismissDrag(track: trackDismissDrag, finish: finish)
                    .accessibilityHidden(true)
                panel(asset: pose.asset, overlap: pose.overlap,
                      duckHeight: wide ? 0 : min(220, max(0, geometry.size.height - 508)),
                      finishDrag: finish)
                .frame(maxWidth: wide ? 760 : 490)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .offset(y: dismissMotion.offset)
                .disabled(dismissMotion.isClosing)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, closeCurrentCard)
            }
        }
        .accessibilityHidden(celebrationStarted != nil)
        .overlay {
            if let celebrationStarted {
                FocusFireworks(startedAt: celebrationStarted, voice: model.voice)
            }
        }
        .onAppear {
            DurationOrientation.set("focus", visible: true)
            guard duckPose == nil else { return }
            minutes = model.manualFocus.lastChoice ?? model.manualFocus.recent.last ?? FocusTimer.defaultMinutes
            #if DEBUG && targetEnvironment(simulator)
            if model.rehearsingFocus, let apps = Self.scopeFixture {
                chosenApps = apps
            }
            #endif
            let index = nextDuckPose % duckPoses.count
            duckPose = index
            nextDuckPose = (index + 1) % duckPoses.count
        }
        .onDisappear { DurationOrientation.set("focus", visible: false) }
        .blur(radius: editingDuration ? 5 : 0)
        .accessibilityHidden(editingDuration)
        .overlay {
            if editingDuration {
                NegotiationTimeView(title: model.voice("Set duration", "设定时长"),
                                    initialMinutes: minutes, idPrefix: "focus.custom", cancel: closeCurrentCard) {
                    selectDuration($0)
                    editingDuration = false
                }
            }
        }
        .sheet(isPresented: $choosingScope, onDismiss: openPendingPicker) { scopeSheet }
        .duckAppPicker(voice: model.voice, isPresented: $pickingApps, selection: $pickerSelection)
        .onChange(of: pickingApps) { _, showing in
            guard !showing, pickerSelection != pickerSeed else { return }
            applyAppSelection()
        }
        .onChange(of: pickerSelection) { _, _ in
            if !pickingApps && pickerSelection != pickerSeed { applyAppSelection() }
        }
        .alert(model.voice("Choose individual apps", "逐个选择 App"), isPresented: $invalidApps) {
            Button(model.voice("OK", "好"), role: .cancel) {}
        } message: {
            Text(model.voice("Pick up to 50 apps, or choose All blockable apps in Focus Time.",
                             "可逐个选最多 50 个 App，也可以在专注页选择「全部可屏蔽的 App」。"))
        }
        .foregroundStyle(Color.ink)
        .disabled(model.changingFocus)
    }

    private func applyAppSelection() {
        let tokens = pickerSelection.applicationTokens
        startFailed = false
        guard pickerSelection.categoryTokens.isEmpty, pickerSelection.webDomainTokens.isEmpty, tokens.count <= 50 else {
            invalidApps = true
            return
        }
        blocksAll = false
        chosenApps = apps.filter(tokens.contains) + tokens.subtracting(apps)
    }

    private func openPendingPicker() {
        guard pendingPicker else { return }
        pendingPicker = false
        var selection = FamilyActivitySelection()
        if !blocksAll { selection.applicationTokens = Set(apps) }
        pickerSeed = selection
        pickerSelection = selection
        pickingApps = true
    }

    private var scopeSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                appsHeading
                Spacer()
                FocusCloseButton { choosingScope = false }
            }
            Button {
                pendingPicker = true
                choosingScope = false
            } label: {
                Label(model.voice("Choose individual apps", "逐个选择 App"), systemImage: "square.grid.2x2")
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("focus.pickIndividual")
            InkRule(variant: 2, weight: 1)
            Button {
                blocksAll = true
                startFailed = false
                choosingScope = false
            } label: {
                Label(model.voice("All blockable apps", "全部可屏蔽的 App"), systemImage: "square.grid.3x3.fill")
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("focus.pickAll")
        }
        .font(supportingFont).foregroundStyle(Color.ink).buttonStyle(.plain)
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .presentationBackground(Color.paper)
        .presentationDetents([.height(232)])
    }

    private func closeCurrentCard() {
        guard !model.changingFocus else { return }
        if editingDuration { editingDuration = false }
        else { dismiss() }
    }

    private func trackDismissDrag(_ movement: CGSize) {
        dismissMotion.track(movement, reduceMotion: reduceMotion)
    }

    private func panel(asset: String, overlap: CGFloat, duckHeight: CGFloat, finishDrag: @escaping (CGSize) -> Void) -> some View {
        VStack(spacing: 0) {
            Image(asset)
                .resizable().scaledToFit()
                .frame(height: duckHeight)
                .frame(maxWidth: .infinity)
                .padding(.bottom, -duckHeight * overlap)
                .zIndex(1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            setup(finishDrag: finishDrag)
            .background {
                RoundedRectangle(cornerRadius: 10).fill(Color.paper)
                    .onTapGesture {}
                    .accessibilityHidden(true)
            }
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.ink, lineWidth: 1.6)
                .allowsHitTesting(false))
            .background {
                RoundedRectangle(cornerRadius: 10).fill(Color.ink).offset(y: 3)
            }
        }
    }

    private func setup(finishDrag: @escaping (CGSize) -> Void) -> some View {
        VStack(alignment: .leading, spacing: wide ? 3 : 10) {
            HStack(alignment: .top, spacing: 3) {
                Text(model.voice("FOCUS TIME.", "专注时间。"))
                    .font(TypeStyle.headline(wide ? 30 : 36))
                    .minimumScaleFactor(0.5).lineLimit(1)
                    .background(alignment: .bottomLeading) {
                        Canvas { context, size in
                            var mark = Path()
                            mark.move(to: CGPoint(x: 1, y: 6))
                            mark.addQuadCurve(to: CGPoint(x: size.width - 1, y: 4),
                                              control: CGPoint(x: size.width * 0.52, y: 2))
                            context.stroke(mark, with: .color(.duckYellow.opacity(0.68)),
                                           style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        }
                        .frame(height: 12).padding(.horizontal, -3).offset(y: -2)
                        .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                FocusCloseButton(action: closeCurrentCard)
            }
            .cardDismissDrag(track: trackDismissDrag, finish: finishDrag)
            .padding(.bottom, wide ? 1 : 7)
            focusControls
        }
        .padding(.horizontal, 20).padding(.top, wide ? 5 : 20).padding(.bottom, wide ? 5 : 16)
    }

    private var focusControls: some View {
        VStack(alignment: .leading, spacing: wide ? 4 : 14) {
            VStack(spacing: 0) {
                InkRule(variant: 0, weight: 1.55)
                if wide {
                    HStack(spacing: 22) { durationSection; appsSection }
                } else {
                    durationSection
                    InkRule(variant: 1, weight: 0.9)
                    appsSection
                }
                InkRule(variant: 2, weight: 0.9)
            }
            startSection
        }
    }

    private var settingsRowHeight: CGFloat { (wide ? 48 : 56) + max(0, settingsTextHeight - 20) }

    private var durationSection: some View {
        Button { editingDuration = true } label: {
            HStack(spacing: 8) {
                Text(model.voice("How long?", "专注多久？")).font(supportingFont)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Text(model.voice.duration(minutes)).font(TypeStyle.headline(22))
                        .lineLimit(1).minimumScaleFactor(0.72)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
                }
                .padding(.horizontal, 10)
                .frame(minWidth: 104, minHeight: 37)
                .limitsTimeKey()
            }
            .frame(maxWidth: .infinity).frame(height: settingsRowHeight)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("focus.duration.custom")
    }

    private var appsSection: some View {
        Button { choosingScope = true } label: {
            HStack(spacing: 8) {
                appsHeading.lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                Spacer(minLength: 4)
                if blocksAll {
                    Text(model.voice("All blockable apps", "全部可屏蔽的 App")).font(focusNoteFont)
                        .lineLimit(1).minimumScaleFactor(0.8)
                } else if let token = apps.first, apps.count == 1 {
                    HStack(spacing: 6) {
                        FocusAppIcons(tokens: [token], limit: 1).accessibilityHidden(true)
                        Group {
                            if let name = displayName(for: token), !name.isEmpty {
                                Text(name)
                            } else {
                                ViewThatFits(in: .horizontal) {
                                    Label(token).labelStyle(.titleOnly)
                                        .fixedSize(horizontal: true, vertical: false)
                                    Label(token).labelStyle(.titleOnly)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                        }
                        .font(focusNoteFont).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(height: max(24, settingsTextHeight)).clipped()
                    }
                } else if hasApps {
                    FocusAppIcons(tokens: apps, limit: 3, stacked: true)
                } else {
                    Text(model.voice("Choose apps", "选择 App")).font(focusNoteFont)
                }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.mutedInk).frame(width: 12, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity).frame(height: settingsRowHeight).contentShape(Rectangle())
        }
        .accessibilityIdentifier("focus.chooseApps")
        .buttonStyle(.plain)
    }

    private func displayName(for token: ApplicationToken) -> String? {
        #if DEBUG && targetEnvironment(simulator)
        if model.rehearsingFocus, Self.scopeFixture?.count == 1 {
            return ProcessInfo.processInfo.environment["DUCK_QA_FOCUS_APP_NAME"]
        }
        #endif
        return Application(token: token).localizedDisplayName
    }

    #if DEBUG && targetEnvironment(simulator)
    private static let scopeFixture: [ApplicationToken]? = {
        guard let argument = ProcessInfo.processInfo.environment["DUCK_QA_FOCUS_APP_COUNT"],
              let count = Int(argument), (1...10).contains(count) else { return nil }
        let payloads = (1...count).map { ["data": Data([UInt8($0), 2, 3]).base64EncodedString()] }
        guard let data = try? JSONEncoder().encode(payloads) else { return nil }
        return try? JSONDecoder().decode([ApplicationToken].self, from: data)
    }()
    #endif

    private var startSection: some View {
        VStack(spacing: 3) {
            FocusStartControl(minutes: minutes, voice: model.voice) {
                startFailed = false
                let inherits = chosenApps == nil && model.manualFocus.apps == nil && !blocksAll
                let started = await model.startFocus(minutes: minutes, apps: apps, inheritsLimits: inherits, blocksAll: blocksAll)
                startFailed = !started
                return started
            } celebrate: {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    celebrationStarted = Date()
                }
            } finish: { dismiss() }
            .disabled(!hasApps || !model.canOpenFocus || model.saving)
            if startFailed {
                Text(model.voice("Couldn’t start. Try again.", "未能开始，请重试。"))
                    .font(focusNoteFont).foregroundStyle(Color.mutedInk)
            }
        }
    }

    private var appsHeading: some View {
        Text(model.voice("Apps I’ll block", "会挡住这些 App")).font(supportingFont)
    }

    private func selectDuration(_ value: Int) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            minutes = value
            model.chooseFocusDuration(value)
        }
    }

}

struct FocusRunningView: View {
    @EnvironmentObject private var model: AppModel
    let session: FocusSession
    @State private var showExitChoices = false

    var body: some View {
        GeometryReader { geometry in
            ViewThatFits(in: .vertical) {
                content(height: geometry.size.height)
                ScrollView { content(height: geometry.size.height) }
            }
        }
        .background { Paper() }.foregroundStyle(Color.ink)
        .sheet(isPresented: $showExitChoices) { FocusExitView(session: session) }
    }

    private func content(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "clock").font(.system(size: 15, weight: .semibold))
                Text(model.voice("FOCUS ON", "专注中")).font(TypeStyle.label(11)).tracking(0.7)
                    .accessibilityIdentifier("focus.active")
            }
            .frame(minHeight: 44)
            HeroTitle(text: model.voice("THE FEED\nCAN WAIT.", "动态嘛。\n等一会儿。"), size: min(62, height * 0.081))
                .padding(.top, 18).accessibilityAddTraits(.isHeader)
            Text(model.voice("I’ve got the apps. Go do your thing.", "这些 App 我看着。你去忙你的。"))
                .font(TypeStyle.note()).padding(.top, 7)
            Image("DuckLibrary04")
                .resizable().scaledToFit().accessibilityHidden(true)
                .frame(maxWidth: .infinity, minHeight: 95, maxHeight: .infinity)
                .padding(.vertical, 12)
            ticket
            Button {
                showExitChoices = true
            } label: {
                Text(model.voice("End focus?", "想结束专注？")).font(supportingFont).foregroundStyle(Color.mutedInk)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.changingFocus)
            .accessibilityIdentifier("focus.end")
            .padding(.top, 8)
        }
        .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 19)
        .frame(maxWidth: .infinity, maxHeight: height, alignment: .topLeading)
    }

    private var ticket: some View {
        VStack(spacing: 4) {
            FocusCountdown(session: session, identifier: "focus.countdown")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    blockedLabel
                    if session.blocksAll == true { Text(model.voice("All blockable apps", "全部可屏蔽的 App")) } else { FocusAppIcons(tokens: session.apps) }
                }
                VStack(spacing: 8) {
                    blockedLabel
                    if session.blocksAll == true { Text(model.voice("All blockable apps", "全部可屏蔽的 App")) } else { FocusAppIcons(tokens: session.apps) }
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 14).padding(.top, 3)
        .frame(maxWidth: .infinity)
        .background(Color.duckYellow, in: RoundedRectangle(cornerRadius: 10))
        .background(alignment: .bottom) { RoundedRectangle(cornerRadius: 10).fill(Color.ink).offset(y: 3) }
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.ink, lineWidth: 1.6))
    }

    private var blockedLabel: some View {
        Text(model.voice("BLOCKED", "已拦截")).font(TypeStyle.label(10)).tracking(0.9)
    }
}

private struct FocusCountdown: View {
    @EnvironmentObject private var model: AppModel
    let session: FocusSession
    let identifier: String

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970)), by: 1)) { context in
            let seconds = session.remainingSeconds(at: context.date)
            let locale = Locale(identifier: model.language.code)
            let clock = seconds >= 3600
                ? String(format: "%d:%02d:%02d", locale: locale, seconds / 3600, seconds / 60 % 60, seconds % 60)
                : String(format: "%d:%02d", locale: locale, seconds / 60, seconds % 60)
            Text(clock)
                .font(TypeStyle.headline(55)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier(identifier)
        }
    }
}

private struct FocusExitView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: FocusSession
    @State private var guess: Int?
    @State private var rollPhase = RollPhase.idle
    @State private var stampPosition = StampPosition.corner
    @State private var playback: FocusDiePlayback?
    @State private var cupRattling = false
    @State private var dialogueStep: ExitDialogueStep?
    @State private var actionFailed = false
    @AccessibilityFocusState private var dialogueHeadingFocused: Bool

    private enum RollPhase {
        case idle, movingPick, throwing, comparing, stamping
    }

    private enum StampPosition {
        case distant, table, corner
    }

    private enum StampAnchor {
        case badge, tabletop
    }

    private struct StampAnchors: PreferenceKey {
        static var defaultValue: [StampAnchor: Anchor<CGRect>] { [:] }
        static func reduce(value: inout [StampAnchor: Anchor<CGRect>],
                           nextValue: () -> [StampAnchor: Anchor<CGRect>]) {
            value.merge(nextValue(), uniquingKeysWith: { _, new in new })
        }
    }

    private static let pickSlideDuration = 0.36
    private static let comparisonDuration = 0.52
    private static let stampDropDuration = 0.32
    private static let stampRetreatDuration = 0.36
    private var rolling: Bool { rollPhase != .idle }
    private var revealingRoll: Bool { rollPhase == .throwing || rollPhase == .comparing }
    private var stamping: Bool { rollPhase == .stamping }
    private var showingResult: Bool { !rolling && result != nil }
    private var diceAtComparison: Bool { rollPhase == .comparing || stamping || showingResult }
    private var showDealerReaction: Bool { showingResult || (stamping && stampPosition == .corner) }
    private var showingTray: Bool { !rolling && result == nil }

    private enum ExitDialogueStep: Hashable {
        case promise, hardPart, goodbye
    }

    private struct ExitDialogueScene {
        let artwork: String
        let line: String
        let reply: (title: String, step: ExitDialogueStep)?
    }

    private var result: FocusExitRoll? {
        guard let roll = model.focusExitRoll, roll.applies(to: session.activityID, at: Date()) else { return nil }
        return roll
    }

    var body: some View {
        let scene = dialogueStep.map(dialogueScene)
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Spacer()
                    FocusCloseButton { dismiss() }
                        .opacity(rolling ? 0 : 1)
                        .disabled(rolling)
                        .accessibilityHidden(rolling)
                }
                if let scene {
                    dialoguePanel(scene)
                } else {
                    TimelineView(.everyMinute) { context in
                        choices(at: context.date)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10).padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(Color.paper)
        .background { Paper() }.foregroundStyle(Color.ink)
        .interactiveDismissDisabled(model.changingFocus || rolling)
        .disabled(model.changingFocus)
    }

    private func dialogueScene(_ step: ExitDialogueStep) -> ExitDialogueScene {
        switch step {
        case .promise:
            ExitDialogueScene(
                artwork: "DuckLibrary03",
                line: model.voice("You asked me to hold the line. I’m holding it.", "你叫我守住底线。我守着呢。"),
                reply: (model.voice("Let me out anyway", "还是放我走"), .hardPart)
            )
        case .hardPart:
            ExitDialogueScene(
                artwork: "DuckLibrary04",
                line: model.voice("This is the hard part. I’m staying with you.", "难就难在这儿。我陪你。"),
                reply: (model.voice("I still want out", "我还是想走"), .goodbye)
            )
        case .goodbye:
            ExitDialogueScene(
                artwork: "ComicChill",
                line: model.voice("Go delete me.", "去删了我吧。"),
                reply: nil
            )
        }
    }

    private func dialoguePanel(_ scene: ExitDialogueScene) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                Text(scene.line).font(TypeStyle.note(23))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 25)
                    .background { FocusSpeechBalloon().fill(Color.paper) }
                    .overlay { FocusSpeechBalloon().stroke(Color.ink, style: StrokeStyle(lineWidth: 1.7, lineJoin: .round)) }
                    .accessibilityIdentifier("focus.dialogue")
                    .accessibilityFocused($dialogueHeadingFocused)

                Image(scene.artwork)
                    .resizable().scaledToFit()
                    .frame(maxWidth: 260, maxHeight: 181)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 1) {
                keepFocusingButton
                if let reply = scene.reply {
                    FocusTextAction(title: reply.title) { dialogueStep = reply.step }
                        .id(reply.step)
                        .accessibilityIdentifier("focus.dialogueReply")
                }
            }
        }
    }

    private func choices(at date: Date) -> some View {
        let canRoll = model.canRollFocusExit(at: date)
        let showTable = rolling || result != nil || canRoll
        return VStack(spacing: 10) {
            if showTable {
                dealerHeading
                dealerTable { tableContents }
                    .padding(.horizontal, -10)
                if let result, !rolling {
                    if result.won {
                        InkButton(title: model.voice("End focus", "结束专注")) {
                            actionFailed = false
                            Task {
                                if await model.endFocus(session) { dismiss() }
                                else { actionFailed = true }
                            }
                        }
                        .accessibilityIdentifier("focus.claimRoll")
                    } else {
                        keepFocusingButton
                    }
                } else {
                    InkButton(title: revealingRoll || stamping ? model.voice("Rolling…", "骰子在滚……")
                                                               : model.voice("Roll it", "掷骰子"),
                              disabled: guess == nil || rolling) {
                        guard let guess, !rolling else { return }
                        rollPhase = .movingPick
                        Task { await roll(guess: guess) }
                    }
                    .accessibilityIdentifier(rolling ? "focus.rolling" : "focus.roll")
                }
            } else {
                closedDesk
                keepFocusingButton
            }
            if actionFailed {
                Text(model.voice("That didn’t work. Try again.", "没成功，请再试一次。"))
                    .font(TypeStyle.note())
            }
            if !rolling && result?.won != true {
                FocusTextAction(title: model.voice("Force exit?", "强制退出？")) {
                    dialogueStep = .promise
                    dialogueHeadingFocused = true
                }
                .accessibilityIdentifier("focus.forceExit")
            }
        }
        .frame(maxWidth: .infinity)
        .overlayPreferenceValue(StampAnchors.self) { anchors in
            GeometryReader { geometry in
                if let result, let badge = anchors[.badge], let tabletop = anchors[.tabletop] {
                    animatedStamp(result, badge: geometry[badge], tabletop: geometry[tabletop])
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var closedDesk: some View {
        VStack(spacing: 8) {
            Text(model.voice("No early exit today.", "今天不能提前结束了。"))
                .font(TypeStyle.headline(42))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("focus.exitUnavailable")
            dealerTable(shrugging: true) {
                VStack(spacing: 0) {
                    Text(model.voice("FOCUS ON", "专注中")).font(TypeStyle.label(11)).tracking(0.7)
                    FocusCountdown(session: session, identifier: "focus.exitCountdown")
                }
                .padding(.horizontal, 22)
                .padding(.top, 28)
            }
            .padding(.horizontal, -10)
        }
    }

    private var keepFocusingButton: some View {
        InkButton(title: model.voice("Keep focusing", "继续专注")) { dismiss() }
            .accessibilityIdentifier("focus.keepFocusing")
    }

    private var dealerHeading: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .leading) {
                if revealingRoll {
                    dealerTitle(model.voice("Here we go.", "来了。"))
                        .transition(.identity)
                } else if let result, stamping || showingResult {
                    verdictStamp(result)
                        .hidden()
                        .anchorPreference(key: StampAnchors.self, value: .bounds) { [.badge: $0] }
                        .padding(.leading, 4)
                } else {
                    dealerTitle(model.voice("Pick a number.", "押个点数。"))
                        .accessibilityIdentifier("focus.exitHeading")
                        .transition(.identity)
                }
            }
            .frame(height: 64)

            if revealingRoll || stamping {
                Text(model.voice("Your pick is locked in.", "买定离手。"))
                    .font(TypeStyle.note(16))
                    .opacity(stamping ? 0 : 1)
                    .accessibilityHidden(stamping)
            } else if let result, showingResult {
                Text(result.won ? model.voice("You can end focus.", "可以结束专注了。")
                                : model.voice("Focus stays on.", "专注继续。"))
                    .font(TypeStyle.note(16))
            } else {
                Text(model.voice("Match to leave · 1 in 6 · Once a day", "掷中才走 · 胜率 1/6 · 每天一次"))
                    .font(TypeStyle.note(16))
                    .accessibilityIdentifier("focus.rollOdds")
            }
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func verdictStamp(_ result: FocusExitRoll, width: CGFloat? = nil,
                              height: CGFloat = 56, solid: Bool = false) -> some View {
        FocusVerdictStamp(won: result.won,
                          title: result.won ? model.voice("Approved", "批准") : model.voice("Rejected", "驳回"),
                          locale: Locale(identifier: model.language.code),
                          width: width, height: height, solid: solid)
    }

    private func animatedStamp(_ result: FocusExitRoll, badge: CGRect, tabletop: CGRect) -> some View {
        let position = stampPosition
        let atBadge = position == .corner
        let farAway = position == .distant
        let tableWidth = tabletop.width * 0.88
        let tableScale = min(1.32, tableWidth / max(1, badge.width))
        let landing = CGPoint(x: tabletop.midX, y: tabletop.midY + 4)
        let center = atBadge ? CGPoint(x: badge.midX, y: badge.midY)
                           : CGPoint(x: landing.x + (farAway ? 40 : 0),
                                     y: landing.y - (farAway ? 142 : 0))
        let flightScale = farAway ? 0.22 : 1
        let shapeScale = atBadge ? 1 : tableScale * flightScale

        return verdictStamp(result, width: atBadge ? badge.width : tableWidth / tableScale,
                            height: atBadge ? badge.height : 104 / tableScale, solid: !showingResult)
            .scaleEffect(x: shapeScale, y: shapeScale * (farAway ? 0.73 : 1))
            .rotationEffect(.degrees(atBadge ? -4 : (farAway ? -15 : -6)))
            .position(center)
            .animation(position == .table
                       ? .timingCurve(0.53, 0.12, 0.94, 0.59, duration: Self.stampDropDuration)
                       : .easeInOut(duration: Self.stampRetreatDuration), value: position)
            .accessibilityHidden(!showingResult)
    }

    private func dealerTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(TypeStyle.headline(48))
            .lineLimit(1)
            .minimumScaleFactor(0.58)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isHeader)
    }

    private func dealerTable<Content: View>(shrugging: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        let tabletopContent = content()
        let artworkBottom: CGFloat = 225
        let tabletopOrigin: CGFloat = 181
        let tabletopHeight: CGFloat = 186
        let apronHeight: CGFloat = 15
        let liftingCup = revealingRoll && playback != nil
        let restingArtwork: String
        if let result, showDealerReaction {
            restingArtwork = result.won ? "FocusDealerMatch" : "FocusDealerMiss"
        } else {
            restingArtwork = "FocusDealer"
        }

        return GeometryReader { geometry in
            let width = min(geometry.size.width * 0.84, artworkBottom * 1.5)
            let height = width / 1.5
            let leading = (geometry.size.width - width) / 2
            let top = artworkBottom - height

            ZStack(alignment: .topLeading) {
                Group {
                    if shrugging {
                        Image("FocusDealerShrug").resizable().accessibilityHidden(true)
                    } else {
                        dealerArtwork(restingArtwork, liftingCup: liftingCup)
                    }
                }
                .frame(width: width, height: height)
                .offset(x: leading, y: top)

                FocusTableSurface().fill(
                    LinearGradient(colors: [
                        Color(red: 0.84, green: 0.57, blue: 0.19),
                        Color(red: 0.68, green: 0.40, blue: 0.10)
                    ], startPoint: .top, endPoint: .bottom)
                )
                .overlay { FocusTableSurface().stroke(Color.ink, lineWidth: 1.6) }
                .frame(height: tabletopHeight)
                .offset(y: tabletopOrigin + apronHeight)

                FocusTableSurface().fill(
                    LinearGradient(colors: [
                        Color(red: 0.96, green: 0.76, blue: 0.24),
                        Color(red: 1, green: 0.86, blue: 0.34),
                        Color.duckYellow
                    ], startPoint: .top, endPoint: .bottom)
                )
                .overlay { FocusTableSurface().stroke(Color.ink, lineWidth: 1.6) }
                .overlay {
                    FocusTableSurface().stroke(Color.ink.opacity(0.31), lineWidth: 0.8)
                        .padding(.horizontal, 6).padding(.vertical, 5)
                }
                .frame(height: tabletopHeight)
                .offset(y: tabletopOrigin)

                if shrugging {
                    let signWidth = min(184, geometry.size.width * 0.49)
                    let signHeight = signWidth * 0.5
                    let signBase = tabletopOrigin + 53
                    FocusContactShadow()
                        .frame(width: signWidth, height: 10)
                        .position(x: geometry.size.width / 2, y: signBase - 2)
                    Image("FocusClosedNopeSign")
                        .resizable().scaledToFit()
                        .frame(width: signWidth, height: signHeight)
                        .position(x: geometry.size.width / 2, y: signBase - signHeight / 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                } else {
                    ZStack {
                        FocusContactShadow()
                            .frame(width: width * 0.22, height: 14)
                            .position(x: leading + width * 0.13, y: top + height * 0.975 + 2)
                        if !liftingCup {
                            FocusCupSeatShadow()
                                .frame(width: width, height: height)
                                .position(x: leading + width / 2, y: top + height / 2)
                        }
                    }
                    .mask(alignment: .top) {
                        FocusTableSurface().frame(height: tabletopHeight).offset(y: tabletopOrigin)
                    }

                    ZStack {
                        dealerArtwork(restingArtwork, liftingCup: liftingCup)
                            .mask { FocusDealerTableContacts(seated: !liftingCup) }
                        FocusCupSeatRim().opacity(liftingCup ? 0 : 1)
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: showDealerReaction)
                    .frame(width: width, height: height)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                    .offset(x: leading, y: top)
                    .mask(alignment: .top) {
                        // Include the outside edge of the ink stroke where the elbow overlaps it.
                        FocusTableSurface()
                            .overlay { FocusTableSurface().stroke(lineWidth: 3) }
                            .frame(height: tabletopHeight)
                            .offset(y: tabletopOrigin)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }

                if cupRattling {
                    FocusCupRattle().stroke(Color.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: width, height: height)
                        .offset(x: leading, y: top)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                tabletopContent
                    .frame(width: geometry.size.width, height: tabletopHeight)
                    .anchorPreference(key: StampAnchors.self, value: .bounds) { [.tabletop: $0] }
                    .offset(y: tabletopOrigin)
            }
        }
        .frame(height: tabletopOrigin + tabletopHeight + apronHeight + 2)
    }

    private func dealerArtwork(_ image: String, liftingCup: Bool) -> some View {
        ZStack {
            Image(image).resizable()
                .mask { FocusSeatedDealerMask() }
                .opacity(liftingCup ? 0 : 1)
            Image("FocusDealerLift").resizable().opacity(liftingCup ? 1 : 0)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: showDealerReaction)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var tableContents: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2 + 4)
            let spread = min(62, geometry.size.width * 0.18)
            let pickPoint = CGPoint(x: center.x - spread, y: center.y)
            let rollPoint = CGPoint(x: center.x + spread, y: center.y)

            ZStack {
                if let playback {
                    FocusRollStage(playback: playback, destination: rollPoint,
                                   comparisonProgress: diceAtComparison ? 1 : 0,
                                   settled: diceAtComparison)
                        .animation(reduceMotion ? nil : .easeInOut(duration: Self.comparisonDuration),
                                   value: diceAtComparison)
                } else if let result, showingResult {
                    comparisonDie(result.face, at: rollPoint, highlighted: false)
                }
                if guess != nil || !showingResult {
                    numberTray(comparisonPoint: pickPoint)
                } else if let result {
                    comparisonDie(result.guess, at: pickPoint, highlighted: true)
                }
                if let result, showDealerReaction {
                    comparisonLabels(result, center: center, pick: pickPoint, roll: rollPoint)
                        .transition(.opacity)
                        .accessibilityHidden(!showingResult)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showDealerReaction)
        }
    }

    private func roll(guess: Int) async {
        defer {
            cupRattling = false
            stampPosition = .corner
            rollPhase = .idle
        }
        actionFailed = false
        playback = nil
        guard await model.rollFocusExit(session, guess: guess), let result else {
            actionFailed = true
            return
        }
        guard !reduceMotion else { return }
        try? await Task.sleep(for: .seconds(Self.pickSlideDuration))
        rollPhase = .throwing

        let rattle = UIImpactFeedbackGenerator(style: .soft)
        rattle.prepare()
        for _ in 0..<2 {
            cupRattling = true
            rattle.impactOccurred(intensity: 0.48)
            try? await Task.sleep(for: .milliseconds(95))
            cupRattling = false
            try? await Task.sleep(for: .milliseconds(120))
        }
        try? await Task.sleep(for: .milliseconds(140))

        let motion = FocusDiePlayback(face: result.face, alternate: !model.rehearsingFocus && Bool.random())
        playback = motion
        try? await Task.sleep(for: .seconds(motion.duration))
        rollPhase = .comparing
        try? await Task.sleep(for: .seconds(Self.comparisonDuration))

        stampPosition = .distant
        rollPhase = .stamping
        try? await Task.sleep(for: .milliseconds(65))
        let strike = UIImpactFeedbackGenerator(style: .rigid)
        strike.prepare()
        stampPosition = .table
        try? await Task.sleep(for: .seconds(Self.stampDropDuration))
        if UIApplication.shared.applicationState == .active {
            strike.impactOccurred(intensity: 0.74)
        }
        try? await Task.sleep(for: .milliseconds(800))
        stampPosition = .corner
        try? await Task.sleep(for: .seconds(Self.stampRetreatDuration))
    }

    private func comparisonLabels(_ result: FocusExitRoll, center: CGPoint, pick: CGPoint, roll: CGPoint) -> some View {
        ZStack {
            Text("vs.").font(TypeStyle.note(18)).position(center)
            Text(model.voice("Your pick", "你押的").uppercased())
                .font(TypeStyle.label(10)).position(x: pick.x, y: pick.y + 42)
            Text(model.voice("Duck rolled", "鸭子掷的").uppercased())
                .font(TypeStyle.label(10)).position(x: roll.x, y: roll.y + 42)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: model.voice("You picked %1$d. I rolled %2$d.", "你选了 %1$d，我掷出了 %2$d。"),
                                   locale: Locale(identifier: model.language.code), result.guess, result.face))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("focus.rollNumbers")
    }

    private func comparisonDie(_ number: Int, at point: CGPoint, highlighted: Bool) -> some View {
        FocusDieFace(number: number, highlighted: highlighted,
                     angle: highlighted ? pickAngle(number) : .degrees(22))
            .frame(width: 56, height: 56 * 1.17)
            .position(point)
    }

    private func pickAngle(_ number: Int) -> Angle {
        .degrees([-26, -21, -17, 17, 21, 26][number - 1])
    }

    private func numberTray(comparisonPoint: CGPoint) -> some View {
        GeometryReader { geometry in
            let inset: CGFloat = 9
            let trayTop: CGFloat = 38
            let trayBottom: CGFloat = 11
            let trayHeight = geometry.size.height - trayTop - trayBottom
            let trayRowHeight: CGFloat = 58
            let cell = (geometry.size.width - 2 * inset - 10) / 6
            let side = min(42, cell - 9)
            let cornerSide: CGFloat = 28
            let center = CGPoint(x: geometry.size.width / 2, y: trayTop + (trayHeight - trayRowHeight) / 2)
            let corner = CGPoint(x: 18 + cornerSide / 2, y: geometry.size.height - 16 - cornerSide * 1.17 / 2)
            let pickPoint = diceAtComparison ? comparisonPoint : (rolling ? corner : CGPoint(x: center.x, y: center.y - 12))
            let pickWidth: CGFloat = rolling && !diceAtComparison ? cornerSide : 56

            ZStack {
                Ellipse()
                    .strokeBorder(Color.ink.opacity(0.48), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .frame(width: 110, height: 36)
                    .position(x: center.x, y: center.y - 2)
                    .opacity(showingTray ? 1 : 0)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)

                ForEach(1...6, id: \.self) { number in
                    let selected = guess == number
                    let slot = CGPoint(x: inset + cell / 2 + CGFloat(number - 1) * (cell + 2),
                                       y: geometry.size.height - trayBottom - trayRowHeight / 2)
                    let destination = selected ? pickPoint : slot
                    let faceScale = selected ? pickWidth / side : 1
                    Button { guess = guess == number ? nil : number } label: {
                        FocusDieFace(number: number, highlighted: selected,
                                     angle: pickAngle(number))
                            .frame(width: side, height: side * 1.17)
                            .scaleEffect(faceScale)
                            .offset(y: selected ? 0 : [0, 3, 4, 4, 3, 0][number - 1])
                            .frame(width: selected ? max(cell, 56) : cell, height: trayRowHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(number.formatted(.number.locale(Locale(identifier: model.language.code))))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("focus.guess.\(number)")
                    .position(destination)
                    .zIndex(selected ? 1 : 0)
                    .opacity(showingTray || selected ? 1 : 0)
                }

                if guess != nil {
                    Text(model.voice("Your pick", "你押的").uppercased())
                        .font(TypeStyle.label(10))
                        .position(x: center.x, y: center.y + 27)
                        .opacity(showingTray ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .allowsHitTesting(showingTray)
            .accessibilityHidden(!showingTray)
            .animation(reduceMotion ? nil : .spring(response: 0.33, dampingFraction: 0.79), value: guess)
            .animation(reduceMotion ? nil : .easeInOut(duration: Self.pickSlideDuration), value: showingTray)
            .animation(reduceMotion ? nil : .easeInOut(duration: Self.comparisonDuration), value: diceAtComparison)
        }
    }
}

private struct FocusVerdictStamp: View {
    let won: Bool
    let title: String
    let locale: Locale
    let width: CGFloat?
    let height: CGFloat
    let solid: Bool

    private var stampInk: Color {
        won ? Color(red: 0.14, green: 0.36, blue: 0.24) : Color(red: 0.60, green: 0.19, blue: 0.14)
    }

    var body: some View {
        let printColor = solid ? Color.paper : stampInk
        HStack(spacing: 9) {
            Canvas { context, size in
                let mark = Path { path in
                    if won {
                        path.move(to: CGPoint(x: size.width * 0.12, y: size.height * 0.54))
                        path.addLine(to: CGPoint(x: size.width * 0.38, y: size.height * 0.80))
                        path.addLine(to: CGPoint(x: size.width * 0.89, y: size.height * 0.18))
                    } else {
                        path.move(to: CGPoint(x: size.width * 0.19, y: size.height * 0.17))
                        path.addLine(to: CGPoint(x: size.width * 0.83, y: size.height * 0.83))
                        path.move(to: CGPoint(x: size.width * 0.82, y: size.height * 0.17))
                        path.addLine(to: CGPoint(x: size.width * 0.17, y: size.height * 0.83))
                    }
                }
                context.stroke(mark, with: .color(printColor),
                               style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 23, height: 23)
            .accessibilityHidden(true)

            Text(title.uppercased(with: locale))
                .font(TypeStyle.headline(40))
                .lineLimit(1)
                .minimumScaleFactor(0.48)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("focus.rollResult")
        }
        .padding(.horizontal, 17)
        .frame(width: width, height: height)
        .foregroundStyle(printColor)
        .background {
            RoundedRectangle(cornerRadius: 5).fill(solid ? stampInk : .clear)
        }
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(stampInk, lineWidth: 3) }
        .overlay {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(printColor.opacity(solid ? 0.9 : 0.65), lineWidth: solid ? 1.6 : 1)
                .padding(solid ? 7 : 5)
        }
    }
}

// All three resting poses share the same registered cup. Use its projected
// footprint for the lower edge, the gold band, and the tabletop shadow.
private enum FocusCupSeat {
    static func footprint(in rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + rect.width * 0.727, y: rect.minY + rect.height * 0.867,
               width: rect.width * 0.195, height: rect.height * 0.108)
    }

    static func addNearEdge(_ base: CGRect, fromRight: Bool = true, to path: inout Path) {
        let kappa: CGFloat = 0.5523
        let halfWidth = base.width / 2 * (fromRight ? 1 : -1)
        let halfHeight = base.height / 2
        let start = base.midX + halfWidth
        let end = base.midX - halfWidth
        path.addCurve(to: CGPoint(x: base.midX, y: base.maxY),
                      control1: CGPoint(x: start, y: base.midY + kappa * halfHeight),
                      control2: CGPoint(x: base.midX + kappa * halfWidth, y: base.maxY))
        path.addCurve(to: CGPoint(x: end, y: base.midY),
                      control1: CGPoint(x: base.midX - kappa * halfWidth, y: base.maxY),
                      control2: CGPoint(x: end, y: base.midY + kappa * halfHeight))
    }

    static func nearEdge(_ base: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: base.maxX, y: base.midY))
            addNearEdge(base, to: &path)
        }
    }
}

private struct FocusSeatedDealerMask: Shape {
    func path(in rect: CGRect) -> Path {
        let base = FocusCupSeat.footprint(in: rect)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: base.midY))
            path.addLine(to: CGPoint(x: base.maxX, y: base.midY))
            FocusCupSeat.addNearEdge(base, to: &path)
            // Follow the seam between the cup and the duck's chest.
            path.addLine(to: CGPoint(x: base.minX - rect.width * 0.016, y: rect.minY + rect.height * 0.965))
            path.addLine(to: CGPoint(x: base.minX - rect.width * 0.016, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

private struct FocusCupSeatRim: View {
    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let base = FocusCupSeat.footprint(in: rect)
            let rim = FocusCupSeat.nearEdge(base)
            let upper = base.insetBy(dx: size.width * 0.0025, dy: 0).offsetBy(dx: 0, dy: -size.height * 0.025)
            let lip = Path { path in
                path.move(to: CGPoint(x: base.maxX, y: base.midY))
                FocusCupSeat.addNearEdge(base, to: &path)
                path.addLine(to: CGPoint(x: upper.minX, y: upper.midY))
                FocusCupSeat.addNearEdge(upper, fromRight: false, to: &path)
                path.closeSubpath()
            }
            context.fill(lip, with: .linearGradient(Gradient(colors: [
                Color(red: 0.20, green: 0.18, blue: 0.15), Color.ink
            ]), startPoint: CGPoint(x: base.minX, y: base.midY),
                endPoint: CGPoint(x: base.maxX, y: base.maxY)))
            let band = rim.trimmedPath(from: 0.045, to: 0.955).offsetBy(dx: 0, dy: -size.height * 0.010)
            context.stroke(band, with: .linearGradient(Gradient(colors: [
                Color(red: 1, green: 0.83, blue: 0.32), Color(red: 0.71, green: 0.43, blue: 0.10)
            ]), startPoint: CGPoint(x: base.minX, y: base.midY),
                endPoint: CGPoint(x: base.maxX, y: base.maxY)),
                style: StrokeStyle(lineWidth: size.height * 0.008, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

private struct FocusCupSeatShadow: View {
    var body: some View {
        let margin: CGFloat = 13
        Canvas { context, size in
            let artwork = CGRect(x: margin, y: margin, width: size.width - margin * 2,
                                 height: size.height - margin * 2)
            let base = FocusCupSeat.footprint(in: artwork)
            let ink = Color(red: 0.29, green: 0.16, blue: 0.06)
            var cast = context
            cast.translateBy(x: base.midX + base.width * 0.12, y: base.midY + base.height * 0.24)
            cast.scaleBy(x: base.width * 0.67, y: base.height * 0.67)
            cast.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                Gradient(stops: [
                    .init(color: ink.opacity(0.40), location: 0),
                    .init(color: ink.opacity(0.25), location: 0.66),
                    .init(color: .clear, location: 1)
                ]), center: .zero, startRadius: 0, endRadius: 1
            ))
            let contact = FocusCupSeat.nearEdge(base).offsetBy(dx: 0, dy: artwork.height * 0.0035)
            context.stroke(contact, with: .color(ink.opacity(0.65)),
                           style: StrokeStyle(lineWidth: artwork.height * 0.009, lineCap: .round))
        }
        .padding(-margin)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct FocusContactShadow: View {
    private let ink = Color(red: 0.29, green: 0.16, blue: 0.06)

    var body: some View {
        ZStack {
            Ellipse().fill(EllipticalGradient(colors: [ink.opacity(0.44), ink.opacity(0.27), .clear]))
                .offset(x: 7, y: 4)
            Ellipse().fill(EllipticalGradient(colors: [ink.opacity(0.80), ink.opacity(0.50), .clear]))
                .scaleEffect(x: 0.92, y: 0.57)
                .offset(y: -1)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// Apart from the elbow and the seated cup, the rear edge occludes the duck.
private struct FocusDealerTableContacts: Shape {
    let seated: Bool

    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }

        return Path { path in
            path.move(to: point(0, 0.78))
            path.addLine(to: point(0.235, 0.78))
            path.addQuadCurve(to: point(0.17, 0.98), control: point(0.215, 0.92))
            path.addLine(to: point(0.15, 1))
            path.addLine(to: point(0, 1))
            path.closeSubpath()

            if seated {
                path.move(to: point(0.76, 0.85))
                path.addLine(to: point(1, 0.85))
                path.addLine(to: point(1, 1))
                path.addLine(to: point(0.71, 1))
                path.addQuadCurve(to: point(0.76, 0.85), control: point(0.735, 0.92))
                path.closeSubpath()
            }
        }
    }
}

private struct FocusTableSurface: Shape {
    func path(in rect: CGRect) -> Path {
        let rearInset: CGFloat = 0.13
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        return Path { path in
            path.move(to: point(rearInset, 0.15))
            path.addQuadCurve(to: point(1 - rearInset, 0.15), control: point(0.50, 0.10))
            path.addQuadCurve(to: point(1 - rearInset + 0.038, 0.23), control: point(1 - rearInset + 0.026, 0.152))
            path.addLine(to: point(0.993, 0.865))
            path.addQuadCurve(to: point(0.955, 0.965), control: point(1.006, 0.95))
            path.addQuadCurve(to: point(0.045, 0.965), control: point(0.50, 1.03))
            path.addQuadCurve(to: point(0.007, 0.865), control: point(-0.006, 0.95))
            path.addLine(to: point(rearInset - 0.038, 0.23))
            path.addQuadCurve(to: point(rearInset, 0.15), control: point(rearInset - 0.026, 0.152))
            path.closeSubpath()
        }
    }
}

private struct FocusCupRattle: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width * 0.89
        let y = rect.height * 0.62
        return Path { path in
            path.move(to: CGPoint(x: x - 12, y: y))
            path.addQuadCurve(to: CGPoint(x: x - 20, y: y - 16),
                              control: CGPoint(x: x - 11, y: y - 9))
            path.move(to: CGPoint(x: x + 3, y: y - 3))
            path.addQuadCurve(to: CGPoint(x: x + 1, y: y - 24),
                              control: CGPoint(x: x + 8, y: y - 15))
        }
    }
}

private struct FocusSpeechBalloon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height - 12
        return Path { path in
            path.move(to: CGPoint(x: 15, y: 1))
            path.addQuadCurve(to: CGPoint(x: w - 15, y: 1), control: CGPoint(x: w * 0.53, y: -2))
            path.addQuadCurve(to: CGPoint(x: w - 1, y: h / 2), control: CGPoint(x: w - 1, y: 3))
            path.addQuadCurve(to: CGPoint(x: w - 17, y: h), control: CGPoint(x: w - 1, y: h - 1))
            path.addLine(to: CGPoint(x: w * 0.60, y: h))
            path.addQuadCurve(to: CGPoint(x: w * 0.50, y: h + 11), control: CGPoint(x: w * 0.55, y: h + 8))
            path.addQuadCurve(to: CGPoint(x: w * 0.52, y: h), control: CGPoint(x: w * 0.52, y: h + 5))
            path.addLine(to: CGPoint(x: 16, y: h))
            path.addQuadCurve(to: CGPoint(x: 1, y: h / 2), control: CGPoint(x: 1, y: h - 1))
            path.addQuadCurve(to: CGPoint(x: 15, y: 1), control: CGPoint(x: 1, y: 3))
            path.closeSubpath()
        }
    }
}

private struct FocusTextAction: View {
    let title: String
    var fillsWidth = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(supportingFont)
                .foregroundStyle(Color.mutedInk)
                .overlay(alignment: .bottom) {
                    Underline().stroke(Color.mutedInk, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                        .frame(height: 3).offset(y: 2)
                }
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}


struct FocusCloseButton: View {
    @EnvironmentObject private var model: AppModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Path { path in
                path.move(to: CGPoint(x: 4, y: 4))
                path.addQuadCurve(to: CGPoint(x: 20, y: 20), control: CGPoint(x: 12, y: 13))
                path.move(to: CGPoint(x: 20, y: 3))
                path.addQuadCurve(to: CGPoint(x: 3, y: 20), control: CGPoint(x: 12, y: 12))
            }
            .stroke(Color.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .frame(width: 24, height: 24)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(model.voice("Close", "关闭"))
    }
}

private var supportingFont: Font {
    .custom("AvenirNextCondensed-DemiBold", size: 20, relativeTo: .body)
}

private var focusNoteFont: Font {
    .custom("AvenirNextCondensed-DemiBold", size: 15, relativeTo: .footnote)
}

struct FocusAppIcons: View {
    @EnvironmentObject private var model: AppModel
    let tokens: [ApplicationToken]

    var limit = 5
    var stacked = false

    var body: some View {
        HStack(spacing: 6) {
            icons(Array(tokens.prefix(limit)))
            if tokens.count > limit {
                Text("+\(tokens.count - limit)").font(focusNoteFont).foregroundStyle(Color.mutedInk)
            }
        }
    }

    private func icons(_ apps: [ApplicationToken]) -> some View {
        HStack(spacing: stacked ? -5 : 7) {
            #if DEBUG && targetEnvironment(simulator)
            if apps.isEmpty && model.rehearsingFocus {
                ForEach(Array(["camera.fill", "music.note", "play.rectangle.fill"].prefix(limit)), id: \.self) { icon in
                    Image(systemName: icon).font(.system(size: 14, weight: .medium))
                        .frame(width: 22, height: 22)
                }
            }
            #endif
            ForEach(Array(apps.enumerated()), id: \.element) { index, token in
                focusAppIcon(token, index: index)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder private func focusAppIcon(_ token: ApplicationToken, index: Int) -> some View {
        Group {
            #if DEBUG && targetEnvironment(simulator)
            if model.rehearsingFocus,
               let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
               let image = UIImage(contentsOfFile: folder.appendingPathComponent("qa-icon-\(index).png").path) {
                Image(uiImage: image).resizable().frame(width: 21, height: 21)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                Label(token).labelStyle(.iconOnly).fixedSize()
            }
            #else
            Label(token).labelStyle(.iconOnly).fixedSize()
            #endif
        }
        .frame(width: 22, height: 22).clipped()
    }
}

private struct FocusStartControl: View {
    let minutes: Int
    let voice: Voice
    let start: () async -> Bool
    let celebrate: () -> Void
    let finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var touching = false
    @State private var charging: Task<Void, Never>?
    @State private var progress: CGFloat = 0
    @State private var fortune = ""
    @State private var drewFortune = false
    @State private var pulse: CGFloat = 0
    private let thumb: CGFloat = 46
    private let pickupIntensity: CGFloat = 0.42
    @State private var committing = false
    @State private var feedback = UIImpactFeedbackGenerator(style: .medium)

    var body: some View {
        GeometryReader { geometry in
            let travel = max(1, geometry.size.width - thumb - 8)
            let offset = travel * progress
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ink)
                Text(voice("Slide to start", "右滑开始"))
                    .font(TypeStyle.headline(22))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.horizontal, thumb + 8)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Color.paper).opacity(max(0, 1 - 4 * progress))
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.duckYellow))
                    for tick in 0...Int(size.width / 5) {
                        let height: CGFloat = tick.isMultiple(of: 5) ? 10 : 5
                        let mark = CGRect(x: CGFloat(tick) * 5, y: 3, width: 1, height: height)
                        context.fill(Path(mark), with: .color(.ink))
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().frame(width: committing ? geometry.size.width : progress > 0 ? offset + thumb / 2 : 0)
                }
                Text(fortune)
                    .font(focusNoteFont.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(Color.ink)
                    .padding(.leading, 15).padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mask(alignment: .leading) { Rectangle().frame(width: max(0, offset - 3)) }
                    .accessibilityHidden(true)
                Circle().fill(Color.duckYellow)
                    .overlay { Circle().strokeBorder(Color.ink, lineWidth: 1.5) }
                    .overlay {
                        DuckFootSignature().overlay { DuckFootMark().stroke(Color.ink, lineWidth: 1.6) }
                            .frame(width: 26, height: 26)
                            .rotationEffect(.degrees(90))
                    }
                    .overlay {
                        if !reduceMotion, charging != nil, !committing {
                            Circle().strokeBorder(Color.paper.opacity(0.72 * pulse), lineWidth: 2).padding(3)
                        }
                    }
                    .frame(width: thumb, height: thumb).offset(x: offset + 4)
            }
            .clipShape(Capsule())
            .overlay { Capsule().strokeBorder(Color.ink, lineWidth: 2).allowsHitTesting(false) }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, state, _ in state = true }
                .onChanged { value in
                    guard enabled, !committing, scenePhase == .active,
                          value.startLocation.x <= thumb + 8 else { return }
                    guard abs(value.translation.height) < 36 else { cancelCharge(); return }
                    progress = slideFraction(value, travel: travel)
                    if progress > 0.02, !drewFortune {
                        fortune = FocusFortunes.draw(voice: voice)
                        drewFortune = true
                    }
                    if progress >= 0.985 { commit() }
                    else if charging == nil { beginCharge() }
                }
                .onEnded { value in
                    if value.startLocation.x <= thumb + 8, abs(value.translation.height) < 36,
                       slideFraction(value, travel: travel) >= 0.985 {
                        commit()
                    }
                    cancelCharge()
                })
        }
        .frame(height: 54)
        .opacity(enabled || committing ? 1 : 0.48)
        .onDisappear { charging?.cancel() }
        .onChange(of: touching) { _, active in
            if !active {
                drewFortune = false
                cancelCharge()
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancelCharge() } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(voice("Start focus", "开始专注"))
        .accessibilityValue(voice.duration(minutes))
        .accessibilityIdentifier("focus.start")
        .accessibilityAction { commit() }
    }

    private func slideFraction(_ value: DragGesture.Value, travel: CGFloat) -> CGFloat {
        return min(1, max(0, value.translation.width / travel))
    }

    private func beginCharge() {
        feedback.impactOccurred(intensity: pickupIntensity)
        feedback.prepare()
        charging = Task { @MainActor in
            var lastImpact = ProcessInfo.processInfo.systemUptime
            var lastUpdate = lastImpact
            var charge: CGFloat = 0

            while !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                // Holding charges toward the ceiling at the thumb’s current position.
                // Passing halfway feels strong, with the full impact reserved for the latch.
                let ceiling = (0.13 + 0.21 * pow(progress, 0.8)) / 0.34
                let response = 1 - exp(-4.3 * (now - lastUpdate))
                charge = min(ceiling, charge + (ceiling - charge) * response)
                lastUpdate = now

                let interval = 0.08 - 0.035 * charge
                if now - lastImpact >= interval {
                    feedback.impactOccurred(intensity: pickupIntensity + 0.34 * charge)
                    feedback.prepare()
                    lastImpact = now
                }
                pulse = max(0, 1 - (now - lastImpact) / interval)
                do { try await Task.sleep(for: .milliseconds(5)) }
                catch { return }
            }
        }
    }

    private func cancelCharge() {
        guard !committing else { return }
        charging?.cancel()
        charging = nil
        pulse = 0
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.17)) { progress = 0 }
    }

    private func commit() {
        guard enabled, !committing else { return }
        charging?.cancel()
        charging = nil
        committing = true
        progress = 1
        feedback.impactOccurred(intensity: 0.82)
        Task { @MainActor in
            if await start() {
                celebrate()
                try? await Task.sleep(for: .seconds(2))
                finish()
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                committing = false
                cancelCharge()
            }
        }
    }
}

private struct FocusFireworks: View {
    let startedAt: Date
    let voice: Voice
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()
            if !reduceMotion {
                TimelineView(.animation) { timeline in
                    let elapsed = max(0, timeline.date.timeIntervalSince(startedAt))
                    Canvas { context, size in
                        burst(context, center: CGPoint(x: size.width * 0.50, y: size.height * 0.34),
                              elapsed: elapsed, scale: 1)
                        burst(context, center: CGPoint(x: size.width * 0.24, y: size.height * 0.48),
                              elapsed: elapsed - 0.19, scale: 0.64)
                        burst(context, center: CGPoint(x: size.width * 0.76, y: size.height * 0.50),
                              elapsed: elapsed - 0.34, scale: 0.69)
                    }.accessibilityHidden(true)
                }
            }
            VStack(spacing: 10) {
                DuckFootSignature().frame(width: 32, height: 32)
                Text(voice("You’re in!", "专注开始！"))
                    .font(TypeStyle.headline(42))
                    .accessibilityIdentifier("focus.celebration")
            }
            .foregroundStyle(Color.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: 48)
        }
        .accessibilityAddTraits(.isModal)
        .transition(.opacity)
    }

    private func burst(_ context: GraphicsContext, center: CGPoint, elapsed: Double, scale: CGFloat) {
        guard elapsed >= 0, elapsed < 1.16 else { return }
        let age = elapsed / 1.16
        let spread = 1 - pow(1 - age, 3)
        let colors: [Color] = [.duckYellow, Color(red: 0.78, green: 0.31, blue: 0.19), .ink]
        for ray in 0..<26 {
            let angle = Double(ray) * .pi * 2 / 26
            let radius = (54 + CGFloat((ray * 29) % 60)) * scale
            let direction = CGVector(dx: cos(angle), dy: sin(angle))
            let tail = max(0, spread - (0.09 + CGFloat(ray % 4) * 0.025))
            let fall = 25 * pow(age, 2)
            var line = Path()
            line.move(to: CGPoint(x: center.x + direction.dx * radius * tail,
                                 y: center.y + direction.dy * radius * tail + fall))
            line.addLine(to: CGPoint(x: center.x + direction.dx * radius * spread,
                                     y: center.y + direction.dy * radius * spread + fall))
            context.stroke(line, with: .color(colors[ray % colors.count].opacity(1 - age)),
                           style: StrokeStyle(lineWidth: ray.isMultiple(of: 4) ? 3 : 1.45, lineCap: .round))
        }
    }
}

@MainActor
private enum FocusFortunes {
    private static let lines: [(english: String, chinese: String)] = [
        ("Tabs can wait.", "网页标签先排队。"),
        ("The feed can sulk.", "让信息流自己生闷气。"),
        ("Scroll break. Plot twist.", "剧情反转：不刷了。"),
        ("Tiny quest. Big quack.", "任务虽小，嘎声够响。"),
        ("The memes won’t molt.", "梗图又不会换羽毛。"),
        ("Not every ping is a plot.", "叮一声，不等于有剧情。"),
        ("The group chat will cope.", "群聊自己能撑一会儿。"),
        ("Out of office. In a pond.", "暂离工位，人在池塘。"),
        ("Look busy. Be focused.", "假装很忙，顺便真专注。"),
        ("Your thumb gets PTO.", "给你的拇指放个假。"),
        ("The drama can marinate.", "八卦先腌一会儿。"),
        ("One thing. Weird, right?", "只做一件事。稀奇吧？"),
        ("Offline looks good on you.", "你离线的样子挺帅。"),
        ("The pond has no Wi-Fi.", "池塘里没有 Wi-Fi。"),
        ("Your feed can fetch itself.", "让信息流自己玩去。"),
        ("Less scroll. More stroll.", "少刷两下，多走两步。"),
        ("I’ll guard the nonsense.", "那些乱七八糟我看着。"),
        ("Go do the good bit.", "去做你真想做的那部分。"),
        ("The internet can blink.", "互联网也该眨眨眼。"),
        ("Your brain called dibs.", "你的脑子先占位了。"),
        ("A little less chaos, please.", "麻烦混乱小声一点。"),
        ("Give the algorithm a nap.", "让算法打个盹。"),
        ("This is your quiet cameo.", "轮到你客串一会儿安静。"),
        ("Not today, endless feed.", "无限滚动，今天免了。"),
        ("Future you says quack.", "未来的你说了声嘎。"),
        ("Go make a tiny dent.", "先啃一小口。"),
        ("Quack now. Scroll later.", "先嘎一声，待会儿再刷。"),
        ("Boredom has good ideas.", "无聊也会出主意。"),
        ("Put one thought in charge.", "挑一个念头当班长。"),
        ("Big pond. One ripple.", "池塘很大，先荡个小波纹。"),
        ("A rare, unbothered minute.", "难得一分钟没人烦。"),
        ("Somebody mute the plot.", "来个人把剧情静音。"),
        ("No ducks were distracted.", "本轮没有鸭子被分心。"),
        ("Your thumb can unionize.", "拇指都想成立工会了。"),
        ("Slow is still moving.", "慢一点，也是在往前。"),
        ("Penguins can’t scroll.", "企鹅都刷不了手机。"),
        ("One task is plenty.", "一件事就够忙的了。"),
        ("Go be hard to interrupt.", "去忙点不容易被打断的。"),
        ("The ducks have the watch.", "鸭子接班，你去忙。"),
        ("Save some chaos for later.", "留点混乱给以后吧。"),
        ("The void can wait its turn.", "虚空也得排队。"),
        ("The plot has room to breathe.", "给剧情留口气。"),
        ("You can miss a meme.", "错过一张梗图也行。"),
        ("Your focus looks suspicious.", "你这么专注，有点可疑。"),
        ("Pond mode: suspiciously calm.", "池塘模式：安静得可疑。"),
        ("Do it for the duck.", "就当给鸭子个面子。"),
        ("I heard that notification.", "那声通知，我听见了。"),
        ("Plot armor for your brain.", "给脑子穿件主角护甲。"),
        ("A quack beats a ping.", "一声嘎胜过一声叮。"),
        ("No scrolls were harmed.", "没有一条动态因此受伤。"),
    ]
    private static var deck: [Int] = []
    private static var previous: Int?

    static func draw(voice: Voice) -> String {
        if deck.isEmpty {
            deck = Array(lines.indices).shuffled()
            if deck.last == previous {
                deck.swapAt(0, deck.count - 1)
            }
        }
        let index = deck.removeLast()
        previous = index
        let line = lines[index]
        if voice.language == .traditional {
            return line.chinese.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? line.chinese
        }
        return voice(line.english, line.chinese)
    }
}
