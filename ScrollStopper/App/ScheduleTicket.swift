import SwiftUI
import UIKit

/// A die-cut paper edge with two semicircular bites.
struct ScheduleTicketShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, y = h / 2
        let n: CGFloat = min(8, h / 6), r: CGFloat = 4
        var p = Path()
        p.move(to: CGPoint(x:r,y:0))
        p.addLine(to: CGPoint(x:w-r,y:0))
        p.addQuadCurve(to: CGPoint(x:w,y:r), control: CGPoint(x:w,y:0))
        p.addLine(to: CGPoint(x:w,y:y-n))
        p.addArc(center: CGPoint(x:w,y:y), radius:n, startAngle:.degrees(-90), endAngle:.degrees(-270), clockwise:true)
        p.addLine(to: CGPoint(x:w,y:h-r))
        p.addQuadCurve(to: CGPoint(x:w-r,y:h), control: CGPoint(x:w,y:h))
        p.addLine(to: CGPoint(x:r,y:h))
        p.addQuadCurve(to: CGPoint(x:0,y:h-r), control: CGPoint(x:0,y:h))
        p.addLine(to: CGPoint(x:0,y:y+n))
        p.addArc(center: CGPoint(x:0,y:y), radius:n, startAngle:.degrees(90), endAngle:.degrees(-90), clockwise:true)
        p.addLine(to: CGPoint(x:0,y:r))
        p.addQuadCurve(to: CGPoint(x:r,y:0), control:.zero)
        p.closeSubpath()
        return p
    }
}

struct ScheduleTicket<Content: View, Stub: View>: View {
    var stubColor: Color = .duckYellow
    var stubWidth: CGFloat = 67
    var height: CGFloat? = nil
    @ViewBuilder var content: () -> Content
    @ViewBuilder var stub: () -> Stub

