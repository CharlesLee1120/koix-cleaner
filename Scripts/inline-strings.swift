// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Extracts the inline `KXText("中文", "English")` / `KXLocalized(...)` pairs from the
// Swift sources and maintains a language's `Inline.strings` table, the one
// `KXText` looks up for languages other than Simplified Chinese and English.
// The table key is the Simplified Chinese text, or "中文|context" for a call with
// `context: "…"` (used where the same Chinese text needs different translations).
// See Shared/KXLanguage.swift.
//
// Usage (from anywhere; paths are relative to the repository):
//   swift Scripts/inline-strings.swift update <lang>   create or update Shared/Resources/<lang>.lproj/Inline.strings
//   swift Scripts/inline-strings.swift check <lang>    report missing and obsolete entries; exit 1 if any
//   swift Scripts/inline-strings.swift list            print every pair as TSV: zh, en, locations
//
// `update` keeps existing translations, adds new strings with the English text as
// a placeholder value, and drops strings no longer in the code. An entry whose
// value still equals the English text counts as untranslated (the app shows
// English for it either way).
//
// zh-Hant is different: its Inline.strings only holds corrections to the automatic
// Simplified → Traditional conversion, so `update zh-Hant` adds nothing and only
// drops obsolete entries, and `check zh-Hant` only reports obsolete entries.

import Foundation

// MARK: - Paths

