import SwiftUI
import UIKit

/// Scroll mode: one chapter as a continuous column, with the next chapter one tap away.
/// Uses the same typeset text as the pages, so switching modes keeps your place.
struct BookScrollView: View {
    let model: BookReaderModel
    let settings: ReaderSettings
    let toggleChrome: () -> Void
    @State private var atEnd = false

    var body: some View {
        ZStack(alignment: .bottom) {
            ChapterTextView(model: model, theme: settings.theme, atEnd: $atEnd, tapped: toggleChrome)
            if atEnd, let next = model.after(BookPosition(chapter: model.position.chapter,
                                                          page: (model.layout(model.position.chapter)?.pageCount ?? 1) - 1)) {
                Button {
                    Task { await model.jump(chapter: next.chapter) }
                } label: {
                    Label(next.chapter < model.chapterCount ? "Continue to \(model.chapter(next.chapter)?.displayTitle ?? "next chapter")" : "Finish the book",
                          systemImage: "arrow.down")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, Tokens.Space.s2)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .foregroundStyle(settings.theme.onAccent)
                .padding(.bottom, model.insets.bottom + Tokens.Space.s6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Tokens.ui, value: atEnd)
    }
}

private struct ChapterTextView: UIViewRepresentable {
    let model: BookReaderModel
    let theme: PageTheme
    @Binding var atEnd: Bool
    let tapped: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.backgroundColor = .clear
        view.textContainer.lineFragmentPadding = 0
        view.delegate = context.coordinator
        view.showsVerticalScrollIndicator = false
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        let frame = model.textFrame
        view.textContainerInset = UIEdgeInsets(top: model.insets.top + 40, left: frame.minX, bottom: model.insets.bottom + 120, right: frame.minX)
        guard c.chapter != model.position.chapter || c.version != model.layoutVersion,
              let layout = model.layout(model.position.chapter) else { return }
        c.chapter = model.position.chapter
        c.version = model.layoutVersion

        let heading = NSMutableAttributedString(string: layout.chapter.displayTitle + "\n", attributes: [
            .font: UIFont.systemFont(ofSize: 28).fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 28) } ?? .systemFont(ofSize: 28),
            .foregroundColor: theme.uiText,
            .paragraphStyle: { let p = NSMutableParagraphStyle(); p.alignment = .center; p.paragraphSpacing = 28; return p }(),
        ])
        c.headingLength = heading.length
        heading.append(layout.storage)
        view.attributedText = heading

        let start = model.position.page > 0 ? layout.characterRange(page: model.position.page).location + c.headingLength : 0
        DispatchQueue.main.async {
            view.layoutIfNeeded()
            let glyph = view.layoutManager.glyphIndexForCharacter(at: min(start, max(heading.length - 1, 0)))
            let rect = view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            view.setContentOffset(CGPoint(x: 0, y: max(0, rect.minY)), animated: false)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: ChapterTextView
        var chapter = -1
        var version = -1
        var headingLength = 0

        init(_ parent: ChapterTextView) { self.parent = parent }

        @objc func tap() { parent.tapped() }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func scrollViewDidScroll(_ scroll: UIScrollView) {
            let end = scroll.contentOffset.y + scroll.bounds.height > scroll.contentSize.height - scroll.bounds.height * 0.3
            if end != parent.atEnd { parent.atEnd = end }
        }

        func scrollViewDidEndDecelerating(_ scroll: UIScrollView) { record(scroll) }
        func scrollViewDidEndDragging(_ scroll: UIScrollView, willDecelerate: Bool) { if !willDecelerate { record(scroll) } }

        /// Converts the top line on screen back into a page, so progress and time left stay shared with paged mode.
        private func record(_ scroll: UIScrollView) {
            guard let view = scroll as? UITextView, let layout = parent.model.layout(chapter) else { return }
            let point = CGPoint(x: 0, y: scroll.contentOffset.y + scroll.adjustedContentInset.top + view.textContainerInset.top)
            let index = view.layoutManager.characterIndex(for: point, in: view.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
            let page = layout.page(containing: max(0, index - headingLength))
            let position = BookPosition(chapter: chapter, page: page)
            if position != parent.model.position { parent.model.didShow(position) }
        }
    }
}
