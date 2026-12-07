import AppKit
import MacMoshKit
import SwiftUI

/// The About panel at the end of Settings (look design 6.9, look step 5b), drawn from `AboutSection`, which holds every
/// word: the app's icon, its name and version, the licence, and the two credit lines. There is no About window and no
/// About item in the menu.
///
/// Beside the version and under it, the panel draws the in-app updates' rows (in-app updates design, section 1) exactly
/// as `UpdateRows` gives them: the one button, or the download's bar and Cancel; "MacMosh is up to date." before the
/// button; the lines under the version, with Release Notes as a plain button; and the checkbox. Every word, every
/// tone and whether a button is on are `UpdateRows`'s. Under the update rows it also draws one line for each remote Mac
/// whose script version a check has read (`ScriptLine`), with the menu's warning mark on one whose update failed;
/// every word is `ScriptLine`'s. This adds no word, help line or tooltip. The bar is the system's
/// determinate linear progress view with no label (the plan's open point 1, decided).
///
/// The icon is the app's own, the one Finder and the Dock show. Apple, NSApplication.applicationIconImage
/// (https://developer.apple.com/documentation/appkit/nsapplication/applicationiconimage): "The image used for the
/// app’s icon." Apple, Image.init(nsImage:) (macOS 10.15,
/// https://developer.apple.com/documentation/swiftui/image/init(nsimage:)): "Creates a SwiftUI image from an AppKit
/// image instance." It is decoration, hidden from VoiceOver: Apple, accessibilityHidden(_:) (macOS 11.0,
/// https://developer.apple.com/documentation/swiftui/view/accessibilityhidden(_:)): "Specifies whether to hide this
/// view from system accessibility features." Each credit line may wrap at a narrow window, though no picture shows it yet: Apple,
/// fixedSize(horizontal:vertical:) (macOS 10.15,
/// https://developer.apple.com/documentation/swiftui/view/fixedsize(horizontal:vertical:)): "Fixes this view at its
/// ideal size in the specified dimensions."
struct AboutPanel: View {
    let about: AboutSection
    let rows: UpdateRows
    let run: (UpdateRows.Action) -> Void
    /// A line per remote Mac whose script a check has read, after the update rows' lines and before the checkbox.
    let scripts: [ScriptLine]
    /// Saves the "Check for updates automatically" box.
    let setAutomatic: (Bool) -> Void

    var body: some View {
        SettingsPanel(heading: about.heading, mark: SettingsMarks.aboutHeading) {
            HStack(alignment: .center, spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: about.name)
                        .font(.system(size: LookSize.bodyFont, weight: .semibold))
                        .foregroundStyle(LookColor.text(.primary, on: .surface))
                        .accessibilityIdentifier(SettingsMarks.aboutName)
                    versionRow
                    ForEach(Array(rows.lines.enumerated()), id: \.offset) { index, line in
                        UpdateLineView(line: line, mark: SettingsMarks.updateLine(index), run: run)
                    }
                    ForEach(scripts) { script in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(verbatim: script.words)
                                .font(.system(size: LookSize.secondFont))
                                .foregroundStyle(LookColor.text(.secondary, on: .surface))
                                .accessibilityIdentifier(SettingsMarks.aboutScript(script.id))
                            if script.needsUpdate {
                                Image(nsImage: MenuMarkImage.image(for: .attention))
                                    .resizable()
                                    .frame(width: 12, height: 12)
                                    .accessibilityLabel(Text(verbatim: MenuModel.attentionWords))
                                    .accessibilityIdentifier(SettingsMarks.aboutScriptMark(script.id))
                            }
                        }
                    }
                    if let box = rows.box {
                        Toggle(isOn: Binding(get: { box.isOn }, set: { setAutomatic($0) })) {
                            Text(verbatim: box.title)
                        }
                        .toggleStyle(.checkbox)
                        .accessibilityIdentifier(SettingsMarks.updateAutomatic)
                    }
                    Text(verbatim: about.licence)
                        .font(.system(size: LookSize.secondFont))
                        .foregroundStyle(LookColor.text(.secondary, on: .surface))
                        .accessibilityIdentifier(SettingsMarks.aboutLicence)
                }
            }
            ForEach(Array(about.credits.enumerated()), id: \.offset) { index, line in
                Text(verbatim: line)
                    .font(.system(size: LookSize.tagFont))
                    .foregroundStyle(LookColor.text(.tertiary, on: .surface))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(SettingsMarks.aboutCredit(index))
            }
        }
    }

    /// The version, then at the row's end the words beside the button, the bar and Cancel, or the button. Each
    /// identifier sits on its own element, so CI's driver reads that element's words alone.
    private var versionRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: about.version)
                .font(.system(size: LookSize.secondFont))
                .foregroundStyle(LookColor.text(.secondary, on: .surface))
                .accessibilityIdentifier(SettingsMarks.aboutVersion)
            Spacer(minLength: 8)
            if let beside = rows.beside {
                Text(verbatim: beside)
                    .font(.system(size: LookSize.secondFont))
                    .foregroundStyle(LookColor.text(.tertiary, on: .surface))
                    .accessibilityIdentifier(SettingsMarks.updateBeside)
            }
            if let progress = rows.progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .tint(LookColor.mark(.accent))
                    .frame(width: 160)
                    .accessibilityIdentifier(SettingsMarks.updateProgress)
            }
            if let cancel = rows.cancel {
                updateButton(cancel, mark: SettingsMarks.updateCancel)
            }
            if let button = rows.button {
                updateButton(button, mark: SettingsMarks.updateButton)
            }
        }
    }

    private func updateButton(_ button: UpdateRows.Button, mark: String) -> some View {
        Button { run(button.action) } label: { Text(verbatim: button.title) }
            .buttonStyle(LookButtonStyle(kind: .secondary))
            .disabled(!button.isEnabled)
            .accessibilityIdentifier(mark)
    }
}

/// One line under the version, in its tone, with Release Notes after it when the line has that link. The identifier
/// is on the words alone and the link has its own, so each reads its own words.
private struct UpdateLineView: View {
    let line: UpdateRows.Line
    let mark: String
    let run: (UpdateRows.Action) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: line.words)
                .font(.system(size: LookSize.secondFont))
                .foregroundStyle(LookColor.text(role, on: .surface))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(mark)
            if let link = line.link {
                Button { run(.releaseNotes) } label: {
                    Text(verbatim: link)
                        .font(.system(size: LookSize.secondFont))
                        .underline()
                        .foregroundStyle(LookColor.text(.warm, on: .surface))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(SettingsMarks.releaseNotes)
            }
        }
    }

    private var role: TextRole {
        switch line.tone {
        case .plain: .secondary
        case .problem: .cannot
        case .note: .tertiary
        }
    }
}
