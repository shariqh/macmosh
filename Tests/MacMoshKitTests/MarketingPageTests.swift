import Foundation
import Testing
@testable import MacMoshKit

/// The landing page, `marketing/index.html`. A sync outside this repository publishes `marketing/` at the latest published
/// release, so these checks hold the page to the version, to its own files and to the project's wording rules
/// (docs/releasing.md section 10).
private let marketing = repoRoot().appendingPathComponent("marketing")

private func page() throws -> String {
    try String(contentsOf: marketing.appendingPathComponent("index.html"), encoding: .utf8)
}

/// Every match of `pattern` in `text`, as the capture groups of each match (group 0 first).
private func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
        (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : ns.substring(with: range)
        }
    }
}

/// Each tag's name and its attributes, lowercased names, values as written.
private func tags(_ html: String) -> [(name: String, attributes: [String: String])] {
    matches(#"<([a-zA-Z][a-zA-Z0-9-]*)\b([^>]*)>"#, in: html).map { match in
        var attributes: [String: String] = [:]
        for attribute in matches(#"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*"([^"]*)""#, in: match[2]) {
            attributes[attribute[1].lowercased()] = attribute[2] }
        return (match[1].lowercased(), attributes)
    }
}

/// What a person reads: the text outside tags, scripts, styles and comments, plus every alt, aria-label and title.
private func readableText(_ html: String) -> String {
    var text = html
    for pattern in [#"<script\b[\s\S]*?</script>"#, #"<style\b[\s\S]*?</style>"#, #"<!--[\s\S]*?-->"#] {
        text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression) }
    text = text.replacingOccurrences(of: #"<[^>]*>"#, with: " ", options: .regularExpression)
    let attributes = tags(html).flatMap { tag in ["alt", "aria-label", "title", "content"].compactMap { tag.attributes[$0] } }
    return ([text] + attributes).joined(separator: " ")
        .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
}

private let repository = "https://github.com/shariqh/macmosh"
private let contact = "admin@bundleapps.io"

