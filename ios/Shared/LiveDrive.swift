import ActivityKit
import PaceNotesCore
import SwiftUI

/// A drive on the Lock Screen, in the Dynamic Island and on CarPlay's Dashboard, as a Live Activity. The app
/// sends what to show; the extension in `Live/` draws it, without knowing the route.
struct LiveDrive: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// The next corner or turn. Nil if there are no more, or nothing is being called.
        var next: Item?
        /// Metres to it, or to the finish, in words.
        var distance = ""
        var countdown = Countdown.still(1)
        var after: Item?
        /// The road from the one to the other, in words.
        var link = ""
        var pause: Message?
    }

    /// A corner or a turn.
    struct Item: Codable, Hashable {
        var id: String
        var sign: Sign
        /// Nil for a turn.
        var grade: Int?
        var isFinish = false
        /// What the sign says beside its arrow, and in short.
        var mark, shortMark: String
        /// What it leaves out.
        var rest: String
        var hasCrest: Bool

        var look: SignLook { SignLook(sign, grade: grade, isFinish: isFinish) }
    }

    /// The last 300 metres, as part of a bar.
    enum Countdown: Codable, Hashable {
        case still(Double)
        /// Empties by itself between updates: full at the first time, empty at the second.
        case running(Date, Date)
    }

    /// Why nothing is being called.
    struct Message: Codable, Hashable {
        var title: String
        var symbol: String
        var tone: Tone
    }
}