    var body: some View {
        HStack(spacing: 0) {
            content().frame(maxWidth: .infinity, maxHeight: height == nil ? nil : .infinity, alignment: .topLeading)
            stub().frame(width: stubWidth).frame(maxHeight: .infinity)
                .background(stubColor)
                .overlay(alignment: .leading) {
                    Canvas { context, size in
                        var seam = Path()
                        seam.move(to: .zero)
                        seam.addLine(to: CGPoint(x: 0, y: size.height))
                        context.stroke(seam, with: .color(.ink.opacity(0.65)),
                                       style: StrokeStyle(lineWidth: 1.6, dash: [3, 3]))
                    }.frame(width: 1).allowsHitTesting(false).accessibilityHidden(true)
                }
        }
        .frame(height: height)
        .background(Color.paper)
        .clipShape(ScheduleTicketShape())
        .overlay { ScheduleTicketShape().stroke(Color.ink, lineWidth: 1.4).allowsHitTesting(false) }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ScheduleTicketSwitch: View {
    let enabled: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule().fill(enabled ? Color.ink : .paper)
                .overlay { Capsule().stroke(Color.ink, lineWidth: 1.7) }
                .frame(width: 37, height: 22)
                .overlay(alignment: enabled ? .trailing : .leading) {
                    Circle().fill(Color.paper).overlay { Circle().stroke(Color.ink, lineWidth: 1) }
                        .frame(width: 18, height: 18).padding(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .accessibilityLabel(label).accessibilityAddTraits(.isToggle)
        .accessibilityValue(Text(enabled ? "On" : "Off"))
    }
}

struct ScheduleSwipeRow<Ticket: View, Actions: View>: View {
    let revealed: Bool
    let actionCount: Int
    let setRevealed: (Bool) -> Void
    @ViewBuilder let ticket: (CGFloat, CGFloat?) -> Ticket
    @ViewBuilder let actions: () -> Actions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0
    @GestureState private var legacyDrag: CGFloat = 0

    @ViewBuilder
    var body: some View {
        if #available(iOS 18, *) {
            row.gesture(ScheduleHorizontalPan(update: { drag = $0 }, finish: finishDrag))
        } else {
            row.simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($legacyDrag) { value, position, _ in
                        if position != 0 || isHorizontal(value.translation) {
                            position = value.translation.width
                        }
                    }
                    .onEnded { value in
                        if isHorizontal(value.translation) { finishDrag(value.translation.width) }
                    }
            )
        }
    }

    private var row: some View {
        let actionWidth: CGFloat = 74
        let trayWidth = CGFloat(actionCount) * actionWidth
        let reveal = min(trayWidth, max(0, (revealed ? trayWidth : 0) - drag - legacyDrag))
        // The fully visible ticket defines the row height, including any skip note.
        return ticket(0, nil)
            .hidden().accessibilityHidden(true)
            .overlay {
                GeometryReader { geometry in
                    let width = max(0, geometry.size.width - reveal)
                    ZStack(alignment: .leading) {
                        HStack(spacing: 4, content: actions)
                            .padding(.leading, 5)
                            .frame(width: trayWidth, height: geometry.size.height)
                            .offset(x: width)
                            .allowsHitTesting(revealed)
                            .accessibilityHidden(!revealed)
                        ticket(reveal / trayWidth, geometry.size.height)
                            .frame(width: width, height: geometry.size.height, alignment: .leading)
                            .clipped().contentShape(Rectangle())
                    }.frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }

    private func finishDrag(_ travel: CGFloat?) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            drag = 0
            if let travel, travel < -32 || travel > 24 { setRevealed(travel < 0) }
        }
    }

    private func isHorizontal(_ distance: CGSize) -> Bool {
        abs(distance.width) > abs(distance.height) * 1.25
    }
}

@available(iOS 18, *)
private struct ScheduleHorizontalPan: UIGestureRecognizerRepresentable {
    let update: (CGFloat) -> Void
    let finish: (CGFloat?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let travel = recognizer.translation(in: recognizer.view?.window).x
        switch recognizer.state {
        case .began, .changed: update(travel)
        case .ended: finish(travel)
        case .cancelled, .failed: finish(nil)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view?.window)
            return abs(velocity.x) > abs(velocity.y) * 1.25
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}

/// Independent hour/minute components keep long changes to one flick.
struct ScheduleClock: UIViewRepresentable {
    @Binding var minute: Int
    let label: String
    let hourLabel: String
    let minuteLabel: String
    let identifier: String
    private let formatter = DateFormatter()
    let usesPeriod = DateFormatter.dateFormat(fromTemplate:"j", options:0, locale:.current)?.contains("a") == true
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context:Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.clipsToBounds = true
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.accessibilityIdentifier = identifier
        picker.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return picker
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPickerView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    func updateUIView(_ picker:UIPickerView,context:Context) {
        let coordinator = context.coordinator
        coordinator.owner = self
        guard coordinator.syncedMinute != minute else { return }
        coordinator.syncedMinute = minute
        let hour = minute / 60
        let rows = usesPeriod ? [(hour + 11) % 12, minute % 60, hour / 12] : [hour, minute % 60]
        for (component,row) in rows.enumerated() where picker.selectedRow(inComponent:component) != row {
            picker.selectRow(row,inComponent:component,animated:false)
        }
    }
    final class Coordinator:NSObject,UIPickerViewDataSource,UIPickerViewDelegate {
        var owner:ScheduleClock
        var syncedMinute: Int?
        init(_ owner:ScheduleClock) { self.owner=owner }
        func numberOfComponents(in pickerView:UIPickerView)->Int { owner.usesPeriod ? 3 : 2 }
        func pickerView(_ pickerView:UIPickerView,numberOfRowsInComponent component:Int)->Int {
            switch component {
            case 0: return owner.usesPeriod ? 12 : 24
            case 1: return 60
            default: return 2
            }
        }
        func pickerView(_ pickerView:UIPickerView,rowHeightForComponent component:Int)->CGFloat { 32 }
        func pickerView(_ pickerView:UIPickerView,viewForRow row:Int,forComponent component:Int,reusing view:UIView?)->UIView {
            let label = view as? UILabel ?? UILabel()
            label.font = UIFont(name:"AvenirNextCondensed-Heavy",size:component == 2 ? 16 : 23)
            label.textAlignment = .center
            label.textColor = UIColor(Color.ink)
            switch component {
            case 0 where owner.usesPeriod: label.text = String(row + 1)
            case 2: label.text = row == 0 ? owner.formatter.amSymbol : owner.formatter.pmSymbol
            default: label.text = String(format:"%02d",row)
            }
            label.adjustsFontSizeToFitWidth = true
            return label
        }
        func pickerView(_ pickerView:UIPickerView,accessibilityLabelForComponent component:Int)->String? {
            if component == 2 { return [owner.label, owner.formatter.amSymbol, owner.formatter.pmSymbol].joined(separator:", ") }
            return owner.label + ", " + (component == 0 ? owner.hourLabel : owner.minuteLabel)
        }
        func pickerView(_ pickerView:UIPickerView,didSelectRow row:Int,inComponent component:Int) {
            // Keep the other components' committed values while their wheels coast.
            var hour = owner.minute / 60
            var minutes = owner.minute % 60
            switch component {
            case 0: hour = owner.usesPeriod ? (row + 1) % 12 + (hour / 12) * 12 : row
            case 1: minutes = row
            default: hour = hour % 12 + row * 12
            }
            let value = hour * 60 + minutes
            syncedMinute = value
            owner.minute = value
        }
    }
}