let repoRoot = URL(fileURLWithPath: #filePath, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    .standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent()
let sourceFolders = ["KoiXCleaner", "KoiXCleanerHelper", "Shared"]
let callNames: Set<String> = ["KXText", "KXLocalized"]
let ignoreMarker = "inline-strings: ignore"

func inlineTableURL(_ lang: String) -> URL {
    repoRoot.appendingPathComponent("Shared/Resources/\(lang).lproj/Inline.strings")
}

// MARK: - Model

struct Location: CustomStringConvertible {
    let file: String
    let line: Int
    var description: String { "\(file):\(line)" }
}

struct Pair {
    /// The Inline.strings key: the Chinese text, plus "|context" when the call has one.
    let key: String
    var en: String
    var locations: [Location]
}

struct Extraction {
    var pairs: [Pair] = []
    var index: [String: Int] = [:]
    /// Calls whose arguments are not plain string literals: they cannot have a table entry.
    var dynamicCalls: [Location] = []
    /// Same key with different English text; one translation serves all of them.
    var conflicts: [(key: String, en: [String], locations: [Location])] = []

    mutating func add(key: String, en: String, at location: Location) {
        if let i = index[key] {
            if pairs[i].en != en, !conflicts.contains(where: { $0.key == key && $0.en.contains(en) }) {
                if let c = conflicts.firstIndex(where: { $0.key == key }) {
                    conflicts[c].en.append(en)
                    conflicts[c].locations.append(location)
                } else {
                    conflicts.append((key, [pairs[i].en, en], [pairs[i].locations[0], location]))
                }
            }
            pairs[i].locations.append(location)
        } else {
            index[key] = pairs.count
            pairs.append(Pair(key: key, en: en, locations: [location]))
        }
    }
}

// MARK: - Swift lexing

/// A minimal Swift scanner: enough to skip comments and string literals and to
/// read the string-literal arguments of `KXText(...)` calls.
struct Scanner {
    let chars: [Character]
    var pos = 0
    var line: Int
    /// Code inside `\( … )` of the string literals read so far, with its starting line.
    /// It is scanned separately, since calls can sit inside an interpolation.
    var interpolations: [(code: String, line: Int)] = []

    init(_ text: String, line: Int = 1) {
        chars = Array(text)
        self.line = line
    }

    var atEnd: Bool { pos >= chars.count }
    func peek(_ offset: Int = 0) -> Character? { pos + offset < chars.count ? chars[pos + offset] : nil }

    mutating func advance() {
        if chars[pos] == "\n" { line += 1 }
        pos += 1
    }

    func starts(with s: String) -> Bool {
        var i = pos
        for c in s {
            guard i < chars.count, chars[i] == c else { return false }
            i += 1
        }
        return true
    }

    /// Skips whitespace and comments (line, block, nested block).
    mutating func skipTrivia() {
        while !atEnd {
            if let c = peek(), c.isWhitespace { advance(); continue }
            if starts(with: "//") {
                while !atEnd && peek() != "\n" { advance() }
                continue
            }
            if starts(with: "/*") {
                var depth = 0
                repeat {
                    if starts(with: "/*") { depth += 1; advance(); advance() }
                    else if starts(with: "*/") { depth -= 1; advance(); advance() }
                    else { advance() }
                } while depth > 0 && !atEnd
                continue
            }
            break
        }
    }

    /// True if a string literal (plain, multi-line or raw) starts here.
    func atStringLiteral() -> Bool {
        var i = pos
        while i < chars.count, chars[i] == "#" { i += 1 }
        return i < chars.count && chars[i] == "\""
    }

    /// Reads a string literal. Returns its value, or nil when it has interpolation.
    mutating func readStringLiteral() -> String? {
        var hashes = 0
        while peek() == "#" { hashes += 1; advance() }
        let multiline = starts(with: "\"\"\"")
        let quote = multiline ? 3 : 1
        for _ in 0..<quote { advance() }
        let closing = String(repeating: "\"", count: quote) + String(repeating: "#", count: hashes)
        let escape = "\\" + String(repeating: "#", count: hashes)
        var value = ""
        var interpolated = false
        while !atEnd {
            if starts(with: closing) {
                for _ in 0..<closing.count { advance() }
                break
            }
            if starts(with: escape) {
                for _ in 0..<escape.count { advance() }
                guard let c = peek() else { break }
                advance()
                switch c {
                case "n": value.append("\n")
                case "t": value.append("\t")
                case "r": value.append("\r")
                case "0": value.append("\0")
                case "\"", "'", "\\": value.append(c)
                case "u":
                    advance() // {
                    var hex = ""
                    while let h = peek(), h != "}" { hex.append(h); advance() }
                    advance() // }
                    if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) { value.unicodeScalars.append(scalar) }
                case "(":
                    interpolated = true
                    let start = pos, startLine = line, captured = interpolations.count
                    var depth = 1
                    while !atEnd && depth > 0 {
                        if atStringLiteral() { _ = readStringLiteral(); continue }
                        if peek() == "(" { depth += 1 } else if peek() == ")" { depth -= 1 }
                        advance()
                    }
                    // Nested literals are part of this code and get scanned with it.
                    interpolations.removeSubrange(captured...)
                    interpolations.append((String(chars[start..<max(start, pos - 1)]), startLine))
                case "\n": // line continuation in a multi-line literal
                    break
                default:
                    value.append("\\"); value.append(c)
                }
                continue
            }
            value.append(chars[pos])
            advance()
        }
        if multiline {
            // Drop the newline after the opening delimiter and the indentation of the closing one.
            var lines = value.components(separatedBy: "\n")
            if lines.first?.isEmpty == true { lines.removeFirst() }
            let indent = lines.last.map { $0.prefix { $0 == " " || $0 == "\t" }.count } ?? 0
            if lines.last?.allSatisfy({ $0 == " " || $0 == "\t" }) == true { lines.removeLast() }
            value = lines.map { String($0.dropFirst(min(indent, $0.prefix { $0 == " " || $0 == "\t" }.count))) }
                .joined(separator: "\n")
        }
        return interpolated ? nil : value
    }

    /// Reads one argument made only of string literals joined by `+`.
    /// Returns nil (with the position unchanged as far as the caller cares) for anything else.
    mutating func readLiteralArgument() -> String? {
        var result = ""
        while true {
            skipTrivia()
            guard atStringLiteral(), let part = readStringLiteral() else { return nil }
            result += part
            skipTrivia()
            if peek() == "+" { advance(); continue }
            return result
        }
    }
}

