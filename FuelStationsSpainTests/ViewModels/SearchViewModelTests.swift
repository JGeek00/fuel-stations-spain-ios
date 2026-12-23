import Foundation
import Testing
@testable import FuelStationsSpain

/// Tests no-UI de `SearchViewModel`: sin término de búsqueda no hay carga
/// inicial ni resultados (estado vacío), y al escribir se dispara una
/// búsqueda remota con debounce contra NUESTRA API
/// (`GET {apiBaseUrl}/municipalities?search=&limit=20`, wrapper
/// `{municipalities:[...]}`; la insensibilidad a diacríticos es del servidor;
/// aquí se fija el passthrough de la query y que los resultados se aplican).
///
/// Elección fijada para el test: una búsqueda remota FALLIDA deja
/// `filteredMunicipalitiesData == []` (vacío no-nil) además de
/// `municipalitiesSearchError == true`, para distinguirla del estado vacío
/// (`nil`) y poder pintar el error de búsqueda. Texto vacío o solo espacios
/// limpia resultados, error y selección sin nueva request.
@Suite(.serialized)
@MainActor
struct SearchViewModelTests {

    private static var municipalitiesURL: String {
        "\(Config.apiBaseUrl)/municipalities"
    }

    /// URL exacta de búsqueda remota, construida como en `ApiClient`:
    /// queryItems `search` y `limit=20` en ese orden.
    private static func searchURL(_ search: String) -> String {
        var components = URLComponents(string: municipalitiesURL)!
        components.queryItems = [
            URLQueryItem(name: "search", value: search),
            URLQueryItem(name: "limit", value: "20"),
        ]
        return components.url!.absoluteString
    }

    private static func municipalitiesBody(_ municipalitiesJSON: String) -> Data {
        Data("{\"municipalities\":[\(municipalitiesJSON)]}".utf8)
    }

    private static let zamoraJSON = """
    {"municipalityId":"49022","provinceId":"49","regionId":"07","municipality":"Zamora",\
    "province":"Zamora","region":"Castilla y León","latitude":41.5086,"longitude":-5.7463}
    """

    private static let jaenJSON = """
    {"municipalityId":"23050","provinceId":"23","regionId":"01","municipality":"Jaén",\
    "province":"Jaén","region":"Andalucía","latitude":37.7794,"longitude":-3.5874}
    """

    private func withStubSession(_ body: () async throws -> Void) async throws {
        let original = HTTPClientSessionProvider.shared.session
        HTTPClientSessionProvider.shared.session = StubURLProtocol.session()
        defer { HTTPClientSessionProvider.shared.session = original }
        try await body()
    }

    private func makeVM() -> SearchViewModel {
        SearchViewModel()
    }

    /// Espera acotada a una condición en el actor principal.
    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    /// Requests a `/municipalities` (con o sin query) recibidas.
    private func municipalityRequests() -> [URLRequest] {
        StubURLProtocol.Registry.requests.filter { request in
            guard let url = request.url,
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { return false }
            return components.path == "/municipalities"
        }
    }

    /// Requests de búsqueda remota (`/municipalities?search=...`) recibidas.
    private func remoteSearchRequests() -> [URLRequest] {
        municipalityRequests().filter { request in
            guard let url = request.url,
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { return false }
            return components.queryItems?.contains { $0.name == "search" } ?? false
        }
    }

    private func lastRemoteSearchText() -> String? {
        guard let url = remoteSearchRequests().last?.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        return components.queryItems?.first { $0.name == "search" }?.value
    }

    // MARK: estado inicial y búsqueda remota de municipios

    @Test func initStartsEmptyWithoutFetchingMunicipalities() async throws {
        try await withStubSession {
            let requestsBefore = municipalityRequests().count

            let vm = makeVM()

            #expect(vm.hasSearchTerm == false)
            #expect(vm.municipalitiesSearchText.isEmpty)
            #expect(vm.filteredMunicipalitiesData == nil)
            #expect(vm.municipalitiesSearchError == false)

            try? await Task.sleep(nanoseconds: 350_000_000)
            #expect(municipalityRequests().count == requestsBefore)
            #expect(vm.filteredMunicipalitiesData == nil)
        }
    }

    @Test func searchMunicipalitiesAppliesRemoteResultsWithTrimmedQuery() async throws {
        try await withStubSession {
            let vm = makeVM()

            let url = Self.searchURL("zam")
            StubURLProtocol.Registry.set(
                url: url,
                stub: StubURLProtocol.Stub(statusCode: 200, body: Self.municipalitiesBody(Self.zamoraJSON))
            )

            // Espacios alrededor: la query viaja recortada ("zam").
            vm.municipalitiesSearchText = " zam "
            await vm.searchMunicipalities()

            let applied = await waitUntil { vm.filteredMunicipalitiesData?.map(\.municipality) == ["Zamora"] }
            #expect(applied)
            #expect(vm.municipalitiesSearchError == false)
            #expect(StubURLProtocol.Registry.requests.filter { $0.url?.absoluteString == url }.count == 1)
        }
    }

