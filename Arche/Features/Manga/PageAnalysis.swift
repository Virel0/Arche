import UIKit

/// What the reader knows about one manga page: its panels in reading order, where the
/// artwork sits inside the margins, and what colour the margins are.
///
/// Melete will send panels as a Readium Guided Navigation document (guided.json, one object
/// per panel with `imgref: "p012.jpg#xywh=percent:…"`); `guidedObjects` emits that shape so
/// the on-device cutter and the server's detector are interchangeable.
nonisolated struct PageAnalysis: Sendable {
    /// Panel rectangles in unit coordinates (0…1 of the page), in reading order.
    let panels: [CGRect]
    /// The artwork without its blank margins, in unit coordinates.
    let content: CGRect
    /// 0 (black) … 1 (white): the colour of the page's outer margin.
    let marginTone: CGFloat
    /// Average brightness of the page, 0…1. Very dark runs of pages feel dark.
    let brightness: CGFloat

    var marginColor: UIColor { UIColor(white: marginTone, alpha: 1) }

    func guidedObjects(href: String) -> [[String: String]] {
        panels.map { r in
            let f = { (v: CGFloat) in String(format: "%.2f", v * 100) }
            return ["imgref": "\(href)#xywh=percent:\(f(r.minX)),\(f(r.minY)),\(f(r.width)),\(f(r.height))", "role": "panel"]
        }
    }
}

