import Testing
@testable import MorrowReader

struct CommandMenuTests {
    @Test func editingCommandsKeepFindAlongsideNativeTextOperations() {
        let commands = ReaderCommands.editing
        #expect(commands.findRequired)
        #expect(commands.undoRequired)
        #expect(commands.redoRequired)
        #expect(commands.copyRequired)
        #expect(commands.selectAllRequired)
    }

    @Test func zoomMenuOffersEverySupportedExactScale() {
        #expect(ReaderCommands.ZoomLevel.allCases.map(\.rawValue) == [50, 75, 100, 125, 150, 200, 300, 400])
        #expect(ReaderCommands.ZoomLevel.allCases.map(\.title) == ["50%", "75%", "100%", "125%", "150%", "200%", "300%", "400%"])
    }

}
