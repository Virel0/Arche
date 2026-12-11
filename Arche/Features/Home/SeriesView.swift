import SwiftUI

/// Every volume of a series, including the ones not in the library.
/// Gaps can be requested; Melete has no request queue yet, so requests are kept on the device.
struct SeriesView: View {
    @Environment(MeleteClient.self) private var client
    let name: String
    let open: (LibraryEntry) -> Void
    let covers: Namespace.ID

    @AppStorage("arche.requested") private var requestedRaw = ""
    @State private var announcement: String?

    private var items: [LibraryEntry] { client.series.first { $0.name == name }?.items ?? [] }

    /// 1…highest owned. Melete should send the real total (MangaUpdates, or the book series) later.
    private var slots: [Int] {
        let top = items.map(\.order).max() ?? 0
        return top > 0 ? Array(1...top) : []
    }

    private var requested: Set<String> { Set(requestedRaw.split(separator: ",").map(String.init)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(Tokens.muted)
                    .padding(.horizontal, Tokens.Space.s4)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: Tokens.Space.s4, alignment: .top)],
                          spacing: Tokens.Space.s5) {
                    ForEach(slots, id: \.self) { number in
                        if let entry = items.first(where: { $0.order == number }) {
                            Tile(entry: entry, width: 104, open: open, covers: covers)
                        } else {
                            gap(number)
                        }
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
            }
            .padding(.bottom, Tokens.Space.s7)
        }
        .background(Tokens.bg)
        .navigationTitle(name)
        .toolbarTitleDisplayMode(.inlineLarge)
        .overlay(alignment: .bottom) {
            if let announcement {
                Text(announcement)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.vertical, Tokens.Space.s3)
                    .glassEffect()
                    .padding(.bottom, Tokens.Space.s5)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var summary: String {
        let owned = items.count
        let missing = slots.count - owned
        let unit = items.first?.kind == .book ? "book" : "volume"
        var text = "\(owned) \(unit)\(owned == 1 ? "" : "s") in your library"
        if missing > 0 { text += ", \(missing) missing" }
        return text
    }

    private func key(_ number: Int) -> String { "\(name)#\(number)" }

    private func gap(_ number: Int) -> some View {
        let isRequested = requested.contains(key(number))
        let unit = items.first?.kind == .book ? "Book" : "Volume"
        return VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            RoundedRectangle(cornerRadius: Tokens.Radius.cover)
                .strokeBorder(Tokens.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .frame(width: 104, height: 156)
                .overlay {
                    Text("\(number)")
                        .font(.system(size: 34, weight: .semibold, design: .serif))
                        .foregroundStyle(Tokens.line)
                }
            Text("\(unit) \(number)")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Tokens.muted)
            Button(isRequested ? "Requested" : "Request") {
                toggle(number)
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(isRequested ? Tokens.muted : Tokens.accentFallback)
            .accessibilityLabel(isRequested ? "\(unit) \(number) requested. Cancel request" : "Request \(unit.lowercased()) \(number)")
        }
        .frame(width: 104, alignment: .leading)
    }

    private func toggle(_ number: Int) {
        var set = requested
        let k = key(number)
        let unit = items.first?.kind == .book ? "Book" : "Volume"
        if set.contains(k) {
            set.remove(k)
            show("Request for \(unit.lowercased()) \(number) cancelled")
        } else {
            set.insert(k)
            show("\(unit) \(number) requested")
        }
        requestedRaw = set.sorted().joined(separator: ",")
    }

    private func show(_ text: String) {
        withAnimation(Tokens.ui) { announcement = text }
        UIAccessibility.post(notification: .announcement, argument: text)
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(Tokens.ui) { if announcement == text { announcement = nil } }
        }
    }
}
