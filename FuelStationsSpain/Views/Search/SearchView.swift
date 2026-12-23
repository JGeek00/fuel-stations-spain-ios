import SwiftUI

struct SearchView: View {

    @EnvironmentObject private var searchViewModel: SearchViewModel

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        if horizontalSizeClass == .regular {
            // Dos columnas: izquierda = búsqueda, derecha = mapa. La estación
            // seleccionada se pushea en el NavigationStack del panel derecho.
            NavigationSplitView(columnVisibility: $columnVisibility) {
                SearchMunicipalitiesList(isSplitView: true)
                    .navigationSplitViewColumnWidth(min: 320, ideal: 400, max: 480)
            } detail: {
                NavigationStack(path: $searchViewModel.detailNavigationPath) {
                    Group {
                        if let municipality = searchViewModel.selectedMunicipality {
                            SearchLocalityMapView(municipality: municipality, isSplitView: true)
                                .id(municipality)
                        }
                        else {
                            ContentUnavailableView("Select a locality", systemImage: "map", description: Text("Select a locality to see its service stations on the map."))
                        }
                    }
                    .navigationDestination(for: FuelStation.self) { _ in
                        SearchStationDetails(isSplitView: true)
                    }
                    .navigationDestination(for: NavigateHowToReachStation.self) { value in
                        HowToReachStation(station: value.station)
                    }
                }
            }
            .navigationSplitViewStyle(.balanced)
            .onChange(of: searchViewModel.selectedMunicipality) { _, _ in
                // Al cambiar de localidad, el panel derecho vuelve a su mapa.
                searchViewModel.detailNavigationPath = NavigationPath()
                searchViewModel.selectedStation = nil
            }
        }
        else {
            NavigationStack(path: $searchViewModel.navigationPath) {
                SearchMunicipalitiesList(isSplitView: false)
                    .navigationDestination(for: Municipality.self) { item in
                        SearchLocalityMapView(municipality: item)
                    }
                    .navigationDestination(for: FuelStation.self) { _ in
                        SearchStationDetails(isSplitView: false)
                    }
                    .navigationDestination(for: NavigateHowToReachStation.self) { value in
                        HowToReachStation(station: value.station)
                    }
            }
        }
    }
}
