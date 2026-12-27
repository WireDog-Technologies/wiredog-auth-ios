import SwiftUI

/// The design's 48 pt navigation bar: blue back button, centered title.
struct NavBar<Trailing: View>: View {
    var title: LocalizedStringKey = ""
    var backTitle: LocalizedStringKey? = nil
    var onBack: (() -> Void)? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            Text(title)
                .wdFont(17, .semibold)
                .lineLimit(1)
                .padding(.horizontal, 88)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                if let onBack {
                    Button(action: onBack) {
                        HStack(spacing: 2) {
                            WDIcon(.chevronLeft, 20, weight: .semibold)
                            if let backTitle { Text(backTitle).wdFont(17).lineLimit(1) }
                        }
                        .navButtonFrame()
                    }
                    .accessibilityLabel(backTitle ?? "Back")
                }
                Spacer(minLength: 0)
                trailing
            }
            .foregroundStyle(WD.blue)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 48)
    }
}

extension NavBar where Trailing == EmptyView {
    init(title: LocalizedStringKey = "", backTitle: LocalizedStringKey? = nil, onBack: (() -> Void)? = nil) {
        self.init(title: title, backTitle: backTitle, onBack: onBack) { EmptyView() }
    }
}

/// Cancel on the left, title, an optional action on the right.
struct SheetBar: View {
    var title: LocalizedStringKey = ""
    /// An X instead of the word, as over the camera.
    var closeIcon = false
    var onCancel: () -> Void
    var actionTitle: LocalizedStringKey? = nil
    var actionDisabled = false
    var onAction: () -> Void = {}

    var body: some View {
        ZStack {
            Text(title).wdFont(17, .semibold).lineLimit(1).padding(.horizontal, 80)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: onCancel) {
                    if closeIcon {
                        WDIcon(.close, 20).foregroundStyle(.white).navButtonFrame()
                    } else {
                        Text("Cancel").wdFont(17).navButtonFrame()
                    }
                }
                .accessibilityLabel(closeIcon ? "Close" : "Cancel")
                Spacer()
                if let actionTitle {
                    Button(action: onAction) { Text(actionTitle).wdFont(17, .semibold).navButtonFrame() }
                        .disabled(actionDisabled)
                        .opacity(actionDisabled ? 0.4 : 1)
                }
            }
            .foregroundStyle(WD.blue)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 48)
    }
}

extension View {
    /// 44 pt minimum touch target for navigation bar buttons.
    func navButtonFrame() -> some View {
        self
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

struct NavIconButton: View {
    let icon: Icon
    let label: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            WDIcon(icon, 24)
                .foregroundStyle(WD.blue)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
}

struct LargeTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .wdFont(32, .bold)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Keeps the swipe-back gesture working while the system navigation bar is hidden.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
