import SwiftUI

struct SearchMunicipalitiesList: View {
    var isSplitView: Bool
    
    init(isSplitView: Bool) {
        self.isSplitView = isSplitView
    }
    
    @EnvironmentObject private var searchViewModel: SearchViewModel
    
    var body: some View {
        Group {
            if !searchViewModel.hasSearchTerm {
                ContentUnavailableView("Search a locality", systemImage: "magnifyingglass", description: Text("Type the name of a locality to see its service stations."))
                    .transition(.opacity)
            }
            else if searchViewModel.municipalitiesSearchError {
                ContentUnavailableView {
                    Label("Cannot load municipalities", systemImage: "exclamationmark.circle.fill")
                } description: {
                    Text("An error occurred when searching municipalities. Try again later.")
                } actions: {
                    Button("Retry") {
                        Task {
                            await searchViewModel.searchMunicipalities()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .transition(.opacity)
            }
            else if let filtered = searchViewModel.filteredMunicipalitiesData {
                if filtered.isEmpty {
                    ContentUnavailableView("No results", systemImage: "magnifyingglass", description: Text("Change the inputted search term."))
                        .transition(.opacity)
                }
                else if isSplitView {
                    List(filtered, id: \.self, selection: $searchViewModel.selectedMunicipality) { item in
                        MunicipalitySearchRow(municipality: item)
                    }
                    .transition(.opacity)
                }
                else {
                    List(filtered, id: \.self) { item in
                        Button {
                            searchViewModel.selectedMunicipality = item
                            searchViewModel.navigationPath.append(item)
                        } label: {
                            MunicipalitySearchRow(municipality: item)
                        }
                        .foregroundStyle(Color.foreground)
                    }
                    .transition(.opacity)
                }
            }
            else {
                ProgressView()
                    .transition(.opacity)
            }
        }
        .searchable(text: $searchViewModel.municipalitiesSearchText, isPresented: $searchViewModel.municipalitiesSearchPresented, prompt: "Search municipality")
        .onSubmit(of: .search) {
            Task {
                await searchViewModel.searchMunicipalities()
            }
        }
        .onChange(of: searchViewModel.municipalitiesSearchText) {
            searchViewModel.municipalitiesSearchTextChanged()
        }
        .onChange(of: searchViewModel.municipalitiesSearchPresented, { oldValue, newValue in
            if oldValue == true && newValue == false {
                searchViewModel.clearMunicipalitiesSearch()
            }
        })
        .navigationTitle("Search")
    }
}

private struct MunicipalitySearchRow: View {
    let municipality: Municipality

    var body: some View {
        let subtitle = municipality.searchListSubtitle

        VStack(alignment: .leading, spacing: 2) {
            Text(municipality.municipality ?? "")
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
