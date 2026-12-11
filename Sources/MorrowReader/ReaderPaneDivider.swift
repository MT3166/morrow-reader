import SwiftUI

struct ReaderPaneDivider: View {
    let title: String
    let width: CGFloat
    let isDragging: Bool
    let increment: CGFloat
    let resize: (CGFloat) -> Void
    private var hovered = State(wrappedValue: false)

    init(title: String, width: CGFloat, isDragging: Bool, increment: CGFloat, resize: @escaping (CGFloat) -> Void) {
        self.title = title
        self.width = width
        self.isDragging = isDragging
        self.increment = increment
        self.resize = resize
    }

    var body: some View {
        Rectangle()
            .fill(hovered.wrappedValue || isDragging ? Color.accentColor : Color(nsColor: .separatorColor))
            .frame(width: hovered.wrappedValue || isDragging ? 2 : 1)
            .frame(width: ReaderPaneWidths.dividerWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .onHover { hovered.wrappedValue = $0 }
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue("\(Int(width.rounded())) 点")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: resize(increment)
                case .decrement: resize(-increment)
                @unknown default: return
                }
            }
    }
}
