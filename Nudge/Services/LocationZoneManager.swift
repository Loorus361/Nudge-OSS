import Foundation
import CoreLocation
import NudgeCore

@MainActor
@Observable
final class LocationZoneManager: NSObject {
    private let manager = CLLocationManager()
    private var monitoredZones: [LocationZone] = []

    var authorizationStatus: CLAuthorizationStatus
    var lastLocation: CLLocation?
    var locationError: String?
    var activeZoneIDs: Set<UUID> = []
    var onZonesChanged: ((Set<UUID>) -> Void)?

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isAlwaysAuthorized: Bool {
        authorizationStatus == .authorizedAlways
    }

    var isAtLeastWhenInUse: Bool {
        authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
    }

    func requestWhenInUseThenAlways() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
        default:
            break
        }
    }

    func requestOneTimeLocation() {
        locationError = nil
        if authorizationStatus == .denied || authorizationStatus == .restricted {
            locationError = "Standort nicht verfügbar. Tippe auf die Karte oder prüfe die Freigabe."
            return
        }
        guard isAtLeastWhenInUse else {
            requestWhenInUseThenAlways()
            return
        }
        manager.requestLocation()
    }

    func syncMonitoredZones(_ zones: [LocationZone]) {
        monitoredZones = zones
        let desiredIDs = Set(zones.map { $0.id.uuidString })

        // Stop stale regions
        for region in manager.monitoredRegions {
            if !desiredIDs.contains(region.identifier) {
                manager.stopMonitoring(for: region)
            }
        }

        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self),
              isAtLeastWhenInUse else {
            return
        }

        // Apple allows up to 20 monitored regions per app
        for zone in zones.prefix(20) {
            let center = CLLocationCoordinate2D(latitude: zone.latitude, longitude: zone.longitude)
            let radius = min(max(zone.radiusMeters, 100), manager.maximumRegionMonitoringDistance)
            let region = CLCircularRegion(center: center, radius: radius, identifier: zone.id.uuidString)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
            manager.requestState(for: region)
        }

        if let lastLocation {
            recomputeActiveZonesFromLocation(lastLocation)
        } else {
            manager.requestLocation()
        }
    }

    private func recomputeActiveZonesFromLocation(_ location: CLLocation) {
        var matched = Set<UUID>()
        for zone in monitoredZones {
            let zoneLocation = CLLocation(latitude: zone.latitude, longitude: zone.longitude)
            if location.distance(from: zoneLocation) <= zone.radiusMeters {
                matched.insert(zone.id)
            }
        }
        applyActiveZoneUpdate(matched, logChange: true)
    }

    private func applyActiveZoneUpdate(_ newSet: Set<UUID>, logChange: Bool) {
        let oldSet = NudgeStore.shared.loadRuntimeState().activeZoneIDs
        activeZoneIDs = newSet

        guard oldSet != newSet else {
            onZonesChanged?(newSet)
            return
        }

        let entered = newSet.subtracting(oldSet)
        let exited = oldSet.subtracting(newSet)
        let config = NudgeStore.shared.loadConfiguration()

        NudgeStore.shared.mutateRuntimeState { state in
            state.activeZoneIDs = newSet
            if logChange {
                for id in entered {
                    if let name = config.zones.first(where: { $0.id == id })?.name {
                        state.appendEvent("Ort betreten: \(name)")
                    }
                }
                for id in exited {
                    if let name = config.zones.first(where: { $0.id == id })?.name {
                        state.appendEvent("Ort verlassen: \(name)")
                    }
                }
            }
        }

        NudgeEngine.syncSchedulesAndShields()
        onZonesChanged?(newSet)
    }
}

extension LocationZoneManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .denied || status == .restricted {
                self.locationError = "Standort nicht verfügbar. Tippe auf die Karte oder prüfe die Freigabe."
            }
            if status == .authorizedWhenInUse {
                self.manager.requestAlwaysAuthorization()
            }
            if status == .authorizedAlways || status == .authorizedWhenInUse {
                self.syncMonitoredZones(self.monitoredZones)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.locationError = nil
            self.lastLocation = latest
            self.recomputeActiveZonesFromLocation(latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.locationError = "Standort nicht gefunden. Tippe auf die Karte." }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard let id = UUID(uuidString: region.identifier) else { return }
        Task { @MainActor in
            var current = NudgeStore.shared.loadRuntimeState().activeZoneIDs
            current.insert(id)
            self.applyActiveZoneUpdate(current, logChange: true)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard let id = UUID(uuidString: region.identifier) else { return }
        Task { @MainActor in
            var current = NudgeStore.shared.loadRuntimeState().activeZoneIDs
            current.remove(id)
            self.applyActiveZoneUpdate(current, logChange: true)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        guard let id = UUID(uuidString: region.identifier) else { return }
        Task { @MainActor in
            var current = NudgeStore.shared.loadRuntimeState().activeZoneIDs
            switch state {
            case .inside:
                current.insert(id)
            case .outside:
                current.remove(id)
            case .unknown:
                return
            }
            self.applyActiveZoneUpdate(current, logChange: false)
        }
    }
}
