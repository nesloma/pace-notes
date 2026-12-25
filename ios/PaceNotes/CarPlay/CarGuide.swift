import CarPlay
import MapKit
import PaceNotesCore

/// Everything on the car's screen but the map: Apple's own buttons, lists and cards. It shows the same state as the
/// phone and changes it the same way, so a drive can be started on either and ended on the other.
@MainActor
final class CarGuide: NSObject {
    /// Something that has to be answered or waited for before going on.
    private enum Alert: Equatable {
        case planning(AppModel.Planning, isAsking: Bool)
        case ending
        case ended(String)
    }

    let map = CPMapTemplate()
    private(set) var session: CPNavigationSession?

    private let model: AppModel
    private let interface: CPInterfaceController?
    private let search = PlaceSearch()
    private var isOpen = true

    private var alert: Alert?
    private var alertTask: Task<Void, Never>?
    private var buttons: [String] = []
    private var offered: (plan: UUID, trip: CPTrip)?

    // Driving
    private var route: [Point] = [] // the road the cards are for
    private var cards: [String: CPManeuver] = [:]
    private var shown: [String] = []
    private var distance = "" // as last shown
    private var estimate = "" // the same for the whole route
    private var pause: String?
    private var wasFinished = false

    /// `interface` is nil only for looking at the cards without a car.
    init(_ model: AppModel, _ interface: CPInterfaceController?) {
        self.model = model
        self.interface = interface
        super.init()
        map.mapDelegate = self
        interface?.setRootTemplate(map, animated: false, completion: nil)
        watch()
    }

    /// The car is gone. The drive goes on, on the phone.
    func close() {
        isOpen = false
        session?.cancelTrip()
        session = nil
        search.onChange = {}
    }

    /// Updates now, and again whenever anything that it looked at changes.
    private func watch() {
        guard isOpen else { return }
        withObservationTracking { update() } onChange: { [weak self] in
            Task { @MainActor in self?.watch() }
        }
    }

    private func update() {
        if let route = model.driving {
            offered = nil
            drive(route)
        } else {
            endSession()
            offer()
        }
        setButtons()
        if let planning = model.planning {
            show(.planning(planning, isAsking: model.isAskingForLocation))
        } else if case .planning = alert {
            show(nil)
        }
    }

    #if DEBUG
    /// What was last sent that CarPlay does not give back.
    var lastShown: String { "in \(distance), \(estimate) left, pause: \(pause ?? "none"), offers: \(offered != nil)" }
    #endif

    // MARK: Buttons

    private func setButtons() {
        let isDriving = model.driving != nil
        let hasSound = model.preferences.sound
        let canReroute = isDriving && model.pause?.canReroute == true
        let names = isDriving ? ["End", hasSound ? "Mute" : "Unmute"] + (canReroute ? ["Reroute"] : []) : offered != nil ? ["Cancel"] : ["Loop", "Search"]
        if names == buttons { return }
        buttons = names
        if isDriving {
            map.leadingNavigationBarButtons = [button("End") { $0.show(.ending) }]
                + (canReroute ? [button("Reroute") { $0.model.reroute() }] : [])
            map.trailingNavigationBarButtons = [button(names[1]) { $0.model.preferences.sound.toggle() }]
        } else if offered != nil {
            map.leadingNavigationBarButtons = [button("Cancel") { $0.model.closePlan() }]
            map.trailingNavigationBarButtons = []
        } else {
            map.leadingNavigationBarButtons = [button("Find a loop") { $0.pushLoops() }]
            map.trailingNavigationBarButtons = [button("Search") { $0.pushSearch() }]
        }
        // Before a drive there is nothing on the map that they could hide, and off the route there is one to press.
        map.automaticallyHidesNavigationBar = isDriving && !canReroute
    }

    private func button(_ title: String, _ act: @escaping (CarGuide) -> Void) -> CPBarButton {
        CPBarButton(title: title) { [weak self] _ in
            if let self { act(self) }
        }
    }

    // MARK: Where to

