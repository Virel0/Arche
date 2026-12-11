import SwiftUI
import UIKit

/// Pages mode: the page as printed. Right-to-left when the manifest says so, two pages
/// side by side on a wide screen, pinch or double-tap to zoom.
struct MangaPagesView: UIViewControllerRepresentable {
    let model: MangaReaderModel
    let settings: ReaderSettings
    let wide: Bool
    let toggleChrome: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal,
                                         options: [.interPageSpacing: 12])
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .black
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.cancelsTouchesInView = false
        pager.view.addGestureRecognizer(tap)
        context.coordinator.pager = pager
        context.coordinator.reload()
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        let c = context.coordinator
        let key = "\(wide)|\(settings.spreads)|\(model.spreadOffset)|\(settings.matchMargins)|\(settings.trimMargins)|\(settings.pageFilter)|\(settings.dimWithNight)|\(settings.theme)|\(model.jumpVersion)"
        c.parent = self
        if key != c.key { c.reload() }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: MangaPagesView
        weak var pager: UIPageViewController?
        var spreads: [[Int]] = []
        var key = ""
        /// When the current slide began; taps during it are dropped so the count never runs ahead.
        /// A slide that never reports its end stops counting after a second.
        private var turnStarted: Date?
        private var turning: Bool { turnStarted.map { Date.now.timeIntervalSince($0) < 1 } ?? false }

        init(_ parent: MangaPagesView) { self.parent = parent }

        private var model: MangaReaderModel { parent.model }
        private var rtl: Bool { model.rightToLeft }

        func reload() {
            let p = parent
            key = "\(p.wide)|\(p.settings.spreads)|\(p.model.spreadOffset)|\(p.settings.matchMargins)|\(p.settings.trimMargins)|\(p.settings.pageFilter)|\(p.settings.dimWithNight)|\(p.settings.theme)|\(p.model.jumpVersion)"
            spreads = model.spreads(wide: parent.wide)
            let index = spreads.firstIndex { $0.contains(model.page) } ?? 0
            pager?.setViewControllers([controller(index)], direction: .forward, animated: false)
        }

        func controller(_ index: Int) -> SpreadController {
            SpreadController(index: index, pages: spreads[index], model: model, settings: parent.settings)
        }

        private func neighbour(of vc: UIViewController, step: Int) -> UIViewController? {
            guard let spread = vc as? SpreadController else { return nil }
            let next = spread.index + step
            return spreads.indices.contains(next) ? controller(next) : nil
        }

        // For right-to-left books the next page comes in from the left.
        func pageViewController(_ pager: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            neighbour(of: vc, step: rtl ? 1 : -1)
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            neighbour(of: vc, step: rtl ? -1 : 1)
        }

        func pageViewController(_ pager: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let spread = pager.viewControllers?.first as? SpreadController else { return }
            model.didShow(page: spread.pages[0])
        }

        func turn(forward: Bool) {
            guard !turning, let pager, let current = pager.viewControllers?.first as? SpreadController else { return }
            let next = current.index + (forward ? 1 : -1)
            guard spreads.indices.contains(next) else { return }
            let fromRight = forward != rtl
            let animated = !UIAccessibility.isReduceMotionEnabled
            turnStarted = animated ? .now : nil
            pager.setViewControllers([controller(next)], direction: fromRight ? .forward : .reverse, animated: animated) { _ in
                self.turnStarted = nil
                self.model.didShow(page: self.spreads[next][0])
            }
        }

        /// Tap zones follow the reading direction: in a right-to-left book the left edge moves forward.
        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view else { return }
            let x = tap.location(in: view).x / max(view.bounds.width, 1)
            if x < 0.3 { turn(forward: rtl) }
            else if x > 0.7 { turn(forward: !rtl) }
            else { parent.toggleChrome() }
        }
    }
}

