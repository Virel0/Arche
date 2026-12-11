import UIKit

/// A chapter ready to lay out: its opener (art, epigraph) split from its body text.
nonisolated struct BookChapter: Sendable {
    let index: Int
    let title: String
    let href: String
    let words: Int
    let opener: Opener?
    /// Body blocks after the opener. Typeset per style, so it is kept raw.
    let body: [ChapterContent.Block]
    let mood: Mood
    /// Plain body text, for the mood estimate and for "where you left off".
    let plainText: String

    struct Opener: Sendable {
        var art: String?
        var artAspect: CGFloat?
        var subtitle: String?
        var epigraph: [String] = []
    }

    static let italicOn: Character = "\u{1}"
    static let italicOff: Character = "\u{2}"

    /// Splits off the chapter's opening furniture. Books mark this differently
    /// (one book: epigraph, art, number; another: a heading), so this reads
    /// the first few blocks and stops at the first real paragraph.
    nonisolated static func make(index: Int, toc: BookManifest.Chapter, content: ChapterContent) -> BookChapter {
        var opener = Opener()
        var sawMarker = false
        var i = 0
        let blocks = content.blocks
        let title = toc.title.lowercased()

        scan: while i < min(blocks.count, 10) {
            let block = blocks[i]
            switch block.t {
            case "break":
                break
            case "img":
                if opener.art == nil, let src = block.src {
                    opener.art = src
                    if let w = block.w, let h = block.h, h > 0 { opener.artAspect = CGFloat(w) / CGFloat(h) }
                }
                sawMarker = true
            case "h":
                sawMarker = true
            default:
                let text = clean(block.x ?? "")
                let isNumberOrTitle = text.count <= 30 && (text.lowercased() == title || Int(text) != nil)
                let isSubtitle = sawMarker && text.count < 40 && text == text.uppercased()
                    && !(text.last.map { ".!?”\"".contains($0) } ?? false)
                if isNumberOrTitle {
                    sawMarker = true
                } else if isSubtitle {
                    opener.subtitle = text.capitalized
                } else if !sawMarker, text.count < 500 {
                    opener.epigraph.append(block.x ?? "")
                } else {
                    break scan
                }
            }
            i += 1
        }
        if !sawMarker {
            // No marker: what looked like an epigraph was the body. Start over.
            opener.epigraph = []
            i = 0
        }

        let body = Array(blocks[i...])
        let plain = body.compactMap { $0.x.map(clean) }.joined(separator: "\n")
        let hasOpener = toc.title.lowercased() != "front matter"
        return BookChapter(index: index, title: toc.title, href: toc.href, words: toc.words,
                           opener: hasOpener ? opener : nil, body: body,
                           mood: MoodEstimate.estimate(plain), plainText: plain)
    }

    nonisolated static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: String(italicOn), with: "").replacingOccurrences(of: String(italicOff), with: "")
    }

    /// Chapter names as a reader expects them: "Chapter 2", not "2".
    var displayTitle: String { Int(title) != nil ? "Chapter \(title)" : title }
}

/// Turns body blocks into typeset text for one style.
struct Typesetter {
    let font: UIFont
    let leading: CGFloat
    let justify: Bool
    let color: UIColor
    let muted: UIColor
    let maxImageSize: CGSize
    let images: [String: UIImage]

    func typeset(_ blocks: [ChapterContent.Block]) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var indentNext = false
        var first = true
        for block in blocks {
            switch block.t {
            case "p", "h":
                guard let raw = block.x, !raw.isEmpty else { continue }
                let para = paragraph(raw, indent: indentNext && block.t == "p", leadIn: first, heading: block.t == "h")
                if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: para.attributes(at: 0, effectiveRange: nil))) }
                out.append(para)
                indentNext = block.t == "p"
                first = false
            case "img":
                guard let src = block.src, let image = images[src] else { continue }
                if out.length > 0 { out.append(NSAttributedString(string: "\n")) }
                out.append(imageParagraph(image))
                indentNext = false
            case "break":
                if out.length == 0 { continue }
                out.append(NSAttributedString(string: "\n"))
                out.append(sceneBreak())
                indentNext = false
                first = true
            default:
                continue
            }
        }
        return out
    }

    private func style(indent: Bool, center: Bool = false, spacingBefore: CGFloat = 0) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        // Settings speak in multiples of the type size; the font's own line height is ~1.2 of that.
        p.lineHeightMultiple = leading / 1.2
        p.alignment = center ? .center : (justify ? .justified : .natural)
        p.hyphenationFactor = justify ? 0.9 : 0.3
        p.firstLineHeadIndent = indent ? font.pointSize * 1.3 : 0
        p.paragraphSpacingBefore = spacingBefore
        p.lineBreakStrategy = .pushOut
        return p
    }

    private func paragraph(_ raw: String, indent: Bool, leadIn: Bool, heading: Bool) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [
            .font: heading ? font.withTraits(.traitBold) : font,
            .foregroundColor: color,
            .paragraphStyle: style(indent: indent, center: heading, spacingBefore: heading ? font.pointSize : 0),
        ]
        let out = NSMutableAttributedString()
        var italic = false
        var run = ""
        func flush() {
            guard !run.isEmpty else { return }
            var attrs = base
            if italic, let font = attrs[.font] as? UIFont { attrs[.font] = font.withTraits(.traitItalic) }
            out.append(NSAttributedString(string: run, attributes: attrs))
            run = ""
        }
        for ch in raw {
            if ch == BookChapter.italicOn { flush(); italic = true }
            else if ch == BookChapter.italicOff { flush(); italic = false }
            else { run.append(ch) }
        }
        flush()
        if leadIn && !heading { applySmallCapsLeadIn(out) }
        return out
    }

    /// Print books open chapters with the first words in capitals ("IT WAS LATE when the bell rang").
    /// Shown as real small caps, which read as calmer than shouted capitals.
    private func applySmallCapsLeadIn(_ text: NSMutableAttributedString) {
        let s = text.string as NSString
        var end = 0
        var letters = 0
        s.enumerateSubstrings(in: NSRange(location: 0, length: min(s.length, 80)), options: .byWords) { word, range, _, stop in
            guard let word, word == word.uppercased(), word.rangeOfCharacter(from: .lowercaseLetters) == nil,
                  word.rangeOfCharacter(from: .letters) != nil else { stop.pointee = true; return }
            end = range.location + range.length
            letters += word.count
        }
        guard letters >= 4, end > 1 else { return }
        // Most reading faces (Charter included) have no true small caps, so set the capitals
        // smaller and spaced, the way typesetters fake them.
        let range = NSRange(location: 1, length: end - 1)
        let caps = font.withSize(font.pointSize * 0.8)
        text.addAttribute(.font, value: caps, range: range)
        text.addAttribute(.kern, value: font.pointSize * 0.06, range: NSRange(location: 0, length: end))
    }

    private func imageParagraph(_ image: UIImage) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = image
        let scale = min(maxImageSize.width / image.size.width, maxImageSize.height / image.size.height, 1.0 * maxImageSize.width / image.size.width)
        attachment.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        let out = NSMutableAttributedString(attachment: attachment)
        out.addAttribute(.paragraphStyle, value: style(indent: false, center: true, spacingBefore: font.pointSize * 0.5), range: NSRange(location: 0, length: out.length))
        return out
    }

    private func sceneBreak() -> NSAttributedString {
        NSAttributedString(string: "⁂", attributes: [
            .font: font, .foregroundColor: muted,
            .paragraphStyle: style(indent: false, center: true, spacingBefore: font.pointSize * 0.6),
        ])
    }
}

extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let d = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(traits)) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }
}