    private func pushLoops() {
        let items = LoopSize.allCases.map { size in
            let item = CPListItem(
                text: size.name, detailText: "\(size.miles.lowerBound) to \(size.miles.upperBound) miles")
            item.handler = { [weak self] _, done in
                done()
                self?.back()
                self?.model.preferences.loop = size
                self?.model.findLoop()
            }
            return item
        }
        push(CPListTemplate(title: "A winding loop from here", sections: [CPListSection(items: items)]))
    }

    private func pushSearch() {
        let template = CPSearchTemplate()
        template.delegate = self
        push(template)
    }

    private func push(_ template: CPTemplate) { interface?.pushTemplate(template, animated: true, completion: nil) }
    private func back() { interface?.popToRootTemplate(animated: true, completion: nil) }

    private var matches: [CPListItem] {
        search.matches.prefix(Int(CPListTemplate.maximumItemCount)).map { match in
            let item = CPListItem(text: match.title, detailText: match.subtitle)
            item.userInfo = match
            item.handler = { [weak self] _, done in
                done()
                self?.go(to: match)
            }
            return item
        }
    }

    private func go(to match: MKLocalSearchCompletion) {
        back()
        model.go(to: match)
    }

    // MARK: Choosing a route

    private func offer() {
        guard let plan = model.plan, model.chosen != nil else {
            if offered != nil { map.hideTripPreviews() }
            offered = nil
            return
        }
        if plan.id == offered?.plan { return }
        // The one to start with is the one the car shows first.
        let options = [plan.option] + plan.options.filter { $0.id != plan.selected }
        let trip = trip(plan.route, options.map { option in
            let route = model.corrected(option.route)
            let corners = route.calledCorners
            let facts = [milesText(route.path.length), durationText(route.duration), counted(corners.count, "corner")]
            let choice = CPRouteChoice(
                summaryVariants: [option.label],
                additionalInformationVariants: [
                    (facts + ["\(corners.filter(\.isTight).count) tight"]).joined(separator: ", "), facts[2],
                ],
                selectionSummaryVariants: [option.label])
            choice.userInfo = option.id
            return choice
        })
        back()
        map.showTripPreviews([trip], textConfiguration: CPTripPreviewTextConfiguration(
            startButtonTitle: "Start", additionalRoutesButtonTitle: "Other routes", overviewButtonTitle: "Overview"))
        map.updateEstimates(estimates(plan.route, from: 0), for: trip)
        offered = (plan.id, trip)
    }

    private func trip(_ route: Route, _ choices: [CPRouteChoice]) -> CPTrip {
        func item(_ point: Point, _ name: String) -> MKMapItem {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
            item.name = name
            return item
        }
        let points = route.path.points
        return CPTrip(
            origin: item(points[0], "Start"), destination: item(points[points.count - 1], route.name),
            routeChoices: choices)
    }

    /// What is left of a route at `s`.
    private func estimates(_ route: Route, from s: Double) -> CPTravelEstimates {
        let left = max(0, route.path.length - s)
        // Without a time from Maps, as in the demo, 40 mph.
        let time = (route.duration ?? route.path.length / 18) * left / route.path.length
        return CPTravelEstimates(
            distanceRemaining: Measurement(value: (left / 160.9344).rounded() / 10, unit: UnitLength.miles),
            timeRemaining: time)
    }

    // MARK: Driving

    private func drive(_ route: Route) {
        let view = model.view
        let isNew = session == nil
        if isNew {
            back()
            map.hideTripPreviews()
            session = map.startNavigationSession(for: trip(route, [CPRouteChoice(
                summaryVariants: [route.name], additionalInformationVariants: [""], selectionSummaryVariants: [route.name])]))
            show(nil)
            (self.route, shown, estimate, pause) = ([], [], "", nil)
        }
        guard let session else { return }
        if self.route != route.path.points { // a new drive, or a new way after going wrong
            self.route = route.path.points
            (cards, shown) = ([:], [])
        }
        wasFinished = view.status == .finished

        let left = milesText(route.path.length - view.s)
        if left != estimate {
            estimate = left
            map.updateEstimates(estimates(route, from: view.s), for: session.trip)
        }
        if let now = model.pause {
            if now.title != pause {
                pause = now.title
                shown = []
                session.pauseTrip(for: now.reason, description: now.title, turnCardColor: UIColor(now.tone.background))
            }
            return
        }
        guide(session, route, view)
    }

