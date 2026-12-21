import SwiftUI
import UIKit

/// A one-line text field for typing player names. Unlike SwiftUI's TextField, pressing return
/// doesn't close the keyboard, and moving to another NameField hands the keyboard straight over,
/// so it stays up while you type name after name.
struct NameField: UIViewRepresentable {
    @Binding var text: String
    /// Which name field has the cursor (shared by all of them); `index` is this one.
    @Binding var focused: Int?
    var index: Int
    var placeholder: String
    var placeholderColor: Color
    var accessibilityLabel: String
    var maxLength = 24
    var onReturn: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.delegate = context.coordinator
        f.font = UIFont(name: "InterUI-Medium", size: 15) ?? .systemFont(ofSize: 15, weight: .medium)
        f.textColor = .white
        f.tintColor = .white
        f.autocapitalizationType = .words
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.textContentType = .none
        f.returnKeyType = .next
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.parent = self
        if f.text != text { f.text = text }
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: UIColor(placeholderColor), .font: f.font as Any,
        ])
        f.accessibilityLabel = accessibilityLabel
        // Return says "Done" on an empty field (it closes the keyboard) and "Next" otherwise.
        let key: UIReturnKeyType = text.isEmpty ? .done : .next
        if f.returnKeyType != key {
            f.returnKeyType = key
            if f.isFirstResponder { f.reloadInputViews() }
        }
        if focused == index, !f.isFirstResponder {
            // Taking over directly from another field keeps the keyboard on screen.
            DispatchQueue.main.async { f.becomeFirstResponder() }
        } else if focused == nil, f.isFirstResponder {
            DispatchQueue.main.async { f.resignFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: NameField
        init(_ parent: NameField) { self.parent = parent }

        @objc func changed(_ f: UITextField) {
            var t = f.text ?? ""
            if t.count > parent.maxLength, !t.contains(",") {
                t = String(t.prefix(parent.maxLength))
                f.text = t
            }
            parent.text = t
        }

        func textFieldDidBeginEditing(_ f: UITextField) {
            if parent.focused != parent.index { parent.focused = parent.index }
        }

        func textFieldDidEndEditing(_ f: UITextField) {
            // When the cursor moves to another name field, that one has claimed focus by now.
            let index = parent.index
            DispatchQueue.main.async { [weak self] in
                guard let self, self.parent.focused == index, !f.isFirstResponder else { return }
                self.parent.focused = nil
            }
        }

        func textFieldShouldReturn(_ f: UITextField) -> Bool {
            parent.onReturn()
            return false   // keep the keyboard up
        }
    }
}
