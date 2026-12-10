enum TranslationLanguage: String {
    case chinese = "zh"
    case english = "en"

    var title: String { self == .chinese ? "简体中文" : "英语" }
    var shortTitle: String { self == .chinese ? "简中" : "英语" }
    var qwenName: String { self == .chinese ? "Chinese" : "English" }
}

enum TranslationDirection: String, CaseIterable, Identifiable {
    case automaticToChinese, chineseToEnglish, englishToChinese, automaticToEnglish

    var id: Self { self }
    var source: TranslationLanguage? {
        switch self {
        case .automaticToChinese, .automaticToEnglish: nil
        case .englishToChinese: .english
        case .chineseToEnglish: .chinese
        }
    }

    var target: TranslationLanguage {
        switch self {
        case .chineseToEnglish, .automaticToEnglish: .english
        case .automaticToChinese, .englishToChinese: .chinese
        }
    }

    var title: String { "\(source?.shortTitle ?? "自动识别") → \(target.shortTitle)" }
}