func extract(from text: String, file: String, line: Int = 1, into extraction: inout Extraction) {
    var s = Scanner(text, line: line)
    var previousWord = ""
    // Lines marked `inline-strings: ignore`, such as wrappers that forward their parameters.
    let ignoredLines = Set(text.components(separatedBy: "\n").enumerated()
        .filter { $0.element.contains(ignoreMarker) }.map { $0.offset + line })
    defer {
        for (code, line) in s.interpolations { extract(from: code, file: file, line: line, into: &extraction) }
    }
    while !s.atEnd {
        if s.starts(with: "//") || s.starts(with: "/*") { s.skipTrivia(); continue }
        if s.atStringLiteral() { _ = s.readStringLiteral(); continue }
        guard let c = s.peek() else { break }
        guard c.isLetter || c == "_" else { s.advance(); continue }

        var word = ""
        let line = s.line
        while let w = s.peek(), w.isLetter || w.isNumber || w == "_" { word.append(w); s.advance() }
        defer { previousWord = word }
        guard callNames.contains(word), previousWord != "func" else { continue }
        s.skipTrivia()
        guard s.peek() == "(" else { continue }
        s.advance()

        let location = Location(file: file, line: line)
        if ignoredLines.contains(line) { continue }
        guard let zh = s.readLiteralArgument(), s.peek() == "," else {
            extraction.dynamicCalls.append(location)
            continue
        }
        s.advance()
        guard let en = s.readLiteralArgument() else {
            extraction.dynamicCalls.append(location)
            continue
        }
        var key = zh
        if s.peek() == "," {
            // Optional `context: "…"`.
            s.advance()
            s.skipTrivia()
            var label = ""
            while let w = s.peek(), w.isLetter { label.append(w); s.advance() }
            s.skipTrivia()
            guard label == "context", s.peek() == ":" else {
                extraction.dynamicCalls.append(location)
                continue
            }
            s.advance()
            guard let context = s.readLiteralArgument() else {
                extraction.dynamicCalls.append(location)
                continue
            }
            key = "\(zh)|\(context)"
        }
        guard s.peek() == ")" else {
            extraction.dynamicCalls.append(location)
            continue
        }
        s.advance()
        extraction.add(key: key, en: en, at: location)
    }
}

func extractAll() -> Extraction {
    var extraction = Extraction()
    let fm = FileManager.default
    for folder in sourceFolders {
        let base = repoRoot.appendingPathComponent(folder)
        guard let walker = fm.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
        let files = walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .sorted { $0.path < $1.path }
        for url in files {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = String(url.standardizedFileURL.path.dropFirst(repoRoot.path.count + 1))
            extract(from: text, file: relative, into: &extraction)
        }
    }
    return extraction
}

// MARK: - .strings files

func readTable(_ url: URL) -> [String: String] {
    guard let data = try? Data(contentsOf: url) else { return [:] }
    do {
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] ?? [:]
    } catch {
        fail("cannot parse \(url.path): \(error.localizedDescription)")
    }
}

func quoted(_ s: String) -> String {
    var out = "\""
    for c in s {
        switch c {
        case "\\": out += "\\\\"
        case "\"": out += "\\\""
        case "\n": out += "\\n"
        case "\t": out += "\\t"
        case "\r": out += "\\r"
        default: out.append(c)
        }
    }
    return out + "\""
}

func comment(_ s: String) -> String {
    s.replacingOccurrences(of: "*/", with: "* /").replacingOccurrences(of: "\n", with: "\\n")
}

func render(lang: String, entries: [(pair: Pair, value: String)], overridesOnly: Bool) -> String {
    var out = """
    /* Inline strings for \(lang): translations of KXText("中文", "English") calls, keyed by the Chinese text
       ("中文|context" for calls with a context).
       Maintained by Scripts/inline-strings.swift: run `swift Scripts/inline-strings.swift update \(lang)`
       after adding or changing KXText calls.\n
    """
    out += overridesOnly
        ? "   Corrections only: strings not listed here are converted from Simplified Chinese automatically. */\n"
        : "   Values still equal to the English text are untranslated; the app shows English for them. */\n"
    for (pair, value) in entries {
        let places = pair.locations.prefix(3).map(\.description).joined(separator: ", ")
            + (pair.locations.count > 3 ? ", +\(pair.locations.count - 3)" : "")
        out += "\n/* \(comment(places))\n   en: \(comment(pair.en)) */\n\(quoted(pair.key)) = \(quoted(value));\n"
    }
    return out
}

