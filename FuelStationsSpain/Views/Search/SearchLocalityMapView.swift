import CoreLocation
import MapKit
import SwiftUI

struct SearchLocalityMapView: View {
    let municipality: Municipality
    /// En split, la estación se pushea en el stack del panel derecho;
    /// en compacto, en el stack único de la vista de búsqueda.
    var isSplitView: Bool = false

    @EnvironmentObject private var searchViewModel: SearchViewModel
    @StateObject private var viewModel: SearchLocalityMapViewModel

    @AppStorage(StorageKeys.mapStyle, store: UserDefaults.shared) private var mapStyle: Enums.MapStyle = Defaults.mapStyle

    init(municipality: Municipality, isSplitView: Bool = false) {
        self.municipality = municipality
        self.isSplitView = isSplitView
        _viewModel = StateObject(wrappedValue: SearchLocalityMapViewModel(municipality: municipality))
    }

    var body: some View {
        Group {
            if viewModel.missingCoordinates {
                ContentUnavailableView("Location not available", systemImage: "location.slash.fill", description: Text("This locality has no coordinates available."))
            }
            else {
                MapContent()
            }
        }
        .navigationTitle(municipality.municipality?.capitalized ?? String(localized: "Locality"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.loadedOnce {
                await viewModel.loadInitial()
            }
        }
    }

    @ViewBuilder
    private func MapContent() -> some View {
        let mpStyle: MapStyle = {
            switch mapStyle {
            case .standard: return MapStyle.standard
            case .hybrid: return MapStyle.hybrid
            case .satellite: return MapStyle.imagery
            }
        }()

        ZStack {
            Map(position: $viewModel.position, bounds: MapCameraBounds(minimumDistance: 500, maximumDistance: 50000)) {
                ForEach(Array(viewModel.outerRings.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring)
                        .foregroundStyle(Color.accentColor.opacity(0.15))
                    MapPolyline(coordinates: ring)
                        .stroke(Color.accentColor, lineWidth: 2)
                }

                ForEach(clusterStations(viewModel.stations, latitudeDelta: viewModel.visibleLatitudeDelta)) { cluster in
                    if let station = cluster.singleStation {
                        Annotation(station.signage, coordinate: cluster.coordinate) {
                            LocalStationMarker(station: station) {
                                searchViewModel.selectedStation = station
                                if isSplitView {
                                    searchViewModel.detailNavigationPath.append(station)
                                }
                                else {
                                    searchViewModel.navigationPath.append(station)
                                }
                            }
                        }
                    }
                    else {
                        Annotation("\(cluster.count) stations", coordinate: cluster.coordinate) {
                            MapClusterBubble(count: cluster.count) {
                                viewModel.zoomTo(coordinate: cluster.coordinate)
                            }
                        }
                    }
                }
            }
            .mapStyle(mpStyle)
            .mapControls {
                MapScaleView()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                viewModel.handleCameraChange(center: context.camera.centerCoordinate, latitudeDelta: context.region.span.latitudeDelta)
            }

            if viewModel.loading {
                VStack {
                    ProgressView()
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    Spacer()
                }
                .padding(.top, 12)
                .transition(.opacity)
            }

            if viewModel.loadError && viewModel.stations.isEmpty {
                ContentUnavailableView {
                    Label("Failed to load service stations", systemImage: "exclamationmark.circle.fill")
                } description: {
                    Text("An error occurred when loading the service stations. Try again later.")
                } actions: {
                    Button("Retry") {
                        Task {
                            await viewModel.loadInitial()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .background(Color.listBackground.opacity(0.9))
                .transition(.opacity)
            }
        }
    }
}

private struct LocalStationMarker: View {
    let station: FuelStation
    let onTap: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @AppStorage(StorageKeys.closedStationsShowMethod, store: UserDefaults.shared) private var closedStationsShowMethod: Enums.ClosedStationsMode = Defaults.closedStationsShowMethod
    @AppStorage(StorageKeys.showRedClockClosedStations, store: UserDefaults.shared) private var showRedClockClosedStations = Defaults.showRedClockClosedStations
    @FavoriteFuelValue private var favoriteFuel: Enums.FuelType?

    @State private var formattedSchedule: OpeningSchedule?

    var body: some View {
        let fuelPrice: Double? = {
            guard let fav = favoriteFuel else { return nil }
            return FuelStation.getObjectProperty(station: station, propertyName: "\(fav.rawValue)Price")
        }()

        Group {
            if !(formattedSchedule?.isCurrentlyOpen == false && closedStationsShowMethod == .hideCompletely) {
                if let _ = favoriteFuel, let fuelPrice {
                    PriceMarker()
                        .foregroundStyle(Color.background)
                        .frameDynamicSize(width: 60, height: 34)
                        .overlay(alignment: .center) {
                            Text(verbatim: "\(formattedNumber(value: fuelPrice, digits: 3))€")
                                .fontSize(14)
                                .fontWeight(.semibold)
                                .padding(.bottom, 30 * 0.2)
                        }
                        .overlay(PriceMarker().stroke(Color.gray, lineWidth: 0.5))
                        .overlay(alignment: .topTrailing, content: {
                            if formattedSchedule?.isCurrentlyOpen == false && showRedClockClosedStations == true {
                                RedClock()
                            }
                        })
                        .opacity(formattedSchedule?.isCurrentlyOpen == false && closedStationsShowMethod == .showDimmed ? 0.5 : 1)
                        .shadow(color: .black.opacity(0.3), radius: 5)
                        .onTapGesture(perform: onTap)
                }
                else {
                    NormalMarker()
                        .foregroundStyle(LinearGradient(gradient: Gradient(colors: [Color.markerGradientStart, Color.markerGradientEnd]), startPoint: .top, endPoint: .bottom))
                        .frameDynamicSize(width: 30, height: 30)
                        .overlay(alignment: .topTrailing, content: {
                            if formattedSchedule?.isCurrentlyOpen == false && showRedClockClosedStations == true {
                                RedClock()
                            }
                        })
                        .opacity(formattedSchedule?.isCurrentlyOpen == false && closedStationsShowMethod == .showDimmed ? 0.5 : 1)
                        .shadow(color: .black.opacity(0.3), radius: 5)
                        .onTapGesture(perform: onTap)
                }
            }
        }
        .onAppear {
            formattedSchedule = getStationSchedule(station.openingHours)
        }
    }

    @ViewBuilder
    private func RedClock() -> some View {
        Circle()
            .offset(x: 6 * fontSizeMultiplier(for: dynamicTypeSize), y: -6 * fontSizeMultiplier(for: dynamicTypeSize))
            .frameDynamicSize(width: 15, height: 15)
            .foregroundStyle(Color.background)
            .overlay(alignment: .center) {
                Image(systemName: "clock.fill")
                    .offset(x: 6 * fontSizeMultiplier(for: dynamicTypeSize), y: -6 * fontSizeMultiplier(for: dynamicTypeSize))
                    .foregroundStyle(Color.red)
                    .fontSize(14)
            }
    }
}
