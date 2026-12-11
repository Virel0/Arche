import AVFoundation
import Testing
import UIKit
@testable import Arche

// Test pages and text are drawn or written here, so no copyrighted book or manga is needed.

// MARK: - Panel cutter

struct PanelCutterTests {
    /// A white page with dark panels at `panels` (unit rectangles). With `blackGutters` the page
    /// is black and the panels light, as in shōnen manga's dark pages.
    private func page(_ panels: [CGRect], blackGutters: Bool = false) -> UIImage {
        let size = CGSize(width: 880, height: 1280)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            (blackGutters ? UIColor.black : UIColor.white).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            for unit in panels {
                let r = CGRect(x: unit.minX * size.width, y: unit.minY * size.height,
                               width: unit.width * size.width, height: unit.height * size.height)
                UIColor(white: blackGutters ? 0.75 : 0.5, alpha: 1).setFill()
                ctx.fill(r)
                UIColor(white: blackGutters ? 0.95 : 0.05, alpha: 1).setStroke()
                ctx.cgContext.setLineWidth(4)
                ctx.cgContext.stroke(r.insetBy(dx: 2, dy: 2))
            }
        }
    }

    /// Top tier, a middle tier of two panels, a bottom tier: a common shōnen page.
    private let layout = [
        CGRect(x: 0.05, y: 0.04, width: 0.90, height: 0.28),
        CGRect(x: 0.05, y: 0.35, width: 0.43, height: 0.30),
        CGRect(x: 0.52, y: 0.35, width: 0.43, height: 0.30),
        CGRect(x: 0.05, y: 0.68, width: 0.90, height: 0.28),
    ]

    private func close(_ a: CGRect, _ b: CGRect, within t: CGFloat = 0.03) -> Bool {
        abs(a.minX - b.minX) < t && abs(a.minY - b.minY) < t && abs(a.maxX - b.maxX) < t && abs(a.maxY - b.maxY) < t
    }

    @Test func readsTiersRightToLeft() {
        let result = PanelCutter.analyse(page(layout), rightToLeft: true)
        #expect(result.panels.count == 4)
        guard result.panels.count == 4 else { return }
        // Manga order: top, then the middle tier's right panel before its left, then bottom.
        #expect(close(result.panels[0], layout[0]))
        #expect(close(result.panels[1], layout[2]))
        #expect(close(result.panels[2], layout[1]))
        #expect(close(result.panels[3], layout[3]))
    }

    @Test func readsTiersLeftToRight() {
        let result = PanelCutter.analyse(page(layout), rightToLeft: false)
        #expect(result.panels.count == 4)
        guard result.panels.count == 4 else { return }
        #expect(close(result.panels[1], layout[1]))
        #expect(close(result.panels[2], layout[2]))
    }

    @Test func cutsOnBlackGutters() {
        let result = PanelCutter.analyse(page(layout, blackGutters: true), rightToLeft: true)
        #expect(result.panels.count == 4)
        #expect(result.marginTone == 0)
    }

    @Test func blankPageIsOneWholePage() {
        let result = PanelCutter.analyse(page([]), rightToLeft: true)
        #expect(result.panels.count == 1)
        #expect(result.panels.first.map { $0.width > 0.9 && $0.height > 0.9 } == true)
    }

    @Test func guidedNavigationShape() {
        let analysis = PageAnalysis(panels: [CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)],
                                    content: CGRect(x: 0, y: 0, width: 1, height: 1), marginTone: 1, brightness: 0.8)
        #expect(analysis.guidedObjects(href: "p012.jpg") == [["imgref": "p012.jpg#xywh=percent:10.00,20.00,30.00,40.00", "role": "panel"]])
    }
}

// MARK: - Manga spreads

struct SpreadTests {
    @Test func coverAloneThenPairs() {
        let spreads = MangaReaderModel.pairPages(isDouble: [false, false, false, false, false], offset: false)
        #expect(spreads == [[0], [1, 2], [3, 4]])
    }