    /// The next two notes on their cards, and how far it is to the first.
    private func guide(_ session: CPNavigationSession, _ route: Route, _ view: Drive.View) {
        var next = view.next.prefix(2).map { (id: $0.id, distance: $0.distance) }
        // There is always one card: without directions the last is not the finish.
        if next.isEmpty { next = [("end", route.path.length - view.s)] }
        if cards.isEmpty { cards = makeCards(route, session) }

        let ids = next.map(\.id)
        let now = ids.compactMap { cards[$0] }
        let far = next[0].distance
        if ids != shown || pause != nil {
            // Cards also end a pause. `resumeTrip` is only for after rerouting: after any other pause it crashes the app.
            session.upcomingManeuvers = now
            (shown, pause, distance) = (ids, nil, "")
        }
        if let first = now.first, roadText(far) != distance {
            distance = roadText(far)
            session.updateEstimates(arrival(far, view.speed), for: first)
        }
    }

    /// In the same steps as on the phone: metres when near, then miles.
    private func arrival(_ metres: Double, _ speed: Double) -> CPTravelEstimates {
        let near = roundMetres(metres) < 1000
        return CPTravelEstimates(
            distanceRemaining: near
                ? Measurement(value: Double(roundMetres(metres)), unit: UnitLength.meters)
                : Measurement(value: (metres / 160.9344).rounded() / 10, unit: UnitLength.miles),
            timeRemaining: metres / max(speed, 5))
    }

    private func makeCards(_ route: Route, _ session: CPNavigationSession) -> [String: CPManeuver] {
        var cards: [String: CPManeuver] = [:]
        var all: [CPManeuver] = []
        var last = 0.0
        for note in route.notes where !note.muted {
            guard let look = SignLook(note, on: route.path) else { continue } // a crest is told of with its corner
            let card = card(look, note.instructions(model.preferences.wording))
            card.initialTravelEstimates = arrival(max(0, note.entry - last), 0)
            card.userInfo = note is Turn
            last = note.exit
            cards[note.id] = card
            all.append(card)
        }
        let end = card(nil, ["Finish"])
        cards["end"] = end
        if #available(iOS 17.4, *) { session.add(all + [end]) }
        return cards
    }

    private func card(_ look: SignLook?, _ instructions: [String]) -> CPManeuver {
        let card = CPManeuver()
        card.instructionVariants = instructions
        if let look, !look.isFinish {
            // The sign keeps its own colour behind it: CarPlay may choose another for the card.
            card.symbolImage = .tile(look, size: 60)
            if #available(iOS 15.4, *) { card.cardBackgroundColor = UIColor(look.color) }
        } else {
            card.symbolImage = UIImage(systemName: "flag.checkered")
        }
        return card
    }

    private func endSession() {
        guard let session else { return }
        self.session = nil
        if wasFinished { session.finishTrip() } else { session.cancelTrip() }
        if let summary = model.summary {
            let called = summary.stats.called
            let corners = called < summary.corners
                ? "\(called) of \(summary.corners) corners called" : "\(counted(called, "corner")) called"
            show(.ended("\(summary.finished ? "Finish" : "Drive ended"). \(corners)."))
        } else {
            show(nil)
        }
    }

    // MARK: Alerts

    /// One at a time: the car refuses a second while another is still coming or going.
    private func show(_ new: Alert?) {
        if new == alert { return }
        alert = new
        guard let interface else { return }
        alertTask = Task { [weak self, last = alertTask] in
            await last?.value
            guard let self, self.alert == new else { return } // another has already taken its place
            if interface.presentedTemplate != nil { _ = try? await interface.dismissTemplate(animated: true) }
            if let new { _ = try? await interface.presentTemplate(self.template(new), animated: true) }
        }
    }

