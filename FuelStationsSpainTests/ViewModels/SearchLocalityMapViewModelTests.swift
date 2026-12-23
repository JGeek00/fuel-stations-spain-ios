import CoreLocation
import Foundation
import MapKit
import Testing
@testable import FuelStationsSpain

/// Tests no-UI de `SearchLocalityMapViewModel` (S9): la carga inicial pide
/// `GET /municipalities/{id}/service-stations?distance=15` a NUESTRA API,
/// centra la cámara en el centroide [lon,lat] devuelto, convierte el contorno
/// GeoJSON a coordenadas (lat,lon) y, al mover el mapa más de
/// `Config.defaultFetchDistance` (20 km) desde el último fetch, recarga con
/// el endpoint principal `GET /service-stations?coordinates=&distance=15`.
///
/// La comprobación del centro usa la propiedad `region` de `MapCameraPosition`
/// (struct del SDK iOS 27.2, la misma que usa `MapManager` para construirla).
@Suite(.serialized)
@MainActor
struct SearchLocalityMapViewModelTests {

    private static let cordobaLatitude = 37.8797
    private static let cordobaLongitude = -4.7798

    /// URL exacta del endpoint de localidad, como la construye `ApiClient`.
    private static func localityURL(municipalityId: String = "14021", distance: Int = 15) -> String {
        var components = URLComponents(string: "\(Config.apiBaseUrl)/municipalities/\(municipalityId)/service-stations")!
        components.queryItems = [URLQueryItem(name: "distance", value: String(distance))]
        return components.url!.absoluteString
    }

    /// URL exacta del endpoint principal por coordenadas, como la construye
    /// `ApiClient.fetchServiceStationsByLocation(lat:long:distance:)`.
    private static func stationsByLocationURL(latitude: Double, longitude: Double, distance: Int = 15) -> String {
        var components = URLComponents(string: "\(Config.apiBaseUrl)/service-stations")!
        components.queryItems = [
            URLQueryItem(name: "coordinates", value: "\(latitude),\(longitude)"),
            URLQueryItem(name: "distance", value: String(distance)),
        ]
        return components.url!.absoluteString
    }

    private static func stationJSON(id: String, latitude: Double, longitude: Double) -> String {
        """
        {"id":"\(id)","postalCode":"14001","address":"Avenida de Andalucía 1",\
        "openingHours":"L-D: 24h","latitude":\(latitude),"longitude":\(longitude),\
        "locality":"Córdoba","signage":"REPSOL","percBioEthanol":"","percMethylEster":"",\
        "municipalityId":14021,"provinceId":14,"regionId":1,"gasoline95E5Price":1.559}
        """
    }

    /// Cuerpo del endpoint de localidad para Córdoba: centroide Point
    /// [lon,lat], contorno Polygon (anillo exterior) y 2 estaciones.
    private static let localityBody = """
    {
      "municipality": {
        "municipalityId": "14021",
        "municipality": "Córdoba",
        "province": "Córdoba",
        "region": "Andalucía",
        "latitude": 37.8797,
        "longitude": -4.7798,
        "centroid": {"type": "Point", "coordinates": [-4.7798, 37.8797]}
      },
      "geometry": {
        "type": "Polygon",
        "coordinates": [[[-4.85, 37.82], [-4.72, 37.82], [-4.72, 37.94], [-4.85, 37.94], [-4.85, 37.82]]]
      },
      "lastUpdated": "2024-01-15T10:00:00.000+0100",
      "count": 2,
      "results": [
        \(stationJSON(id: "8533", latitude: 37.8797, longitude: -4.7798)),
        \(stationJSON(id: "8421", latitude: 37.7794, longitude: -3.5874))
      ]
    }
    """

    /// Cuerpo del endpoint principal al mover el mapa: otra estación (7777).
    private static let movedStationsBody = """
    {
      "lastUpdated": "2024-01-15T10:00:00.000+0100",
      "count": 1,
      "results": [\(stationJSON(id: "7777", latitude: 38.3797, longitude: -4.7798))]
    }
    """

    private func cordobaMunicipality(latitude: Double? = cordobaLatitude, longitude: Double? = cordobaLongitude) throws -> Municipality {
        let lat = latitude.map { "\"latitude\":\($0)" } ?? "\"latitude\":null"
        let lon = longitude.map { "\"longitude\":\($0)" } ?? "\"longitude\":null"
        let json = """
        {"municipalityId":"14021","provinceId":"14","regionId":"01","municipality":"Córdoba",\
        "province":"Córdoba","region":"Andalucía",\(lat),\(lon)}
        """
        return try JSONDecoder().decode(Municipality.self, from: Data(json.utf8))
    }

    private func withStubSession(_ body: () async throws -> Void) async throws {
        let original = HTTPClientSessionProvider.shared.session
        HTTPClientSessionProvider.shared.session = StubURLProtocol.session()
        defer { HTTPClientSessionProvider.shared.session = original }
        try await body()
    }

    /// Espera acotada a una condición en el actor principal.
    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    private func requestCount(to url: String) -> Int {
        StubURLProtocol.Registry.requests.filter { $0.url?.absoluteString == url }.count
    }

    /// Requests al endpoint principal por coordenadas (`/service-stations?coordinates=`).
    private func stationsByLocationRequestCount() -> Int {
        StubURLProtocol.Registry.requests.filter { request in
            guard let url = request.url,
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { return false }
            return components.path == "/service-stations"
                && (components.queryItems?.contains { $0.name == "coordinates" } ?? false)
        }.count
    }

