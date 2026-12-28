//
//  MapCardView.swift
//  wheelcmd
//
//  The embedded directions snippet shown to the right of the search bar. Renders an
//  Apple MapKit route preview; clicking it (or the buttons) opens full directions.
//

import SwiftUI
import MapKit

// MARK: - MKMapView wrapper (non-interactive snippet)

struct MapRouteView: NSViewRepresentable {
    var route: MKRoute?
    var region: MKCoordinateRegion?
    var destination: MKMapItem?

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        // A static snippet — interaction is via "open directions".
        map.isZoomEnabled = false
        map.isScrollEnabled = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        // We manage location via CLLocationManager; don't let the map poke it too.
        map.showsUserLocation = false
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })

        if let route { map.addOverlay(route.polyline) }
        if let destination {
            let pin = MKPointAnnotation()
            pin.coordinate = destination.placemark.coordinate
            pin.title = destination.name
            map.addAnnotation(pin)
        }
        if let region { map.setRegion(region, animated: false) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = .controlAccentColor
                renderer.lineWidth = 5
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

// MARK: - Card

struct MapCardView: View {
    @ObservedObject var model: MapDirectionsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.5)
            modePicker
            Divider().opacity(0.5)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(VisualEffectBlur(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 30, y: 14)
        .padding(18)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "map.fill").foregroundStyle(Color.accentColor)
            Text(model.destinationName)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Spacer()
            Text("Maps")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.accentColor.opacity(0.22)))
                .foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var modePicker: some View {
        Picker("", selection: $model.mode) {
            ForEach(TransportMode.allCases) { mode in
                Label(mode.label, systemImage: mode.symbol).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .onChange(of: model.mode) { model.recompute() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .locating:
            statusView("Finding your location…")
        case .routing:
            statusView("Getting directions…")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
                Button("Open in Apple Maps") { model.openInAppleMaps() }
                    .disabled(model.destinationItem == nil)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
        case .ready:
            VStack(spacing: 0) {
                MapRouteView(route: model.route, region: model.region, destination: model.destinationItem)
                    .overlay(
                        // Transparent hit layer so a click on the snippet opens directions.
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .onTapGesture { model.openInAppleMaps() }
                    )
                    .frame(maxWidth: .infinity, minHeight: 240)

                if let hint = routeHint {
                    HStack(spacing: 7) {
                        Image(systemName: "info.circle")
                        Text(hint)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                }

                footer
            }
        }
    }

    /// Shown when no route line is drawn (transit always; drive/walk where MapKit
    /// can't route). Apple doesn't expose transit geometry to apps — hand off to Maps.
    private var routeHint: String? {
        guard model.route == nil else { return nil }
        switch model.mode {
        case .transit:
            return "Apple shows transit routes only in the Maps app. Tap “Open in Maps” for step-by-step transit."
        case .walking:
            return "No in-app walking route for this trip. Tap “Open in Maps”."
        case .driving:
            return "No in-app driving route for this trip. Tap “Open in Maps”."
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let eta = model.etaText {
                Label(eta, systemImage: "clock")
                    .font(.system(size: 13, weight: .medium))
            }
            if let distance = model.distanceText {
                Text(distance)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Google") { model.openInGoogleMaps() }
                .buttonStyle(.borderless)
                .font(.caption)
            Button("Open in Maps") { model.openInAppleMaps() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func statusView(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(24)
    }
}
