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
    var background = Color.coal
    var ink = Color.white

    init?(_ status: Drive.Status, hasSetOff: Bool, isRerouting: Bool) {
        switch status {
        case .off where isRerouting, .wrongWay where isRerouting:
            (title, detail) = ("Finding a way", "Looking for a way back to your route.")
            reason = .rerouting
            (symbol, background, ink) = (.system("arrow.triangle.branch"), .signal, .coal)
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
            (title, detail) = ("Off route", "Notes start again once you’re back on the line on the map.")
            reason = .proceedToRoute
            (symbol, background, ink) = (.system("arrow.triangle.branch"), .signal, .coal)
        case .wrongWay:
            (title, detail) = ("Wrong way", "Notes are paused. The route goes the other way.")
            reason = .proceedToRoute
            (symbol, background) = (.system("arrow.uturn.down"), .danger)
        case .finished:
            (title, detail) = ("Finish", "End of the route.")
            reason = .arrived
            symbol = .system("flag.checkered")
        }
    }
}
