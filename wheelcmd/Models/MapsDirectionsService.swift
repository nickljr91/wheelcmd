//
//  MapsDirectionsService.swift
//  wheelcmd
//
//  Native Apple MapKit directions for the command palette. Deterministic keyword
//  detection routes a query here instead of the LLM; we get the user's location,
//  geocode the destination, and compute a driving route to show an in-app snippet.
//

import Foundation
import MapKit
import CoreLocation
import AppKit
import Combine

// MARK: - Query detection

enum MapsQuery {
    /// Returns the destination if `raw` looks like a directions/place query, else nil.
    static func parse(_ raw: String) -> String? {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        let lower = q.lowercased()

        // Suffix patterns: "<place> directions", "<place> on the map".
        let suffixes = [" directions", " on the map", " on map"]
        for suffix in suffixes where lower.hasSuffix(suffix) {
            let dest = String(q.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !dest.isEmpty { return dest }
        }

        // Prefix patterns (longest/most-specific first).
        let prefixes = [
            "how do i get to ", "how do i drive to ", "how to get to ",
            "directions to ", "directions for ", "navigate to ", "route to ",
            "get to ", "drive to ", "walk to ", "take me to ", "go to ",
            "map to ", "map of ", "map ",
            "where is ", "where's ", "nearest ", "directions "
        ]
        for prefix in prefixes where lower.hasPrefix(prefix) {
            let dest = String(q.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return dest.isEmpty ? nil : dest
        }
        return nil
    }
}

// MARK: - Transport mode

enum TransportMode: String, CaseIterable, Identifiable {
    case driving, walking, transit
    var id: String { rawValue }

    var label: String {
        switch self {
        case .driving: return "Drive"
        case .walking: return "Walk"
        case .transit: return "Transit"
        }
    }

    var symbol: String {
        switch self {
        case .driving: return "car.fill"
        case .walking: return "figure.walk"
        case .transit: return "tram.fill"
        }
    }

    var mkType: MKDirectionsTransportType {
        switch self {
        case .driving: return .automobile
        case .walking: return .walking
        case .transit: return .transit
        }
    }

    /// Apple Maps only draws routes for driving/walking; transit has no geometry.
    var drawsRoute: Bool { self != .transit }

    var launchMode: String {
        switch self {
        case .driving: return MKLaunchOptionsDirectionsModeDriving
        case .walking: return MKLaunchOptionsDirectionsModeWalking
        case .transit: return MKLaunchOptionsDirectionsModeTransit
        }
    }

    var googleMode: String { rawValue } // driving | walking | transit
}

// MARK: - Directions view model

final class MapDirectionsViewModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Phase: Equatable {
        case locating
        case routing
        case ready
        case failed(String)
    }

    @Published var phase: Phase = .locating
    @Published var mode: TransportMode = .driving
    @Published var destinationName: String
    @Published var route: MKRoute?
    @Published var region: MKCoordinateRegion?
    @Published var etaText: String?
    @Published var distanceText: String?

    private(set) var destinationItem: MKMapItem?
    private var originCoordinate: CLLocationCoordinate2D?
    private var requestToken = 0   // guards against stale mode-switch results
    private var didStart = false   // geocoding starts exactly once (location OR timeout)
    private var timeoutWork: DispatchWorkItem?
    private let manager = CLLocationManager()
    private let query: String

    init(destination: String) {
        self.query = destination
        self.destinationName = destination
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        startLocationTimeout()
        requestLocation()
    }

    /// If we can't get a fix quickly, proceed without one (show the place; Apple Maps
    /// resolves the origin itself when opened). Prevents an endless "Finding your location".
    private func startLocationTimeout() {
        let work = DispatchWorkItem { [weak self] in
            self?.start(with: nil)
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func requestLocation() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            start(with: nil)   // no origin — still show the place
        @unknown default:
            manager.requestWhenInUseAuthorization()
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if !didStart { manager.requestLocation() }
        case .denied, .restricted:
            start(with: nil)
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        start(with: location.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        start(with: nil)   // fall back to place-only rather than hanging
    }

    // MARK: Routing

    /// Geocodes the destination (once) and computes the route. `origin` is nil when we
    /// couldn't get the user's location — we still show the place.
    private func start(with origin: CLLocationCoordinate2D?) {
        guard !didStart else { return }
        didStart = true
        timeoutWork?.cancel()

        originCoordinate = origin
        phase = .routing

        let searchRequest = MKLocalSearch.Request()
        searchRequest.naturalLanguageQuery = query
        if let origin {
            searchRequest.region = MKCoordinateRegion(
                center: origin, latitudinalMeters: 60_000, longitudinalMeters: 60_000
            )
        }

        MKLocalSearch(request: searchRequest).start { [weak self] response, _ in
            guard let self else { return }
            guard let destination = response?.mapItems.first else {
                self.phase = .failed("Couldn't find “\(self.query)”.")
                return
            }
            self.destinationItem = destination
            self.destinationName = destination.name ?? self.query
            self.computeRoute()
        }
    }

    /// Re-run directions for the current `mode` (called on first load and mode switches).
    func recompute() {
        guard destinationItem != nil else { return }
        computeRoute()
    }

    private func computeRoute() {
        guard let destination = destinationItem else { return }

        requestToken += 1
        let token = requestToken
        route = nil
        etaText = nil
        distanceText = nil

        // No origin (location unavailable) → show the place only.
        guard let origin = originCoordinate else {
            region = MKCoordinateRegion(
                center: destination.placemark.coordinate,
                latitudinalMeters: 4_000, longitudinalMeters: 4_000
            )
            phase = .ready
            return
        }

        phase = .routing

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = destination
        request.transportType = mode.mkType
        let directions = MKDirections(request: request)

        let originCoord = origin
        let destCoord = destination.placemark.coordinate

        if mode.drawsRoute {
            directions.calculate { [weak self] result, _ in
                guard let self, token == self.requestToken else { return }
                if let route = result?.routes.first {
                    self.route = route
                    self.etaText = Self.etaFormatter.string(from: route.expectedTravelTime)
                    self.distanceText = Self.distanceFormatter.string(fromDistance: route.distance)
                    self.region = Self.paddedRegion(for: route.polyline.boundingMapRect)
                } else {
                    self.region = MKCoordinateRegion(
                        center: destCoord, latitudinalMeters: 3_000, longitudinalMeters: 3_000
                    )
                }
                self.phase = .ready
            }
        } else {
            // Transit: Apple provides no route geometry — get an ETA (region-dependent)
            // and show the place; "Open in Maps" launches transit directions.
            directions.calculateETA { [weak self] response, _ in
                guard let self, token == self.requestToken else { return }
                if let response {
                    self.etaText = Self.etaFormatter.string(from: response.expectedTravelTime)
                    self.distanceText = Self.distanceFormatter.string(fromDistance: response.distance)
                }
                self.region = Self.region(covering: [originCoord, destCoord])
                self.phase = .ready
            }
        }
    }

    // MARK: Open externally

    func openInAppleMaps() {
        guard let destination = destinationItem else { return }
        MKMapItem.openMaps(
            with: [MKMapItem.forCurrentLocation(), destination],
            launchOptions: [MKLaunchOptionsDirectionsModeKey: mode.launchMode]
        )
    }

    func openInGoogleMaps() {
        var urlString = "https://www.google.com/maps/dir/?api=1&travelmode=\(mode.googleMode)"
        if let coordinate = destinationItem?.placemark.coordinate {
            urlString += "&destination=\(coordinate.latitude),\(coordinate.longitude)"
        } else if let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "&destination=\(encoded)"
        }
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }

    // MARK: Helpers

    private static func paddedRegion(for rect: MKMapRect) -> MKCoordinateRegion {
        var region = MKCoordinateRegion(rect)
        region.span.latitudeDelta *= 1.35
        region.span.longitudeDelta *= 1.35
        return region
    }

    /// A region that fits all the given coordinates (used for transit, which has no
    /// route polyline to frame).
    private static func region(covering coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        var rect = MKMapRect.null
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        var region = MKCoordinateRegion(rect)
        region.span.latitudeDelta = max(region.span.latitudeDelta * 1.4, 0.02)
        region.span.longitudeDelta = max(region.span.longitudeDelta * 1.4, 0.02)
        return region
    }

    private static let etaFormatter: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute]
        f.unitsStyle = .abbreviated
        return f
    }()

    private static let distanceFormatter: MKDistanceFormatter = {
        let f = MKDistanceFormatter()
        f.unitStyle = .abbreviated
        return f
    }()
}