@Suite struct MarketingPageTests {
    /// The version pull request changes MacMoshKit's version and this line together, or this fails.
    @Test func theReleaseLineCarriesTheAppsVersion() throws {
        let html = try page()
        let line = try #require(matches(#"<div class="release-line">([\s\S]*?)</div>"#, in: html).first, "no release line")
        let versions = matches(#"<span class="version">([^<]*)</span>"#, in: line[1]).map { $0[1] }
        #expect(versions == ["v" + MacMoshInfo.version])
        #expect(line[1].contains("href=\"\(repository)/releases\""))
        // No other version number in the page's text, so none is left behind when the line changes.
        #expect(matches(#"\bv?\d+\.\d+\.\d+\b"#, in: readableText(html)).map { $0[0] } == ["v" + MacMoshInfo.version])
    }

    @Test func thePageLoadsNothingFromAnotherSite() throws {
        let html = try page()
        // Attributes that make the browser fetch something must name a file of the page's own.
        for tag in tags(html) {
            var fetched = ["src", "srcset", "poster", "data", "action", "formaction", "background"].compactMap { tag.attributes[$0] }
            if tag.name == "link", let href = tag.attributes["href"] { fetched.append(href) }
            if tag.name == "use", let href = tag.attributes["href"] ?? tag.attributes["xlink:href"] { fetched.append(href) }
            for value in fetched {
                #expect(!value.contains("://") && !value.hasPrefix("//") && !value.hasPrefix("data:text"), "<\(tag.name)> \(value)") }
            #expect(!["iframe", "embed", "object", "frame", "base"].contains(tag.name), "<\(tag.name)>")
            if tag.name == "script" { #expect(tag.attributes["src"] == nil && tag.attributes["type"] != "importmap") }
        }
        // CSS and scripts: no outside stylesheet, font, picture or request.
        for word in ["@import", "fetch(", "import(", "XMLHttpRequest", "WebSocket", "EventSource", "sendBeacon", "@font-face"] {
            #expect(!html.contains(word), "\(word)") }
        for url in matches(#"url\(\s*['"]?([^'")]*)"#, in: html) {
            #expect(!url[1].contains("://") && !url[1].hasPrefix("//"), "url(\(url[1]))") }
        // Absolute addresses: only the repository's pages, as links a person clicks or text, and the SVG namespace.
        for url in matches(#"[a-zA-Z][a-zA-Z0-9+.-]*://[^\s"'<>)]+"#, in: html).map({ $0[0] }) {
            #expect(url.hasPrefix(repository) || url == "http://www.w3.org/2000/svg", "\(url)") }
        for tag in tags(html) {
            guard let href = tag.attributes["href"], href.contains(":") else { continue }
            #expect(tag.name == "a" || (tag.name == "svg" && href == "http://www.w3.org/2000/svg"), "<\(tag.name) href=\(href)>")
            #expect(href.hasPrefix(repository) || href == "mailto:\(contact)", "\(href)") }
    }

    /// Every file the page names is under marketing/, so publishing the folder publishes the whole page, and every
    /// link inside the page lands on an element.
    @Test func everyFileAndAnchorThePageNamesExists() throws {
        let html = try page()
        let ids = Set(matches(#"\bid="([^"]+)""#, in: html).map { $0[1] })
        let root = marketing.standardizedFileURL.path + "/"
        var files = 0
        for tag in tags(html) {
            var values = ["src", "href"].compactMap { tag.attributes[$0] }
            if let srcset = tag.attributes["srcset"] {
                values += srcset.split(separator: ",").compactMap { $0.split(separator: " ").first.map(String.init) } }
            for value in values where !value.contains(":") {
                if value.hasPrefix("#") {
                    #expect(value == "#" ? false : ids.contains(String(value.dropFirst())), "\(value)"); continue }
                let file = marketing.appendingPathComponent(value).standardizedFileURL
                #expect(file.path.hasPrefix(root), "\(value) is outside marketing/")
                #expect(FileManager.default.fileExists(atPath: file.path), "\(value) is missing")
                files += 1 } }
        #expect(files >= 6)
    }

    /// The pictures are the README's own screenshots and the app's own icon, byte for byte, so a re-taken picture fails
    /// here until the page carries it too.
    @Test func thePicturesAreTheRepositorysOwn() throws {
        let pairs = ["images/window-light.png": "docs/images/window-light.png", "images/window-dark.png": "docs/images/window-dark.png",
                     "images/settings-light.png": "docs/images/settings-light.png", "images/settings-dark.png": "docs/images/settings-dark.png",
                     "images/icon-64.png": "App/AppIcon.iconset/icon_32x32@2x.png",
                     "images/icon-256.png": "App/AppIcon.iconset/icon_128x128@2x.png"]
        for (copy, original) in pairs {
            let copied = try Data(contentsOf: marketing.appendingPathComponent(copy))
            #expect(copied == (try Data(contentsOf: repoRoot().appendingPathComponent(original))), "\(copy)") }
        let html = try page()
        for name in ["window", "settings"] {
            #expect(html.contains("src=\"images/\(name)-light.png\"") && html.contains("src=\"images/\(name)-dark.png\""), "\(name)") }
        #expect(readableText(html).contains("made-up sample data"))
    }

    @Test func thePageHoldsTheContactAndTheProjectsCredits() throws {
        let html = try page()
        #expect(html.contains("href=\"mailto:\(contact)\""))
        #expect(readableText(html).contains(contact))
        for line in ["Mac and macOS are trademarks of Apple Inc., registered in the U.S. and other countries and regions.",
                     "MacMosh is an independent project, not affiliated with Apple or with the mosh project."] {
            #expect(readableText(html).contains(line), "\(line)") }
        #expect(html.contains("href=\"\(repository)/blob/main/LICENSE\""))
    }

    /// The wording rules: "remote Mac", never the old word; no Intel Macs; Homebrew never as a way to install MacMosh;
    /// no store and no automatic updates.
    @Test func thePageKeepsTheWordingRules() throws {
        let html = try page()
        let text = readableText(html)
        #expect(!html.lowercased().contains("workhorse"))
        for pattern in [#"\bIntel\b"#, #"App Store"#, #"\bcask\b"#, #"\btap\b"#, #"brew install (--cask )?macmosh"#,
                        #"(install|get|download) MacMosh (with|from|using|through) Homebrew"#, #"automatic update"#] {
            #expect(matches(pattern, in: text, options: [.caseInsensitive]).isEmpty, "\(pattern)") }
        #expect(text.contains("remote Mac"))
        #expect(!text.contains("!"))
    }

    /// Homebrew is optional on both Macs: MacMosh gets mosh and tmux itself where it is not installed (#261).
    @Test func homebrewIsOptional() throws {
        let html = try page()
        let text = readableText(html)
        let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
        let sentences = ["Where it is installed, MacMosh uses it to install mosh and tmux. Without it, MacMosh gets them itself.",
                         "Its tab installs mosh and tmux, with Homebrew where the Mac has it, and puts MacMosh's small script "
                            + "and its login agent on the remote Mac."]
        #expect(html.contains("<dt>Homebrew<small>Optional</small></dt>"))
        for sentence in sentences {
            #expect(text.contains(sentence), "\(sentence)")
            #expect(readme.contains(sentence), "\(sentence)") }
        #expect(!text.contains("The package manager mosh and tmux come from"))
        #expect(!readme.lowercased().contains("the package manager mosh and tmux come from"))
    }

    /// The page sends people to the disk image, and no longer to the zip.
    @Test func theLandingPageOffersTheDiskImage() throws {
        let text = readableText(try page())
        #expect(text.contains("The release is a disk image of the signed app, notarized by Apple, with a SHA-256 checksum file beside it."))
        #expect(text.contains("Download the disk image, open it and drag MacMosh to Applications."))
        #expect(!text.contains("The release is a zip"))
        #expect(!text.contains("Download the zip"))
    }

    /// The README's Install lines send people to the disk image, and no longer to the zip.
    @Test func theReadmeOffersTheDiskImage() throws {
        let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
        #expect(readme.contains("Download the disk image from the [latest release]("))
        #expect(readme.contains("open it and drag MacMosh to Applications. The app is signed and notarized."))
        #expect(readme.contains("file beside it and run `shasum -a 256 -c` on that file."))
        #expect(!readme.contains("Download the zip"))
    }

    /// The README's Remove MacMosh section names the Settings button as the app says it, every path the removal tab
    /// lists for the remote Mac, and the files on the daily Mac that nothing else removes.
    @Test func theReadmeSaysHowToRemoveMacMosh() throws {
        let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
        #expect(readme.contains("## Remove MacMosh"))
        #expect(readme.contains("`\(SettingsWords.removeMacMosh)`"))
        for item in Removal.whatIsRemoved {
            let path = item.split(separator: " ").first { $0.hasPrefix("~/") }.map(String.init) ?? item
            #expect(readme.contains("`\(path)`"), "\(item)")
        }
        #expect(readme.contains("`~/Library/Application Support/MacMosh`"))
        #expect(readme.contains("`~/.ssh/macmosh_ed25519`"))
        #expect(readme.contains("`~/.ssh/macmosh_ed25519.pub`"))
    }

    /// The README's security notes say, once, what MacMosh's key without a passphrase means (design 10).
    @Test func theReadmeSaysTheKeyHasNoPassphraseOnce() throws {
        let readme = try String(contentsOf: repoRoot().appendingPathComponent("README.md"), encoding: .utf8)
        let sentence = "MacMosh's own ssh key has no passphrase, so anyone who can use your account on the daily Mac "
            + "can open a shell on the remote Mac."
        #expect(readme.contains("## Security and privacy"))
        #expect(readme.components(separatedBy: sentence).count - 1 == 1)
        #expect(!readme.contains("No update check"))
    }

    /// The same skeleton as Agent Inbox's page: a title, one h1, a skip link, light appearance unless the scoutTheme
    /// parameter asks for dark, chosen before paint, and a footer button that switches it.
    @Test func thePageHasAgentInboxsSkeleton() throws {
        let html = try page()
        #expect(html.hasPrefix("<!doctype html>\n<html lang=\"en\" data-theme=\"light\">"))
        #expect(matches(#"<title>MacMosh — [^<]+</title>"#, in: html).count == 1)
        #expect(matches(#"<h1\b"#, in: html).count == 1)
        #expect(html.contains("<a class=\"skip-link\" href=\"#main\">"))
        #expect(html.contains("<main id=\"main\""))
        #expect(html.contains("get(\"scoutTheme\") === \"dark\" ? \"dark\" : \"light\""))
        #expect(!html.contains("prefers-color-scheme"))
        #expect(html.contains("id=\"theme-toggle\""))
        for part in ["prefers-reduced-motion", ":focus-visible", "@media (max-width: 640px)", "minmax(0, 1fr)"] {
            #expect(html.contains(part), "\(part)") }
        #expect(matches(#"<details class="faq-item">"#, in: html).count == 6)
    }
}
