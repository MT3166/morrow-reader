import Foundation

struct ReaderCommands {
    struct Editing {
        let findRequired: Bool
        let undoRequired: Bool
        let redoRequired: Bool
        let copyRequired: Bool
        let selectAllRequired: Bool
    }

    // Standard edit commands remain available to text fields, PDFKit and
    // translation results. Command-F is added alongside them instead of
    // replacing the macOS editing group.
    static let editing = Editing(
        findRequired: true,
        undoRequired: true,
        redoRequired: true,
        copyRequired: true,
        selectAllRequired: true
    )

    enum ZoomLevel: Int, CaseIterable {
        case fifty = 50
        case seventyFive = 75
        case oneHundred = 100
        case oneHundredTwentyFive = 125
        case oneHundredFifty = 150
        case twoHundred = 200
        case threeHundred = 300
        case fourHundred = 400

        var title: String { "\(rawValue)%" }
        var scale: CGFloat { CGFloat(rawValue) / 100 }

        func matches(_ currentScale: CGFloat) -> Bool { abs(currentScale - scale) < 0.001 }
    }
}
