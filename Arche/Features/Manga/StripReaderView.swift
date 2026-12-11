import SwiftUI

/// Strip mode: every page in one vertical scroll, edge to edge, like a webtoon.
/// Optional auto-scroll at the reader's pace.
struct StripReaderView: View {
    let model: MangaReaderModel
    let settings: ReaderSettings
    @Binding var playing: Bool
    let toggleChrome: () -> Void

    @State private var position = ScrollPosition(idType: Int.self)
    @State private var offset: CGFloat = 0
    @State private var viewport: CGSize = .zero
    /// False until a scroll to the reader's page has landed. Before that the stack is still at
    /// the top of the volume, and reporting those pages would show the wrong chapter and save them.
    @State private var landed = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<model.pageCount, id: \.self) { index in
                    StripPage(model: model, index: index, tint: settings.mangaOverlay)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition($position)
        // Auto-scroll moves a fraction of a point at a time; snapping would pull it back to the edge.
        .scrollTargetBehavior(PageEdges(enabled: snaps && !playing))
        .scrollIndicators(.hidden)
        .background(Color.black)
        .ignoresSafeArea()
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = y }
        .onScrollGeometryChange(for: CGSize.self) { $0.containerSize } action: { _, size in viewport = size }
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.4) { visible in
            guard landed else { landed = visible.contains(model.page); return }
            if let first = visible.min(), first != model.page { model.didShow(page: first) }
        }
        .onTapGesture { toggleChrome() }
        .onAppear { position.scrollTo(id: model.page, anchor: .top) }
        .onChange(of: model.jumpVersion) {
            landed = false
            position.scrollTo(id: model.page, anchor: .top)
        }
        .task(id: playing) { await autoscroll() }
    }

    /// Printed manga stops at page edges, but only while a whole page fits on screen: a page
    /// taller than the screen must scroll freely or its lower half could never be read.
    private var snaps: Bool {
        guard settings.stripSnap, !model.isWebtoon, viewport.width > 0 else { return false }
        return viewport.width / model.typicalAspect <= viewport.height + 1
    }

    /// 60 points a second at pace 1: about a phone screen every 12 seconds.
    private func autoscroll() async {
        while playing, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            position.scrollTo(y: offset + 60 * settings.autoPace / 60)
        }
    }
}

private struct StripPage: View {
    let model: MangaReaderModel
    let index: Int
    let tint: UIColor?
    @State private var image: UIImage?

    var body: some View {
        let aspect = model.manifest?.readingOrder[safe: index]?.aspect ?? (2.0 / 3.0)
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                    .overlay { if let tint { Color(tint) } }
            } else {
                Color(white: 0.06)
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Page \(index + 1)")
        .task { image = await model.image(index, maxPixel: 1600) }
    }
}

/// Snaps to the nearest page edge when enabled; otherwise the scroll is free.
private struct PageEdges: ScrollTargetBehavior {
    var enabled: Bool

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard enabled else { return }
        ViewAlignedScrollTargetBehavior().updateTarget(&target, context: context)
    }
}
