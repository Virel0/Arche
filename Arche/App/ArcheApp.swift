import SwiftUI

@main
struct ArcheApp: App {
    @State private var client = MeleteClient()
    @State private var settings = ReaderSettings.shared
    @State private var progress = ProgressStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(client)
                .environment(settings)
                .environment(progress)
                .preferredColorScheme(.dark)
                .tint(Tokens.accentFallback)
        }
    }
}

/// What's open in the reader. Identified by the publication, so the same book
/// isn't presented twice.
struct ReaderTarget: Identifiable, Hashable {
    let entry: LibraryEntry
    var id: String { entry.id }
}

struct RootView: View {
    @Environment(MeleteClient.self) private var client
    @State private var path: [String] = []
    @State private var reading: ReaderTarget?
    @Namespace private var covers

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(open: open, showSeries: { path.append($0) }, covers: covers)
                .navigationDestination(for: String.self) { series in
                    SeriesView(name: series, open: open, covers: covers)
                }
        }
        .fullScreenCover(item: $reading) { target in
            Group {
                switch target.entry.kind {
                case .manga: MangaReaderView(entry: target.entry)
                case .book: BookReaderView(entry: target.entry, openOther: open)
                }
            }
            // The reader grows out of the cover that was tapped, like opening the book.
            .navigationTransition(.zoom(sourceID: target.id, in: covers))
        }
        .task { await client.loadLibrary() }
        .onOpenURL { url in
            // arche://read/<id>, used by tests and, later, Melete's share links.
            if url.host() == "read", let id = url.pathComponents.last, let entry = client.entry(id) {
                open(entry)
            }
        }
    }

    private func open(_ entry: LibraryEntry) {
        guard reading != nil else {
            reading = ReaderTarget(entry: entry)
            return
        }
        // From the end of one book to the next: a full-screen cover doesn't swap its content,
        // so close this reader and open the next one once it has gone.
        reading = nil
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            reading = ReaderTarget(entry: entry)
        }
    }
}
