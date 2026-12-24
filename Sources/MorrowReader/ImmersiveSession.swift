import Foundation
import PDFKit
import Observation

@MainActor @Observable
final class ImmersiveSession {
    var enabled = false
    var showsToolbar = false
    var showsOutline = false
    var outlineWidth: CGFloat?
    var translationWidth: CGFloat?
    var reflow = false
    var prefetch = false
    private(set) var secondary: TranslationProvider?
    private(set) var secondarySettings = TranslationSettings()
    private var approvals: [TranslationProvider: String] = [:]

    func selectSecondary(_ provider: TranslationProvider?, settings: TranslationSettings = .init()) {
        if let provider, provider == secondary,
           settings.endpoint(for: provider) != secondarySettings.endpoint(for: provider) {
            revoke(provider)
        }
        secondary = provider
        secondarySettings = settings
    }

    func revoke(_ provider: TranslationProvider) {
        approvals.removeValue(forKey: provider)
    }

    func approve(_ provider: TranslationProvider, settings: TranslationSettings) {
        approvals[provider] = settings.endpoint(for: provider)
    }

    func approved(_ provider: TranslationProvider, settings: TranslationSettings) -> Bool {
        approvals[provider] == settings.endpoint(for: provider)
    }
}

extension ReaderModel {
    func toggleImmersive() {
        guard document != nil else { return }
        immersiveViewport.preservePosition()
        if isImmersive { immersiveEngine.stop() }
        else { immersiveViewport.refresh() }
        immersive.showsOutline = false
        immersive.showsToolbar = false
        immersive.outlineWidth = nil
        immersive.translationWidth = nil
        immersive.enabled.toggle()
        if let view = controls.view { view.window?.makeFirstResponder(view) }
    }

    var pageProviders: [TranslationProvider] {
        guard let secondary = immersive.secondary, secondary != translationProvider else { return [translationProvider] }
        return [translationProvider, secondary]
    }

    func pageSettings(for provider: TranslationProvider) -> TranslationSettings {
        provider == translationProvider ? translationSettings : immersive.secondarySettings
    }

    func pageAccess(for provider: TranslationProvider) -> PageAccess {
        let settings = pageSettings(for: provider)
        if provider.requiresSignIn && !doubaoSession.isSignedIn { return .signIn }
        guard (try? TranslationAdapters.validate(settings, for: provider)) != nil else { return .configure }
        return immersive.approved(provider, settings: settings) ? .approved : .consent
    }

    enum PageAccess: Equatable { case configure, signIn, consent, approved }
}
