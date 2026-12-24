import Foundation
import Testing
@testable import MorrowReader

struct ReaderResourcesTests {
    @Test func installedAppLoadsOnlyItsEmbeddedResources() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Morrow Reader.app")
        let resources = app.appendingPathComponent("Contents/Resources/MorrowReader_MorrowReader.bundle")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundlePackageType": "APPL",
            "CFBundleIdentifier": "com.morrowreader.resources-test"], format: .xml, options: 0)
        try plist.write(to: app.appendingPathComponent("Contents/Info.plist"))
        let marker = Data("embedded".utf8)
        try marker.write(to: resources.appendingPathComponent("translation-core.js"))
        let bundle = try #require(Bundle(url: app))
        let script = try #require(ReaderResources.url(forResource: "translation-core", withExtension: "js", in: bundle))
        #expect(try Data(contentsOf: script) == marker)
        #expect(ReaderResources.url(forResource: "Reading Sample", withExtension: "pdf", in: bundle) == nil)
    }
}
