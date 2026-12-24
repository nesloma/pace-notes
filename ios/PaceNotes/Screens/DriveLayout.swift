import SwiftUI

/// Where everything on the drive screen goes. It depends on the window alone, so nothing moves while driving.
///
/// A tall window has the board above the map. A wide one has the board on its left and the map on its right. On an
/// open iPhone Duo they meet at the fold, so each page holds whole things however far it is bent. Where the window
/// has room at the side, the controls stand there in a column, on the Duo under the clock.
struct DriveLayout {
    /// Points. Smaller than this is not readable at a glance from arm's length and more.
    static let text: CGFloat = 22
    static let bar: CGFloat = 14
    private static let button: CGFloat = 76

    let isWide: Bool
    /// Width of the controls' column, with the inset it covers. Nil: they are a row at the bottom.
    let side: CGFloat?
    /// The next corners. The size includes `insets`, which the coloured parts run under and the rest stays clear of.
    let board: CGSize
    let insets: EdgeInsets
    /// The big arrow is a square of this size in a row that may be higher.
    let sign: CGFloat
    let signRow: CGFloat
    let band: CGFloat
    /// Room for the words beside the distance, whatever that is, so that they do not move as it changes.
    let words: CGFloat
    let after: CGFloat
    /// Corners after the next one: side by side, or in a list with room for their words.
    let isList: Bool
    let count: Int

    /// `fold` is where the window bends, if it can.
    init(_ size: CGSize, _ insets: EdgeInsets, fold: CGRect?) {
        isWide = size.width > size.height
        let isBig = min(size.width, size.height) >= 600
        // The inset on the Duo's trailing edge is a bar for the clock and for buttons.
        let hasBar = insets.trailing >= Self.button
        side = hasBar ? insets.trailing : isWide ? Self.button + 8 + insets.trailing : nil

        let middle = CGRect(x: size.width / 2, y: size.height / 2, width: 0, height: 0)
        let fold = isBig ? fold ?? middle : middle
        self.insets = EdgeInsets(
            top: insets.top, leading: insets.leading,
            bottom: isWide ? insets.bottom : fold.height / 2, trailing: isWide ? fold.width / 2 : 0)
        // A small window has no fold, but may have a camera to stay clear of: the notes come before the map.
        let small = min(max(fold.midX, insets.leading + 380), size.width - (side ?? 0) - 170)
        let width = !isWide ? size.width - (side ?? 0) : isBig ? fold.midX : small
        let room = width - self.insets.leading - self.insets.trailing
        band = min(0.235 * room, 0.2 * size.height, 108).rounded()
        words = room - 1.6 * band - 74 // three digits and their unit, and the space around
        let square = min(0.57 * room, isWide ? 0.52 * size.height : 0.3 * size.height).rounded()

        // What the board has to fill, if that is fixed: a whole side of the window.
        let height = isWide ? size.height : isBig ? fold.midY : nil
        let rest = (height ?? 0) - self.insets.top - self.insets.bottom - band - Self.bar
        isList = isWide && room >= 420 && rest - square >= 210
        after = isList ? min(rest - square, 222) : min((isWide ? 0.165 : 0.125) * size.height, 92).rounded()
        signRow = height == nil ? square : rest - after
        sign = min(square, signRow)
        count = isList || room >= 510 ? 3 : 2
        board = CGSize(
            width: width, height: self.insets.top + signRow + band + Self.bar + after + self.insets.bottom)
    }
}

extension GeometryProxy {
    /// Where an iPhone Duo folds, in this view's own space: also while it is flat, so that bending it moves nothing.
    /// Nil on a phone, or a screen, without a fold.
    var fold: CGRect? {
        #if compiler(>=6.4) // GitHub's Xcode is older and does not know of folds
        guard #available(iOS 27.1, *) else { return nil }
        return reservedRegions(kind: .division, options: .includeInactive).first?.frame
        #else
        return nil
        #endif
    }
}