/// A rule-based panel cutter (recursive XY cut on gutters), the on-device stand-in for
/// Melete's model. Gutters can be white or black: shōnen manga use both.
nonisolated enum PanelCutter {
    private static let width = 220

    static func analyse(_ image: UIImage, rightToLeft: Bool) -> PageAnalysis {
        guard let cg = image.cgImage else { return .whole }
        let w = width
        let h = max(1, Int(CGFloat(w) * CGFloat(cg.height) / CGFloat(cg.width)))
        var pixels = [UInt8](repeating: 0, count: w * h)
        // The context writes into `pixels` while drawing, so the buffer pointer must stay valid
        // for the whole draw, not just the context's creation.
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return .whole }
        let grid = Grid(pixels: pixels, w: w, h: h)

        let full = Region(x0: 0, y0: 0, x1: w, y1: h)
        var content = grid.trim(full)
        // A blank or nearly blank page trims to almost nothing: treat it as one whole page.
        if Double(content.area) < Double(full.area) * 0.05 { content = full }
        var panels: [Region] = []
        grid.cut(content, rightToLeft: rightToLeft, depth: 0, into: &panels)
        let minArea = Double(w * h) * 0.02
        var kept = panels.filter { Double($0.area) >= minArea }
        if kept.isEmpty { kept = [content] }

        let unit = { (r: Region) in
            CGRect(x: CGFloat(r.x0) / CGFloat(w), y: CGFloat(r.y0) / CGFloat(h),
                   width: CGFloat(r.x1 - r.x0) / CGFloat(w), height: CGFloat(r.y1 - r.y0) / CGFloat(h))
        }
        let total = pixels.reduce(0) { $0 + Int($1) }
        return PageAnalysis(panels: kept.map(unit), content: unit(content),
                            marginTone: grid.edgeTone, brightness: CGFloat(total) / CGFloat(w * h * 255))
    }

    struct Region {
        var x0, y0, x1, y1: Int
        var area: Int { max(0, x1 - x0) * max(0, y1 - y0) }
    }

    struct Grid {
        let pixels: [UInt8]
        let w: Int, h: Int

        private func lum(_ x: Int, _ y: Int) -> UInt8 { pixels[y * w + x] }

        enum Line { case art, white, black }

        /// A line is gutter when nearly all of it is paper-white, or nearly all ink-black.
        private func kind(_ count: Int, _ value: (Int) -> UInt8) -> Line {
            guard count > 0 else { return .white }
            var white = 0, black = 0
            for i in 0..<count {
                let v = value(i)
                if v > 222 { white += 1 } else if v < 40 { black += 1 }
            }
            let need = Int(Double(count) * 0.97)
            return white >= need ? .white : (black >= need ? .black : .art)
        }

        func row(_ y: Int, _ r: Region) -> Line { kind(r.x1 - r.x0) { lum(r.x0 + $0, y) } }
        func col(_ x: Int, _ r: Region) -> Line { kind(r.y1 - r.y0) { lum(x, r.y0 + $0) } }
        func rowIsGutter(_ y: Int, _ r: Region) -> Bool { row(y, r) != .art }
        func colIsGutter(_ x: Int, _ r: Region) -> Bool { col(x, r) != .art }

        func trim(_ r: Region) -> Region {
            var r = r
            while r.y0 < r.y1 - 1, rowIsGutter(r.y0, r) { r.y0 += 1 }
            while r.y1 > r.y0 + 1, rowIsGutter(r.y1 - 1, r) { r.y1 -= 1 }
            while r.x0 < r.x1 - 1, colIsGutter(r.x0, r) { r.x0 += 1 }
            while r.x1 > r.x0 + 1, colIsGutter(r.x1 - 1, r) { r.x1 -= 1 }
            return r
        }

        /// Splits a region at runs of gutter lines; returns the pieces between them.
        private func split(_ r: Region, rows: Bool) -> [Region] {
            let start = rows ? r.y0 : r.x0, end = rows ? r.y1 : r.x1
            var pieces: [Region] = []
            var pieceStart: Int?
            var gutterRun = 0
            for i in start..<end {
                let line = rows ? row(i, r) : col(i, r)
                if line != .art {
                    gutterRun += 1
                    // Black gutters must be wider: dark art is full of thin black lines.
                    if let s = pieceStart, gutterRun >= (line == .black ? 4 : 2) {
                        let stop = i - gutterRun + 1
                        if stop - s > 4 { pieces.append(rows ? Region(x0: r.x0, y0: s, x1: r.x1, y1: stop) : Region(x0: s, y0: r.y0, x1: stop, y1: r.y1)) }
                        pieceStart = nil
                    }
                } else {
                    if pieceStart == nil { pieceStart = i }
                    gutterRun = 0
                }
            }
            if let s = pieceStart, end - s > 4 {
                pieces.append(rows ? Region(x0: r.x0, y0: s, x1: r.x1, y1: end) : Region(x0: s, y0: r.y0, x1: end, y1: r.y1))
            }
            return pieces
        }

        /// Pieces too thin to be panels are usually art (window bars, speed lines, a black sky)
        /// cut off by a false gutter, so they rejoin their neighbour instead of standing alone.
        private func mergeThin(_ pieces: [Region], rows: Bool) -> [Region] {
            let isThin = { (p: Region) in
                rows ? Double(p.y1 - p.y0) < Double(h) * 0.08 : Double(p.x1 - p.x0) < Double(w) * 0.2
            }
            var out: [Region] = []
            for piece in pieces {
                if let last = out.last, isThin(piece) || isThin(last) {
                    out[out.count - 1] = Region(x0: min(last.x0, piece.x0), y0: min(last.y0, piece.y0),
                                                x1: max(last.x1, piece.x1), y1: max(last.y1, piece.y1))
                } else {
                    out.append(piece)
                }
            }
            return out
        }

        /// Rows first (top to bottom), then columns (right to left for manga), recursively.
        func cut(_ r: Region, rightToLeft: Bool, depth: Int, into out: inout [Region]) {
            guard depth < 6 else { out.append(r); return }
            let rows = mergeThin(split(r, rows: true).map(trim), rows: true)
            if rows.count > 1 {
                for piece in rows { cut(piece, rightToLeft: rightToLeft, depth: depth + 1, into: &out) }
                return
            }
            var cols = mergeThin(split(r, rows: false).map(trim), rows: false)
            if cols.count > 1 {
                if rightToLeft { cols.reverse() }
                for piece in cols { cut(piece, rightToLeft: rightToLeft, depth: depth + 1, into: &out) }
                return
            }
            out.append(r)
        }

        /// Brightness of the outermost ring of pixels: the page's margin colour.
        var edgeTone: CGFloat {
            var sum = 0, n = 0
            for x in 0..<w { sum += Int(lum(x, 0)) + Int(lum(x, h - 1)); n += 2 }
            for y in 0..<h { sum += Int(lum(0, y)) + Int(lum(w - 1, y)); n += 2 }
            let tone = CGFloat(sum) / CGFloat(max(n, 1) * 255)
            // Snap near-white and near-black so a speck of ink doesn't tint the whole screen grey.
            return tone > 0.85 ? 1 : (tone < 0.15 ? 0 : tone)
        }
    }
}

nonisolated extension PageAnalysis {
    static let whole = PageAnalysis(panels: [CGRect(x: 0, y: 0, width: 1, height: 1)],
                                    content: CGRect(x: 0, y: 0, width: 1, height: 1), marginTone: 1, brightness: 0.8)
}
