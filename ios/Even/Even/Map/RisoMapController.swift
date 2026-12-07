import CoreLocation
import MapLibre
import Observation
import SwiftUI
import UIKit

/// Bumps whenever the map moves or the ring changes size, so SwiftUI overlays re-place themselves.
@Observable
final class CameraTick {
    var n = 0
}

/// Lays the two plates out: the city fills the view; the plate inside the ring is twice the size,
/// shrunk by half, so it can be drawn a zoom closer (see `shift`).
final class PlateContainer: UIView {
    weak var outer: UIView?
    weak var inner: UIView?
    override func layoutSubviews() {
        super.layoutSubviews()
        outer?.frame = bounds
        guard let inner else { return }
        inner.transform = .identity
        inner.bounds = CGRect(x: 0, y: 0, width: bounds.width * 2, height: bounds.height * 2)
        inner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        inner.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
    }
}

/// Two MapLibre maps: the city everywhere, washed out, and the full-colour plate on top of it,
/// clipped to the ring and moving with it. Pins, the ring and labels are drawn in SwiftUI.
///
/// The plate inside the ring is drawn one zoom level closer at twice the size, then halved. Below
/// z14 the map tiles merge a whole block of buildings into one shape; one level closer, each
/// building is its own, so each gets its own colour. The style files are shifted to match.
final class RisoMapController: NSObject, MLNMapViewDelegate {
    static let shift: Double = 1
    let container = PlateContainer()
    let outer: MLNMapView
    let inner: MLNMapView
    let camera = CameraTick()
    var onTap: ((GeoPoint) -> Void)?

    private let mask = CAShapeLayer()
    private var link: CADisplayLink?
    private var lastCamera = (lat: 0.0, lon: 0.0, zoom: 0.0)
    private var didInitialFit = false
    private var styled: [MLNMapView] = []
    private var data: [String: () -> MLNShape] = [:]   // latest shape per source, applied once a style loads

    // the ring: its center, and its size in meters on screen right now (eases toward the target)
    private(set) var ringCenter: GeoPoint?
    private(set) var ringShown: Double = 0
    private var ringTarget: Double = 0
    private var ringAnim: (from: Double, to: Double, start: CFTimeInterval)?

    private(set) var look: MapLook

    override init() {
        look = Riso.look
        outer = MLNMapView(frame: .zero, styleURL: Riso.styleURL(look, .ground))
        inner = MLNMapView(frame: .zero, styleURL: Riso.styleURL(look, .paper))
        super.init()
        container.backgroundColor = look.bg
        for m in [outer, inner] {
            m.delegate = self
            m.allowsRotating = false
            m.allowsTilting = false
            m.compassView.isHidden = true
            container.addSubview(m)
        }
        container.outer = outer
        container.inner = inner
        // the paper plate only shows through the ring, and never takes touches
        inner.isUserInteractionEnabled = false
        outer.logoView.isHidden = true
        inner.logoView.isHidden = true
        inner.attributionButton.isHidden = true
        mask.path = UIBezierPath(rect: .zero).cgPath
        inner.layer.mask = mask

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        for g in outer.gestureRecognizers ?? [] where (g as? UITapGestureRecognizer)?.numberOfTapsRequired == 2 {
            tap.require(toFail: g)   // a double tap zooms; only a single tap inspects
        }
        outer.addGestureRecognizer(tap)

        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Switches the map style: both plates reload, and our data goes back on once they have.
    func setLook(_ l: MapLook) {
        guard l != look else { return }
        look = l
        Riso.look = l
        container.backgroundColor = l.bg
        styled.removeAll()
        outer.styleURL = Riso.styleURL(l, .ground)
        inner.styleURL = Riso.styleURL(l, .paper)
        redraw()
    }

    // MARK: projection

    func point(for p: GeoPoint) -> CGPoint {
        outer.convert(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), toPointTo: outer)
    }

    func point(for c: [Double]) -> CGPoint { point(for: GeoPoint(lat: c[1], lon: c[0])) }

    func coordinate(at pt: CGPoint) -> GeoPoint {
        let c = outer.convert(pt, toCoordinateFrom: outer)
        return GeoPoint(lat: c.latitude, lon: c.longitude)
    }

    var zoom: Double { outer.zoomLevel }

