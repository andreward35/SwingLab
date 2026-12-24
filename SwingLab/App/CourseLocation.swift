import Foundation
import CoreLocation
import Observation

/// Where the phone is, for course mode. Read only while the course screen is open, used only
/// on this phone to work out yardages, and never sent or saved. The Diagnostics text gets
/// events and how good the fix is, never the position.
@Observable
final class CourseLocation: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    static let shared = CourseLocation()

    enum State: Equatable {
        case idle
        case asking
        case refused
        case running
    }

    // Only changed on the main thread.
    private(set) var position: GeoPoint?
    private(set) var accuracyYards: Double?
    private(set) var state: State = .idle

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var notedFirst = false
    @ObservationIgnored private var notedFailure = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 2
        manager.activityType = .fitness
    }

    /// Call when the course screen appears.
    func start() {
        wanted = true
        apply(manager.authorizationStatus)
    }

    /// Call when the course screen goes away.
    func stop() {
        wanted = false
        manager.stopUpdatingLocation()
        position = nil
        accuracyYards = nil
        if state == .running { state = .idle }
    }

    private func apply(_ status: CLAuthorizationStatus) {
        guard wanted else { return }
        switch status {
        case .notDetermined:
            state = .asking
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            if state != .running {
                state = .running
                startedAt = Date()
                notedFirst = false
                notedFailure = false
                manager.startUpdatingLocation()
                Diagnostics.note("Course mode: location allowed, looking for a position")
            }
        default:
            if state != .refused { Diagnostics.note("Course mode: location is not allowed for the app") }
            state = .refused
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        DispatchQueue.main.async { self.apply(status) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0 else { return }
        let point = GeoPoint(latitude: latest.coordinate.latitude, longitude: latest.coordinate.longitude)
        let accuracy = latest.horizontalAccuracy / 0.9144
        DispatchQueue.main.async {
            guard self.wanted else { return }
            self.position = point
            self.accuracyYards = accuracy
            if !self.notedFirst {
                self.notedFirst = true
                let waited = Date().timeIntervalSince(self.startedAt ?? Date())
                Diagnostics.note(String(format: "Course mode: first position after %.0f s, good to %.0f yards", waited, accuracy))
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as NSError).code
        DispatchQueue.main.async {
            // The phone repeats this while it keeps trying: said once each time the screen opens.
            guard !self.notedFailure else { return }
            self.notedFailure = true
            Diagnostics.note("Course mode: the phone could not find a position (code \(code))")
        }
    }
}
