import SwiftUI

struct HomeView: View {
    @Environment(MeleteClient.self) private var client
    @Environment(ProgressStore.self) private var progress
    let open: (LibraryEntry) -> Void
    let showSeries: (String) -> Void
    let covers: Namespace.ID

    var body: some View {
        Group {
            switch client.state {
            case .loading where client.library.isEmpty:
                loading
            case .failed(let message) where client.library.isEmpty:
                ContentUnavailableView {
                    Label("Library unavailable", systemImage: "books.vertical")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await client.loadLibrary() } }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(Tokens.onAccent)
                }
            default:
                if client.library.isEmpty {
                    ContentUnavailableView("Nothing to read yet",
                                           systemImage: "books.vertical",
                                           description: Text("Add books or manga to Melete's library folder. They appear here once Melete has scanned them."))
                } else {
                    content
                }
            }
        }
        .background(Tokens.bg)
        .navigationTitle("Library")
        .toolbarTitleDisplayMode(.inlineLarge)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s6) {
                if let hero = heroEntry {
                    ContinueHero(entry: hero.entry, locator: hero.locator, open: open, covers: covers)
                }
                ForEach(client.series, id: \.name) { series in
                    Shelf(name: series.name, items: series.items, open: open, showSeries: showSeries, covers: covers)
                }
            }
            .padding(.bottom, Tokens.Space.s7)
        }
        .refreshable { await client.loadLibrary() }
    }

    private var heroEntry: (entry: LibraryEntry, locator: Locator?)? {
        if let last = progress.lastRead, let entry = client.entry(last.id), last.locator.totalProgression < 0.995 {
            return (entry, last.locator)
        }
        return client.library.first(where: \.isReadable).map { ($0, nil) }
    }

    private var loading: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(Tokens.surface).frame(height: 260)
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4).fill(Tokens.surface).frame(width: 140, height: 18)
                    HStack(spacing: Tokens.Space.s4) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: Tokens.Radius.cover).fill(Tokens.surface).frame(width: 110, height: 165)
                        }
                    }
                }
            }
            .padding(Tokens.Space.s4)
        }
        .accessibilityLabel("Loading your library")
    }
}

// MARK: Continue

struct ContinueHero: View {
    @Environment(MeleteClient.self) private var client
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: LibraryEntry
    let locator: Locator?
    let open: (LibraryEntry) -> Void
    let covers: Namespace.ID
    @State private var accent: Color = Tokens.accentFallback

    var body: some View {
        HStack(alignment: .bottom, spacing: Tokens.Space.s5) {
                CoverView(entry: entry, width: 132) { image in
                    accent = CoverColor.accent(from: image)
                }
                .matchedTransitionSource(id: entry.id, in: covers)

                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    Text(locator == nil ? "New in your library" : "Continue")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                    Text(entry.fullTitle)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Tokens.text)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Tokens.muted)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    }
                    if let locator {
                        ProgressView(value: locator.totalProgression)
                            .tint(accent)
                            .accessibilityLabel("\(Int(locator.totalProgression * 100)) percent read")
                    }
                    Button {
                        open(entry)
                    } label: {
                        Label(locator == nil ? "Start reading" : "Resume", systemImage: entry.kind == .book ? "book.fill" : "book.pages.fill")
                            .font(.body.weight(.semibold))
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .foregroundStyle(Tokens.onAccent)
                    .padding(.top, Tokens.Space.s2)
                }
                // On iPad the card is wide; keep the progress bar to the length of the text.
                .frame(maxWidth: 440, alignment: .leading)
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s7)
            .frame(maxWidth: .infinity, alignment: .bottomLeading)
            .background {
                // The cover, blurred and darkened, fills the card so each book brings its own light.
                RemoteImage(url: client.coverURL(entry), maxPixel: 200)
                    .blur(radius: 40)
                    .opacity(0.55)
                    .overlay(LinearGradient(colors: [.clear, Tokens.bg], startPoint: .top, endPoint: .bottom))
                    .clipped()
                    .accessibilityHidden(true)
            }
    }

    private var detail: String? {
        if let locator {
            var parts: [String] = []
            if let title = locator.title { parts.append(title) }
            if let left = timeLeft(locator) { parts.append("\(TimeText.minutes(left)) left in the \(entry.kind == .book ? "book" : "volume")") }
            return parts.joined(separator: "\n")
        }
        switch entry.kind {
        case .book: return [entry.author, entry.words.map { "About \(TimeText.minutes(Double($0) / progress.wordsPerMinute))" }].compactMap { $0 }.joined(separator: "\n")
        case .manga: return entry.pages.map { "\($0) pages" }
        }
    }

    private func timeLeft(_ locator: Locator) -> Double? {
        let remaining = 1 - locator.totalProgression
        switch entry.kind {
        case .book: return entry.words.map { Double($0) * remaining / progress.wordsPerMinute }
        case .manga: return entry.pages.map { Double($0) * remaining * progress.secondsPerPage / 60 }
        }
    }
}

