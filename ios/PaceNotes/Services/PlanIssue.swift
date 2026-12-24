/// Something that stopped a plan or a drive, in words for the person.
struct PlanIssue: Error, Equatable {
    enum Remedy { case none, retry, settings }

    var symbol = "exclamationmark.triangle"
    var title: String
    var text: String
    var remedy = Remedy.retry

    static let noLoop = PlanIssue(
        title: "No good loop from here", text: "Try another length, or start somewhere else.")
    static let noRoute = PlanIssue(
        title: "No road route there", text: "Try a different place.", remedy: .none)
    static let noPlaces = PlanIssue(
        symbol: "magnifyingglass", title: "No places found", text: "Try adding a town.", remedy: .none)
    static let placeNotFound = PlanIssue(
        title: "Couldn’t find that place", text: "Try adding a town.", remedy: .none)
    static let alreadyThere = PlanIssue(
        title: "You’re already there", text: "Pick somewhere further away.", remedy: .none)
    static let tooFar = PlanIssue(
        title: "That’s too far away", text: "Pick somewhere within 300 miles.", remedy: .none)
    static let offline = PlanIssue(
        symbol: "wifi.slash", title: "You’re offline",
        text: "Routes need a connection. The demo road works without one.")
    static let busy = PlanIssue(title: "Maps is busy", text: "Wait a minute, then try again.")
    static let failed = PlanIssue(
        title: "That didn’t work", text: "Something went wrong while planning the route.")
    static let noPosition = PlanIssue(
        symbol: "location.slash", title: "Can’t find your position",
        text: "Move somewhere with a clear view of the sky, then try again.")
    static let locationOff = PlanIssue(
        symbol: "location.slash", title: "Location is off",
        text: "Pace Notes needs your position to plan from here and to call corners on time.",
        remedy: .settings)
    static let imprecise = PlanIssue(
        symbol: "location.slash", title: "Precise Location is off",
        text: "Corner calls need your exact position. Turn on Precise Location in Settings.",
        remedy: .settings)
}