    @Test func searchMunicipalitiesFailureSetsSearchErrorAndEmptyFiltered() async throws {
        try await withStubSession {
            let vm = makeVM()

            let url = Self.searchURL("zm-fail")
            StubURLProtocol.Registry.set(
                url: url,
                stub: StubURLProtocol.Stub(statusCode: 500, body: Data(#"{"error":{"message":"boom","code":"INTERNAL"}}"#.utf8))
            )

            vm.municipalitiesSearchText = "zm-fail"
            await vm.searchMunicipalities()

            let failed = await waitUntil { vm.municipalitiesSearchError == true }
            #expect(failed)
            // Elección fijada: filtrado vacío no-nil, distinto del estado vacío.
            #expect(vm.filteredMunicipalitiesData != nil)
            #expect(vm.filteredMunicipalitiesData?.isEmpty == true)

            // Una búsqueda posterior con éxito limpia el error de búsqueda.
            StubURLProtocol.Registry.set(
                url: url,
                stub: StubURLProtocol.Stub(statusCode: 200, body: Self.municipalitiesBody(Self.zamoraJSON))
            )
            await vm.searchMunicipalities()

            let recovered = await waitUntil { vm.municipalitiesSearchError == false }
            #expect(recovered)
            #expect(vm.filteredMunicipalitiesData?.map(\.municipality) == ["Zamora"])
        }
    }

    @Test func emptySearchClearsFilteredWithoutNewRequest() async throws {
        try await withStubSession {
            let vm = makeVM()

            let url = Self.searchURL("zam")
            StubURLProtocol.Registry.set(
                url: url,
                stub: StubURLProtocol.Stub(statusCode: 200, body: Self.municipalitiesBody(Self.zamoraJSON))
            )
            vm.municipalitiesSearchText = "zam"
            await vm.searchMunicipalities()
            _ = await waitUntil { vm.filteredMunicipalitiesData != nil }
            #expect(vm.filteredMunicipalitiesData?.map(\.municipality) == ["Zamora"])

            let searchesBefore = remoteSearchRequests().count

            // Solo espacios: se recorta a vacío -> limpia sin nueva request.
            vm.municipalitiesSearchText = "   "
            await vm.searchMunicipalities()
            #expect(vm.hasSearchTerm == false)
            #expect(vm.filteredMunicipalitiesData == nil)
            #expect(vm.municipalitiesSearchError == false)
            #expect(remoteSearchRequests().count == searchesBefore)
        }
    }

    @Test func municipalitiesSearchTextChangedDebouncesRapidCallsToLatestText() async throws {
        try await withStubSession {
            let vm = makeVM()

            for text in ["j", "ja", "jaen"] {
                StubURLProtocol.Registry.set(
                    url: Self.searchURL(text),
                    stub: StubURLProtocol.Stub(statusCode: 200, body: Self.municipalitiesBody(Self.jaenJSON))
                )
            }

            let searchesBefore = remoteSearchRequests().count

            vm.municipalitiesSearchText = "j"
            vm.municipalitiesSearchTextChanged()
            vm.municipalitiesSearchText = "ja"
            vm.municipalitiesSearchTextChanged()
            vm.municipalitiesSearchText = "jaen"
            vm.municipalitiesSearchTextChanged()

            // Debounce ~300ms: debe llegar exactamente UNA request, la del último texto.
            let fired = await waitUntil(timeout: 3) { remoteSearchRequests().count == searchesBefore + 1 }
            #expect(fired)
            try? await Task.sleep(nanoseconds: 500_000_000)
            #expect(remoteSearchRequests().count == searchesBefore + 1)
            #expect(lastRemoteSearchText() == "jaen")

            let applied = await waitUntil { vm.filteredMunicipalitiesData?.map(\.municipality) == ["Jaén"] }
            #expect(applied)
            #expect(vm.municipalitiesSearchError == false)
        }
    }

    @Test func municipalitiesSearchTextChangedWithEmptyTextClearsWithoutRequest() async throws {
        try await withStubSession {
            let vm = makeVM()

            let url = Self.searchURL("zam")
            StubURLProtocol.Registry.set(
                url: url,
                stub: StubURLProtocol.Stub(statusCode: 200, body: Self.municipalitiesBody(Self.zamoraJSON))
            )
            vm.municipalitiesSearchText = "zam"
            await vm.searchMunicipalities()
            _ = await waitUntil { vm.filteredMunicipalitiesData != nil }

            let selected = try #require(
                try JSONDecoder().decode(MunicipalitiesResult.self, from: Self.municipalitiesBody(Self.zamoraJSON)).municipalities.first
            )
            vm.selectedMunicipality = selected

            let searchesBefore = remoteSearchRequests().count

            vm.municipalitiesSearchText = ""
            vm.municipalitiesSearchTextChanged()
            #expect(vm.hasSearchTerm == false)
            #expect(vm.filteredMunicipalitiesData == nil)
            #expect(vm.municipalitiesSearchError == false)
            #expect(vm.selectedMunicipality == nil)

            // Sin request programada: ni siquiera tras superar la ventana de debounce.
            try? await Task.sleep(nanoseconds: 450_000_000)
            #expect(remoteSearchRequests().count == searchesBefore)
        }
    }
}
