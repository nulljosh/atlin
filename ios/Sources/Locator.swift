import CoreLocation

// One-shot "where am I": asks for When In Use, takes a single coarse fix and names it.
@MainActor
final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    // True when the person has said no (or it is restricted), so the UI can say so plainly.
    var denied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    // The raw fix, or nil when location is off or no fix came.
    func fix() async -> CLLocation? {
        guard waiting == nil else { return nil }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return await withCheckedContinuation { c in
            waiting = c
            proceed()
        }
    }

    func current() async -> Place? {
        guard let loc = await fix(), let mark = try? await CLGeocoder().reverseGeocodeLocation(loc).first else { return nil }
        // Start on the neighbourhood (Brookswood), and ask the feeds for the town it is in (Langley).
        let name = mark.subLocality ?? mark.locality ?? mark.name ?? "Current location"
        let detail = [mark.subLocality == nil ? nil : mark.locality, mark.administrativeArea, mark.country].compactMap { $0 }.joined(separator: ", ")
        let c = loc.coordinate, half = 0.025  // about 5 km from top to bottom
        return Place(name: name, detail: detail, lat: c.latitude, lng: c.longitude, countryCode: mark.isoCountryCode ?? "US", area: mark.locality,
                     bounds: Bounds(s: c.latitude - half, n: c.latitude + half, w: c.longitude - half, e: c.longitude + half))
    }

    private func proceed() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: finish(nil)
        }
    }

    private func finish(_ loc: CLLocation?) {
        waiting?.resume(returning: loc)
        waiting = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.waiting != nil, self.manager.authorizationStatus != .notDetermined { self.proceed() } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let first = locations.first
        Task { @MainActor in self.finish(first) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
