import MapKit
import PaceNotesCore
import SwiftUI

/// Apple's map with the route drawn on it: all of it, or following the car.
struct RouteMap: UIViewRepresentable {
    struct Car: Equatable {
        var point: Point
        var heading: Double
        var speed: Double
        var accuracy: Double
        /// False when the place on the route is not known: no arrow then, only a rough position.
        var isSure: Bool
    }

    let route: Route
    /// Corners, crests and turns that get a marker. Nil means every one that is called.
    var marked: [String]?
    var follows = false
    var isNight = false
    var car: Car?
    /// Turned off when the person moves the map.
    var isFollowing: Binding<Bool> = .constant(true)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = LaidOutMap()
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.showsCompass = false
        map.isPitchEnabled = false
        map.delegate = context.coordinator
        if follows { map.overrideUserInterfaceStyle = .dark }
        context.coordinator.attach(map, follows: follows)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.isFollowing = isFollowing
        coordinator.isNight = isNight
        coordinator.reduceMotion = reduceMotion
        coordinator.show(route)
        coordinator.mark(marked)
        coordinator.move(car)
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) { coordinator.detach() }
}

/// The road ahead of the car during a drive, with its next notes.
struct DriveMap: View {
    let route: Route
    let isNight: Bool
    var isFollowing: Binding<Bool> = .constant(true)

    @Environment(AppModel.self) private var model

    var body: some View {
        let view = model.view
        let crests = view.status == .on ? route.crests.filter { $0.entry > view.s }.prefix(4) : []
        RouteMap(
            route: route,
            marked: view.next.map(\.id) + crests.map(\.id),
            follows: true,
            isNight: isNight,
            car: view.point.map {
                .init(point: $0, heading: view.heading ?? 0, speed: view.speed,
                      accuracy: model.accuracy, isSure: view.status == .on)
            },
            isFollowing: isFollowing)
    }
}

private final class LaidOutMap: MKMapView {
    var onLayout: (() -> Void)?
    private var laidOut = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laidOut {
            laidOut = bounds.size
            onLayout?()
        }
    }
}

private final class Stripe: MKMultiPolyline {
    var color = UIColor.white
    var width = 0.0
    var cap = CGLineCap.round
}

private final class Marker: MKPointAnnotation {
    enum Kind { case start, finish, corner(Corner), crest(Crest), turn(Turn, UIImage), car, rough }
    let kind: Kind

    /// The note's.
    var id: String? {
        switch kind {
        case .corner(let corner): corner.id
        case .crest(let crest): crest.id
        case .turn(let turn, _): turn.id
        default: nil
        }
    }

    init(_ kind: Kind, _ point: Point) {
        self.kind = kind
        super.init()
        coordinate = point.coordinate
    }
}

extension RouteMap {
    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var isFollowing: Binding<Bool> = .constant(true)
        var reduceMotion = false
        var isNight = false { didSet { if isNight != oldValue { dim() } } }

        private weak var map: MKMapView?
        private var follows = false
        private var link: CADisplayLink?
        private var route: Route?
        private var marked: [String]?
        private var noteMarkers: [Marker] = [] // the most important first
        private var tiles: [Marker] = [] // those of them on the map now
        private var carMarker: Marker?
        private var roughCircle: MKCircle?
        /// While driving it lies between the map and the route, so that streets and names do not draw the eye.
        private var veil: MKPolygon?
        private var plain: Stripe? // the route between corners

        private var car: Car?
        private var shown: (point: Point, heading: Double, ahead: Double)? // eases towards `car`
        private var lastFrame = 0.0
        private var metresPerAltitude = 0.5 // height of the visible map per metre of camera distance

