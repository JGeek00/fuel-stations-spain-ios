import CoreLocation
import MapKit
import SwiftUI

@MainActor
class SearchLocalityMapViewModel: ObservableObject {
    @Published var position: MapCameraPosition
    @Published var stations: [FuelStation] = []
    @Published var outerRings: [[CLLocationCoordinate2D]] = []
    @Published var loading: Bool = false
    @Published var loadError: Bool = false
    @Published var missingCoordinates: Bool = false
    @Published var visibleLatitudeDelta: Double = Config.mapDefaultZoom
    @Published var loadedOnce: Bool = false

    let municipality: Municipality

    private var lastFetchCenter: CLLocationCoordinate2D? = nil
    private var generation = 0

    init(municipality: Municipality) {
        self.municipality = municipality
        if let latitude = municipality.latitude, let longitude = municipality.longitude {
            self.position = MapCameraPosition.region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                    span: MKCoordinateSpan(latitudeDelta: Config.mapDefaultZoom, longitudeDelta: Config.mapDefaultZoom)
                )
            )
        }
        else {
            self.position = MapCameraPosition.region(
                MKCoordinateRegion(
                    center: Config.defaultCoordinates,
                    span: MKCoordinateSpan(latitudeDelta: Config.mapDefaultZoom, longitudeDelta: Config.mapDefaultZoom)
                )
            )
            self.missingCoordinates = true
        }
    }

    func loadInitial() async {
        guard !missingCoordinates, let municipalityId = municipality.municipalityId else { return }

        generation += 1
        let currentGeneration = generation
        loading = true

        let result = await ApiClient.fetchServiceStationsByLocality(
            municipalityId: municipalityId,
            distance: Int(Config.defaultFetchDistance * 0.75)
        )

        guard currentGeneration == generation else { return }
        loading = false
        loadedOnce = true

        if result.successful == true, let data = result.data {
            stations = data.results
            outerRings = data.geometry.outerRings

            let centroid = data.municipality.centroid.coordinates
            if centroid.count >= 2 {
                lastFetchCenter = CLLocationCoordinate2D(latitude: centroid[1], longitude: centroid[0])
            }
            else if let latitude = municipality.latitude, let longitude = municipality.longitude {
                lastFetchCenter = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            }

            loadError = false
        }
        else {
            loadError = true
        }
    }

    func handleCameraChange(center: CLLocationCoordinate2D, latitudeDelta: Double) {
        visibleLatitudeDelta = latitudeDelta

        guard !missingCoordinates, let lastFetchCenter else { return }

        let distance = distanceBetweenCoordinates(
            Coordinate(latitude: center.latitude, longitude: center.longitude),
            Coordinate(latitude: lastFetchCenter.latitude, longitude: lastFetchCenter.longitude)
        )
        guard distance > Config.defaultFetchDistance else { return }

        generation += 1
        let currentGeneration = generation

        Task { [weak self] in
            guard let self else { return }
            let result = await ApiClient.fetchServiceStationsByLocation(
                lat: center.latitude,
                long: center.longitude,
                distance: Int(Config.defaultFetchDistance * 0.75)
            )
            guard currentGeneration == self.generation else { return }
            if result.successful == true, let data = result.data {
                self.stations = data.results
                self.lastFetchCenter = center
            }
        }
    }

    func zoomTo(coordinate: CLLocationCoordinate2D) {
        let span = max(visibleLatitudeDelta / 3, Config.mapDefaultZoom / 3)
        withAnimation(.default) {
            position = MapCameraPosition.region(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
                )
            )
        }
    }
}
