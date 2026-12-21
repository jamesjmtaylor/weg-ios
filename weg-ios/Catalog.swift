import Foundation

enum EquipmentDomain: String, CaseIterable, Identifiable, Sendable {
    case land
    case air
    case sea

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    static var studyDomains: [EquipmentDomain] { allCases }
}

struct CatalogEntry: Hashable, Identifiable, Sendable {
    let identifier: String
    let name: String
    let domain: EquipmentDomain
    let imagePath: String?

    var id: String { identifier }

    func matches(_ query: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query)
    }
}

struct Catalog: Sendable {
    let version: String
    let entries: [CatalogEntry]
    let dataDirectory: URL

    static let directoryName = "WEG_Data_20261216-191458Z"

    func entries(for domain: EquipmentDomain) -> [CatalogEntry] {
        entries.filter { $0.domain == domain }
    }

    func assetURL(for path: String?) throws -> URL? {
        guard let path else { return nil }
        let components = path.split(separator: "/")
        guard
            path.hasPrefix("/dA/") || path.hasPrefix("/images/"),
            !components.contains(".."),
            !components.contains(".")
        else {
            throw CatalogError.invalidAssetPath(path)
        }
        return URL(fileURLWithPath: dataDirectory.path + "/images" + path)
    }

    func loadDetail(for entry: CatalogEntry) throws -> CatalogDetail {
        guard entry.identifier.range(of: #"^[0-9a-fA-F-]{32,36}$"#, options: .regularExpression) != nil else {
            throw CatalogError.invalidRecordIdentifier(entry.identifier)
        }
        let file = dataDirectory
            .appendingPathComponent("content", isDirectory: true)
            .appendingPathComponent(entry.identifier)
            .appendingPathExtension("json")
        let data = try Data(contentsOf: file)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CatalogError.invalidRecord(entry.identifier)
        }
        return try CatalogDetail(entry: entry, object: object)
    }

    static func load(bundle: Bundle = .main) throws -> Catalog {
        guard let resources = bundle.resourceURL else {
            throw CatalogError.missingResources
        }
        let directory = resources.appendingPathComponent(directoryName, isDirectory: true)
        let metadata = try decode(Metadata.self, from: directory, file: "metadata.json")
        let categories = try decode([String: [CategoryEntry]].self, from: directory, file: "categoryIndex.json")
        let domainIndex = try decode(DomainIndex.self, from: directory, file: "domainIndex.json")
        let thumbnails = try decode([String: ThumbnailEntry].self, from: directory, file: "thumbnailIndex.json")

        var entries = [CatalogEntry]()
        for domain in EquipmentDomain.allCases {
            guard let (key, _) = domainIndex.children?.first(where: {
                $0.value.name.caseInsensitiveCompare(domain.title) == .orderedSame
            }) else {
                throw CatalogError.missingDomain(domain.title)
            }
            guard let categoryEntries = categories[key] else {
                throw CatalogError.missingCategoryIndex(key)
            }
            entries.append(contentsOf: categoryEntries.map { item in
                CatalogEntry(
                    identifier: item.identifier,
                    name: item.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    domain: domain,
                    imagePath: thumbnails[item.identifier]?.image?.url
                )
            })
        }

        guard entries.count == metadata.recordCount else {
            throw CatalogError.recordCountMismatch(expected: metadata.recordCount, found: entries.count)
        }
        return Catalog(
            version: metadata.version,
            entries: entries.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            },
            dataDirectory: directory
        )
    }

    private static func decode<T: Decodable>(
        _ type: T.Type,
        from directory: URL,
        file: String
    ) throws -> T {
        let url = directory.appendingPathComponent(file)
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch {
            throw CatalogError.cannotReadIndex(file, error.localizedDescription)
        }
    }
}

struct CatalogDetail: Sendable {
    let title: String
    let description: String
    let role: String
    let origin: String
    let introduced: String
    let proliferation: String
    let photos: [String]
    let sections: [SpecSection]