        func attach(_ map: MKMapView, follows: Bool) {
            self.map = map
            self.follows = follows
            (map as? LaidOutMap)?.onLayout = { [weak self] in
                guard let self, !follows || car == nil else { return }
                showAll()
            }
            guard follows else { return }
            for gesture in [UIPanGestureRecognizer(), UIPinchGestureRecognizer(), UIRotationGestureRecognizer()] {
                gesture.addTarget(self, action: #selector(touched))
                gesture.delegate = self
                map.addGestureRecognizer(gesture)
            }
            let link = CADisplayLink(target: self, selector: #selector(frame))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        /// The display link holds on to this object until stopped.
        func detach() { link?.invalidate() }

        @objc private func touched(_ gesture: UIGestureRecognizer) {
            if gesture.state == .began { isFollowing.wrappedValue = false }
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        // MARK: The route

        func show(_ route: Route) {
            guard let map else { return }
            if let old = self.route, old.path.points == route.path.points, old.corners == route.corners,
               old.crests == route.crests, old.turns == route.turns { return }
            let isNewRoad = self.route?.path.points != route.path.points
            self.route = route
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)
            roughCircle = nil
            carMarker = nil

            let road = [MKPolyline(route.path.points)]
            let (casing, width) = follows ? (20.0, 14.0) : (11, 7)
            let plain = stripe(road, .white, width, .round)
            self.plain = plain
            var stripes = [stripe(road, UIColor(0x121412), casing, .round), plain]
            let called = route.calledCorners
            for (grade, corners) in Dictionary(grouping: called, by: \.tightGrade) {
                let bends = corners.map { MKPolyline(route.path.slice(from: $0.entry, to: $0.exit)) }
                stripes.append(stripe(bends, .grade(grade), width, .butt))
            }
            if follows {
                let world = MKMapRect.world
                let ends = [
                    (world.minX, world.minY), (world.maxX, world.minY), (world.maxX, world.maxY), (world.minX, world.maxY),
                ]
                let veil = MKPolygon(points: ends.map { MKMapPoint(x: $0.0, y: $0.1) }, count: ends.count)
                self.veil = veil
                map.addOverlay(veil, level: .aboveLabels)
            }
            map.addOverlays(stripes, level: follows ? .aboveLabels : .aboveRoads)
            let points = route.path.points
            let ends = [Marker(.finish, points[points.count - 1]), Marker(.start, points[0])]
            // The next corner matters most while driving, the tightest when looking at all of the route.
            let ranked = follows ? called : called.sorted { $0.tightGrade < $1.tightGrade }
            let turns = route.turns.filter { $0.way != .finish }.map { turn in
                Marker(.turn(turn, .turn(Sign(turn, on: route.path), size: follows ? 40 : 26)), turn.at)
            }
            noteMarkers = (follows ? [] : ends) + ranked.map { Marker(.corner($0), $0.at) } + turns
                + route.crests.filter { !$0.muted }.map { Marker(.crest($0), $0.at) }
            if follows { map.addAnnotations(ends) }
            tiles = []
            marked = []
            if isNewRoad { showAll() }
        }

        private func stripe(_ lines: [MKPolyline], _ color: UIColor, _ width: Double, _ cap: CGLineCap) -> Stripe {
            let stripe = Stripe(lines)
            (stripe.color, stripe.width, stripe.cap) = (color, width, cap)
            return stripe
        }

        func mark(_ ids: [String]?) {
            guard let map, ids != marked else { return }
            marked = ids
            if let ids { put(noteMarkers.filter { ids.contains($0.id ?? "") }, on: map) } else { arrange(on: map) }
        }

        /// Those that stay are not touched, or they would blink.
        private func put(_ new: [Marker], on map: MKMapView) {
            let old = tiles
            if new == old { return }
            tiles = new
            map.removeAnnotations(old.filter { !new.contains($0) })
            map.addAnnotations(new.filter { !old.contains($0) })
        }

        /// At night the map gives way further, and white no longer outshines the colours of the corners.
        private func dim() {
            for overlay in [veil, plain] as [MKOverlay?] {
                guard let overlay, let renderer = map?.renderer(for: overlay) as? MKOverlayPathRenderer else { continue }
                dim(renderer)
                renderer.setNeedsDisplay()
            }
        }

        private func dim(_ renderer: MKOverlayPathRenderer) {
            if renderer.overlay === veil { renderer.alpha = isNight ? 0.6 : 0.4 }
            if renderer.overlay === plain { renderer.strokeColor = isNight ? UIColor(0x9AA19A) : .white }
        }

        private func showAll() {
            guard let map, let route, map.bounds.width > 0 else { return }
            let rect = MKPolyline(route.path.points).boundingMapRect
            let edge = min(40, map.bounds.height / 5) // very large text leaves a low map
            let padding = UIEdgeInsets(top: edge, left: edge, bottom: edge, right: edge)
            map.setVisibleMapRect(rect, edgePadding: padding, animated: false)
        }

        // MARK: The car

        func move(_ car: Car?) {
            guard let map, follows else { return }
            let changed = car?.isSure != self.car?.isSure
            let moved = car?.point != self.car?.point
            self.car = car
            if changed {
                if let carMarker { map.removeAnnotation(carMarker) }
                carMarker = car.map { Marker($0.isSure ? .car : .rough, $0.point) }
                if let carMarker { map.addAnnotation(carMarker) }
            }
            guard changed || moved else { return }
            if let roughCircle { map.removeOverlay(roughCircle) }
            roughCircle = nil
            if let car, !car.isSure {
                let circle = MKCircle(center: car.point.coordinate, radius: max(car.accuracy, 10))
                map.addOverlay(circle)
                roughCircle = circle
            }
        }

        /// Positions come ten times a second or less; the map glides between them.
        @objc private func frame(_ link: CADisplayLink) {
            let dt = min(0.1, link.timestamp - lastFrame)
            if reduceMotion && link.timestamp - lastFrame < 1 { return }
            lastFrame = link.timestamp
            guard let map, let car, map.bounds.height > 0 else { return }

            let ahead = min(900, max(250, car.speed * 14))
            var now = shown ?? (car.point, car.heading, ahead)
            if reduceMotion || distance(now.point, car.point) > 200 {
                now = (car.point, car.heading, ahead)
            } else {
                let ease = 1 - exp(-dt / 0.2)
                now.point.longitude += (car.point.longitude - now.point.longitude) * ease
                now.point.latitude += (car.point.latitude - now.point.latitude) * ease
                now.ahead += (ahead - now.ahead) * (1 - exp(-dt / 1.5))
                // Below walking pace a heading means nothing.
                if car.speed >= 2 { now.heading += turnBetween(now.heading, car.heading) * (1 - exp(-dt / 0.35)) }
            }
            shown = now
            carMarker?.coordinate = now.point.coordinate

            if isFollowing.wrappedValue {
                let visible = now.ahead / 0.7 // the car sits 70% of the way down
                map.camera = MKMapCamera(
                    lookingAtCenter: travel(now.point, now.heading, visible * 0.2).coordinate,
                    fromDistance: visible / metresPerAltitude, pitch: 0, heading: now.heading)
                calibrate(map)
            }
            if let carMarker, car.isSure {
                let turn = rad(turnBetween(map.camera.heading, now.heading))
                map.view(for: carMarker)?.transform = CGAffineTransform(rotationAngle: turn)
            }
        }

        nonisolated func mapViewDidChangeVisibleRegion(_ map: MKMapView) {
            MainActor.assumeIsolated { arrange(on: map) }
        }

        nonisolated func mapView(_ map: MKMapView, didAdd views: [MKAnnotationView]) {
            MainActor.assumeIsolated { arrange(on: map) }
        }

        /// Keeps tiles whole and apart. While driving, all that are marked stay until their corner is passed. On the map
        /// of the whole route those with no room for them wait, the least important first, until somebody zooms in.
        private func arrange(on map: MKMapView) {
            if !follows {
                var taken: [CGRect] = []
                put(noteMarkers.filter { marker in
                    guard map.bounds.contains(map.convert(marker.coordinate, toPointTo: map)) else { return false }
                    let box = box(of: marker, on: map).insetBy(dx: 3, dy: 3)
                    if taken.contains(where: { $0.intersects(box) }) { return false }
                    taken.append(box)
                    return true
                }, on: map)
            }
            for (i, marker) in tiles.enumerated() {
                guard let view = map.view(for: marker) else { continue }
                let place = map.convert(marker.coordinate, toPointTo: map)
                let box = box(of: marker, on: map)
                view.centerOffset = CGPoint(x: box.midX - place.x, y: box.midY - place.y)
                view.zPriority = MKAnnotationViewZPriority(Float(max(1, 900 - i)))
            }
        }

        /// Where a tile goes, with some room around it. The edge of the map never cuts it: it moves in while its place is
        /// on the map, and out when it is not. It stays off Apple's marks at the bottom left.
        private func box(of marker: Marker, on map: MKMapView) -> CGRect {
            func shift(_ place: CGFloat, _ end: CGFloat, _ size: CGFloat) -> CGFloat {
                if place < 0 { return min(place, -size / 2) }
                if place > end { return max(place, end + size / 2) }
                return min(max(place, size / 2), end - size / 2)
            }
            let place = map.convert(marker.coordinate, toPointTo: map)
            let image = image(of: marker).size
            let size = CGSize(width: image.width + 8, height: image.height + 8)
            let marks = CGSize(width: map.safeAreaInsets.left + 100, height: map.safeAreaInsets.bottom + 28)
            let x = shift(place.x, map.bounds.width, size.width)
            var y = shift(place.y, map.bounds.height, size.height)
            if map.bounds.contains(place) && x - size.width / 2 < marks.width {
                y = min(y, map.bounds.height - marks.height - size.height / 2)
            }
            return CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
        }

        private func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }

        /// Learns how much map a camera distance really shows.
        private func calibrate(_ map: MKMapView) {
            let middle = map.bounds.midX
            let top = map.convert(CGPoint(x: middle, y: 0), toCoordinateFrom: map)
            let bottom = map.convert(CGPoint(x: middle, y: map.bounds.height), toCoordinateFrom: map)
            let ratio = distance(Point(top), Point(bottom)) / map.camera.centerCoordinateDistance
            if ratio.isFinite && ratio > 0.1 && ratio < 3 { metresPerAltitude = ratio }
        }

        // MARK: Drawing

        nonisolated func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            MainActor.assumeIsolated { renderer(for: overlay) }
        }

        private func renderer(for overlay: MKOverlay) -> MKOverlayRenderer {
            if let stripe = overlay as? Stripe {
                let renderer = MKMultiPolylineRenderer(multiPolyline: stripe)
                renderer.strokeColor = stripe.color
                renderer.lineWidth = stripe.width
                renderer.lineCap = stripe.cap
                renderer.lineJoin = .round
                dim(renderer)
                return renderer
            }
            if overlay === veil {
                let renderer = MKPolygonRenderer(overlay: overlay)
                renderer.fillColor = UIColor(0x121412)
                dim(renderer)
                return renderer
            }
            let renderer = MKCircleRenderer(overlay: overlay)
            renderer.fillColor = .white.withAlphaComponent(0.16)
            renderer.strokeColor = .white
            renderer.lineWidth = 2
            renderer.lineDashPattern = [6, 6]
            return renderer
        }

        nonisolated func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            MainActor.assumeIsolated { (annotation as? Marker).map { view(for: $0, on: map) } }
        }

