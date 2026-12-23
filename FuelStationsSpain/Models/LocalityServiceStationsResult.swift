import CoreLocation
import Foundation

// MARK: - LocalityServiceStationsResult
struct LocalityServiceStationsResult: Decodable {
    let municipality: LocalitySummary
    let geometry: GeoJsonGeometry
    let lastUpdated: String
    let count: Int
    let results: [FuelStation]
}

// MARK: - LocalitySummary
struct LocalitySummary: Decodable {
    let municipalityId, municipality, province, region: String?
    let latitude, longitude: Double?
    let centroid: GeoJsonPoint
}

// MARK: - GeoJsonPoint
struct GeoJsonPoint: Decodable {
    let type: String
    let coordinates: [Double]
}

// MARK: - GeoJsonGeometry
enum GeoJsonGeometry: Decodable {
    case polygon(rings: [[[Double]]])
    case multiPolygon(polygons: [[[[Double]]]])

    private enum CodingKeys: String, CodingKey {
        case type
        case coordinates
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "Polygon":
            self = .polygon(rings: try container.decode([[[Double]]].self, forKey: .coordinates))
        case "MultiPolygon":
            self = .multiPolygon(polygons: try container.decode([[[[Double]]]].self, forKey: .coordinates))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unsupported GeoJSON geometry type: \(type)")
        }
    }

    /// Outer rings converted from GeoJSON [lon, lat] to (lat, lon); holes ignored.
    var outerRings: [[CLLocationCoordinate2D]] {
        switch self {
        case .polygon(let rings):
            guard let ring = rings.first else { return [] }
            return [ring.compactMap { Self.coordinate(from: $0) }]
        case .multiPolygon(let polygons):
            return polygons.compactMap { polygon in
                guard let ring = polygon.first else { return nil }
                return ring.compactMap { Self.coordinate(from: $0) }
            }
        }
    }

    private static func coordinate(from pair: [Double]) -> CLLocationCoordinate2D? {
        guard pair.count >= 2 else { return nil }
        return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
    }
}
