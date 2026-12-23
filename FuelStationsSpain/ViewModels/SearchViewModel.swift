import SwiftUI

@MainActor
class SearchViewModel: ObservableObject {
    /// Stack de la vista compacta (lista → mapa → estación).
    @Published var navigationPath = NavigationPath()
    /// Stack del panel derecho en split (mapa → estación pusheada).
    @Published var detailNavigationPath = NavigationPath()

    @Published var filteredMunicipalitiesData: [Municipality]? = nil
    @Published var municipalitiesSearchError: Bool = false

    @Published var municipalitiesSearchText = ""
    @Published var municipalitiesSearchPresented = false

    @Published var selectedMunicipality: Municipality? = nil
    @Published var selectedStation: FuelStation? = nil

    var hasSearchTerm: Bool {
        !municipalitiesSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var municipalitiesSearchGeneration = 0
    private var municipalitiesSearchTask: Task<Void, Never>? = nil

    func searchMunicipalities() async {
        let trimmed = municipalitiesSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            filteredMunicipalitiesData = nil
            municipalitiesSearchError = false
            selectedMunicipality = nil
            return
        }

        municipalitiesSearchGeneration += 1
        let generation = municipalitiesSearchGeneration

        let result = await ApiClient.fetchMunicipalities(search: trimmed, limit: 20)
        guard generation == municipalitiesSearchGeneration else { return }

        if result.successful == true, let data = result.data {
            withAnimation(.default) {
                self.filteredMunicipalitiesData = data.municipalities
                self.municipalitiesSearchError = false
            }
        }
        else {
            withAnimation(.default) {
                self.filteredMunicipalitiesData = []
                self.municipalitiesSearchError = true
            }
        }
    }

    func municipalitiesSearchTextChanged() {
        municipalitiesSearchGeneration += 1
        municipalitiesSearchTask?.cancel()

        let trimmed = municipalitiesSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            filteredMunicipalitiesData = nil
            municipalitiesSearchError = false
            selectedMunicipality = nil
            return
        }

        let generation = municipalitiesSearchGeneration
        municipalitiesSearchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, generation == self.municipalitiesSearchGeneration, !Task.isCancelled else { return }
            await self.searchMunicipalities()
        }
    }

    func clearMunicipalitiesSearch() {
        municipalitiesSearchGeneration += 1
        municipalitiesSearchTask?.cancel()
        municipalitiesSearchTask = nil
        filteredMunicipalitiesData = nil
        municipalitiesSearchError = false
        selectedMunicipality = nil
    }
}
