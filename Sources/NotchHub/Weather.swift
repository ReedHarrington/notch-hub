import CoreLocation
import NotchCore

/// Weather for where the Mac is. Only the rounded position is sent, to Open-Meteo, and nothing is stored.
@MainActor
@Observable
final class Weather: NSObject, @preconcurrency CLLocationManagerDelegate {
    var access = Agenda.Access.notAsked
    var report: WeatherReport?
    var hasFailed = false
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var readAt = Date.distantPast
    @ObservationIgnored private var isReading = false

    /// Called each time the panel opens, but asks for news only every 20 minutes.
    func refresh() {
        if manager == nil {
            manager = CLLocationManager()
            manager?.desiredAccuracy = kCLLocationAccuracyReduced
            manager?.delegate = self
        }
        readAccess()
        guard access == .allowed, !isReading, Date.now.timeIntervalSince(readAt) > 20 * 60 else { return }
        isReading = true
        manager?.requestLocation()
    }

    func ask() {
        refresh()
        manager?.requestWhenInUseAuthorization()
    }

    private func readAccess() {
        switch manager?.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: access = .allowed
        case .denied, .restricted: access = .denied
        default: access = .notAsked
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { refresh() }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        NSLog("Location: \(error)")
        finish(nil)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return finish(nil) }
        let address = WeatherReport.address(latitude: place.latitude, longitude: place.longitude, inFahrenheit: Locale.current.measurementSystem == .us)
        Task {
            do { finish(WeatherReport(json: try await URLSession(configuration: .ephemeral).data(from: address).0)) }
            catch { NSLog("Weather: \(error.localizedDescription)"); finish(nil) }
        }
    }

    private func finish(_ new: WeatherReport?) {
        isReading = false
        hasFailed = new == nil
        if let new { report = new; readAt = .now }
        // Weather from hours ago would mislead.
        else if Date.now.timeIntervalSince(readAt) > 3 * 3600 { report = nil }
    }
}
