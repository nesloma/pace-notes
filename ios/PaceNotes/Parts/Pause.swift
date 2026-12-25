import CarPlay
import PaceNotesCore
import SwiftUI

/// Why nothing is being called, in words for the driver.
struct Pause {
    enum Symbol { case target, system(String) }

    var symbol = Symbol.target
    /// Which kind of pause it is to CarPlay.
    var reason = CPNavigationSession.PauseReason.locating
    var title: String
    var detail: String
    var tone = Tone.plain
    /// Whether asking for another way makes sense.
    var canReroute = false

    /// `issue` is why no other way was found, if one has been looked for.
    init?(_ status: Drive.Status, hasSetOff: Bool, isRerouting: Bool, _ issue: PlanIssue? = nil) {
        switch status {
        case .off where isRerouting, .wrongWay where isRerouting:
            (title, detail) = ("Finding a way", "Looking for another way from here.")
            reason = .rerouting
            (symbol, tone) = (.system("arrow.triangle.branch"), .signal)
        case .on:
            return nil
        case .waiting:
            (title, detail) = ("Waiting for GPS", "Notes start once your position is known.")
        case .locating where !hasSetOff:
            (title, detail) = ("Set off", "Follow the line on the map. Notes start as you join it.")
            reason = .proceedToRoute
        case .locating:
            (title, detail) = ("Finding your place", "Notes start once it’s clear where you are on the route.")
        case .weakGPS:
            (title, detail) = ("Weak GPS", "Notes are paused until the signal improves.")
        case .off:
            (title, detail) = ("Off route", issue?.whenRerouting ?? "Rejoin the line on the map, or take a new route.")
            canReroute = true
            reason = .proceedToRoute
            (symbol, tone) = (.system("arrow.triangle.branch"), .signal)
        case .wrongWay:
            (title, detail) = ("Wrong way", issue?.whenRerouting ?? "Notes are paused. The route goes the other way.")
            canReroute = true
            reason = .proceedToRoute
            (symbol, tone) = (.system("arrow.uturn.down"), .danger)
        case .finished:
            (title, detail) = ("Finish", "End of the route.")
            reason = .arrived
            symbol = .system("flag.checkered")
        }
    }
}

private extension PlanIssue {
    /// It goes on trying by itself, so there is nothing to do about any of them.
    var whenRerouting: String {
        switch self {
        case .offline: "No signal to look for another way. Trying again soon."
        case .busy: "Maps is busy. Trying again soon."
        default: "No other way found yet. Trying again soon."
        }
    }
}