    @Test func doublePageStandsAlone() {
        // Page 3 is a double-page image: page 2 is left alone rather than paired across it.
        let spreads = MangaReaderModel.pairPages(isDouble: [false, false, false, true, false, false], offset: false)
        #expect(spreads == [[0], [1, 2], [3], [4, 5]])
        let lonely = MangaReaderModel.pairPages(isDouble: [false, false, true, false], offset: false)
        #expect(lonely == [[0], [1], [2], [3]])
    }

    @Test func offsetShiftsPairing() {
        let spreads = MangaReaderModel.pairPages(isDouble: [false, false, false, false, false], offset: true)
        #expect(spreads == [[0], [1], [2, 3], [4]])
    }

    @Test func everyPageAppearsOnce() {
        let doubles = [false, false, true, false, false, false, true, true, false, false, false]
        for offset in [false, true] {
            let flat = MangaReaderModel.pairPages(isDouble: doubles, offset: offset).flatMap { $0 }
            #expect(flat == Array(doubles.indices))
        }
    }
}

// MARK: - Pagination

struct PaginationTests {
    private func chapter(paragraphs: Int) throws -> BookChapter {
        let sentence = "The mists came at night, curling over the cobbles and the canals of the city. "
        let blocks = (0..<paragraphs).map { i in
            ["t": "p", "x": String(repeating: sentence, count: 4 + i % 5)]
        }
        let content = try JSONDecoder().decode(ChapterContent.self, from: JSONSerialization.data(withJSONObject: ["blocks": blocks]))
        let toc = try JSONDecoder().decode(BookManifest.Chapter.self,
                                           from: JSONSerialization.data(withJSONObject: ["href": "c1.xhtml", "title": "Chapter One", "words": 5000]))
        return BookChapter.make(index: 1, toc: toc, content: content)
    }

    private func layout(paragraphs: Int, size: CGSize = CGSize(width: 340, height: 560)) throws -> ChapterLayout {
        let chapter = try chapter(paragraphs: paragraphs)
        let text = NSAttributedString(string: chapter.plainText, attributes: [.font: UIFont.systemFont(ofSize: 18)])
        return ChapterLayout(chapter: chapter, text: text, textSize: size)
    }

    @Test func pagesCoverTheTextOnceInOrder() throws {
        let layout = try layout(paragraphs: 40)
        #expect(layout.pageCount > 3)
        var next = 0
        for page in 0..<layout.pageCount {
            let range = layout.characterRange(page: page)
            #expect(range.location == next, "page \(page) should start where the last ended")
            #expect(range.length > 0)
            next = NSMaxRange(range)
        }
        #expect(next == layout.length)
    }

    @Test func pageContainingFindsTheRightPage() throws {
        let layout = try layout(paragraphs: 30)
        for page in 0..<layout.pageCount {
            let range = layout.characterRange(page: page)
            #expect(layout.page(containing: range.location) == page)
            #expect(layout.page(containing: NSMaxRange(range) - 1) == page)
        }
    }

    @Test func smallerPagesMeanMorePages() throws {
        let big = try layout(paragraphs: 30, size: CGSize(width: 560, height: 800))
        let small = try layout(paragraphs: 30, size: CGSize(width: 300, height: 500))
        #expect(small.pageCount > big.pageCount)
    }

    @Test func lineRectsGoDownThePage() throws {
        let layout = try layout(paragraphs: 10)
        let lines = layout.lineRects(page: 0)
        #expect(lines.count > 5)
        #expect(zip(lines, lines.dropFirst()).allSatisfy { $0.minY < $1.minY })
        #expect(lines.allSatisfy { $0.maxY <= layout.textSize.height + 0.5 })
    }
}

// MARK: - Positions and resume snippets

struct PositionTests {
    @Test func positionsOrderByChapterThenPage() {
        let opener = BookPosition(chapter: 2, page: BookPosition.opener)
        #expect(BookPosition(chapter: 1, page: 30) < opener)
        #expect(opener < BookPosition(chapter: 2, page: 0))
        #expect(BookPosition(chapter: 2, page: 0) < BookPosition(chapter: 2, page: 1))
    }

