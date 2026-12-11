import SwiftUI
import UIKit

/// Paged reading on UIPageViewController: Curl is the real page curl, Slide is a flat swipe.
/// Native, not a web view, so the curl follows the finger at the screen's full frame rate.
struct BookPager: UIViewControllerRepresentable {
    let model: BookReaderModel
    let settings: ReaderSettings
    let speech: ReadAloud
    let toggleChrome: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> ResizingPageViewController {
        let c = context.coordinator
        let options: [UIPageViewController.OptionsKey: Any]
        switch c.style {
        case .single where settings.pageTurn == .curl:
            options = [.spineLocation: UIPageViewController.SpineLocation.min.rawValue]
        case .spine:
            options = [.spineLocation: UIPageViewController.SpineLocation.mid.rawValue]
        default:
            options = [.interPageSpacing: 0]
        }
        let pager = ResizingPageViewController(transitionStyle: settings.pageTurn == .curl ? .pageCurl : .scroll,
                                               navigationOrientation: .horizontal, options: options)
        pager.dataSource = c
        pager.delegate = c
        // Two pages on one spine are the two sides of a leaf, as in a printed book.
        pager.isDoubleSided = c.style == .spine
        pager.view.backgroundColor = UIColor(settings.theme.background)

        // Our own tap zones (back / controls / forward) replace the curl's built-in taps,
        // so a tap in the middle never turns the page by accident.
        for recognizer in pager.gestureRecognizers where recognizer is UITapGestureRecognizer {
            recognizer.isEnabled = false
        }
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = c
        pager.view.addGestureRecognizer(tap)
        c.pager = pager
        // The pager puts back its own page at the end of a rotation, so rebuild after it.
        pager.onResize = { [weak c, weak pager] in
            guard let c, let pager else { return }
            c.show(c.parent.model.position, in: pager)
        }

        c.show(model.position, in: pager)
        return pager
    }

