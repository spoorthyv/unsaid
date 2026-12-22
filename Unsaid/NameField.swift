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
    var textColor: Color = .white
    var maxLength = 24
    /// While a pop-up with its own text box is open: let it have the cursor, then take it back.
    var yields = false
    /// Gets the text straight from the field, since `text` can be a few letters behind fast typing.
    var onReturn: (String) -> Void

    /// The name fields on screen, by index.
    private static let fields = NSMapTable<NSNumber, UITextField>.strongToWeakObjects()

    /// Empties one field and puts the cursor in another (or the same one) right away. Waiting for the
    /// next screen update would leave letters typed in between in the old field.
    static func handOver(from old: Int, to next: Int) {
        fields.object(forKey: old as NSNumber)?.text = ""
        if next != old { fields.object(forKey: next as NSNumber)?.becomeFirstResponder() }
    }

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.delegate = context.coordinator
        f.font = UIFont(name: "Inter-Medium", size: 15) ?? .systemFont(ofSize: 15, weight: .medium)
        f.textColor = .white
        f.tintColor = .white
        f.autocapitalizationType = .words
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.textContentType = .none
        f.returnKeyType = .done   // the blue check, for adding a name and for closing the keyboard
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.parent = self
        Self.fields.setObject(f, forKey: index as NSNumber)
        // `text` can be a few letters behind fast typing, so leave the field being typed in alone.
        // `handOver` empties that one.
        if !f.isFirstResponder || focused == nil, f.text != text { f.text = text }
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: UIColor(placeholderColor), .font: f.font as Any,
        ])
        f.textColor = UIColor(textColor)
        f.accessibilityLabel = accessibilityLabel
        if focused == index, !yields, !f.isFirstResponder {
            // Taking over directly from another field keeps the keyboard on screen.
            DispatchQueue.main.async { f.becomeFirstResponder() }
        } else if focused == nil, f.isFirstResponder {
            DispatchQueue.main.async { f.resignFirstResponder() }
        }
    }

    /// Only as wide as its text (or placeholder), so it can sit centered next to the plus.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView f: UITextField, context: Context) -> CGSize? {
        let shown = text.isEmpty ? placeholder : text
        let size = (shown as NSString).size(withAttributes: [.font: f.font as Any])
        let width = ceil(size.width) + 4   // room for the cursor
        return CGSize(width: min(width, proposal.width ?? width), height: ceil(size.height))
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
                guard let self, !self.parent.yields, self.parent.focused == index, !f.isFirstResponder else { return }
                self.parent.focused = nil
            }
        }

        func textFieldShouldReturn(_ f: UITextField) -> Bool {
            parent.onReturn(f.text ?? "")
            return false   // keep the keyboard up
        }
    }
}
