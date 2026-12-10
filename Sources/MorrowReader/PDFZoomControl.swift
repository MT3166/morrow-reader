import PDFKit
import SwiftUI

struct PDFZoomControl: View {
    let reader: ReaderModel
    @Binding var showsOptions: Bool
    private var percent: String { "\(Int((reader.zoom * 100).rounded()))%" }

    var body: some View {
        HStack(spacing: 0) {
            stepButton("缩小 PDF", icon: "minus.magnifyingglass", action: reader.controls.zoomOut)
                .disabled(reader.zoom <= PDFControls.minimumZoom + 0.001)
            Button { showsOptions.toggle() } label: {
                HStack(spacing: 4) {
                    Text(percent).font(.callout.monospacedDigit())
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .frame(width: 54, height: 30)
                .contentShape(Rectangle())
                .background {
                    if showsOptions {
                        RoundedRectangle(cornerRadius: 5).fill(.quaternary)
                    }
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("PDF 缩放比例")
            .accessibilityValue(percent)
            .help("选择 PDF 缩放比例")
            .anchorPreference(key: PDFZoomAnchor.self, value: .bounds) { $0 }
            stepButton("放大 PDF", icon: "plus.magnifyingglass", action: reader.controls.zoomIn)
                .keyboardShortcut("+")
                .disabled(reader.zoom >= PDFControls.maximumZoom - 0.001)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PDF 缩放")
    }

    private func stepButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .frame(width: 28, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .help(title)
    }
}

struct PDFZoomAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct PDFZoomOptions: View {
    let reader: ReaderModel
    let dismiss: () -> Void
    static let width: CGFloat = 140
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 2) {
            zoomOption("适合宽度", selected: reader.controls.view?.autoScales == true) { reader.controls.fit() }
            Divider().padding(.vertical, 4)
            ForEach(ReaderCommands.ZoomLevel.allCases, id: \.rawValue) { level in
                zoomOption(level.title, selected: reader.controls.view?.autoScales == false && level.matches(reader.zoom)) {
                    reader.controls.setZoom(level.scale)
                }
            }
        }
        .padding(8)
        .frame(width: Self.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
        .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("缩放选项")
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onExitCommand(perform: dismiss)
    }

    private func zoomOption(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(selected ? 1 : 0)
                    .frame(width: 12)
                    .accessibilityHidden(true)
                Text(title).monospacedDigit()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PDFZoomLevels: View {
    let controls: PDFControls
    let currentScale: CGFloat

    var body: some View {
        ForEach(ReaderCommands.ZoomLevel.allCases, id: \.rawValue) { level in
            Button { controls.setZoom(level.scale) } label: {
                if level.matches(currentScale) {
                    Label(level.title, systemImage: "checkmark")
                } else {
                    Text(level.title)
                }
            }
        }
    }
}
