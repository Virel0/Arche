import SwiftUI

/// An image from Melete, downsampled and cached. Shows a quiet placeholder while
/// loading and a retry button if the load fails.
struct RemoteImage: View {
    @Environment(MeleteClient.self) private var client
    let url: URL
    var maxPixel: CGFloat = 600
    var contentMode: ContentMode = .fill
    var placeholder: Color = Tokens.surface
    var onLoad: ((UIImage) -> Void)? = nil

    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else if failed {
                Button {
                    failed = false
                    attempt += 1
                } label: {
                    Label("Retry image", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .tint(Tokens.muted)
                .accessibilityLabel("Image didn't load. Retry")
            } else {
                placeholder
            }
        }
        .task(id: "\(url.absoluteString)#\(attempt)") {
            if let hit = ImageStore.shared.cached(url, maxPixel: maxPixel) {
                image = hit
                onLoad?(hit)
                return
            }
            do {
                let loaded = try await ImageStore.shared.image(url, maxPixel: maxPixel, client: client)
                withAnimation(Tokens.ui) { image = loaded }
                onLoad?(loaded)
            } catch is CancellationError {
            } catch {
                failed = true
            }
        }
    }
}

struct CoverView: View {
    @Environment(MeleteClient.self) private var client
    let entry: LibraryEntry
    var width: CGFloat = 120
    var onLoad: ((UIImage) -> Void)? = nil

    var body: some View {
        RemoteImage(url: client.coverURL(entry), maxPixel: max(300, width * 3), onLoad: onLoad)
            .frame(width: width, height: width * 1.5)
            .clipShape(.rect(cornerRadius: Tokens.Radius.cover))
            .overlay {
                RoundedRectangle(cornerRadius: Tokens.Radius.cover)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
            .accessibilityHidden(true)
    }
}

enum CoverColor {
    /// The cover's strongest saturated hue, lifted to a lightness that reads on the dark chrome.
    /// Falls back to the brand gold for grey covers.
    static func accent(from image: UIImage) -> Color {
        guard let cg = image.cgImage else { return Tokens.accentFallback }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Tokens.accentFallback }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        var buckets = [Double](repeating: 0, count: 24)
        var hueSum = [Double](repeating: 0, count: 24)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = UIColor(red: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                            blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            guard s > 0.3, b > 0.25 else { continue }
            // Weighted by area, not brightness: the colour that covers the cover wins,
            // not a small bright highlight.
            let bucket = min(23, Int(h * 24))
            buckets[bucket] += 1
            hueSum[bucket] += Double(h)
        }
        guard let best = buckets.indices.max(by: { buckets[$0] < buckets[$1] }), buckets[best] > 20 else {
            return Tokens.accentFallback
        }
        let hue = hueSum[best] / buckets[best]
        // Same lightness for every cover, so contrast on the chrome stays predictable.
        return Color(hue: hue, saturation: 0.55, brightness: 0.92)
    }
}