    /// VM de Córdoba con la carga inicial ya completada contra el stub.
    private func makeLoadedVM() async throws -> SearchLocalityMapViewModel {
        StubURLProtocol.Registry.set(
            url: Self.localityURL(),
            stub: StubURLProtocol.Stub(statusCode: 200, body: Data(Self.localityBody.utf8))
        )
        let vm = SearchLocalityMapViewModel(municipality: try cordobaMunicipality())
        await vm.loadInitial()
        _ = await waitUntil { vm.stations.count == 2 }
        return vm
    }

    // MARK: loadInitial

    @Test func loadInitialSuccessCentersOnCentroidPaintsContourAndLoadsStations() async throws {
        try await withStubSession {
            StubURLProtocol.Registry.set(
                url: Self.localityURL(),
                stub: StubURLProtocol.Stub(statusCode: 200, body: Data(Self.localityBody.utf8))
            )
            let vm = SearchLocalityMapViewModel(municipality: try cordobaMunicipality())
            let requestsBefore = requestCount(to: Self.localityURL())

            await vm.loadInitial()

            let loaded = await waitUntil { vm.stations.map(\.id) == ["8533", "8421"] }
            #expect(loaded)
            #expect(vm.missingCoordinates == false)
            #expect(vm.loadError == false)
            #expect(vm.loading == false)
            #expect(requestCount(to: Self.localityURL()) == requestsBefore + 1)

            // Cámara centrada en el centroide de la localidad.
            guard let region = vm.position.region else {
                Issue.record("position no es .region")
                return
            }
            #expect(region.center.latitude == Self.cordobaLatitude)
            #expect(region.center.longitude == Self.cordobaLongitude)

            // Contorno: 1 anillo exterior; la conversión GeoJSON [lon,lat] ->
            // (lat,long) se prueba con el primer vértice exacto.
            #expect(vm.outerRings.count == 1)
            #expect(vm.outerRings.first?.count == 5)
            #expect(vm.outerRings.first?.first?.latitude == 37.82)
            #expect(vm.outerRings.first?.first?.longitude == -4.85)
        }
    }

    @Test func loadInitialWithNilCoordinatesSetsMissingCoordinatesAndSendsNoRequest() async throws {
        try await withStubSession {
            StubURLProtocol.Registry.set(
                url: Self.localityURL(),
                stub: StubURLProtocol.Stub(statusCode: 200, body: Data(Self.localityBody.utf8))
            )
            let vm = SearchLocalityMapViewModel(
                municipality: try cordobaMunicipality(latitude: nil, longitude: nil)
            )
            let requestsBefore = requestCount(to: Self.localityURL())

            await vm.loadInitial()

            #expect(vm.missingCoordinates == true)
            #expect(vm.stations.isEmpty)
            #expect(vm.outerRings.isEmpty)
            #expect(requestCount(to: Self.localityURL()) == requestsBefore)
        }
    }

    @Test func loadInitialFailureSetsLoadErrorAndKeepsStationsEmpty() async throws {
        try await withStubSession {
            StubURLProtocol.Registry.set(
                url: Self.localityURL(),
                stub: StubURLProtocol.Stub(statusCode: 503, body: Data(#"{"error":{"message":"unavailable","code":"UPSTREAM_UNAVAILABLE"}}"#.utf8))
            )
            let vm = SearchLocalityMapViewModel(municipality: try cordobaMunicipality())

            await vm.loadInitial()

            let failed = await waitUntil { vm.loadError == true }
            #expect(failed)
            #expect(vm.stations.isEmpty)
            #expect(vm.missingCoordinates == false)
            #expect(vm.loading == false)
        }
    }

    // MARK: handleCameraChange

    @Test func handleCameraChangeSmallMoveSendsNoRequest() async throws {
        try await withStubSession {
            let vm = try await makeLoadedVM()
            #expect(vm.stations.map(\.id) == ["8533", "8421"])

            let movedBefore = stationsByLocationRequestCount()
            let localityBefore = requestCount(to: Self.localityURL())

            // ~1,1 km desde el centroide: por debajo del umbral de 20 km.
            vm.handleCameraChange(
                center: CLLocationCoordinate2D(latitude: Self.cordobaLatitude + 0.01, longitude: Self.cordobaLongitude),
                latitudeDelta: 0.05
            )

            #expect(vm.visibleLatitudeDelta == 0.05)

            // Margen para que una request indebida (si la hubiera) se registre.
            try? await Task.sleep(nanoseconds: 450_000_000)
            #expect(stationsByLocationRequestCount() == movedBefore)
            #expect(requestCount(to: Self.localityURL()) == localityBefore)
            #expect(vm.stations.map(\.id) == ["8533", "8421"])
        }
    }

    @Test func handleCameraChangeLargeMoveReloadsStationsAroundNewCenter() async throws {
        try await withStubSession {
            let vm = try await makeLoadedVM()

            // +0,5° de latitud ≈ 55 km > 20 km desde el último fetch.
            let newCenter = CLLocationCoordinate2D(
                latitude: Self.cordobaLatitude + 0.5,
                longitude: Self.cordobaLongitude
            )
            let url = Self.stationsByLocationURL(latitude: newCenter.latitude, longitude: newCenter.longitude)
            StubURLProtocol.Registry.set(
                url: url,
                stub: StubURLProtocol.Stub(statusCode: 200, body: Data(Self.movedStationsBody.utf8))
            )
            let movedBefore = requestCount(to: url)

            vm.handleCameraChange(center: newCenter, latitudeDelta: 0.05)

            let reloaded = await waitUntil { vm.stations.map(\.id) == ["7777"] }
            #expect(reloaded)
            #expect(requestCount(to: url) == movedBefore + 1)
        }
    }
}