    /// What's on screen as lon/lat bounds, with a margin in points (the map never rotates).
    func visible(margin: CGFloat = 24) -> (w: Double, s: Double, e: Double, n: Double) {
        let b = outer.bounds.insetBy(dx: -margin, dy: -margin)
        let nw = coordinate(at: CGPoint(x: b.minX, y: b.minY)), se = coordinate(at: CGPoint(x: b.maxX, y: b.maxY))
        return (nw.lon, se.lat, se.lon, nw.lat)
    }

    /// Screen points per meter around a place.
    func pointsPerMeter(at p: GeoPoint) -> CGFloat {
        let a = point(for: p), b = point(for: Geo.east(of: p, meters: 100))
        return hypot(b.x - a.x, b.y - a.y) / 100
    }

    /// The ring on screen: center and radius in points.
    var ringOnScreen: (center: CGPoint, radius: CGFloat)? {
        guard let c = ringCenter, ringShown > 0 else { return nil }
        let p = point(for: c)
        return (p, pointsPerMeter(at: c) * ringShown)
    }

    // MARK: the ring

    /// `exact` follows a finger on the dial; otherwise the ring eases to its new size.
    func setRing(center: GeoPoint?, meters: Double, exact: Bool) {
        ringCenter = center
        guard center != nil else {
            ringShown = 0; ringTarget = 0; ringAnim = nil
            redraw()
            return
        }
        if exact || UIAccessibility.isReduceMotionEnabled {
            ringShown = meters; ringTarget = meters; ringAnim = nil
            redraw()
        } else if meters != ringTarget {
            ringTarget = meters
            ringAnim = (ringShown, meters, CACurrentMediaTime())
        } else {
            redraw()
        }
    }

    // MARK: data

    nonisolated private static func coord(_ c: [Double]) -> CLLocationCoordinate2D { .init(latitude: c[1], longitude: c[0]) }

    nonisolated private static func line(_ c: [[Double]], _ attributes: [String: Any] = [:]) -> MLNPolylineFeature {
        var pts = c.map(coord)
        let f = MLNPolylineFeature(coordinates: &pts, count: UInt(pts.count))
        f.attributes = attributes
        return f
    }

    /// Lines into one of our sources, each with its own attributes.
    func setLines(_ source: String, _ lines: [(coords: [[Double]], attributes: [String: Any])]) {
        set(source) {
            let features: [MLNShape & MLNFeature] = lines.filter { $0.coords.count > 1 }.map { Self.line($0.coords, $0.attributes) }
            return MLNShapeCollectionFeature(shapes: features)
        }
    }

    func setPoints(_ source: String, _ points: [(coord: [Double], attributes: [String: Any])]) {
        set(source) {
            let features: [MLNShape & MLNFeature] = points.map { p in
                let f = MLNPointFeature()
                f.coordinate = Self.coord(p.coord)
                f.attributes = p.attributes
                return f
            }
            return MLNShapeCollectionFeature(shapes: features)
        }
    }

    private func set(_ source: String, _ make: @escaping () -> MLNShape) {
        data[source] = make
        for m in styled { (m.style?.source(withIdentifier: source) as? MLNShapeSource)?.shape = make() }
    }

    // MARK: camera

    /// Keep the ⓘ attribution button (map data credits) above the sign at the bottom.
    /// Their margins count from the safe area, so take that out of the space the cards cover.
    func liftChrome(above insets: UIEdgeInsets) {
        let y = max(8, insets.bottom - outer.safeAreaInsets.bottom)
        outer.attributionButtonMargins = CGPoint(x: 12, y: y)
    }

    private var pendingFit: (points: [[Double]], padding: UIEdgeInsets)?

    func fit(_ points: [[Double]], padding: UIEdgeInsets) {
        guard !points.isEmpty else { return }
        // not laid out yet: do it on the first frame instead
        guard outer.bounds.width > 0 else { pendingFit = (points, padding); return }
        let b = outer.bounds
        var padding = padding
        // the cards can't take so much room that nothing is left for the map
        func squeeze(_ a: inout CGFloat, _ c: inout CGFloat, _ total: CGFloat, keep: CGFloat) {
            let over = a + c - (total - keep)
            guard over > 0, a + c > 0 else { return }
            let k = max(0, 1 - over / (a + c)); a *= k; c *= k
        }
        squeeze(&padding.top, &padding.bottom, b.height, keep: 180)
        squeeze(&padding.left, &padding.right, b.width, keep: 180)
        let lons = points.map { $0[0] }, lats = points.map { $0[1] }
        let bounds = MLNCoordinateBounds(sw: .init(latitude: lats.min()!, longitude: lons.min()!),
                                         ne: .init(latitude: lats.max()!, longitude: lons.max()!))
        let cam = outer.cameraThatFitsCoordinateBounds(bounds, edgePadding: padding)
        outer.setCamera(cam, withDuration: 0.6, animationTimingFunction: CAMediaTimingFunction(name: .easeInEaseOut))
    }