    private func template(_ alert: Alert) -> CPAlertTemplate {
        func action(_ title: String, _ style: CPAlertAction.Style = .default, _ act: @escaping (CarGuide) -> Void) -> CPAlertAction {
            CPAlertAction(title: title, style: style) { [weak self] _ in
                guard let self else { return }
                self.show(nil)
                act(self)
            }
        }
        let cancel = action("Cancel", .cancel) { $0.model.cancelPlanning() }
        switch alert {
        case .planning(.failed(let issue), _):
            let close = action("Close", .cancel) { $0.model.cancelPlanning() }
            return CPAlertTemplate(
                titleVariants: ["\(issue.title). \(issue.text)", issue.title],
                actions: issue.remedy == .retry ? [action("Try again") { $0.model.tryAgain() }, close] : [close])
        case .planning(_, isAsking: true):
            return CPAlertTemplate(
                titleVariants: ["Allow Pace Notes to use your location. Your iPhone is asking.", "See your iPhone"],
                actions: [cancel])
        case .planning(.destination(let place), _):
            return CPAlertTemplate(titleVariants: ["Finding the way to \(place)", "Finding the way"], actions: [cancel])
        case .planning(.loop, _):
            return CPAlertTemplate(titleVariants: ["Looking for a winding loop"], actions: [cancel])
        case .ending:
            return CPAlertTemplate(titleVariants: ["End this drive?"], actions: [
                action("End drive", .destructive) { $0.model.stopDrive() }, action("Keep going", .cancel) { _ in },
            ])
        case .ended(let text):
            return CPAlertTemplate(titleVariants: [text], actions: [action("Done") { _ in }])
        }
    }
}

extension CarGuide: CPMapTemplateDelegate {
    func mapTemplate(_ map: CPMapTemplate, selectedPreviewFor trip: CPTrip, using choice: CPRouteChoice) { select(choice) }

    func mapTemplate(_ map: CPMapTemplate, startedTrip trip: CPTrip, using choice: CPRouteChoice) {
        select(choice)
        model.startDrive()
    }

    private func select(_ choice: CPRouteChoice) {
        guard let plan = model.plan, let id = choice.userInfo as? Int, plan.selected != id,
              let option = plan.options.first(where: { $0.id == id }) else { return }
        model.select(option)
    }

    /// The car's own navigation has started.
    func mapTemplateDidCancelNavigation(_ map: CPMapTemplate) { model.stopDrive() }

    /// Over other apps only turns are shown. Corners come too often, and are spoken.
    func mapTemplate(_ map: CPMapTemplate, shouldShowNotificationFor card: CPManeuver) -> Bool {
        card.userInfo as? Bool == true
    }

    func mapTemplate(
        _ map: CPMapTemplate, shouldUpdateNotificationFor card: CPManeuver, with estimates: CPTravelEstimates
    ) -> Bool { card.userInfo as? Bool == true }
}

extension CarGuide: CPSearchTemplateDelegate {
    func searchTemplate(
        _ template: CPSearchTemplate, updatedSearchText text: String, completionHandler: @escaping ([CPListItem]) -> Void
    ) {
        search.onChange() // whoever still waits for older text gets what there is
        // Each has to be answered, once.
        var isAnswered = false
        search.onChange = { [weak self] in
            if isAnswered { return }
            isAnswered = true
            completionHandler(self?.matches ?? [])
        }
        search.update(text)
        if text.isEmpty { search.onChange() }
    }

    func searchTemplate(
        _ template: CPSearchTemplate, selectedResult item: CPListItem, completionHandler: @escaping () -> Void
    ) {
        completionHandler()
        if let match = item.userInfo as? MKLocalSearchCompletion { go(to: match) }
    }

    func searchTemplateSearchButtonPressed(_ template: CPSearchTemplate) {
        let list = CPListTemplate(title: "Places", sections: [CPListSection(items: matches)])
        list.emptyViewTitleVariants = [search.issue?.title ?? "No places found"]
        push(list)
    }
}

private extension Note {
    /// From most to least that a card may have room for.
    func instructions(_ wording: Wording) -> [String] {
        var all = [line(wording)]
        if let turn = self as? Turn {
            if let road = turn.road { all.insert("\(line(wording)) onto \(road)", at: 0) }
            all.append(turn.mark)
        } else if let corner = self as? Corner {
            all.append("\(corner.dir == .left ? "Left" : "Right") \(corner.mark.lowercased())")
        }
        return all
    }
}
