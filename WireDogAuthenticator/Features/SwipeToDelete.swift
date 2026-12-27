import SwiftUI

extension View {
    /// Swiping left uncovers a red Delete tile with the card's height and corners. The system's own swipe
    /// button can't be shaped. Only a tap on the tile runs `onDelete`; a long pull stops at the tile.
    /// `open` is shared by the whole list, so one card is open at a time. iOS 17 keeps the system's button.
    @ViewBuilder func swipeToDelete(id: UUID, open: Binding<UUID?>, onDelete: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            modifier(SwipeToDelete(id: id, open: open, onDelete: onDelete))
        } else {
            swipeActions(edge: .trailing, allowsFullSwipe: false) { Button("Delete", action: onDelete).tint(WD.red) }
        }
    }

    /// Runs when the person starts scrolling. Only needed for the tile, so it does nothing on iOS 17.
    @ViewBuilder func onScrollByHand(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, phase in if phase == .interacting { action() } }
        } else {
            self
        }
    }
}

@available(iOS 18.0, *)
private struct SwipeToDelete: ViewModifier {
    let id: UUID
    @Binding var open: UUID?
    let onDelete: () -> Void

    /// Where the finger has the card. Nil when nobody is dragging it.
    @State private var dragged: CGFloat?

    private let tileWidth: CGFloat = 88
    private let gap: CGFloat = 8
    private let overpull: CGFloat = 14

    private var isOpen: Bool { open == id }
    private var rest: CGFloat { isOpen ? -(tileWidth + gap) : 0 }
    private var offset: CGFloat { dragged ?? rest }

    func body(content: Content) -> some View {
        content
            .overlay {
                // While a card is open, a tap on any card only closes it.
                if open != nil {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { settle(nil) }
                        .accessibilityHidden(true)
                }
            }
            .offset(x: offset)
            .background(alignment: .trailing) { tile }
            .gesture(SidewaysPan(isOpen: isOpen, onMove: move, onEnd: end))
    }

    private var tile: some View {
        Button {
            settle(nil)
            onDelete()
        } label: {
            VStack(spacing: 6) {
                WDIcon(.trash, 24, weight: .semibold)
                Text("Delete").wdFont(15, .semibold).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(WD.ink)
            .padding(.horizontal, 6)
            .frame(width: tileWidth)
            .frame(maxHeight: .infinity)
            .background(WD.red, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Hidden at rest, or its red edge would show around the card's corners.
        .opacity(offset < 0 ? 1 : 0)
        // VoiceOver has Delete in the card's own actions.
        .accessibilityHidden(!isOpen)
    }

    private func move(_ translation: CGFloat) {
        if open != nil && !isOpen { settle(nil) }
        dragged = min(0, max(rest + translation, -(tileWidth + gap + overpull)))
    }

    private func end(_ translation: CGFloat, _ velocity: CGFloat) {
        // A quick flick counts as a longer pull.
        let landing = rest + translation + velocity * 0.1
        settle(landing < -(tileWidth + gap) / 2 ? id : nil)
    }

    private func settle(_ target: UUID?) {
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.22)) {
            dragged = nil
            open = target
        }
    }
}

/// A pan that starts only when the finger moves sideways, so the list keeps every vertical scroll.
/// A SwiftUI DragGesture can't refuse a touch, and would block scrolling.
@available(iOS 18.0, *)
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let onMove: (_ translation: CGFloat) -> Void
    let onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            // A closed card only opens to the left.
            return abs(velocity.x) > abs(velocity.y) && (isOpen || velocity.x < 0)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        // Two fingers on a trackpad, on an iPad or a Mac.
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = context.coordinator
        context.coordinator.isOpen = isOpen
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isOpen = isOpen
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let translation = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: onMove(translation)
        case .ended: onEnd(translation, pan.velocity(in: pan.view).x)
        // Interrupted, for example by a call: back to where the card was.
        case .cancelled, .failed: onEnd(0, 0)
        default: break
        }
    }
}