    func fitRing(padding: UIEdgeInsets) {
        guard let c = ringCenter, ringTarget > 0 else { return }
        let (kx, ky) = Geo.metersPerDegree(c.lat)
        let dLon = ringTarget / kx, dLat = ringTarget / ky
        let pad = UIEdgeInsets(top: padding.top + 34, left: padding.left + 34, bottom: padding.bottom + 34, right: padding.right + 34)
        fit([[c.lon - dLon, c.lat - dLat], [c.lon + dLon, c.lat + dLat]], padding: pad)
    }

    /// True when the ring doesn't fit in the space left between the cards.
    func ringOutgrows(_ padding: UIEdgeInsets) -> Bool {
        guard let c = ringCenter, ringTarget > 0 else { return false }
        let p = point(for: c), r = pointsPerMeter(at: c) * ringTarget, b = outer.bounds
        return p.x - r < padding.left || p.y - r < padding.top || p.x + r > b.width - padding.right || p.y + r > b.height - padding.bottom
    }

    func fly(to c: [Double]) {
        outer.setCenter(Self.coord(c), zoomLevel: max(outer.zoomLevel, 16.5), animated: true)
    }

    // MARK: every frame: keep the paper plate on the orange one, and ease the ring

    @objc private func frame(_ link: CADisplayLink) {
        if !didInitialFit, outer.bounds.width > 0 {
            didInitialFit = true
            if let f = pendingFit {
                pendingFit = nil
                fit(f.points, padding: f.padding)
            } else {
                let (s, w, n, e) = (37.748, -122.43, 37.795, -122.39)
                outer.setVisibleCoordinateBounds(MLNCoordinateBounds(sw: .init(latitude: s, longitude: w), ne: .init(latitude: n, longitude: e)),
                                                 animated: false)
            }
        }
        var changed = false
        let c = outer.centerCoordinate, z = outer.zoomLevel
        if c.latitude != lastCamera.lat || c.longitude != lastCamera.lon || z != lastCamera.zoom {
            lastCamera = (c.latitude, c.longitude, z)
            inner.setCenter(c, zoomLevel: z + Self.shift, direction: 0, animated: false)
            changed = true
        }
        if let a = ringAnim {
            let k = min(1, (link.timestamp - a.start) / 0.52)
            ringShown = a.from + (a.to - a.from) * (1 - pow(1 - k, 3))
            if k >= 1 { ringAnim = nil }
            changed = true
        }
        if changed { redraw() }
    }

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let ring = ringOnScreen {
            // the inner plate is twice the size, so the mask is drawn in its doubled coordinates
            let k = CGFloat(pow(2, Self.shift)), r = ring.radius * k
            let cx = ring.center.x * k, cy = ring.center.y * k
            mask.path = UIBezierPath(ovalIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)).cgPath
        } else {
            mask.path = UIBezierPath(rect: .zero).cgPath
        }
        CATransaction.commit()
        camera.n &+= 1
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        onTap?(coordinate(at: g.location(in: outer)))
    }

    // MARK: MLNMapViewDelegate

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        for name in Riso.imageNames where style.image(forName: name) == nil {
            if let img = Riso.image(named: name) { style.setImage(img, forName: name) }
        }
        if !styled.contains(where: { $0 === mapView }) { styled.append(mapView) }
        for (id, make) in data { (style.source(withIdentifier: id) as? MLNShapeSource)?.shape = make() }
    }

    func mapView(_ mapView: MLNMapView, didFailToLoadImage imageName: String) -> UIImage? {
        Riso.image(named: imageName)
    }
}

/// The two plates, as a SwiftUI view.
struct RisoMap: UIViewRepresentable {
    let controller: RisoMapController
    func makeUIView(context: Context) -> UIView { controller.container }
    func updateUIView(_ view: UIView, context: Context) {}
}