        private func view(for marker: Marker, on map: MKMapView) -> MKAnnotationView {
            let view = map.dequeueReusableAnnotationView(withIdentifier: "marker")
                ?? MKAnnotationView(annotation: marker, reuseIdentifier: "marker")
            view.annotation = marker
            view.transform = .identity
            view.centerOffset = .zero
            view.collisionMode = .none // `arrange` sees to it
            view.displayPriority = .required
            view.zPriority = .min
            view.isEnabled = false
            view.isAccessibilityElement = false
            view.image = image(of: marker)
            if case .car = marker.kind { view.zPriority = .max }
            return view
        }

        private func image(of marker: Marker) -> UIImage {
            switch marker.kind {
            case .start: .start
            case .rough: .rough
            case .finish: .finish
            case .car: .car
            case .crest: follows ? .largeCrest : .smallCrest
            case .turn(_, let image): image
            case .corner(let corner): .corner(corner.tightGrade, size: follows ? 40 : 26, text: follows ? 27 : 15)
            }
        }
    }
}

private extension MKPolyline {
    convenience init(_ points: [Point]) {
        let coordinates = points.map(\.coordinate)
        self.init(coordinates: coordinates, count: coordinates.count)
    }
}

@MainActor
extension UIImage {
    private static func drawn(_ size: CGFloat, _ height: CGFloat? = nil, _ draw: (CGRect) -> Void) -> UIImage {
        let size = CGSize(width: size, height: height ?? size)
        return UIGraphicsImageRenderer(size: size).image { _ in draw(CGRect(origin: .zero, size: size)) }
    }

