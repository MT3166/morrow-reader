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
}
