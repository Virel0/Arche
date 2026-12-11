import UIKit

/// One chapter laid out into pages with TextKit: one text container per page, all sharing
/// one layout manager, so a paragraph that runs across pages keeps its indent and hyphens.
final class ChapterLayout {
    let chapter: BookChapter
    let storage: NSTextStorage
    let manager = NSLayoutManager()
    private(set) var containers: [NSTextContainer] = []
    let textSize: CGSize

    var pageCount: Int { containers.count }
    var length: Int { storage.length }

    init(chapter: BookChapter, text: NSAttributedString, textSize: CGSize) {
        self.chapter = chapter
        self.textSize = textSize
        storage = NSTextStorage(attributedString: text)
        manager.usesFontLeading = true
        storage.addLayoutManager(manager)
        paginate()
    }

    private func paginate() {
        let glyphCount = { self.manager.numberOfGlyphs }
        while containers.count < 3000 {
            let container = NSTextContainer(size: textSize)
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
            containers.append(container)
            let range = manager.glyphRange(for: container)
            if NSMaxRange(range) >= glyphCount() { break }
            // A container that takes nothing would loop forever (an image taller than the page).
            if range.length == 0 { break }
        }
    }

    func characterRange(page: Int) -> NSRange {
        guard containers.indices.contains(page) else { return NSRange(location: length, length: 0) }
        let glyphs = manager.glyphRange(for: containers[page])
        return manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    func page(containing character: Int) -> Int {
        guard length > 0 else { return 0 }
        let index = min(max(character, 0), length - 1)
        let glyph = manager.glyphIndexForCharacter(at: index)
        guard let container = manager.textContainer(forGlyphAt: glyph, effectiveRange: nil),
              let page = containers.firstIndex(where: { $0 === container }) else { return 0 }
        return page
    }

    func text(page: Int) -> String {
        let range = characterRange(page: page)
        return (storage.string as NSString).substring(with: range)
    }

    func words(page: Int) -> Int {
        text(page: page).split(whereSeparator: \.isWhitespace).count
    }

    /// Words from the start of `page` to the end of the chapter.
    func wordsRemaining(from page: Int) -> Int {
        let start = characterRange(page: page).location
        guard start < length else { return 0 }
        let rest = (storage.string as NSString).substring(from: start)
        return rest.split(whereSeparator: \.isWhitespace).count
    }

    /// One rectangle per line of text on a page, top to bottom, in page coordinates.
    func lineRects(page: Int) -> [CGRect] {
        guard containers.indices.contains(page) else { return [] }
        let glyphs = manager.glyphRange(for: containers[page])
        var out: [CGRect] = []
        manager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
            if used.height > 0 { out.append(used) }
        }
        return out
    }

    /// Rectangles covering a character range on a page, in page coordinates.
    func rects(for characters: NSRange, page: Int) -> [CGRect] {
        guard containers.indices.contains(page) else { return [] }
        let glyphs = manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        let pageGlyphs = manager.glyphRange(for: containers[page])
        guard let overlap = glyphs.intersection(pageGlyphs), overlap.length > 0 else { return [] }
        var out: [CGRect] = []
        manager.enumerateEnclosingRects(forGlyphRange: overlap, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                        in: containers[page]) { rect, _ in out.append(rect) }
        return out
    }
}

/// Draws one page of a chapter layout.
final class TextPageView: UIView {
    let layout: ChapterLayout
    let page: Int
    var highlight: NSRange? { didSet { if oldValue != highlight { setNeedsDisplay() } } }
    var highlightColor: UIColor = .systemYellow.withAlphaComponent(0.3)
    /// Line Guide: when on, every line but `guideLine` sits under `guideShade`; a page without
    /// the guide (the facing page) is shaded whole.
    var guideOn = false { didSet { if oldValue != guideOn { setNeedsDisplay() } } }
    var guideLine: Int? { didSet { if oldValue != guideLine { setNeedsDisplay() } } }
    var guideShade: UIColor = UIColor.black.withAlphaComponent(0.7)

    init(layout: ChapterLayout, page: Int) {
        self.layout = layout
        self.page = page
        super.init(frame: CGRect(origin: .zero, size: layout.textSize))
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        accessibilityLabel = layout.text(page: page)
    }

    required init?(coder: NSCoder) { fatalError("Not used from storyboards") }

    override var intrinsicContentSize: CGSize { layout.textSize }

    override func draw(_ rect: CGRect) {
        guard layout.containers.indices.contains(page) else { return }
        let glyphs = layout.manager.glyphRange(for: layout.containers[page])
        if let highlight {
            highlightColor.setFill()
            for r in layout.rects(for: highlight, page: page) {
                UIBezierPath(roundedRect: r.insetBy(dx: -2, dy: 0), cornerRadius: 3).fill()
            }
        }
        layout.manager.drawBackground(forGlyphRange: glyphs, at: .zero)
        layout.manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        if guideOn {
            // The page's own colour, mostly opaque, over everything but a band round the line.
            let shade = UIBezierPath(rect: bounds.insetBy(dx: -8, dy: -8))
            if let guideLine, let line = layout.lineRects(page: page)[safe: guideLine] {
                let band = CGRect(x: -8, y: line.minY - 3, width: bounds.width + 16, height: line.height + 6)
                shade.append(UIBezierPath(roundedRect: band, cornerRadius: 4))
                shade.usesEvenOddFillRule = true
            }
            guideShade.setFill()
            shade.fill()
        }
    }
}
