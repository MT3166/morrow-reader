import CoreGraphics

struct ReaderPaneWidths {
    enum Side { case outline, translation }

    static let dividerWidth: CGFloat = 8
    static let minimumOutline: CGFloat = 150
    static let minimumTranslation: CGFloat = 260
    static let minimumDocument: CGFloat = 320
    static let maximumOutline: CGFloat = 400
    static let maximumTranslation: CGFloat = 620

    let outline: CGFloat
    let translation: CGFloat
    let document: CGFloat

    init(width: CGFloat, showsOutline: Bool, preferredOutline: CGFloat, preferredTranslation: CGFloat,
         immersive: Bool = false) {
        let minimumOutline = showsOutline ? Self.minimumOutline : 0
        let available = width - Self.dividerWidth * (showsOutline ? 2 : 1)
        let sideBudget = max(minimumOutline + Self.minimumTranslation, available - Self.minimumDocument)
        outline = showsOutline ? Self.clamp(preferredOutline, minimumOutline,
                                             min(Self.maximumOutline, sideBudget - Self.minimumTranslation)) : 0
        let preferred = immersive ? (available - outline) / 2 : preferredTranslation
        let maximum = immersive ? sideBudget - outline : min(Self.maximumTranslation, sideBudget - outline)
        translation = Self.clamp(preferred, Self.minimumTranslation, maximum)
        document = max(0, available - outline - translation)
    }

    private init(outline: CGFloat, translation: CGFloat, document: CGFloat) {
        self.outline = outline
        self.translation = translation
        self.document = document
    }

    // Drag deltas are measured in the window. The opposite sidebar keeps its width.
    func resizing(_ side: Side, by delta: CGFloat, immersive: Bool = false) -> Self {
        let extra = max(0, document - Self.minimumDocument)
        switch side {
        case .outline:
            guard outline > 0 else { return self }
            let width = Self.clamp(outline + delta, Self.minimumOutline, min(Self.maximumOutline, outline + extra))
            return Self(outline: width, translation: translation, document: document + outline - width)
        case .translation:
            let maximum = immersive ? translation + extra : min(Self.maximumTranslation, translation + extra)
            let width = Self.clamp(translation - delta, Self.minimumTranslation, maximum)
            return Self(outline: outline, translation: width, document: document + translation - width)
        }
    }

    private static func clamp(_ width: CGFloat, _ minimum: CGFloat, _ maximum: CGFloat) -> CGFloat {
        min(maximum, max(minimum, width.isFinite ? width : minimum))
    }
}
