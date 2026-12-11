import SwiftUI
import CoreImage

/// The first page of a chapter, as a printed book would set it: the chapter's own art,
/// its number, its epigraph. The one deliberate moment of motion in the book reader.
struct ChapterOpenerView: View {
    let chapter: BookChapter
    let entry: LibraryEntry
    let theme: PageTheme
    let client: MeleteClient
    let minutes: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(spacing: Tokens.Space.s5) {
            Spacer(minLength: Tokens.Space.s7)
            if let art = chapter.opener?.art {
                // Chapter art is printed in the page's own ink: the line work keeps its shape,
                // the paper-coloured box around it disappears on every theme.
                InkArt(url: client.url(for: entry, art), ink: theme.text)
                    .environment(client)
                    .aspectRatio(chapter.opener?.artAspect ?? 3, contentMode: .fit)
                    .frame(maxWidth: 520)
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(shown || reduceMotion ? 1 : 1.04)
                    .accessibilityHidden(true)
            }
            VStack(spacing: Tokens.Space.s2) {
                Text(chapter.displayTitle)
                    .font(.system(size: 30, weight: .regular, design: .serif))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                if let subtitle = chapter.opener?.subtitle {
                    Text(subtitle)
                        .font(.system(.subheadline, design: .serif).smallCaps())
                        .tracking(1.5)
                        .foregroundStyle(theme.muted)
                }
            }
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 8)

            if let epigraph = chapter.opener?.epigraph, !epigraph.isEmpty {
                VStack(spacing: Tokens.Space.s3) {
                    ForEach(Array(epigraph.enumerated()), id: \.offset) { _, line in
                        Text(Self.styled(line))
                            .font(.system(.callout, design: .serif))
                            .italic()
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                    }
                }
                .frame(maxWidth: 440)
                .opacity(shown ? 1 : 0)
            }
            Spacer()
            if let minutes {
                Text("\(TimeText.minutes(minutes)) chapter")
                    .font(.caption)
                    .foregroundStyle(theme.muted)
                    .padding(.bottom, Tokens.Space.s7)
            }
        }
        .padding(.horizontal, Tokens.Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .timingCurve(0.45, 0, 0.2, 1, duration: 1.6)) { shown = true }
        }
    }

    /// Epigraphs are already italic, so marked italics flip back to roman, as in print.
    static func styled(_ raw: String) -> AttributedString {
        var out = AttributedString()
        var italic = false
        var run = ""
        func flush() {
            guard !run.isEmpty else { return }
            var piece = AttributedString(run)
            if italic { piece.inlinePresentationIntent = .emphasized }
            out += piece
            run = ""
        }
        for ch in raw {
            if ch == BookChapter.italicOn { flush(); italic = true }
            else if ch == BookChapter.italicOff { flush(); italic = false }
            else { run.append(ch) }
        }
        flush()
        return out
    }
}

/// After the last page: what's next in the series, so finishing leads somewhere.
struct BookEndView: View {
    let entry: LibraryEntry
    let next: LibraryEntry?
    let theme: PageTheme
    let client: MeleteClient
    let openNext: (LibraryEntry) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: Tokens.Space.s5) {
            Spacer()
            Text("The end")
                .font(.system(size: 34, weight: .regular, design: .serif))
                .foregroundStyle(theme.text)
            Text(entry.fullTitle)
                .font(.system(.body, design: .serif).italic())
                .foregroundStyle(theme.muted)
            if let next {
                VStack(spacing: Tokens.Space.s3) {
                    CoverView(entry: next, width: 110)
                        .environment(client)
                    Text("Next in \(next.series)")
                        .font(.footnote)
                        .foregroundStyle(theme.muted)
                    Text(next.fullTitle)
                        .font(.headline)
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.center)
                    Button("Start \(next.fullTitle)") { openNext(next) }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(theme.onAccent)
                }
                .padding(.top, Tokens.Space.s5)
            }
            Button("Close book", action: close)
                .buttonStyle(.bordered)
                .tint(theme.muted)
            Spacer()
        }
        .padding(Tokens.Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Chapter art printed in the page's own ink: the line work takes the theme's text colour and
/// the paper around it disappears, on every theme. The art is turned into a template image once,
/// at full resolution; a SwiftUI luminance mask is drawn at lower resolution and steps the edges.
private struct InkArt: View {
    @Environment(MeleteClient.self) private var client
    let url: URL
    let ink: Color
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(ink)
                    .aspectRatio(contentMode: .fit)
            }
        }
        .task(id: url) {
            guard let source = try? await ImageStore.shared.image(url, maxPixel: 1400, client: client) else { return }
            image = await Task.detached(priority: .userInitiated) { InkArt.inkMask(source) }.value
        }
    }

    /// Dark pixels become opaque, light paper becomes clear. Some publishers' art was enlarged
    /// from a small bitmap and has stepped edges, so it is blurred slightly first and the
    /// steep curve below puts the crisp line back without the steps.
    nonisolated static func inkMask(_ image: UIImage) -> UIImage? {
        guard let original = image.cgImage else { return nil }
        let input = CIImage(cgImage: original)
        let softened = input.clampedToExtent().applyingGaussianBlur(sigma: 2.2).cropped(to: input.extent)
        guard let cg = CIContext(options: [.useSoftwareRenderer: false]).createCGImage(softened, from: input.extent) else { return nil }
        let w = cg.width, h = cg.height
        guard let gray = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        gray.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let src = gray.data?.assumingMemoryBound(to: UInt8.self),
              let dst = out.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let srcRow = gray.bytesPerRow, dstRow = out.bytesPerRow
        for y in 0..<h {
            for x in 0..<w {
                // Smoothstep between 30% and 65% darkness: paper and haze go clear, line work
                // goes solid, and only the softened edge keeps the in-between values.
                let darkness = Double(255 - Int(src[y * srcRow + x])) / 255
                let t = min(max((darkness - 0.3) / 0.35, 0), 1)
                let alpha = t * t * (3 - 2 * t)
                let i = y * dstRow + x * 4
                dst[i] = 0; dst[i + 1] = 0; dst[i + 2] = 0
                dst[i + 3] = UInt8(alpha * 255)
            }
        }
        guard let masked = out.makeImage() else { return nil }
        return UIImage(cgImage: masked).withRenderingMode(.alwaysTemplate)
    }
}
