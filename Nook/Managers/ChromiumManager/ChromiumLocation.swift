// Licensed under GPL-3.0. See LICENSE.
//
// Where the Mac is, for a Chromium page the person allowed. macOS is asked for Vega, and the helper gets only the answer.

import CoreLocation

@MainActor
final class ChromiumLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    enum Answer { case place(CLLocation), blocked, unknown }
    static let shared = ChromiumLocation()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<Answer, Never>] = []

    func ask() async -> Answer {
        manager.delegate = self
        return await withCheckedContinuation { done in
            waiting.append(done)
            if waiting.count == 1 { proceed() }
        }
    }

    private func proceed() {
        guard !waiting.isEmpty else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: answer(.blocked)
        default: manager.requestLocation()
        }
    }
    private func answer(_ answer: Answer) {
        waiting.forEach { $0.resume(returning: answer) }
        waiting = []
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if manager.authorizationStatus != .notDetermined { proceed() } }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { answer(locations.last.map(Answer.place) ?? .unknown) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { answer((error as? CLError)?.code == .denied ? .blocked : .unknown) }
}
