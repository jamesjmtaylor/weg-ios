import XCTest
@testable import weg_ios

final class CatalogTests: XCTestCase {
    func testBundledCatalogHasAllCurrentEquipmentRecords() throws {
        let catalog = try Catalog.load()

        XCTAssertEqual(catalog.version, "16 DEC 2026")
        XCTAssertEqual(catalog.entries.count, 4_205)
        XCTAssertEqual(catalog.entries(for: .land).count, 2_510)
        XCTAssertEqual(catalog.entries(for: .air).count, 1_225)
        XCTAssertEqual(catalog.entries(for: .sea).count, 470)
    }

    func testBundledRecordAndPhotoCanBeLoadedWithoutNetwork() throws {
        let catalog = try Catalog.load()
        let entry = try XCTUnwrap(catalog.entries.first { $0.imagePath != nil })
        let detail = try catalog.loadDetail(for: entry)
        let imageURL = try XCTUnwrap(catalog.assetURL(for: entry.imagePath))

        XCTAssertEqual(detail.title, entry.name)
        XCTAssertTrue(FileManager.default.fileExists(atPath: imageURL.path))
    }

    func testRejectsImagePathTraversal() throws {
        let catalog = try Catalog.load()

        XCTAssertThrowsError(try catalog.assetURL(for: "/dA/../secret.avif"))
    }
}
