import AppKit
import SwiftUI

struct PDFSearchBar: View {
    let controls: PDFControls
    @Binding var query: String
    let dismiss: () -> Void
    private var results = State(wrappedValue: PDFSearchResults.empty)

    init(controls: PDFControls, query: Binding<String>, dismiss: @escaping () -> Void) {
        self.controls = controls
        self._query = query
        self.dismiss = dismiss
    }

    private var currentResults: PDFSearchResults {
        get { results.wrappedValue }
        nonmutating set { results.wrappedValue = newValue }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            FocusTextField(text: $query, placeholder: "在 PDF 中查找") {
                    controls.showNextSearchMatch()
                    currentResults = controls.searchResults
            }
            .accessibilityLabel("在 PDF 中查找")
            let displayedResults = currentResults.isCurrent(for: query) ? currentResults : .empty
            Text(displayedResults.label)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 45, alignment: .trailing)
                .accessibilityLabel(displayedResults.label)
            Divider().frame(height: 16)
            Button {
                controls.showPreviousSearchMatch()
                currentResults = controls.searchResults
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 18, height: 22)
            }
            .buttonStyle(.borderless)
            .disabled(displayedResults.count == 0)
            .help("上一个匹配")
            .accessibilityLabel("上一个匹配")
            Button {
                controls.showNextSearchMatch()
                currentResults = controls.searchResults
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 18, height: 22)
            }
            .buttonStyle(.borderless)
            .disabled(displayedResults.count == 0)
            .help("下一个匹配")
            .accessibilityLabel("下一个匹配")
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 18, height: 22)
            }
            .buttonStyle(.borderless)
            .help("关闭查找")
            .accessibilityLabel("关闭查找")
        }
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .frame(height: 34)
        .background(.bar, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .onChange(of: query) {
            controls.search(query)
            currentResults = controls.searchResults
        }
        .onExitCommand(perform: dismiss)
    }
}