    func updateUIViewController(_ pager: ResizingPageViewController, context: Context) {
        let c = context.coordinator
        c.parent = self
        pager.view.backgroundColor = UIColor(settings.theme.background)
        if c.layoutVersion != model.layoutVersion || c.jumpVersion != model.jumpVersion {
            c.layoutVersion = model.layoutVersion
            c.jumpVersion = model.jumpVersion
            c.show(model.position, in: pager)
        }
        for page in c.shownPages(in: pager) {
            page.update(highlight: speech.spokenRange)
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        /// How pages sit in the pager. `spine`: two pages curl on a middle spine (Curl, landscape
        /// iPad). `spreads`: two pages slide as one (Slide, landscape iPad). `single`: one page.
        enum Style { case single, spine, spreads }

        var parent: BookPager
        let style: Style
        var layoutVersion = 0
        var jumpVersion = 0
        weak var pager: UIPageViewController?
        /// When the current page turn began; taps during it are dropped. A turn that never
        /// reports its end (one started while the reader was still opening) stops counting
        /// after a second, so taps can't be blocked for good.
        private var turnStarted: Date?
        private var turning: Bool { turnStarted.map { Date.now.timeIntervalSince($0) < 1 } ?? false }

        init(_ parent: BookPager) {
            self.parent = parent
            style = parent.model.twoUp ? (parent.settings.pageTurn == .curl ? .spine : .spreads) : .single
            layoutVersion = parent.model.layoutVersion
            jumpVersion = parent.model.jumpVersion
        }

        private var model: BookReaderModel { parent.model }
        private var twoUp: Bool { style != .single }

        func controller(_ p: BookPosition) -> BookPageController {
            BookPageController(position: p, model: model, settings: parent.settings)
        }

        private func blank(previous: BookPosition? = nil, next: BookPosition? = nil) -> BlankPageController {
            BlankPageController(precedingPage: previous, followingPage: next, color: UIColor(parent.settings.theme.background))
        }

        // MARK: One page at a time
        // With two pages showing, the book starts on a right-hand page and ends on a left-hand
        // one, so blank pages fill the other side.

        private func pageAfter(_ vc: UIViewController) -> UIViewController? {
            switch vc {
            case let page as BookPageController:
                if let p = model.after(page.position) { return controller(p) }
                return twoUp ? blank(previous: page.position) : nil
            case let empty as BlankPageController:
                return empty.followingPage.map(controller)
            default:
                return nil
            }
        }

        private func pageBefore(_ vc: UIViewController) -> UIViewController? {
            switch vc {
            case let page as BookPageController:
                if let p = model.before(page.position) { return controller(p) }
                return twoUp ? blank(next: page.position) : nil
            case let empty as BlankPageController:
                return empty.precedingPage.map(controller)
            default:
                return nil
            }
        }

        // MARK: Spreads (Slide with two pages)

        private func spread(after s: BookSpreadController) -> BookSpreadController? {
            guard let left = pageAfter(s.right), left is BookPageController else { return nil }
            return BookSpreadController(left: left, right: pageAfter(left) ?? blank())
        }

        private func spread(before s: BookSpreadController) -> BookSpreadController? {
            guard let right = pageBefore(s.left), right is BookPageController else { return nil }
            return BookSpreadController(left: pageBefore(right) ?? blank(next: nil), right: right)
        }

        /// What the pager shows for a position: one page, a page and its facing page, or a spread.
        private func screen(for p: BookPosition) -> [UIViewController] {
            let first = controller(p)
            switch style {
            case .single: return [first]
            case .spine: return [first, pageAfter(first) ?? blank(previous: p)]
            case .spreads: return [BookSpreadController(left: first, right: pageAfter(first) ?? blank(previous: p))]
            }
        }

        /// The book pages on screen, left to right.
        func shownPages(in pager: UIPageViewController) -> [BookPageController] {
            (pager.viewControllers ?? []).flatMap { vc -> [UIViewController] in
                if let s = vc as? BookSpreadController { return [s.left, s.right] }
                return [vc]
            }.compactMap { $0 as? BookPageController }
        }

        func show(_ p: BookPosition, in pager: UIPageViewController) {
            pager.setViewControllers(screen(for: p), direction: .forward, animated: false)
            startGuide(in: pager, atEnd: false)
        }

        // MARK: Data source and delegate

        func pageViewController(_ pager: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            if let s = vc as? BookSpreadController { return spread(before: s) }
            return pageBefore(vc)
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            if let s = vc as? BookSpreadController { return spread(after: s) }
            return pageAfter(vc)
        }

        func pageViewController(_ pager: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let first = shownPages(in: pager).first else { return }
            let forward = (previousViewControllers.first as? BookPageController).map { first.position > $0.position } ?? true
            startGuide(in: pager, atEnd: !forward)
            model.didShow(first.position)
        }

        func turn(forward: Bool, in pager: UIPageViewController) {
            guard !turning, let shown = pager.viewControllers, let firstShown = shown.first, let lastShown = shown.last else { return }
            let next: [UIViewController]
            switch style {
            case .single:
                guard let page = forward ? pageAfter(firstShown) : pageBefore(firstShown) else { return }
                next = [page]
            case .spine:
                if forward {
                    guard let a = pageAfter(lastShown), let b = pageAfter(a) else { return }
                    next = [a, b]
                } else {
                    guard let b = pageBefore(firstShown), let a = pageBefore(b) else { return }
                    next = [a, b]
                }
            case .spreads:
                guard let s = firstShown as? BookSpreadController,
                      let page = forward ? spread(after: s) : spread(before: s) else { return }
                next = [page]
            }
            let animated = !UIAccessibility.isReduceMotionEnabled
            turnStarted = animated ? .now : nil
            pager.setViewControllers(next, direction: forward ? .forward : .reverse, animated: animated) { _ in
                self.turnStarted = nil
                self.startGuide(in: pager, atEnd: !forward)
                if let first = self.shownPages(in: pager).first { self.model.didShow(first.position) }
            }
        }

        // MARK: Line Guide

        /// Puts the guide on the first line on screen, or the last when paging back.
        private func startGuide(in pager: UIPageViewController, atEnd: Bool) {
            let pages = shownPages(in: pager)
            pages.forEach { $0.guideLine = nil; $0.guideOn = parent.settings.lineGuide }
            guard parent.settings.lineGuide else { return }
            let candidates = atEnd ? pages.reversed() : pages
            for page in candidates where page.lineCount > 0 {
                page.guideLine = atEnd ? page.lineCount - 1 : 0
                return
            }
        }

        /// Moves the guide one line. False when it is already at the edge of what's on screen,
        /// so the tap turns the page instead.
        private func stepGuide(forward: Bool, in pager: UIPageViewController) -> Bool {
            let pages = shownPages(in: pager).filter { $0.lineCount > 0 }
            guard let index = pages.firstIndex(where: { $0.guideLine != nil }), let line = pages[index].guideLine else { return false }
            let page = pages[index]
            if forward, line + 1 < page.lineCount { page.guideLine = line + 1; return true }
            if !forward, line > 0 { page.guideLine = line - 1; return true }
            let neighbour = forward ? index + 1 : index - 1
            guard pages.indices.contains(neighbour) else { return false }
            page.guideLine = nil
            pages[neighbour].guideLine = forward ? 0 : pages[neighbour].lineCount - 1
            return true
        }

        /// The end page has its own buttons (the next book, close); page taps must not swallow them.
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let pager else { return true }
            return !shownPages(in: pager).contains { page in
                page.hasOwnControls && page.view.bounds.contains(touch.location(in: page.view))
            }
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let pager else { return }
            let x = tap.location(in: tap.view).x / max(tap.view?.bounds.width ?? 1, 1)
            if x > 0.28, x < 0.72 { parent.toggleChrome(); return }
            let forward = x >= 0.72
            if parent.settings.lineGuide, !turning, stepGuide(forward: forward, in: pager) { return }
            turn(forward: forward, in: pager)
        }
    }
}