// MARK: Shelves

struct Shelf: View {
    let name: String
    let items: [LibraryEntry]
    let open: (LibraryEntry) -> Void
    let showSeries: (String) -> Void
    let covers: Namespace.ID
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Button {
                showSeries(name)
            } label: {
                HStack(spacing: Tokens.Space.s1) {
                    Text(name).font(.title3.weight(.semibold))
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.muted)
                }
                .foregroundStyle(Tokens.text)
                .frame(minHeight: 44)
            }
            .accessibilityHint("Shows every volume, including the ones you don't have")
            .padding(.horizontal, Tokens.Space.s4)

            if typeSize.isAccessibilitySize {
                // Very large text doesn't fit under a cover: one row per volume instead.
                LazyVStack(alignment: .leading, spacing: Tokens.Space.s4) {
                    ForEach(items) { item in
                        Tile(entry: item, open: open, covers: covers)
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Tokens.Space.s4) {
                        ForEach(items) { item in
                            Tile(entry: item, open: open, covers: covers)
                        }
                    }
                    .padding(.horizontal, Tokens.Space.s4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

struct Tile: View {
    @Environment(ProgressStore.self) private var progress
    let entry: LibraryEntry
    var width: CGFloat = 112
    let open: (LibraryEntry) -> Void
    let covers: Namespace.ID
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button { open(entry) } label: {
            if typeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: Tokens.Space.s4) {
                    cover(width: 72)
                    VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                        Text(entry.displayTitle).font(.footnote.weight(.medium)).foregroundStyle(Tokens.text)
                        Text(status).font(.caption).foregroundStyle(Tokens.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                tile
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.fullTitle), \(status)")
        .accessibilityAddTraits(.isButton)
    }

    private var tile: some View {
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                cover(width: width)
                Text(entry.displayTitle)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Tokens.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(status)
                    .font(.caption)
                    .foregroundStyle(Tokens.muted)
            }
            .frame(width: width, alignment: .leading)
    }

    private func cover(width: CGFloat) -> some View {
                CoverView(entry: entry, width: width)
                    .overlay(alignment: .bottom) {
                        if let value = fraction, value > 0 {
                            ProgressView(value: value)
                                .tint(.white)
                                .padding(Tokens.Space.s2)
                                .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                                .clipShape(.rect(bottomLeadingRadius: Tokens.Radius.cover, bottomTrailingRadius: Tokens.Radius.cover))
                        }
                    }
                    .opacity(entry.isReadable ? 1 : 0.55)
                    .matchedTransitionSource(id: entry.id, in: covers)
    }

    private var fraction: Double? { progress.locator(entry.id)?.totalProgression }

    private var status: String {
        if !entry.isReadable { return "Preparing" }
        guard let value = fraction else { return entry.kind == .book ? (entry.author ?? "") : "\(entry.pages ?? 0) pages" }
        if value >= 0.995 { return "Finished" }
        return "\(Int(value * 100))% read"
    }
}
