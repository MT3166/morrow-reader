import Foundation
import Testing
@testable import MorrowReader

struct ReleaseUpdatesTests {
    @Test func stableReleaseRequiresAnAppleSiliconInstaller() throws {
        let data = Data(#"{"tag_name":"v0.7.10","prerelease":false,"release_status":"latest","assets":[{"name":"MorrowReader-0.7.10-macos-arm64.dmg"}]}"#.utf8)
        let release = try ReaderRelease.decode(data)
        #expect(release.newer(than: "0.7.9"))
        #expect(!release.newer(than: "0.7.10"))
        #expect(!release.newer(than: "0.8.0"))
        let json = String(decoding: data, as: UTF8.self)
        for (original, replacement) in [("latest", "pre"), ("false", "true"), (".dmg", ".zip"), ("v0.7.10", "v0.7.10-beta")] {
            let invalid = Data(json.replacingOccurrences(of: original, with: replacement).utf8)
            #expect(throws: URLError.self) { try ReaderRelease.decode(invalid) }
        }
    }
}
