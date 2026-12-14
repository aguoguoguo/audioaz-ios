import Foundation

enum EbookBlockKind: Equatable, Sendable {
    case heading(level: Int)
    case paragraph
    case quote
    case divider
}

struct EbookBlock: Identifiable, Equatable, Sendable {
    let id: Int
    let kind: EbookBlockKind
    let text: String
}

enum EbookHTMLParser {
    /// Parses AudioAZ ebook chapter HTML into structured, cleanly rendered text blocks.
    static func parse(_ html: String) -> [EbookBlock] {
        var blocks: [EbookBlock] = []
        var nextId = 0

        // Normalize newlines
        let normalized = html
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Match block-level tags: h1-h6, p, blockquote, li, hr
        let pattern = #"(?is)<(h[1-6]|p|blockquote|li)\b[^>]*>(.*?)</\1>|<hr\b[^>]*/?>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            let fallback = cleanInlineHTML(normalized)
            return fallback.isEmpty ? [] : [EbookBlock(id: 0, kind: .paragraph, text: fallback)]
        }

        let ns = normalized as NSString
        let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))

        for match in matches {
            let fullMatch = ns.substring(with: match.range)
            if fullMatch.lowercased().hasPrefix("<hr") {
                blocks.append(EbookBlock(id: nextId, kind: .divider, text: ""))
                nextId += 1
                continue
            }

            guard match.numberOfRanges >= 3 else { continue }
            let tag = ns.substring(with: match.range(at: 1)).lowercased()
            let inner = ns.substring(with: match.range(at: 2))
            let cleaned = cleanInlineHTML(inner)
            guard !cleaned.isEmpty else { continue }

            let kind: EbookBlockKind
            if tag.hasPrefix("h"), let level = Int(tag.dropFirst()) {
                kind = .heading(level: level)
            } else if tag == "blockquote" {
                kind = .quote
            } else {
                kind = .paragraph
            }

            blocks.append(EbookBlock(id: nextId, kind: kind, text: cleaned))
            nextId += 1
        }

        if blocks.isEmpty {
            let fallback = cleanInlineHTML(normalized)
            if !fallback.isEmpty {
                blocks.append(EbookBlock(id: 0, kind: .paragraph, text: fallback))
            }
        }

        return blocks
    }

    static func cleanInlineHTML(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = decodeEntities(text)
        // Collapse excessive whitespace while preserving intentional line breaks
        let lines = text
            .components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func decodeEntities(_ input: String) -> String {
        var s = input
        let named: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&hellip;", "…"),
            ("&lsquo;", "\u{2018}"),
            ("&rsquo;", "\u{2019}"),
            ("&ldquo;", "\u{201C}"),
            ("&rdquo;", "\u{201D}"),
        ]
        for (entity, replacement) in named {
            s = s.replacingOccurrences(of: entity, with: replacement)
        }

        // Numeric entities &#1234; and &#x1F600;
        let numericPattern = #"&#(?:x([0-9A-Fa-f]+)|([0-9]+));"#
        if let regex = try? NSRegularExpression(pattern: numericPattern) {
            let ns = s as NSString
            let matches = regex.matches(in: s, range: NSRange(location: 0, length: ns.length))
            var result = s
            for match in matches.reversed() {
                var scalarValue: UInt32?
                if match.range(at: 1).location != NSNotFound {
                    let hex = ns.substring(with: match.range(at: 1))
                    scalarValue = UInt32(hex, radix: 16)
                } else if match.range(at: 2).location != NSNotFound {
                    let dec = ns.substring(with: match.range(at: 2))
                    scalarValue = UInt32(dec, radix: 10)
                }
                if let val = scalarValue, let scalar = UnicodeScalar(val),
                   let swiftRange = Range(match.range, in: result) {
                    result.replaceSubrange(swiftRange, with: String(scalar))
                }
            }
            s = result
        }
        return s
    }
}
