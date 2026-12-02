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
}
