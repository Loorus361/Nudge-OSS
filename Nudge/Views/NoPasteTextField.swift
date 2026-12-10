import SwiftUI
import UIKit

/// A UITextField wrapper that blocks Paste, Copy, Cut, and Select actions,
/// and properly respects SwiftUI proposed widths so it never pushes content off-screen.
struct NoPasteTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var autoFocus: Bool = true

    func makeUIView(context: Context) -> RestrictedTextField {
        let field = RestrictedTextField()
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.font = UIFont.monospacedSystemFont(ofSize: 17, weight: .medium)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.clearButtonMode = .whileEditing
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        if autoFocus {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                field.becomeFirstResponder()
            }
        }
        return field
    }

    func updateUIView(_ uiView: RestrictedTextField, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: RestrictedTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 280, height: 46)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        @Binding var text: String

        init(text: Binding<String>) {
            self._text = text
        }

        @objc func textChanged(_ sender: UITextField) {
            text = sender.text ?? ""
        }

        func textField(
            _ textField: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            // Prevent multi-character clipboard dumps (allows single characters, emojis, and backspace)
            if string.count > 2 {
                return false
            }
            return true
        }
    }
}

final class RestrictedTextField: UITextField {
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(UIResponderStandardEditActions.paste(_:))
            || action == #selector(UIResponderStandardEditActions.copy(_:))
            || action == #selector(UIResponderStandardEditActions.cut(_:))
            || action == #selector(UIResponderStandardEditActions.select(_:))
            || action == #selector(UIResponderStandardEditActions.selectAll(_:)) {
            return false
        }
        return super.canPerformAction(action, withSender: sender)
    }
}
