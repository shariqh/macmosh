import Foundation

/// Where a desk's name goes in a command line, so that a name that starts with a dash is read as a name and not
/// as an option (issue #155). Such names have been refused for new desks since #150, but older desks keep them.
/// Every other name goes exactly where it went before.
public enum DeskArguments {
    /// A `macmosh` command line: `prefix`, the desk, then `options`. `macmosh` reads any word that starts with `-` as
    /// an option, and every word after `--` as a positional argument (swift-argument-parser 1.8.2,
    /// Documentation.docc/Articles/DeclaringArguments.md: "Any input after the `--` terminator is automatically
    /// treated as positional input"). So for such a name the options come first, then `--`, then the name.
    public static func macmosh(_ prefix: [String], desk name: String, options: [String] = []) -> [String] {
        name.hasPrefix("-") ? prefix + options + ["--", name] : prefix + [name] + options
    }

    /// The desk and the options of `words`, the part of a `macmosh` line that `macmosh(_:desk:options:)` put after
    /// its prefix. nil when there is no desk, or when `--` is anywhere but just before the last word.
    static func read(_ words: [String]) -> (desk: String, options: [String])? {
        if let end = words.firstIndex(of: "--") {
            guard end == words.count - 2 else { return nil }
            return (words[end + 1], Array(words[..<end]))
        }
        guard let first = words.first else { return nil }
        return (first, Array(words.dropFirst()))
    }

    /// The desk's name as the script's `desk-remove` and `attach` take it, after their options. Every version of
    /// the script reads a word that starts with `--` as an option there; from 0.15.0 on, every word after `--` is
    /// a name. A name with one leading dash and no second one is a name to every version, so it goes as it is,
    /// and a script older than 0.15.0, which refuses `--`, keeps working for it. The script's other desk commands
    /// read their words by place, so they take any name as it is.
    public static func script(_ name: String) -> [String] {
        name.hasPrefix("--") ? ["--", name] : [name]
    }
}
