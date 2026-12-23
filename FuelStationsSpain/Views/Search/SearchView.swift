import SwiftUI

struct SearchView: View {

    @EnvironmentObject private var searchViewModel: SearchViewModel

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        if horizontalSizeClass == .regular {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                SearchMunicipalitiesList(isSplitView: true)
            } content: {
                if let municipality = searchViewModel.selectedMunicipality {
                    SearchLocalityMapView(municipality: municipality)
                        .id(municipality)
                }
                else {
                    ContentUnavailableView("Select a locality", systemImage: "map", description: Text("Select a locality to see its service stations on the map."))
                }
            } detail: {
                SearchStationDetails(isSplitView: true)
            }
            .navigationSplitViewStyle(.balanced)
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
