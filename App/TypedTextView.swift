import SwiftUI
import UIKit

/// A text box you have to type (or dictate) into: no pasting, dropping or AI writing tools.
/// `text` only fills it in at the start. Writing back later would cut off dictation and autocorrect.
struct TypedTextView: UIViewRepresentable {
    @Binding var text: String
    var limit = 600

    final class NoPasteView: UITextView {
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            let allowed = [#selector(select(_:)), #selector(selectAll(_:)), #selector(cut(_:)), #selector(delete(_:))]
            return allowed.contains(action) && super.canPerformAction(action, withSender: sender)
        }
        override func paste(_ sender: Any?) {}
        override func paste(itemProviders: [NSItemProvider]) {}
        override func canPaste(_ itemProviders: [NSItemProvider]) -> Bool { false }
    }

    func makeUIView(context: Context) -> NoPasteView {
        let view = NoPasteView()
        view.text = text
        view.delegate = context.coordinator
        view.textDropInteraction.map(view.removeInteraction)
        view.inlinePredictionType = .no
        if #available(iOS 18.0, *) { view.writingToolsBehavior = .none }
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.textColor = UIColor(Theme.text)
        view.tintColor = UIColor(Theme.signal)
        view.accessibilityIdentifier = "answer"
        view.accessibilityLabel = "Your answer"
        view.becomeFirstResponder()
        return view
    }
    func updateUIView(_ view: NoPasteView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        let parent: TypedTextView
        init(_ parent: TypedTextView) { self.parent = parent }
        func textViewDidChange(_ view: UITextView) {
            if view.text.count > parent.limit { view.text = String(view.text.prefix(parent.limit)) }
            parent.text = view.text
        }
    }
}