    fileprivate static let start = dot(16)
    fileprivate static let rough = dot(18)

    private static func dot(_ size: CGFloat) -> UIImage {
        drawn(size) { box in
            let circle = UIBezierPath(ovalIn: box.insetBy(dx: 1.5, dy: 1.5))
            circle.lineWidth = 3
            fill(circle, .white)
        }
    }

    fileprivate static let finish = drawn(24) { box in
        UIColor.white.setFill()
        UIBezierPath(roundedRect: box, cornerRadius: 4).fill()
        UIColor(0x121412).setFill()
        for i in stride(from: 0, to: 9, by: 2) {
            UIRectFill(CGRect(x: 2 + CGFloat(i % 3) * 20 / 3, y: 2 + CGFloat(i / 3) * 20 / 3, width: 20 / 3, height: 20 / 3))
        }
        let border = UIBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), cornerRadius: 4)
        border.lineWidth = 2
        UIColor(0x121412).setStroke()
        border.stroke()
    }

    fileprivate static let car = drawn(50, 58) { box in
        let arrow = UIBezierPath()
        for (i, spot) in [(0, -26), (22, 26), (0, 13), (-22, 26)].enumerated() {
            let point = CGPoint(x: box.midX + CGFloat(spot.0), y: box.midY + CGFloat(spot.1))
            if i == 0 { arrow.move(to: point) } else { arrow.addLine(to: point) }
        }
        arrow.close()
        arrow.lineWidth = 4
        arrow.lineJoinStyle = .round
        fill(arrow, .white)
    }

    fileprivate static let smallCrest = crest(CGSize(width: 28, height: 20))
    fileprivate static let largeCrest = crest(CGSize(width: 46, height: 32))

    /// Dark, so that it is not taken for a grade.
    private static func crest(_ size: CGSize) -> UIImage {
        drawn(size.width, size.height) { box in
            let tile = UIBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), cornerRadius: 4)
            tile.lineWidth = 2
            UIColor(0x121412).setFill()
            UIColor.white.setStroke()
            tile.fill()
            tile.stroke()
            UIColor.white.setFill()
            UIBezierPath(cgPath: CrestMark().path(in: box.insetBy(dx: 5, dy: 5)).cgPath).fill()
        }
    }

    private static var corners: [Int: UIImage] = [:]

    fileprivate static func corner(_ grade: Int, size: CGFloat, text: CGFloat) -> UIImage {
        let key = grade * 100 + Int(size)
        if let made = corners[key] { return made }
        let image = drawn(size) { box in
            let tile = UIBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), cornerRadius: 4)
            tile.lineWidth = 2
            fill(tile, .grade(grade))
            let number = NSAttributedString(string: "\(grade)", attributes: [
                .font: UIFont.systemFont(ofSize: text, weight: .heavy), .foregroundColor: UIColor(0x121412),
            ])
            let size = number.size()
            number.draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
        }
        corners[key] = image
        return image
    }

    /// A junction's arrow, on green.
    fileprivate static func turn(_ sign: Sign, size: CGFloat) -> UIImage {
        drawn(size) { box in
            let tile = UIBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), cornerRadius: 4)
            tile.lineWidth = 2
            fill(tile, .guide)
            draw(sign, in: box.insetBy(dx: 2, dy: 2), .white)
        }
    }

    /// A corner's or a turn's sign on its colour, to its very edge.
    static func tile(_ look: SignLook, size: CGFloat) -> UIImage {
        drawn(size) { box in
            UIColor(look.color).setFill()
            UIRectFill(box)
            draw(look.sign, in: box, UIColor(look.ink))
        }
    }

    private static func draw(_ sign: Sign, in box: CGRect, _ color: UIColor) {
        func line(_ spots: [Sign.Spot]) -> UIBezierPath {
            let line = UIBezierPath()
            for (i, spot) in spots.enumerated() {
                let point = CGPoint(x: box.minX + spot.x * box.width / 100, y: box.minY + spot.y * box.width / 100)
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            line.lineWidth = Sign.roadWidth * box.width / 100
            line.lineJoinStyle = .round
            return line
        }
        color.withAlphaComponent(0.4).setStroke()
        for road in sign.others { line(road).stroke() }
        color.set()
        line(sign.road).stroke()
        line(sign.arrow).fill()
        let r = Sign.ballRadius
        UIBezierPath(ovalIn: CGRect(
            x: box.minX + (sign.ball.x - r) * box.width / 100, y: box.minY + (sign.ball.y - r) * box.width / 100,
            width: 2 * r * box.width / 100, height: 2 * r * box.width / 100)).fill()
    }

    private static func fill(_ path: UIBezierPath, _ color: UIColor) {
        color.setFill()
        UIColor(0x121412).setStroke()
        path.fill()
        path.stroke()
    }
}
