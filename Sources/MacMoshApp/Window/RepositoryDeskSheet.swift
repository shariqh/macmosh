import MacMoshKit
import SwiftUI

/// The Clone Repository sheet (issue #218, design section 5), drawn from `RepositoryDeskForm`, which holds every rule
/// and word; `WindowActionRunner.newDeskFromRepository` makes the desk. It decides nothing.
///
/// The owner's rule of 1 December 2026, "what we see as standard in today's apps": a short label per field, grey
/// example text in the empty fields, a pop-up button for the Mac, and a red line under a field only while something is
/// wrong with it. Controls: Button, Text, TextField, Toggle and a pop-up Picker (main window design, section 7.2, as
/// amended that day: a pop-up is allowed where a person picks one of several things). A Mac that can't be chosen stays
/// in the pop-up, disabled, with its reason after its name. Apple, PickerStyle.menu (macOS 11.0,
/// https://developer.apple.com/documentation/swiftui/pickerstyle/menu): "A picker style that presents the options as a
/// menu when the user presses a button, or as a submenu when nested within a larger menu." Apple, TextField.init(text:prompt:label:)
/// (macOS 12.0, https://developer.apple.com/documentation/swiftui/textfield/init(text:prompt:label:)): "prompt: A Text
/// representing the prompt of the text field which provides users with guidance on what to type into the text field."
struct RepositoryDeskSheet: View {
    @ObservedObject var forms: WindowActionRunner
    @State var form: RepositoryDeskForm
    /// Closes the sheet: with the chosen Mac's id after the desk was made, so the window shows its page; nil on Cancel.
    let close: (String?) -> Void
    /// Why the last Clone didn't make it, when no one field can show it; the sheet stays open with it.
    @State private var failure: String?
    /// The Mac the last Clone was sent to: its New desk is the one running while `making`.
    @State private var sentTo: String?

    private var making: Bool { sentTo.map { forms.making.contains($0) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sheetTitle(RepositoryDeskForm.Words.title)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.repository)
                    field(RepositoryDeskForm.Words.repository, example: RepositoryDeskForm.Words.repositoryExample,
                          text: Binding(get: { form.address }, set: { form.setAddress($0) }),
                          message: form.addressMessage, mark: FormMarks.address)
                }
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.mac)
                    VStack(alignment: .leading, spacing: 2) {
                        macPicker
                        messageLine(form.macMessage, mark: FormMarks.macMessage)
                    }
                    .frame(width: Self.fieldWidth, alignment: .leading)
                }
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.folder)
                    field(RepositoryDeskForm.Words.folder, example: RepositoryDeskForm.Words.folderExample,
                          text: Binding(get: { form.folder }, set: { form.setFolder($0) }),
                          message: form.folderMessage, mark: FormMarks.repositoryFolder)
                }
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.name)
                    field(RepositoryDeskForm.Words.name, example: RepositoryDeskForm.Words.nameExample,
                          text: Binding(get: { form.name }, set: { form.setName($0) }),
                          message: form.nameMessage, mark: FormMarks.repositoryName)
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Toggle(isOn: $form.openInTab) { Text(verbatim: RepositoryDeskForm.Words.openInATab) }
                        .toggleStyle(.checkbox)
                        .accessibilityIdentifier(FormMarks.openInTab)
                }
            }
            // Nothing changes under a desk being made: what he sees is what was sent.
            .disabled(making)
            HStack(spacing: 8) {
                Spacer()
                Button { close(nil) } label: { Text(verbatim: RepositoryDeskForm.Words.cancel) }
                    .buttonStyle(LookButtonStyle(kind: FormButton.cancel.kind))
                    .keyboardShortcut(.cancelAction)
                    .disabled(making)
                    .accessibilityIdentifier(FormMarks.cancel)
                Button { make() } label: { Text(verbatim: making ? RepositoryDeskForm.Words.cloning : RepositoryDeskForm.Words.clone) }
                    .buttonStyle(LookButtonStyle(kind: FormButton.makeDesk.kind))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!form.canMake || making)
                    .accessibilityIdentifier(FormMarks.make)
            }
            if let failure {
                failureLine(failure)
            }
        }
        .padding(20)
        .frame(width: 560)
        .lookSheetGround()
        .interactiveDismissDisabled(making)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(FormMarks.repository)
    }

    /// The Mac, a pop-up button: every saved Mac in the saved list's order, the one that can't be chosen disabled with
    /// its reason after its name. With none chosen (the page's own Mac can't be) it starts empty.
    private var macPicker: some View {
        Picker(selection: Binding(get: { form.chosen }, set: { if let id = $0 { form.choose(id) } })) {
            if form.chosen == nil { Text(verbatim: "").tag(String?.none) }
            ForEach(form.macs) { mac in
                Text(verbatim: mac.menuTitle)
                    .tag(Optional(mac.id))
                    .disabled(mac.whyNot != nil)
            }
        } label: {
            Text(verbatim: RepositoryDeskForm.Words.mac)
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityIdentifier(FormMarks.mac)
    }

    /// A field's label, at the right of the label column, level with its field's first line (as in the sketch). Apple,
    /// gridColumnAlignment(_:) (macOS 13.0, https://developer.apple.com/documentation/swiftui/view/gridcolumnalignment(_:)):
    /// "Overrides the default horizontal alignment of the grid column that the view appears in." The empty cell beside
    /// the checkbox takes no room: gridCellUnsizedAxes(_:) (macOS 13.0,
    /// https://developer.apple.com/documentation/swiftui/view/gridcellunsizedaxes(_:)): "Asks grid layouts not to offer
    /// the view extra size in the specified axes."
    private func label(_ words: String) -> some View {
        formLabel(words).gridColumnAlignment(.trailing)
    }

    private func field(_ title: String, example: String, text: Binding<String>, message: String?, mark: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(text: text, prompt: Text(verbatim: example)) { Text(verbatim: title) }
                .labelsHidden()
                .accessibilityIdentifier(mark)
            messageLine(message, mark: mark + ".message")
        }
        .frame(width: Self.fieldWidth, alignment: .leading)
    }

    /// One short red line under a field, only while something is wrong with it.
    @ViewBuilder private func messageLine(_ words: String?, mark: String) -> some View {
        if let words {
            helpLine(words, isProblem: true)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(mark)
        }
    }

    /// The field column's width, so the fields reach the sheet's right edge as the sketch draws them: the sheet's 560
    /// points, less its padding (40), the label column ("Repository", about 66) and the grid's spacing (12). Left to the
    /// grid, the column took about 255 points on the runners' pictures, with or without a flexible frame.
    static let fieldWidth: CGFloat = 430

    /// Makes the desk. Started as a task of its own, so closing the window does not cut it short.
    private func make() {
        guard form.canMake, !making, let to = form.chosen else { return }
        failure = nil
        form.clearRefusal()
        sentTo = to
        let sent = form
        Task {
            switch await forms.newDeskFromRepository(sent) {
            case .done: close(to)
            case .failed(let why): failure = why
            case .refused(let refusal, _): form.refuse(refusal)
            }
        }
    }
}