    @Test func snippetEndsOnAWholeWordWhenThePageBreaksInsideOne() {
        let text = "He turned. Vin approached cautiously, studying the man." as NSString
        let breakInside = text.range(of: "tiously").location
        #expect(ResumeSnippet.text(text, before: breakInside)?.hasSuffix("approached cautiously") == true)
    }

    @Test func snippetDoesNotTakeTheNextPagesFirstWord() {
        let text = "It was a little more effective at it.\u{201D} The obligator turned." as NSString
        let pageStart = text.range(of: "The obligator").location
        let snippet = ResumeSnippet.text(text, before: pageStart)
        #expect(snippet?.hasSuffix("The") == false)
        #expect(snippet?.contains("effective at it.") == true)
    }

    @Test func snippetAtTheStartIsEmpty() {
        #expect(ResumeSnippet.text("Ash fell from the sky." as NSString, before: 0) == nil)
    }
}

// MARK: - Sound

struct AmbienceTests {
    /// Every mood at full volume for ten seconds: no NaNs, no clipping.
    @Test(arguments: Mood.allCases)
    func synthStaysInRange(mood: Mood) {
        let synth = NoiseSynth()
        synth.sampleRate = 48_000
        synth.setTarget(mood.mix, master: 1)
        let frames = 4_800
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        var peak: Float = 0
        for _ in 0..<100 {
            synth.render(frames: frames, buffers: UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList))
            for channel in 0..<2 {
                let samples = UnsafeBufferPointer(start: buffer.floatChannelData![channel], count: frames)
                let finite = samples.allSatisfy { $0.isFinite }
                #expect(finite)
                peak = max(peak, samples.map(abs).max() ?? 0)
            }
        }
        // Well under the output limiter, so it rarely has to bend anything.
        #expect(peak < 0.95)
        #expect(peak > 0.001, "a mood should make some sound")
    }
}

// MARK: - Small helpers

struct TimeTextTests {
    @Test func minutesReadNaturally() {
        #expect(TimeText.minutes(0.4) == "Under a minute")
        #expect(TimeText.minutes(12) == "12 min")
        #expect(TimeText.minutes(60) == "1 h")
        #expect(TimeText.minutes(65) == "1 h 5 min")
    }
}

// MARK: - Dialogue voice

struct SpeechSegmentTests {
    private func parts(_ text: String) -> [(String, Bool)] {
        let ns = text as NSString
        return SpeechSegments.split(ns).map { (ns.substring(with: $0.range), $0.isDialogue) }
    }

    @Test func quotesGoToTheDialogueVoice() {
        let result = parts("Mara shrugged. \u{201C}They\u{2019}re not that dangerous.\u{201D} He smiled.")
        #expect(result.map(\.0) == ["Mara shrugged. ", "\u{201C}They\u{2019}re not that dangerous.\u{201D}", " He smiled."])
        #expect(result.map(\.1) == [false, true, false])
    }

    @Test func straightQuotesWorkToo() {
        #expect(parts("He said \"run\" twice.").map(\.1) == [false, true, false])
    }

    @Test func openQuoteEndsAtTheParagraph() {
        // Speech running into the next paragraph reopens with a new quote mark.
        let result = parts("\u{201C}First part,\n\u{201C}second part.\u{201D}")
        #expect(result.map(\.1) == [true, false, true])
    }

    @Test func segmentsCoverEveryCharacter() {
        let text = "A \u{201C}b\u{201D} c \u{201C}d\nE\u{201D} f" as NSString
        let segments = SpeechSegments.split(text)
        #expect(segments.first?.range.location == 0)
        #expect(zip(segments, segments.dropFirst()).allSatisfy { NSMaxRange($0.range) == $1.range.location })
        #expect(segments.last.map(\.range).map(NSMaxRange) == text.length)
    }
}
