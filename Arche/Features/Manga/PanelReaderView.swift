import SwiftUI

/// Panels mode (guided view). Each page is shown whole first, then the camera moves from
/// panel to panel in reading order, hiding the neighbours. The reader sets the pace; double-tap
/// always returns to the whole page.
struct PanelReaderView: View {
    let model: MangaReaderModel
    let settings: ReaderSettings
    @Binding var playing: Bool
    let toggleChrome: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var shownPage = -1
    /// A step asked for while the page was still loading; applied once it's ready.
    @State private var pendingStep: Bool?
    @State private var lastCenterTap = Date.distantPast

    var body: some View {
        GeometryReader { geo in
            let view = geo.size
            ZStack {
                Color.black
                if let image, let analysis = model.analysis(model.page), shownPage == model.page {
                    let camera = Camera(view: view, imageAspect: image.size.width / max(image.size.height, 1),
                                        panel: model.panel >= 0 ? analysis.panels[safe: model.panel] : nil)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: camera.fitted.width, height: camera.fitted.height)
                        .overlay { if let tint = settings.mangaOverlay { Color(tint) } }
                        .scaleEffect(camera.scale)
                        .offset(camera.offset)
                        .overlay {
                            Spotlight(hole: camera.hole(in: view))
                                .fill(.black.opacity(0.94), style: FillStyle(eoFill: true))
                                .frame(width: view.width, height: view.height)
                                .allowsHitTesting(false)
                        }
                        .frame(width: view.width, height: view.height)
                        .transition(.opacity)
                        .id(model.page)
                        .accessibilityElement()
                        .accessibilityLabel(model.panel >= 0 ? "Page \(model.page + 1), panel \(model.panel + 1) of \(analysis.panels.count)" : "Page \(model.page + 1), whole page")
                        .accessibilityHint("Swipe with three fingers or use the controls to move between panels")
                } else {
                    ProgressView().tint(.white)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag)
            .onTapGesture(coordinateSpace: .local) { tap(at: $0.x / max(view.width, 1)) }
        }
        .ignoresSafeArea()
        .task(id: model.page) { await load(model.page) }
        .task(id: playing) { await autoplay() }
        .accessibilityAction(named: "Next panel") { step(forward: true) }
        .accessibilityAction(named: "Previous panel") { step(forward: false) }
    }

    private func load(_ page: Int) async {
        async let img = model.image(page)
        async let analysis = model.analyse(page)
        let (loaded, _) = await (img, analysis)
        guard page == model.page else { return }
        withAnimation(moveAnimation(pageChange: true)) {
            image = loaded
            shownPage = page
        }
        model.prefetch(from: page + 1)
        if let forward = pendingStep {
            pendingStep = nil
            step(forward: forward)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > abs(value.translation.height), abs(dx) > 50 else { return }
            // In a right-to-left book, pulling the page right moves forward.
            step(forward: (dx > 0) == model.rightToLeft)
        }
    }

    /// Edges step at once, however fast they're tapped. Only the middle knows double-tap:
    /// two quick taps there return to the whole page (and leave the controls as they were).
    private func tap(at x: CGFloat) {
        if x < 0.3 { step(forward: model.rightToLeft) }
        else if x > 0.7 { step(forward: !model.rightToLeft) }
        else {
            toggleChrome()
            if Date.now.timeIntervalSince(lastCenterTap) < 0.35 {
                toggleWholePage()
                lastCenterTap = .distantPast
            } else {
                lastCenterTap = .now
            }
        }
    }

    private func step(forward: Bool) {
        guard shownPage == model.page else { pendingStep = forward; return }
        let before = model.page
        withAnimation(moveAnimation(pageChange: false)) {
            _ = forward ? model.nextPanel() : model.previousPanel()
        }
        if model.page == before, settings.haptics, model.isSplashPanel { Haptics.shared.impact() }
    }

    private func toggleWholePage() {
        guard model.panelStops(model.page) > 0 else { return }
        withAnimation(moveAnimation(pageChange: false)) { model.panel = model.panel == -1 ? 0 : -1 }
    }

    private func moveAnimation(pageChange: Bool) -> Animation? {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        switch settings.panelMove {
        case .glide: return pageChange ? .easeInOut(duration: 0.45) : Tokens.story
        case .fade: return .easeInOut(duration: 0.35)
        case .cut: return nil
        }
    }

    private func autoplay() async {
        while playing, !Task.isCancelled {
            try? await Task.sleep(for: model.panelHold)
            guard playing, !Task.isCancelled else { return }
            let before = (model.page, model.panel)
            step(forward: true)
            if before == (model.page, model.panel) { playing = false }
        }
    }
}

/// Where the camera points: the page fitted to the view, then scaled and moved so the
/// current panel fills the screen with a little air around it.
private struct Camera {
    let view: CGSize
    let fitted: CGSize
    let scale: CGFloat
    let offset: CGSize
    private let panelSize: CGSize

    init(view: CGSize, imageAspect: CGFloat, panel: CGRect?) {
        self.view = view
        let fit = min(view.width / imageAspect, view.height)
        fitted = CGSize(width: fit * imageAspect, height: fit)
        guard let r = panel else {
            scale = 1
            offset = .zero
            panelSize = fitted
            return
        }
        let pad: CGFloat = 14
        let w = r.width * fitted.width, h = r.height * fitted.height
        let k = max(1, min((view.width - pad * 2) / w, (view.height - pad * 2) / h))
        scale = k
        let center = CGPoint(x: (r.midX - 0.5) * fitted.width, y: (r.midY - 0.5) * fitted.height)
        offset = CGSize(width: -center.x * k, height: -center.y * k)
        panelSize = CGSize(width: w * k, height: h * k)
    }

    func hole(in view: CGSize) -> CGRect {
        CGRect(x: (view.width - panelSize.width) / 2, y: (view.height - panelSize.height) / 2,
               width: panelSize.width, height: panelSize.height).insetBy(dx: -2, dy: -2)
    }
}

/// The screen with a rectangular hole where the panel is. Animatable, so the hole
/// moves with the camera.
private struct Spotlight: Shape {
    var hole: CGRect

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(hole.minX, hole.minY), .init(hole.width, hole.height)) }
        set { hole = CGRect(x: newValue.first.first, y: newValue.first.second, width: newValue.second.first, height: newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addRoundedRect(in: hole, cornerSize: CGSize(width: 3, height: 3))
        return p
    }
}