/// One screen of pages (one, or two facing) in a zooming scroll view.
final class SpreadController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let index: Int
    let pages: [Int]
    private let model: MangaReaderModel
    private let settings: ReaderSettings
    private let scroll = UIScrollView()
    private let content = UIView()
    private var imageViews: [UIImageView] = []

    init(index: Int, pages: [Int], model: MangaReaderModel, settings: ReaderSettings) {
        self.index = index
        self.pages = pages
        self.model = model
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used from storyboards") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.delegate = self
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)
        scroll.addSubview(content)

        // Right-to-left spreads put the first page on the right.
        let ordered = model.rightToLeft ? pages.reversed() : pages
        for page in ordered {
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFit
            iv.backgroundColor = UIColor(white: 0.06, alpha: 1)
            iv.tag = page
            iv.isAccessibilityElement = true
            iv.accessibilityLabel = "Page \(page + 1)"
            content.addSubview(iv)
            imageViews.append(iv)
            if let tint = settings.mangaOverlay {
                let overlay = UIView()
                overlay.backgroundColor = tint
                overlay.isUserInteractionEnabled = false
                overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                iv.addSubview(overlay)
            }
        }

        let double = UITapGestureRecognizer(target: self, action: #selector(zoom(_:)))
        double.numberOfTapsRequired = 2
        double.delegate = self
        scroll.addGestureRecognizer(double)

        for (slot, page) in ordered.enumerated() {
            Task { await load(page, slot: slot) }
        }
    }

    private func load(_ page: Int, slot: Int) async {
        guard let image = await model.image(page) else { return }
        var shown = image
        let analysis = await model.analyse(page)
        if settings.trimMargins, let content = analysis?.content, let cg = image.cgImage,
           content.width < 0.98 || content.height < 0.98 {
            let crop = CGRect(x: content.minX * CGFloat(cg.width), y: content.minY * CGFloat(cg.height),
                              width: content.width * CGFloat(cg.width), height: content.height * CGFloat(cg.height)).integral
            if let cut = cg.cropping(to: crop) { shown = UIImage(cgImage: cut) }
        }
        imageViews[slot].image = shown
        imageViews[slot].backgroundColor = .clear
        // Margins melt into the screen: a white-edged page gets a white surround, a black one black.
        // Only clear paper-white edges count; mixed edges (half ink, half paper) stay black, since
        // a grey surround looks like a mistake.
        if settings.matchMargins, analysis?.marginTone == 1, !settings.trimMargins {
            view.backgroundColor = .white
        }
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scroll.zoomScale == 1 else { return }
        let bounds = view.bounds
        let safe = view.safeAreaInsets
        let area = bounds.inset(by: UIEdgeInsets(top: safe.top * 0.5, left: 0, bottom: safe.bottom * 0.5, right: 0))
        // Pages sit edge to edge, scaled together to fit.
        let aspects = imageViews.map { iv -> CGFloat in
            if let img = iv.image { return img.size.width / max(img.size.height, 1) }
            return model.manifest?.readingOrder[safe: iv.tag]?.aspect ?? (2.0 / 3.0)
        }
        let totalAspect = aspects.reduce(0, +)
        let height = min(area.height, area.width / max(totalAspect, 0.1))
        let width = height * totalAspect
        content.frame = CGRect(x: 0, y: 0, width: width, height: height)
        var x: CGFloat = 0
        for (iv, aspect) in zip(imageViews, aspects) {
            iv.frame = CGRect(x: x, y: 0, width: height * aspect, height: height)
            iv.subviews.forEach { $0.frame = iv.bounds }
            x += height * aspect
        }
        scroll.contentSize = content.frame.size
        scrollViewDidZoom(scroll)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    /// Double-tap zooms only in the middle of the screen. The edges turn pages, and people
    /// tap them quickly; those taps must never read as a zoom.
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        let x = g.location(in: view).x / max(view.bounds.width, 1)
        return scroll.zoomScale > 1 || (0.3...0.7).contains(x)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let offsetX = max((scrollView.bounds.width - scrollView.contentSize.width) / 2, 0)
        let offsetY = max((scrollView.bounds.height - scrollView.contentSize.height) / 2, 0)
        scrollView.contentInset = UIEdgeInsets(top: offsetY, left: offsetX, bottom: 0, right: 0)
    }

    @objc private func zoom(_ tap: UITapGestureRecognizer) {
        if scroll.zoomScale > 1 {
            scroll.setZoomScale(1, animated: true)
        } else {
            let point = tap.location(in: content)
            let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
            scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
