import SwiftUI

struct TranslationWork: ViewModifier {
    let model: ReaderModel
    let request: TranslationRequest?

    func body(content: Content) -> some View {
        content.task(id: request?.id) {
            guard let request, model.translation == .loading else { return }
            do {
                try await Task.sleep(for: .milliseconds(300))
                try Task.checkCancellation()
                guard model.request?.id == request.id else { return }
                let context = request.provider == .caiyun && request.direction.source == nil && request.selection.text.count < 12
                    ? model.document?.page(at: request.selection.page)?.string?.prefix(1_000) : nil
                let text = try await TranslationAPI.translate(request.selection.text, using: request.provider,
                                                              settings: request.settings, direction: request.direction,
                                                              context: context.map(String.init), doubaoSession: model.doubaoSession) { [model, id = request.id] partial in
                    guard !Task.isCancelled else { return }
                    model.preview(partial, for: id)
                }
                try Task.checkCancellation()
                model.resolve(text, for: request.id)
            } catch {
                guard !Task.isCancelled else { return }
                model.fail(TranslationAPI.message(for: error, provider: request.provider), for: request.id)
            }
        }
    }
}
