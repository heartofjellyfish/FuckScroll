import SwiftUI
import FamilyControls
import ManagedSettings

struct FocusScheduleView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    private enum Page { case list, overview, templates, edit }
    @State private var page = Page.list
    @State private var editorOrigin = Page.list
    @State private var editorMotion = CardDismissMotion()
    private enum Detail { case time, days }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var editingName: Bool
    @State private var detail: Detail?
    @State private var punched = false
    @State private var falling = false
    @State private var plans: [FocusPlan] = []
    @State private var draft = FocusPlan(name: "", start: 540, end: 585, weekdays: [2,3,4,5,6], apps: [])
    @State private var selection = FamilyActivitySelection()
    @State private var picking = false
    @State private var error: String?
    @State private var deleteCandidate: FocusPlan?
    @State private var revealedTicket: UUID?
    @State private var showingEditorActions = false
    @State private var busy = false
    private var v: Voice { model.voice }
    private var editing: Bool { plans.contains { $0.id == draft.id } }
    private var underlyingPage: Page { page == .edit ? editorOrigin : page }
    private let deleteInk = Color(red: 0.64, green: 0.19, blue: 0.14)
    private let weekdays = Set(2...6), everyDay = Set(1...7), weekends: Set<Int> = [1,7]
    private var templateNames: [String] { [v("Deep work","深度专注"),v("Bedtime","睡觉时间"),v("Slow morning","悠闲早晨")] }

    var body: some View {
        Group {
            if underlyingPage == .list { listPage }
            else { scheduleSubpage }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(page == .edit)
        .disabled(busy)
        .blur(radius: page == .edit ? 5 : 0)
        .background(Color.paper)
        .overlay { if page == .edit { planEditor } }
        .foregroundStyle(Color.ink)
        .presentationDetents([.large])
        .presentationDragIndicator(page == .edit ? .hidden : .automatic)
        .interactiveDismissDisabled(deleteCandidate != nil || busy || page != .list)
        .modifier(deletionDialog)
    }

    private var listPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(v("Schedules", "定时计划"))
                    .font(TypeStyle.headline(32))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                FocusCloseButton { withoutScheduleAnimation { dismiss() } }
                    .accessibilityIdentifier("schedules.close")
            }
            scheduleList
        }
        .padding(24)
    }

    private var scheduleList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if plans.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(v("Choose a template","选择计划模板")).font(TypeStyle.headline(21))
                        Text(v("Pick one, then edit and enable it.","选一张模板票，调整后再启用。")).font(TypeStyle.note(15))
                    }
                    templates
                } else {
                    tickets(limit: 1)
                    if plans.count > 1 {
                        Button(v("View all schedules","查看全部计划") + " (\(plans.count))") { navigate(to: .overview) }
                            .font(TypeStyle.note(18)).underline().frame(minHeight: 44)
                    }
                    InkButton(title: v("+ New schedule","＋ 新建计划")) { navigate(to: .templates) }
                }
                if let error { Text(error).font(TypeStyle.note(16)) }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain)
        .onAppear {
            do { plans = try FocusSchedules.load() }
            catch { self.error = v("Couldn’t read schedules.","无法读取计划。") }
        }
    }

    private var scheduleSubpage: some View {
        let showsTemplates = underlyingPage == .templates
        return ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                if page == .edit {
                    Color.clear.frame(height: 44).accessibilityHidden(true)
                } else {
                    sheetNavigation(for: underlyingPage)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(showsTemplates ? v("Choose a template","选择计划模板") : v("Schedules","定时计划"))
                        .font(TypeStyle.headline(40)).accessibilityAddTraits(.isHeader)
                    if showsTemplates {
                        Text(v("Pick one, then edit and enable it.","选一张模板票，调整后再启用。"))
                            .font(.custom("AvenirNextCondensed-DemiBold", size: 17, relativeTo: .body))
                            .foregroundStyle(Color.mutedInk)
                    }
                }
                if showsTemplates { templates } else { tickets(limit: nil) }
                if let error, page != .edit { Text(error).font(TypeStyle.note(16)).accessibilityLabel(error) }
            }.padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain)
    }

    private var deletionDialog: ScheduleDeleteDialog {
        ScheduleDeleteDialog(voice: v, isPresented: Binding(
            get: { deleteCandidate != nil },
            set: { if !$0 { deleteCandidate = nil } }
        ), plan: deleteCandidate, timeLabel: deleteCandidate.map(times), deleteInk: deleteInk) { commit($0, remove: true) }
    }

    private func sheetNavigation(for destination: Page, finishDrag: ((CGSize) -> Void)? = nil) -> some View {
        HStack(spacing: 6) {
            if !(destination == .templates && plans.isEmpty) {
                Button(action: back) {
                    Image(systemName: "arrow.left").frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }.accessibilityLabel(v("Back","返回")).accessibilityIdentifier("schedule.back")
            }
            if let finishDrag {
                Color.clear.frame(height: 44)
                    .cardDismissDrag(track: trackEditorDrag, finish: finishDrag)
                    .accessibilityHidden(true)
            } else {
                Spacer()
            }
            if destination == .edit && editing && !editingName {
                Button { showingEditorActions.toggle() } label: {
                    Image(systemName: "ellipsis").font(.system(size: 20, weight: .bold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(v("More options","更多选项"))
                .accessibilityIdentifier("schedule.more")
            }
            if destination != .edit {
                Button { navigate(to: .list) } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }.accessibilityLabel(v("Close","关闭")).accessibilityIdentifier("schedule.close")
            }
        }
        .font(.title3.bold())
    }
    private func back() {
        error = nil
        switch page {
        case .edit: navigate(to: editorOrigin)
        default: navigate(to: .list)
        }
    }

    private func navigate(to destination: Page) {
        withoutScheduleAnimation {
            revealedTicket = nil
            showingEditorActions = false
            deleteCandidate = nil
            editingName = false
            detail = nil
            page = destination
        }
    }
    private func makeTemplate(_ i: Int) -> FocusPlan {
        var plan = FocusPlan(name: i < 3 ? templateNames[i] : v("Focus","专注"), start: [540,1380,420,540][i],
                  end: [585,420,450,600][i], weekdays: [weekdays,everyDay,weekends,everyDay][i],
                  apps: Set(model.rules.map(\.token)), bedtimeArt: i == 1)
        if i == 3 {
            let minutes = model.manualFocus.lastChoice ?? model.manualFocus.recent.last ?? FocusTimer.defaultMinutes
            plan.end = (plan.start + minutes) % 1440
        }
        return plan
    }
    private func openEditor(_ plan: FocusPlan) {
        editorOrigin = page
        editorMotion = CardDismissMotion()
        draft = plan
        if draft.bedtimeArt == nil {
            draft.bedtimeArt = AppLanguage.allCases.contains { Voice(language:$0)("Bedtime","睡觉时间") == plan.name }
        }
        punched = false
        falling = false
        error = nil
        navigate(to: .edit)
    }

    private var templates: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(0..<3) { index in
                let plan = makeTemplate(index)
                Button { openEditor(plan) } label: {
                    ScheduleTicket {
                        ticketDetails(plan, status: index == 1 ? v("Every night","每晚") : repeatText(plan))
                    } stub: {
                        Image(systemName: "arrow.right").font(.title3.weight(.semibold)).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("schedule.template.\(index)")
            }
            Button(v("Start from scratch","从零创建")) { openEditor(makeTemplate(3)) }
                .font(TypeStyle.note(20)).underline().frame(minHeight: 44)
        }
    }
    private func tickets(limit: Int?) -> some View {
        TimelineView(.everyMinute) { tick in
            let now = tick.date
            VStack(alignment:.leading,spacing:13) {
                let first = FocusSchedules.ordered(plans, at: now).first?.upcoming(at: now)
                if let first {
                    Text(first.start <= now ? v("On now","进行中") : v("Up next","即将开始")).font(TypeStyle.headline(21))
                }
                ForEach(FocusSchedules.ordered(plans, at: now).prefix(limit ?? plans.count)) { plan in
                    savedTicket(plan, now: now)
                }

            }
        }
    }

    private func savedTicket(_ plan: FocusPlan, now: Date) -> some View {
        let window = plan.upcoming(at: now)
        let skip = skipOption(for: plan, at: now)
        let revealed = revealedTicket == plan.id
        return ScheduleSwipeRow(revealed: revealed, actionCount: skip == nil ? 1 : 2) { open in
            if open { revealedTicket = plan.id }
            else if revealed { revealedTicket = nil }
        } ticket: { reveal, height in
            Button { openEditor(plan) } label: {
                ScheduleTicket(stubColor: plan.enabled && !plan.oneTimeWindowEnded(at: now) ? .duckYellow : .ink.opacity(0.035),
                               stubWidth: 46 - 19 * reveal, height: height) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(plan.name).font(TypeStyle.headline(23)).lineLimit(1).minimumScaleFactor(0.65)
                        savedTicketTiming(plan, window: window, now: now, compact: reveal > 0.45)
                        appScope(plan, compact: reveal > 0.45)
                        if reveal <= 0.45, plan.enabled, let pending = plan.pendingSkip(at: now) {
                            Text(skipText(pending)).font(TypeStyle.note(13)).foregroundStyle(Color.mutedInk)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .padding(.horizontal, 13 - 3 * reveal).padding(.vertical, 6)
                } stub: {
                    Image(systemName: "chevron.right").font(.headline)
                        .opacity(max(0, 1 - 2 * reveal)).accessibilityHidden(true)
                }.contentShape(Rectangle())
            }
            .accessibilityIdentifier("schedule.ticket." + plan.id.uuidString)
            .accessibilityActions {
                if let skip { Button(skipLabel(skip)) { applySkip(skip, to: plan) } }
                Button(v("Delete schedule","删除计划")) { confirmDelete(plan) }
            }
        } actions: {
            if let skip {
                let date = skip.date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: v.language.code)))
                swipeAction(skipLabel(skip), icon: skip.undo ? "arrow.uturn.backward" : "forward.end",
                            ink: .ink, fill: .duckYellow.opacity(0.35), id: "schedule.swipe.skip", detail: date) {
                    applySkip(skip, to: plan)
                }
            }
            swipeAction(v("Delete","删除"), icon: "trash", ink: deleteInk, fill: deleteInk.opacity(0.10),
                        id: "schedule.swipe.delete") { confirmDelete(plan) }
        }
    }

    private func swipeAction(_ title: String, icon: String, ink: Color, fill: Color,
                             id: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).accessibilityHidden(true)
                Text(title).font(TypeStyle.headline(14)).lineLimit(1).minimumScaleFactor(0.7)
                if let detail {
                    Text(detail).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(ink).background(fill, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }

    @ViewBuilder private func savedTicketTiming(_ plan: FocusPlan, window: DateInterval?, now: Date, compact: Bool) -> some View {
        if let window {
            let active = window.start <= now
            let locale = Locale(identifier: v.language.code)
            let calendar = Calendar.current
            let overnight = !calendar.isDate(window.end, inSameDayAs: window.start)
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                               to: calendar.startOfDay(for: window.start)).day ?? 0
            HStack(spacing: 5) {
                HStack(spacing: 4) {
                    if active {
                        Circle().fill(Color(red: 0.34, green: 0.48, blue: 0.22)).frame(width: 6, height: 6)
                        ticketDay(v("On now","进行中"))
                    } else {
                        ticketDay(relativeDay(days, locale: locale))
                    }
                }.lineLimit(1).minimumScaleFactor(0.75)

                if !compact {
                    Text(ticketHours(window, active: active, overnight: overnight, locale: locale))
                        .font(TypeStyle.headline(16)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.duckYellow.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                        .layoutPriority(1)
                }
            }
        } else {
            ticketDay(plan.oneTimeWindowEnded(at: now) ? v("Finished","已结束") : v("Paused","已暂停"))
        }
    }

    private func ticketDay(_ label: String) -> some View {
        Text(label)
            .font(.custom("AvenirNextCondensed-Bold", size: 14, relativeTo: .caption))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
    }

    private func relativeDay(_ days: Int, locale: Locale) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.dateTimeStyle = days < 2 ? .named : .numeric
        formatter.formattingContext = days < 2 ? .beginningOfSentence : .middleOfSentence
        return formatter.localizedString(from: DateComponents(day: days))
    }

    private func ticketHours(_ window: DateInterval, active: Bool, overnight: Bool, locale: Locale) -> String {
        let clockFormat = Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)
        if active {
            let endFormat = Calendar.current.isDateInToday(window.end) ? clockFormat :
                Date.FormatStyle().weekday(.abbreviated).hour().minute().locale(locale)
            return v("Until","至") + " " + window.end.formatted(endFormat)
        }
        if overnight {
            return window.start.formatted(clockFormat) + " → " + window.end.formatted(clockFormat)
        }
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.dateTemplate = "jm"
        return formatter.string(from: window.start, to: window.end)
    }

    private func appScope(_ plan: FocusPlan, compact: Bool) -> some View {
        HStack(spacing: 6) {
            Text(appScopeLabel(plan))
                .font(.custom("AvenirNextCondensed-DemiBold", size: 15, relativeTo: .footnote))
                .foregroundStyle(Color.mutedInk)
                .lineLimit(1).minimumScaleFactor(0.7)
            if !compact && !plan.apps.isEmpty {
                Spacer(minLength: 4)
                FocusAppIcons(tokens: orderedApps(plan), limit: 3, stacked: true)
                    .accessibilityHidden(true)
            }
        }.frame(minHeight: 22, alignment: .leading)
    }

    private func skipText(_ date: Date) -> String {
        v("Skipping","将跳过") + " · " + date.formatted(date:.abbreviated,time:.omitted)
    }

    private var planEditor: some View {
        GeometryReader { geometry in
            let height = min(660, max(0, geometry.size.height - 4))
            let accessible = textSize.isAccessibilitySize
            let duckHeight = min(accessible ? 90 : 176, max(0, (height - 508) / 0.867))
            let ledgeHeight = duckHeight * 0.867
            let finishDrag: (CGSize) -> Void = { movement in
                editorMotion.finish(movement, travel: geometry.size.height + 48,
                                    reduceMotion: reduceMotion, close: closeEditor)
            }
            ZStack(alignment: .bottom) {
                Color.ink.opacity(0.32).ignoresSafeArea()
                    .onTapGesture(perform: closeEditor)
                    .cardDismissDrag(track: trackEditorDrag, finish: finishDrag)
                    .accessibilityHidden(true)
                editorCard(accessible: accessible, finishDrag: finishDrag)
                    .frame(height: height - ledgeHeight)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 22))
                    .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Color.ink, lineWidth: 1.25)
                        .allowsHitTesting(false) }
                    .overlay(alignment: .top) {
                        if duckHeight > 0 {
                            Image("FocusLedgeReady").resizable().scaledToFit()
                                .frame(height: duckHeight).offset(y: -ledgeHeight)
                                .allowsHitTesting(false)
                                .accessibilityLabel(v("Duck leaning on the editor","鸭子趴在编辑卡上"))
                                .accessibilityIdentifier("schedule.editor.duck")
                        }
                    }
                    .frame(maxWidth: 500)
                    .padding(.horizontal, 8).padding(.bottom, 4)
                    .offset(y: editorMotion.offset)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape, closeEditor)
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .buttonStyle(.plain)
        .disabled(busy || editorMotion.isClosing)
        .duckAppPicker(voice: v, isPresented: $picking, selection: $selection)
        .onChange(of: picking) { _, open in
            if !open { finishPicking() }
        }
        .onChange(of: selection) { _, _ in
            if !picking { finishPicking() }
        }
    }

    private func trackEditorDrag(_ movement: CGSize) {
        editorMotion.track(movement, reduceMotion: reduceMotion)
    }

    private func closeEditor() {
        guard page == .edit, !busy, deleteCandidate == nil else { return }
        back()
    }

    private func editorCard(accessible: Bool, finishDrag: @escaping (CGSize) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sheetNavigation(for: .edit, finishDrag: finishDrag)
            nameRow.padding(.bottom, 6)
            if editingName {
                Spacer(minLength: 0)
            } else {
                if accessible {
                    ScrollView { editorRows }.scrollBounceBehavior(.basedOnSize)
                } else {
                    editorRows
                    Spacer(minLength: 0)
                }
                editorFooter
            }
        }
        .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 12)
        .frame(maxWidth: 500)
        .accessibilityHidden(showingEditorActions)
        .overlay(alignment: .topTrailing) {
            if showingEditorActions {
                ZStack(alignment: .topTrailing) {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { showingEditorActions = false }
                        .accessibilityHidden(true)
                    editorActions.padding(.top, 52).padding(.trailing, 24)
                }.transition(.identity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var nameRow: some View {
        HStack(spacing: 5) {
            let font = TypeStyle.headline(34)
            Text(draft.name.isEmpty ? v("Name","名称") : draft.name)
                .font(font).lineLimit(1)
                .hidden().accessibilityHidden(true)
                .overlay(alignment: .leading) {
                    TextField(v("Name","名称"), text: $draft.name)
                        .font(font).focused($editingName).submitLabel(.done)
                        .onSubmit { editingName = false }
                }
            Button { editingName.toggle() } label: {
                Image(systemName: editingName ? "checkmark" : "pencil")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(editingName ? v("Done","完成") : v("Name","名称"))
            .accessibilityIdentifier("schedule.rename")
            Spacer(minLength: 0)
        }
    }

    private var repeatRow: some View {
        let expanded = detail == .days
        return Button { expand(.days) } label: {
            HStack(spacing: 8) {
                Text(v("Repeat","重复")).font(TypeStyle.headline(19))
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(repeatText(draft)).font(.custom("AvenirNextCondensed-DemiBold", size: 17))
                    if let skip = draft.pendingSkip(at: .now) {
                        Text(skipText(skip)).font(.caption).foregroundStyle(Color.mutedInk)
                    }
                }.multilineTextAlignment(.trailing)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.bold()).accessibilityHidden(true)
            }.lineLimit(1).minimumScaleFactor(0.75).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityValue(expanded ? v("Expanded","已展开") : v("Collapsed","已收起"))
        .accessibilityIdentifier(expanded ? "schedule.repeat.done" : "schedule.repeat")
    }

    private func editorRule(_ variant: Int) -> some View {
        InkRule(variant: variant, weight: 0.9).opacity(0.48).frame(height: 3).clipped()
    }

    private var editorRows: some View {
        VStack(spacing: 0) {
            editorRule(0)
            HStack(spacing: 0) {
                timeRow
                if detail == .time {
                    Button { expand(.time) } label: {
                        Text(v("Done","完成")).font(TypeStyle.note(16)).underline()
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }.accessibilityIdentifier("schedule.time.done")
                }
            }
            if detail == .time { timeEditor.transition(.identity) }
            editorRule(1)
            repeatRow
            if detail == .days { repeatEditor.transition(.identity) }
            editorRule(2)
            Button { openAppPicker() } label: {
                HStack(spacing: 8) {
                    if draft.apps.isEmpty {
                        Text(v("Choose apps to block","选择要屏蔽的 App")).font(TypeStyle.headline(19))
                    } else {
                        Text(appScopeLabel(draft)).font(TypeStyle.headline(19))
                        Spacer(minLength: 4)
                        FocusAppIcons(tokens: orderedApps(draft), limit: 3, stacked: true)
                            .accessibilityHidden(true)
                    }
                    if draft.apps.isEmpty { Spacer(minLength: 4) }
                    Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("schedule.access")
            if editing {
                editorRule(3)
                let state = draft.enabled ? v("Enabled","已启用") : v("Paused","已暂停")
                HStack {
                    Text(state).font(TypeStyle.headline(19)).accessibilityHidden(true)
                    Spacer()
                    ScheduleTicketSwitch(enabled: draft.enabled, label: state) { draft.enabled.toggle() }
                        .frame(width: 48, height: 44)
                        .accessibilityIdentifier("schedule.enabled")
                }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private struct SkipOption {
        let date: Date
        let undo: Bool
        var savedDate: Date? { undo ? nil : date }
    }

    private func skipOption(for plan: FocusPlan, at now: Date) -> SkipOption? {
        if let date = plan.pendingSkip(at: now) { return SkipOption(date: date, undo: true) }
        guard plan.once == nil, let date = plan.nextStart(after: now) else { return nil }
        return SkipOption(date: date, undo: false)
    }

    private func skipLabel(_ option: SkipOption) -> String {
        option.undo ? v("Undo skip","撤销跳过") : v("Skip next","跳过下一次")
    }

    private func applySkip(_ option: SkipOption, to plan: FocusPlan) {
        var updated = plan
        updated.skippedStartDay = option.savedDate
        commit(updated)
    }

    private func confirmDelete(_ plan: FocusPlan) {
        revealedTicket = nil
        showingEditorActions = false
        deleteCandidate = plan
    }

    private var editorActions: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let skip = skipOption(for: draft, at: .now) {
                Button {
                    draft.skippedStartDay = skip.savedDate
                    showingEditorActions = false
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(skipLabel(skip)).font(TypeStyle.headline(17))
                        Text(skip.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
                            .locale(Locale(identifier: v.language.code))))
                            .font(.custom("AvenirNextCondensed-DemiBold", size: 15, relativeTo: .footnote))
                            .foregroundStyle(Color.mutedInk)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
                }.accessibilityIdentifier("schedule.menu.skip")
                InkRule(variant: 0, weight: 0.8)
            }
            Button { confirmDelete(plans.first(where: { $0.id == draft.id }) ?? draft) } label: {
                Text(v("Delete schedule","删除计划")).font(TypeStyle.headline(17)).foregroundStyle(deleteInk)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.accessibilityIdentifier("schedule.menu.delete")
        }
        .padding(.horizontal, 12).padding(.vertical, 3)
        .frame(width: 206)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.ink, lineWidth: 1.2) }
        .overlay(alignment: .topTrailing) {
            let pointer = Path { path in
                path.move(to: CGPoint(x: 0, y: 8))
                path.addLine(to: CGPoint(x: 7, y: 1))
                path.addLine(to: CGPoint(x: 14, y: 8))
            }
            pointer.fill(Color.paper)
                .overlay { pointer.stroke(Color.ink, lineWidth: 1.2) }
                .frame(width: 14, height: 8).offset(x: -15, y: -7)
                .allowsHitTesting(false)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { showingEditorActions = false }
    }

    private var editorFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let message = editorMessage {
                Text(message).font(.custom("AvenirNextCondensed-DemiBold", size: 15, relativeTo: .footnote))
                    .foregroundStyle(Color.mutedInk).lineLimit(3)
            }
            saveAction
        }.padding(.top, 4).fixedSize(horizontal: false, vertical: true)
    }

    private var editorMessage: String? {
        if let error { return error }
        if draft.duration < 15 { return v("Choose at least 15 minutes.","请至少选择 15 分钟。") }
        if draft.oneTimeWindowEnded(at: .now) { return v("Choose a later date or time.","请选择晚一些的日期或时间。") }
        return nil
    }
    private var saveAction: some View {
        let missingDays = draft.once == nil && draft.weekdays.isEmpty
        let invalid = draft.duration < 15 || missingDays || draft.apps.isEmpty
            || draft.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            || (draft.enabled && draft.upcoming(at:.now) == nil)
        return InkButton(title:editing ? v("Save changes","保存更改") : v("Enable schedule","启用计划"),disabled:invalid) {
            commit(draft,celebrate:true)
        }.accessibilityIdentifier("schedule.save")
    }

    private var repeatEditor: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing:2) {
                ForEach([2,3,4,5,6,7,1],id:\.self) { day in
                    let selected = draft.once == nil && draft.weekdays.contains(day)
                    Button {
                        if draft.once != nil { draft.weekdays = [day]; draft.once = nil }
                        else if selected { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
                        draft.skippedStartDay = nil
                    } label: {
                        Text(dayName(day,short:true)).font(TypeStyle.headline(15))
                            .frame(width:31,height:31)
                            .background(selected ? Color.duckYellow : Color.paper,in:Circle())
                            .overlay { Circle().stroke(Color.ink,lineWidth:1.3) }
                            .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                    }.accessibilityLabel(dayName(day,short:false))
                     .accessibilityAddTraits(selected ? .isSelected : [])
                     .accessibilityIdentifier("schedule.day.\(day)")
                }
            }
            HStack(spacing: 4) {
                preset(v("Once","仅一次"),selected:draft.once != nil) {
                    draft.skippedStartDay = nil
                    if draft.once == nil {
                        let today = Date()
                        draft.once = today
                        if draft.oneTimeWindowEnded(at:today) {
                            draft.once = Calendar.current.date(byAdding:.day,value:1,to:today)
                        }
                    }
                }
                preset(v("Every day","每天"),selected:draft.once == nil && draft.weekdays == everyDay) { setDays(everyDay) }
                preset(v("Weekdays","工作日"),selected:draft.once == nil && draft.weekdays == weekdays) { setDays(weekdays) }
                preset(v("Weekends","周末"),selected:draft.once == nil && draft.weekdays == weekends) { setDays(weekends) }
            }
            if draft.once != nil {
                DatePicker(v("Date","日期"),selection:Binding(get:{draft.once ?? Date()},set:{draft.once=$0}),displayedComponents:.date)
                    .datePickerStyle(.compact).frame(minHeight: 44)
            }
        }
    }
    private func preset(_ title:String,selected:Bool,action:@escaping () -> Void)->some View {
        Button(action:action) {
            Text(title).font(.custom("AvenirNextCondensed-DemiBold",size:16)).underline(selected)
                .lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(selected ? Color.ink : .mutedInk)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func setDays(_ days:Set<Int>) {
        withoutScheduleAnimation {
            draft.once = nil
            draft.weekdays = days
            draft.skippedStartDay = nil
            detail = nil
        }
    }
    private func expand(_ part:Detail) {
        withoutScheduleAnimation {
            editingName = false
            detail = detail == part ? nil : part
        }
    }
    private var timeRow: some View {
        let overnight = draft.end < draft.start
        let expanded = detail == .time
        let from = clock(draft.start), until = clock(draft.end)
        return Button { expand(.time) } label: {
            HStack(spacing: 8) {
                Text(v("When","时间")).font(TypeStyle.headline(19))
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(from + "–" + until).font(TypeStyle.headline(20))
                        .monospacedDigit()
                        .background(alignment: .bottom) {
                            InkDash(index: 0).fill(Color.duckYellow.opacity(0.82))
                                .frame(height: 11).padding(.horizontal, -3).offset(y: 1)
                                .accessibilityHidden(true)
                        }
                    if overnight {
                        Text(v("Next day","次日")).font(.caption2).foregroundStyle(Color.mutedInk)
                    }
                }
                if !expanded {
                    Image(systemName: "chevron.down").font(.caption.bold()).accessibilityHidden(true)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75).frame(minHeight: 44).contentShape(Rectangle())
        }
        .overlay(alignment: .bottomTrailing) {
            if punched {
                Circle().fill(Color.paper)
                    .overlay { Circle().strokeBorder(Color.ink, lineWidth: 1) }
                    .frame(width: 8, height: 8)
                    .overlay {
                        if !reduceMotion {
                            Circle().fill(Color.duckYellow)
                                .offset(x: falling ? 7 : 0, y: falling ? 35 : 0).opacity(falling ? 0 : 1)
                        }
                    }
                    .offset(x: -20, y: -8).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityLabel(v("From","开始") + " " + from + ", " + v("Until","结束") + " " + until
                            + (overnight ? ", " + v("Next day","次日") : ""))
        .accessibilityValue(expanded ? v("Expanded","已展开") : v("Collapsed","已收起"))
        .accessibilityIdentifier("schedule.time")
    }

    private var timeEditor: some View {
        HStack(spacing: 12) {
            clockWheel(v("From","开始"),value:$draft.start,id:"schedule.start")
            clockWheel(v("Until","结束"),value:$draft.end,id:"schedule.end")
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func clockWheel(_ label:String,value:Binding<Int>,id:String)->some View {
        let wheel = ScheduleClock(minute:value,label:label,hourLabel:v("Hours","小时"),minuteLabel:v("Minutes","分钟"),identifier:id)
        return wheel
            .frame(maxWidth:.infinity).frame(height:116).clipped().contentShape(Rectangle())
            .overlay {
                GeometryReader { geo in
                    Text(":").font(TypeStyle.headline(18))
                        .position(x:geo.size.width / (wheel.usesPeriod ? 3 : 2),y:geo.size.height / 2)
                }.accessibilityHidden(true).allowsHitTesting(false)
            }
    }
    private func openAppPicker() {
        withoutScheduleAnimation {
            editingName = false
            detail = nil
        }
        var current = FamilyActivitySelection()
        current.applicationTokens = draft.apps
        selection = current
        picking = true
    }

    private func finishPicking() {
        guard selection.categoryTokens.isEmpty, selection.webDomainTokens.isEmpty, selection.applicationTokens.count <= 50 else {
            error = v("Choose up to 50 individual apps.","请选择最多 50 个单独的 App。")
            return
        }
        draft.apps = selection.applicationTokens
        error = nil
    }

    private func orderedApps(_ plan: FocusPlan) -> [ApplicationToken] {
        let limits = model.rules.map(\.token).filter(plan.apps.contains)
        let others = plan.apps.subtracting(limits).map { token in
            (token, (try? JSONEncoder().encode(token)) ?? Data())
        }.sorted { $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
        return limits + others
    }

    private func appScopeLabel(_ plan: FocusPlan) -> String {
        let count = plan.apps.count
        let verb = plan.allowOnly ? v("Allows only","仅允许") : v("Blocks","屏蔽")
        let amount = count == 1 ? v("1 app","1 个 App") : String(format: v("%d apps","%d 个 App"), count)
        return verb + " " + amount
    }

    private func ticketDetails(_ plan: FocusPlan, status: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(plan.name).font(TypeStyle.headline(23))
            Text(status + " · " + times(plan))
                .font(.custom("AvenirNextCondensed-DemiBold", size: 18, relativeTo: .body))
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading).contentShape(Rectangle())
    }
    private func clock(_ minute:Int)->String {
        DateComponents(calendar:.current,year:2000,month:1,day:1,hour:minute/60,minute:minute%60).date?.formatted(date:.omitted,time:.shortened) ?? ""
    }
    private func times(_ p:FocusPlan)->String { clock(p.start) + " → " + clock(p.end) }
    private func dayName(_ day:Int,short:Bool)->String {
        var calendar = Calendar.current
        calendar.locale = Locale(identifier:v.language.code)
        if short && v.language == .english { return ["Su","Mo","Tu","We","Th","Fr","Sa"][day-1] }
        return (short ? calendar.veryShortWeekdaySymbols : calendar.shortWeekdaySymbols)[day-1]
    }
    private func repeatText(_ p:FocusPlan)->String {
        if p.once == nil && p.weekdays.isEmpty { return v("Choose days","选择日期") }
        if let once=p.once { return once.formatted(date:.abbreviated,time:.omitted) }
        if p.weekdays == weekdays { return v("Weekdays","工作日") }
        if p.weekdays == weekends { return v("Weekends","周末") }
        if p.weekdays == everyDay { return v("Every day","每天") }
        return [2,3,4,5,6,7,1].filter(p.weekdays.contains).map{dayName($0,short:false)}.joined(separator:" · ")
    }
    private func commit(_ plan:FocusPlan,remove:Bool=false,celebrate:Bool=false) {
        guard !busy else { return }
        let closesEditor = page == .edit
        revealedTicket = nil
        editingName = false
        busy=true; error=nil
        Task {
            do {
                let updatedPlans = try await Task.detached {
                    try FocusSchedules.save(plan,remove:remove)
                    return try FocusSchedules.load()
                }.value
                if celebrate {
                    punched = true
                    if !reduceMotion {
                        try? await Task.sleep(for: .milliseconds(24))
                        withAnimation(.easeIn(duration: 0.19)) { falling = true }
                        try? await Task.sleep(for: .milliseconds(190))
                    }
                }
                withoutScheduleAnimation {
                    if closesEditor || updatedPlans.isEmpty { navigate(to: .list) }
                    plans = updatedPlans
                }
            } catch { self.error = v("Schedule wasn’t saved.","未能保存计划。") + " " + error.localizedDescription }
            busy=false
        }
    }
}

func withoutScheduleAnimation(_ update: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, update)
}

private struct ScheduleDeleteDialog: ViewModifier {
    let voice: Voice
    @Binding var isPresented: Bool
    let plan: FocusPlan?
    let timeLabel: String?
    let deleteInk: Color
    let delete: (FocusPlan) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var headingFocused: Bool

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!isPresented)
            .accessibilityHidden(isPresented)
            .overlay {
                ZStack {
                    if isPresented, let plan {
                        Color.ink.opacity(0.36).ignoresSafeArea()
                            .onTapGesture(perform: close)
                            .accessibilityHidden(true).transition(.identity)
                        card(for: plan)
                            .padding(.horizontal, 20)
                            .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: isPresented)
            }
    }

    private func card(for plan: FocusPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(voice("Delete this schedule?","删除这个计划？"))
                .font(TypeStyle.headline(29))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)

            ScheduleTicket(stubColor: deleteInk.opacity(0.10), stubWidth: 50) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.name).font(TypeStyle.headline(21)).lineLimit(2).minimumScaleFactor(0.8)
                    if let timeLabel {
                        Text(timeLabel).font(.custom("AvenirNextCondensed-DemiBold", size: 15, relativeTo: .footnote))
                            .foregroundStyle(Color.mutedInk).lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(minHeight: 61, alignment: .leading)
            } stub: {
                Image(systemName: "scissors")
                    .font(.system(size: 22, weight: .semibold))
                    .rotationEffect(.degrees(-12))
                    .foregroundStyle(deleteInk).accessibilityHidden(true)
            }

            HStack(spacing: 10) {
                Button(role: .cancel, action: close) {
                    Text(voice("Cancel","取消"))
                        .font(TypeStyle.headline(19)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.paper, in: RoundedRectangle(cornerRadius: 7))
                        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.ink, lineWidth: 1.3) }
                }.accessibilityIdentifier("schedule.delete.cancel")

                Button(role: .destructive) {
                    close()
                    delete(plan)
                } label: {
                    Text(voice("Delete","删除"))
                        .font(TypeStyle.headline(19)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Color.paper)
                        .background(deleteInk, in: RoundedRectangle(cornerRadius: 7))
                }.accessibilityIdentifier("schedule.delete.confirm")
            }.buttonStyle(PressStyle())
        }
        .foregroundStyle(Color.ink)
        .padding(21).frame(maxWidth: 330)
        .background { Paper().clipShape(RoundedRectangle(cornerRadius: 11)) }
        .background { RoundedRectangle(cornerRadius: 11).fill(Color.ink).offset(y: 3) }
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(Color.ink, lineWidth: 1.5).allowsHitTesting(false) }
        .shadow(color: .ink.opacity(0.19), radius: 10, y: 5)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear { headingFocused = true }
    }

    private func close() { isPresented = false }
}