    fileprivate init(entry: CatalogEntry, object: [String: Any]) throws {
        title = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? entry.name
        description = (object["notes"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        origin = (object["originSort"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        introduced = (object["dateOfIntroduction"] as? String).map {
            String($0.prefix(10))
        } ?? ""
        proliferation = Self.stringValues(object["proliferation"]).joined(separator: ", ")
        photos = try Self.stringArray(object["images"], identifier: entry.identifier)
            .compactMap { ($0["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        sections = try Self.stringArray(object["sections"], identifier: entry.identifier)
            .map(SpecSection.init)

        let properties = sections.flatMap(\.allFacts)
        role = properties.first(where: { $0.label.caseInsensitiveCompare("Type") == .orderedSame })?.value
            ?? Self.domainLeaf(object["domain"])
            ?? "Equipment"
    }

    private static func stringArray(_ value: Any?, identifier: String) throws -> [[String: Any]] {
        guard let value else { return [] }
        guard let text = value as? String, let data = text.data(using: .utf8) else {
            throw CatalogError.invalidRecord(identifier)
        }
        do {
            return try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
        } catch {
            throw CatalogError.invalidRecord(identifier)
        }
    }

    private static func stringValues(_ value: Any?) -> [String] {
        switch value {
        case let string as String:
            return [string]
        case let values as [Any]:
            return values.flatMap(stringValues)
        case let dictionary as [String: Any]:
            return dictionary.values.flatMap(stringValues)
        default:
            return []
        }
    }

    private static func domainLeaf(_ value: Any?) -> String? {
        let values = stringValues(value)
            .filter { !["Air", "Land", "Sea"].contains($0) }
        return values.last
    }
}

struct SpecFact: Sendable {
    let label: String
    let value: String
}

struct SpecSection: Sendable, Identifiable {
    let name: String
    let facts: [SpecFact]
    let sections: [SpecSection]

    var id: String { name }
    var allFacts: [SpecFact] { facts + sections.flatMap(\.allFacts) }

    fileprivate init(_ object: [String: Any]) {
        let trimmedName = (object["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        name = trimmedName.map { $0.isEmpty ? "Details" : $0 } ?? "Details"
        facts = ((object["properties"] as? [[String: Any]]) ?? []).compactMap { property -> SpecFact? in
            guard
                let rawValue = Self.text(property["value"])?.trimmingCharacters(in: .whitespacesAndNewlines),
                !rawValue.isEmpty
            else {
                return nil
            }
            let units = (property["units"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let value = units.isEmpty || rawValue.localizedCaseInsensitiveContains(units)
                ? rawValue
                : "\(rawValue) \(units)"
            let trimmedLabel = (property["name"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let label = trimmedLabel.map { $0.isEmpty ? "Notes" : $0 } ?? "Notes"
            return SpecFact(label: label, value: value)
        }
        sections = ((object["sections"] as? [[String: Any]]) ?? []).map(SpecSection.init)
    }

    private static func text(_ value: Any?) -> String? {
        switch value {
        case let string as String:
            return string
        case let number as NSNumber:
            return number.stringValue
        default:
            return nil
        }
    }
}

private struct Metadata: Decodable {
    let version: String
    let recordCount: Int
}

private struct CategoryEntry: Decodable {
    let identifier: String
    let name: String
}

private struct ThumbnailEntry: Decodable {
    let image: ImageReference?
}

private struct ImageReference: Decodable {
    let url: String
}

private struct DomainIndex: Decodable {
    let children: [String: DomainNode]?
}

private struct DomainNode: Decodable {
    let name: String
    let children: [String: DomainNode]?
}

enum CatalogError: LocalizedError {
    case missingResources
    case missingDomain(String)
    case missingCategoryIndex(String)
    case recordCountMismatch(expected: Int, found: Int)
    case cannotReadIndex(String, String)
    case invalidRecordIdentifier(String)
    case invalidRecord(String)
    case invalidAssetPath(String)

    var errorDescription: String? {
        switch self {
        case .missingResources:
            return "The app's resource directory is unavailable."
        case .missingDomain(let domain):
            return "The bundled catalog is missing the \(domain) category."
        case .missingCategoryIndex(let key):
            return "The bundled catalog is missing category index \(key)."
        case .recordCountMismatch(let expected, let found):
            return "The bundled catalog contains \(found) records; expected \(expected)."
        case .cannotReadIndex(let file, let reason):
            return "Unable to load \(file): \(reason)"
        case .invalidRecordIdentifier(let identifier):
            return "Invalid equipment identifier: \(identifier)"
        case .invalidRecord(let identifier):
            return "Unable to read equipment record \(identifier)."
        case .invalidAssetPath(let path):
            return "Invalid bundled image path: \(path)"
        }
    }
}