// MARK: - Commands

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(2)
}

func reportWarnings(_ x: Extraction) {
    for loc in x.dynamicCalls {
        print("warning: \(loc): KXText argument is not a plain string literal (interpolation or a variable); it cannot be translated through Inline.strings. Use String(format: KXText(\"… %@\", \"… %@\"), value) instead.")
    }
    for c in x.conflicts {
        print("warning: \(quoted(c.key)) has different English texts (\(c.en.map(quoted).joined(separator: " / "))) at \(c.locations.map(\.description).joined(separator: ", ")); one translation is used for all of them. Add `context: \"…\"` to the calls that need their own translation.")
    }
}

func run(command: String, lang: String?) {
    let x = extractAll()
    if command == "list" {
        print("key\ten\tlocations")
        for p in x.pairs {
            print([p.key, p.en, p.locations.map(\.description).joined(separator: ", ")]
                .map { $0.replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "\\n") }
                .joined(separator: "\t"))
        }
        FileHandle.standardError.write(Data("\(x.pairs.count) strings, \(x.dynamicCalls.count) calls skipped\n".utf8))
        return
    }

    guard let lang else { fail("missing language, e.g. `\(command) ja`") }
    guard lang != "zh-Hans", lang != "en" else {
        fail("\(lang) does not use Inline.strings: KXText returns its own argument for it")
    }
    let overridesOnly = lang == "zh-Hant"
    let url = inlineTableURL(lang)
    let existing = readTable(url)
    let codeKeys = Set(x.pairs.map(\.key))
    let obsolete = existing.keys.filter { !codeKeys.contains($0) }.sorted()
    let missing = overridesOnly ? [] : x.pairs.filter { existing[$0.key] == nil }
    let entries: [(pair: Pair, value: String)] = x.pairs.compactMap { pair in
        if let value = existing[pair.key] { return (pair, value) }
        return overridesOnly ? nil : (pair, pair.en)
    }
    let untranslated = overridesOnly ? 0 : entries.filter { $0.value == $0.pair.en }.count

    reportWarnings(x)
    for key in obsolete { print("obsolete: \(quoted(key)) is no longer used by any KXText call") }
    if command == "check" {
        for p in missing { print("missing: \(quoted(p.key)) (\(p.locations[0]))") }
    }
    let summary = overridesOnly
        ? "\(lang): \(entries.count) corrections, \(obsolete.count) obsolete"
        : "\(lang): \(x.pairs.count) strings, \(entries.count - untranslated) translated, \(untranslated) untranslated, \(missing.count) new, \(obsolete.count) obsolete"

    switch command {
    case "check":
        print(summary)
        exit(missing.isEmpty && obsolete.isEmpty ? 0 : 1)
    case "update":
        let text = render(lang: lang, entries: entries, overridesOnly: overridesOnly)
        if overridesOnly && obsolete.isEmpty {
            print(summary + " (unchanged)")
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            fail("cannot write \(url.path): \(error.localizedDescription)")
        }
        print(summary + " → \(url.path.dropFirst(repoRoot.path.count + 1))")
    default:
        fail("unknown command \(command)")
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first, ["update", "check", "list"].contains(command) else {
    print("""
    usage: swift Scripts/inline-strings.swift update <lang>   create or update Shared/Resources/<lang>.lproj/Inline.strings
           swift Scripts/inline-strings.swift check <lang>    report missing and obsolete entries (exit 1 if any)
           swift Scripts/inline-strings.swift list            print all KXText pairs as TSV
    """)
    exit(args.isEmpty ? 0 : 2)
}
run(command: command, lang: args.count > 1 ? args[1] : nil)
