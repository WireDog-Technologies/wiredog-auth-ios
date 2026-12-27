import SwiftUI

/// The closest SF Symbols to the design's line icons.
enum Icon: String {
    case search = "magnifyingglass"
    case plus = "plus"
    case gear = "gearshape"
    case close = "xmark"
    case check = "checkmark"
    case checkCircle = "checkmark.circle"
    case chevronRight = "chevron.right"
    case chevronLeft = "chevron.left"
    case chevronDown = "chevron.down"
    case arrowUpRight = "arrow.up.right"
    case pin = "pin"
    case copy = "doc.on.doc"
    case timer = "timer"
    case edit = "pencil"
    case qr = "qrcode"
    case trash = "trash"
    case retry = "arrow.clockwise"
    case undo = "arrow.counterclockwise"
    case warning = "exclamationmark.triangle"
    case info = "info.circle"
    case help = "questionmark.circle"
    case shield = "shield"
    case lock = "lock"
    case faceID = "faceid"
    case touchID = "touchid"
    case passcode = "circle.grid.3x3"
    case eye = "eye"
    case eyeOff = "eye.slash"
    case cloud = "icloud.and.arrow.up"
    case iphone = "iphone"
    case devices = "laptopcomputer.and.iphone"
    case download = "arrow.down.to.line"
    case share = "square.and.arrow.up"
    case key = "key"
    case camera = "camera"
    case image = "photo"
    case file = "doc"
    case autofill = "keyboard"
    case star = "star"
    case invite = "person.badge.plus"
}

struct WDIcon: View {
    let icon: Icon
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight

    init(_ icon: Icon, _ size: CGFloat = 20, weight: Font.Weight = .regular) {
        self.icon = icon
        self.weight = weight
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        Image(systemName: icon.rawValue)
            .resizable()
            .scaledToFit()
            .fontWeight(weight)
            .frame(width: size * 0.9, height: size * 0.9)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
