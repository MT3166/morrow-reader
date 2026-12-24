import Foundation

enum ReaderResources {
    static func url(forResource name: String, withExtension ext: String, in main: Bundle = .main) -> URL? {
        guard main.bundleURL.pathExtension == "app" else {
            return Bundle.module.url(forResource: name, withExtension: ext)
        }
        // SwiftPM looks beside the executable product. The signed app embeds the bundle in Contents/Resources.
        guard let url = main.resourceURL?.appendingPathComponent("MorrowReader_MorrowReader.bundle"),
              let resources = Bundle(url: url) else { return nil }
        return resources.url(forResource: name, withExtension: ext)
    }
}
