import Foundation

// MARK: - Municipality
struct Municipality: Codable, Hashable {
    let municipalityId, provinceId, regionId, municipality, province, region: String?
    let latitude, longitude: Double?
}

// MARK: - MunicipalitiesResult
struct MunicipalitiesResult: Codable {
    let municipalities: [Municipality]
}

extension Municipality {
    var searchListSubtitle: String {
        var parts: [String] = []

        if let province = province?.trimmingCharacters(in: .whitespacesAndNewlines), !province.isEmpty {
            var formatted = province.capitalized
            for connector in ["De", "Del", "La", "Las", "Los", "El", "Y", "E"] {
                formatted = formatted.replacingOccurrences(of: " \(connector) ", with: " \(connector.lowercased()) ")
            }
            parts.append(formatted)
        }

        if let region = region?.trimmingCharacters(in: .whitespacesAndNewlines), !region.isEmpty {
            if !parts.contains(where: { $0.caseInsensitiveCompare(region) == .orderedSame }) {
                parts.append(region)
            }
        }

        return parts.joined(separator: " · ")
    }
}