/// The empty side of an open book: before the first page, or after the last.
final class BlankPageController: UIViewController {
    let precedingPage: BookPosition?
    let followingPage: BookPosition?
    private let color: UIColor

    init(precedingPage: BookPosition?, followingPage: BookPosition?, color: UIColor) {
        self.precedingPage = precedingPage
        self.followingPage = followingPage
        self.color = color
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used from storyboards") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = color
        view.isAccessibilityElement = false
    }
}

/// Two pages side by side that slide as one, for Slide with two pages.
final class BookSpreadController: UIViewController {
    let left: UIViewController
    let right: UIViewController

    init(left: UIViewController, right: UIViewController) {
        self.left = left
        self.right = right
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used from storyboards") }

    override func viewDidLoad() {
        super.viewDidLoad()
        for child in [left, right] {
            addChild(child)
            view.addSubview(child.view)
            child.didMove(toParent: self)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let half = (view.bounds.width / 2).rounded(.down)
        left.view.frame = CGRect(x: 0, y: 0, width: half, height: view.bounds.height)
        right.view.frame = CGRect(x: half, y: 0, width: view.bounds.width - half, height: view.bounds.height)
    }
}

/// A page view controller that reports the end of a size change (rotation, Split View).
final class ResizingPageViewController: UIPageViewController {
    var onResize: (() -> Void)?

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.onResize?() }
    }
}

/// One page: running head, text (or chapter opener, or end page), and footer, all on the paper,
/// so they curl with it.
final class BookPageController: UIViewController {
    let position: BookPosition
    private let model: BookReaderModel
    private let settings: ReaderSettings
    private var textView: TextPageView?
    /// The line the Line Guide is on, or nil when the guide is elsewhere or off.
    var guideLine: Int? { didSet { textView?.guideLine = guideLine } }
    var guideOn = false { didSet { textView?.guideOn = guideOn } }
    /// The end page: its buttons take taps, not the pager.
    var hasOwnControls: Bool { position.chapter >= model.chapterCount }
    /// Lines of text on this page; 0 for openers, end pages and pages still loading.
    var lineCount: Int {
        guard position.page >= 0, position.chapter < model.chapterCount,
              let layout = model.layout(position.chapter) else { return 0 }
        return layout.lineRects(page: position.page).count
    }

    init(position: BookPosition, model: BookReaderModel, settings: ReaderSettings) {
        self.position = position
        self.model = model
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used from storyboards") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = settings.theme
        view.backgroundColor = UIColor(theme.background)

        if position.chapter >= model.chapterCount {
            embed(BookEndView(entry: model.entry, next: model.nextInSeries, theme: theme, client: model.client,
                              openNext: model.openNext, close: model.close))
            return
        }
        guard let layout = model.layout(position.chapter) else {
            embed(ProgressView().tint(theme.muted))
            return
        }
        if position.page == BookPosition.opener {
            embed(ChapterOpenerView(chapter: layout.chapter, entry: model.entry, theme: theme, client: model.client,
                                    minutes: settings.showTimeLeft ? model.minutesLeftInChapter(BookPosition(chapter: position.chapter, page: 0)) : nil))
            view.accessibilityLabel = layout.chapter.displayTitle
            return
        }

        let frame = model.textFrame
        let text = TextPageView(layout: layout, page: position.page)
        text.frame = frame
        text.highlightColor = UIColor(theme.accent).withAlphaComponent(theme.isDark ? 0.28 : 0.22)
        text.guideShade = UIColor(theme.background).withAlphaComponent(0.72)
        text.guideLine = guideLine
        text.guideOn = guideOn
        view.addSubview(text)
        textView = text

        let head = label(layout.chapter.displayTitle, color: theme.muted)
        head.frame = CGRect(x: frame.minX, y: model.insets.top + 10, width: frame.width, height: 20)
        view.addSubview(head)

        let foot = label(footer(layout), color: theme.muted)
        foot.frame = CGRect(x: frame.minX, y: frame.maxY + 14, width: frame.width, height: 20)
        view.addSubview(foot)
    }

    func update(highlight: NSRange?) {
        textView?.highlight = highlight
    }

    private func footer(_ layout: ChapterLayout) -> String {
        guard settings.showTimeLeft, let minutes = model.minutesLeftInChapter(position) else {
            return "\(position.page + 1) of \(layout.pageCount)"
        }
        return minutes < 1 ? "Last page in chapter" : "\(TimeText.minutes(minutes)) left in chapter"
    }

    private func label(_ text: String, color: Color) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = .preferredFont(forTextStyle: .caption1)
        l.adjustsFontForContentSizeCategory = true
        l.textColor = UIColor(color)
        l.textAlignment = .center
        l.isAccessibilityElement = false
        return l
    }

    private func embed<V: View>(_ content: V) {
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
