import MacMoshKit
import SwiftUI

/// The New desk from a repository sheet (issue #218, design section 5), drawn from `RepositoryDeskForm`, which holds
/// every rule and word; `WindowActionRunner.newDeskFromRepository` makes the desk. It decides nothing.
///
/// Controls: Button, Text, TextField, Toggle and a radio-group Picker only (main window design, section 7.2). The Macs
/// that can't be chosen are grey lines under the group, each with why (design section 12, point 1): Apple's page for
/// the style says only "A picker style that presents the options as a group of radio buttons." (PickerStyle.radioGroup,
/// macOS 10.15, https://developer.apple.com/documentation/swiftui/pickerstyle/radiogroup).
struct RepositoryDeskSheet: View {
    @ObservedObject var forms: WindowActionRunner
    @State var form: RepositoryDeskForm
    /// Closes the sheet: with the chosen Mac's id after the desk was made, so the window shows its page; nil on Cancel.
    let close: (String?) -> Void
    /// Why the last Make desk didn't make it; the sheet stays open with it.
    @State private var failure: String?
    /// The Mac the last Make desk was sent to: its New desk is the one running while `making`.
    @State private var sentTo: String?

    private var making: Bool { sentTo.map { forms.making.contains($0) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sheetTitle(RepositoryDeskForm.Words.title)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.repository)
                    field(RepositoryDeskForm.Words.repository,
                          text: Binding(get: { form.address }, set: { form.setAddress($0) }),
                          help: form.addressLine, isProblem: form.addressLineIsProblem, mark: FormMarks.address)
                }
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.on)
                    VStack(alignment: .leading, spacing: 4) {
                        if !form.choosable.isEmpty {
                            Picker(selection: Binding(get: { form.chosen }, set: { if let id = $0 { form.choose(id) } })) {
                                ForEach(form.choosable) { mac in
                                    Text(verbatim: mac.name)
                                        .tag(Optional(mac.id))
                                        .accessibilityIdentifier(FormMarks.mac(mac.id))
                                }
                            } label: {
                                Text(verbatim: RepositoryDeskForm.Words.on)
                            }
                            .pickerStyle(.radioGroup)
                            .labelsHidden()
                            .accessibilityIdentifier(FormMarks.macs)
                        }
                        ForEach(form.notChoosable) { mac in
                            Text(verbatim: mac.whyNot ?? mac.name)
                                .font(.system(size: LookSize.tagFont))
                                .foregroundStyle(LookColor.text(.tertiary, on: .ground))
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier(FormMarks.notChoosable(mac.id))
                        }
                    }
                    .frame(width: Self.fieldWidth, alignment: .leading)
                }
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.cloneInto)
                    field(RepositoryDeskForm.Words.cloneInto,
                          text: Binding(get: { form.folder }, set: { form.setFolder($0) }),
                          help: form.folderLine, isProblem: form.folderLineIsProblem, mark: FormMarks.cloneInto)
                }
                GridRow(alignment: .firstTextBaseline) {
                    label(RepositoryDeskForm.Words.name)
                    field(RepositoryDeskForm.Words.name,
                          text: Binding(get: { form.name }, set: { form.setName($0) }),
                          help: form.nameLine, isProblem: form.nameLineIsProblem, mark: FormMarks.repositoryName)
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Toggle(isOn: $form.openInTab) { Text(verbatim: NewDeskForm.Words.openInATabNow) }
                        .toggleStyle(.checkbox)
                        .accessibilityIdentifier(FormMarks.openInTab)
                }
            }
            // Nothing changes under a desk being made: what he sees is what was sent.
            .disabled(making)
            HStack(spacing: 8) {
                Spacer()
                if let reason = form.makeReason {
                    Text(verbatim: reason)
                        .font(.system(size: LookSize.tagFont))
                        .foregroundStyle(LookColor.text(.tertiary, on: .ground))
                        .lineLimit(1)
                        .accessibilityIdentifier(FormMarks.makeReason)
                }
                Button { close(nil) } label: { Text(verbatim: NewDeskForm.Words.cancel) }
                    .buttonStyle(LookButtonStyle(kind: FormButton.cancel.kind))
                    .keyboardShortcut(.cancelAction)
                    .disabled(making)
                    .accessibilityIdentifier(FormMarks.cancel)
                Button { make() } label: { Text(verbatim: making ? NewDeskForm.Words.making : NewDeskForm.Words.makeDesk) }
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

    /// A field's label, at the right of the label column, level with its field's first line (as in the sketch). Apple,
    /// gridColumnAlignment(_:) (macOS 13.0, https://developer.apple.com/documentation/swiftui/view/gridcolumnalignment(_:)):
    /// "Overrides the default horizontal alignment of the grid column that the view appears in." The empty cell beside
    /// the checkbox takes no room: gridCellUnsizedAxes(_:) (macOS 13.0,
    /// https://developer.apple.com/documentation/swiftui/view/gridcellunsizedaxes(_:)): "Asks grid layouts not to offer
    /// the view extra size in the specified axes."
    private func label(_ words: String) -> some View {
        formLabel(words).gridColumnAlignment(.trailing)
    }

    private func field(_ title: String, text: Binding<String>, help: String, isProblem: Bool, mark: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            plainField(title, text: text)
                .accessibilityIdentifier(mark)
            helpLine(help, isProblem: isProblem)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(mark + ".help")
        }
        .frame(width: Self.fieldWidth, alignment: .leading)
    }

    /// The field column's width, so the fields reach the sheet's right edge as the sketch draws them: the sheet's 560
    /// points, less its padding (40), the label column ("Clone into", about 70) and the grid's spacing (12). Left to the
    /// grid, the column took about 255 points on the runners' pictures, with or without a flexible frame.
    static let fieldWidth: CGFloat = 430

    /// Makes the desk. Started as a task of its own, so closing the window does not cut it short.
    private func make() {
        guard form.canMake, !making, let to = form.chosen else { return }
        failure = nil
        sentTo = to
        let sent = form
        Task {
            switch await forms.newDeskFromRepository(sent) {
            case .done: close(to)
            case .failed(let why): failure = why
            }
        }
    }
}
