import SwiftUI

struct MangaReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MeleteClient.self) private var client
    @Environment(ReaderSettings.self) private var settings
    @Environment(ProgressStore.self) private var progress
    let entry: LibraryEntry

    @State private var model: MangaReaderModel?
    @State private var chrome = false
    @State private var playing = false
    @State private var sheet: Sheet?
    /// The page the slider shows while it moves; cleared once the jump is made.
    @State private var scrub: Double?
    @State private var scrubCommit: Task<Void, Never>?

    enum Sheet: String, Identifiable {
        case chapters, settings
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height && geo.size.width > 700
            ZStack {
                Color.black.ignoresSafeArea()
                if let model {
                    switch model.state {
                    case .loading: ProgressView().tint(.white)
                    case .notPrepared: notPrepared
                    case .failed(let message): failed(message)
                    case .ready: reader(model, wide: wide, insets: geo.safeAreaInsets)
                    }
                }
            }
        }
        .statusBarHidden(!chrome)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .task {
            if model == nil {
                let m = MangaReaderModel(entry: entry, client: client, settings: settings, progress: progress)
                model = m
                await m.start()
                m.prefetch(from: m.page)
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            Ambience.shared.stop()
        }
        .onChange(of: settings.mangaMode) { playing = false; model?.panel = -1 }
        .onChange(of: settings.ambientSound) { model?.updateAmbience() }
        .onChange(of: settings.ambientVolume) { Ambience.shared.setVolume(settings.ambientVolume) }
        .sheet(item: $sheet) { which in
            if let model {
                switch which {
                case .chapters: MangaChaptersSheet(model: model) { sheet = nil }
                case .settings: MangaSettingsSheet(model: model)
                }
            }
        }
    }

    @ViewBuilder
    private func reader(_ model: MangaReaderModel, wide: Bool, insets: EdgeInsets) -> some View {
        ZStack {
            switch settings.mangaMode {
            case .pages:
                MangaPagesView(model: model, settings: settings, wide: wide, toggleChrome: toggleChrome)
                    .ignoresSafeArea()
            case .panels:
                PanelReaderView(model: model, settings: settings, playing: $playing, toggleChrome: toggleChrome)
            case .strip:
                StripReaderView(model: model, settings: settings, playing: $playing, toggleChrome: toggleChrome)
            }
            if let banner = model.chapterBanner, !chrome {
                Text(banner)
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Tokens.Space.s5)
                    .padding(.vertical, Tokens.Space.s3)
                    .glassEffect(.regular, in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Tokens.Space.s4)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if chrome { controls(model, insets: insets) }
        }
        .onAppear { model.updateAmbience() }
    }

    private func toggleChrome() {
        withAnimation(Tokens.ui) { chrome.toggle() }
    }

    // MARK: Controls

    private func controls(_ model: MangaReaderModel, insets: EdgeInsets) -> some View {
        VStack {
            HStack(spacing: Tokens.Space.s3) {
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44)
                        // Toolbar icons stop growing at the largest standard size so they keep their 44 pt buttons.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                    .accessibilityLabel("Close volume")
                VStack(spacing: 2) {
                    Text(entry.fullTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let chapter = model.manifest?.chapter(containing: model.page) {
                        Text(chapter.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                Button { sheet = .chapters } label: { Image(systemName: "list.bullet").frame(width: 44, height: 44)
                        // Toolbar icons stop growing at the largest standard size so they keep their 44 pt buttons.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                    .accessibilityLabel("Chapters")
                Button { sheet = .settings } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                        // Toolbar icons stop growing at the largest standard size so they keep their 44 pt buttons.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                    .accessibilityLabel("Reading settings")
            }
            .padding(.horizontal, Tokens.Space.s2)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, Tokens.Space.s1)

            Spacer()

            VStack(spacing: Tokens.Space.s3) {
                @Bindable var settings = settings
                Picker("Reading mode", selection: $settings.mangaMode) {
                    ForEach(ReaderSettings.MangaMode.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)

                HStack {
                    if settings.mangaMode != .pages {
                        Button {
                            playing.toggle()
                            if playing { withAnimation(Tokens.ui) { chrome = false } }
                        } label: {
                            Label(playing ? "Pause" : (settings.mangaMode == .strip ? "Auto-scroll" : "Auto-advance"),
                                  systemImage: playing ? "pause.fill" : "play.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    Spacer()
                    Text(pageLabel(model))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                // The jump is made on release, or once the value rests. iOS can start a second
                // editing session right after release that never ends, and VoiceOver's adjust
                // sends values with no session at all, so neither may leave the label stuck.
                Slider(value: Binding(get: { scrub ?? Double(model.page) },
                                      set: { value in
                                          scrub = value.rounded()
                                          commitScrub(model, after: .milliseconds(350))
                                      }),
                       in: 0...Double(max(model.pageCount - 1, 1)), step: 1) { editing in
                    if !editing { commitScrub(model, after: .zero) }
                }
                // Manga read right to left, so the slider does too.
                .environment(\.layoutDirection, model.rightToLeft ? .rightToLeft : .leftToRight)
                .accessibilityLabel("Page")
                .accessibilityValue("\(Int(scrub ?? Double(model.page)) + 1) of \(model.pageCount)")
            }
            .padding(Tokens.Space.s4)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.bottom, Tokens.Space.s2)
        }
        .frame(maxWidth: 700)
        .foregroundStyle(.white)
        .transition(.opacity)
    }

    private func commitScrub(_ model: MangaReaderModel, after delay: Duration) {
        scrubCommit?.cancel()
        scrubCommit = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let target = scrub else { return }
            model.jump(to: Int(target))
            scrub = nil
        }
    }

    private func pageLabel(_ model: MangaReaderModel) -> String {
        if let scrub {
            let chapter = model.manifest?.chapter(containing: Int(scrub))?.title ?? ""
            return "\(chapter) · page \(Int(scrub) + 1)"
        }
        return "\(model.page + 1) of \(model.pageCount) · \(TimeText.minutes(model.minutesLeft)) left"
    }

    // MARK: States

    private var notPrepared: some View {
        VStack(spacing: Tokens.Space.s5) {
            CoverView(entry: entry, width: 150)
            Text("Melete is still preparing this volume")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text("Pages appear once Melete has unpacked them and found the panels. Volumes being read come first. Check back in a few minutes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Back to library") { dismiss() }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Tokens.onAccent)
        }
        .padding(Tokens.Space.s6)
        .frame(maxWidth: 480)
    }

    private func failed(_ message: String) -> some View {
        ContentUnavailableView {
            Label("This volume didn't open", systemImage: "book.closed")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") { Task { await model?.start() } }.buttonStyle(.borderedProminent).foregroundStyle(Tokens.onAccent)
            Button("Back to library") { dismiss() }
        }
    }
}

// MARK: Sheets

struct MangaChaptersSheet: View {
    let model: MangaReaderModel
    let picked: () -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array((model.manifest?.toc ?? []).enumerated()), id: \.offset) { _, chapter in
                    Button {
                        model.jump(to: chapter.start)
                        picked()
                    } label: {
                        HStack {
                            Text(chapter.title).foregroundStyle(.primary)
                            Spacer()
                            if model.manifest?.chapter(containing: model.page)?.start == chapter.start {
                                Text("Reading").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                            } else {
                                Text("Page \(chapter.start + 1)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

struct MangaSettingsSheet: View {
    @Environment(ReaderSettings.self) private var settings
    let model: MangaReaderModel

    var body: some View {
        @Bindable var settings = settings
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $settings.mangaMode) {
                        ForEach(ReaderSettings.MangaMode.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(settings.mangaMode.detail)
                }

                if settings.mangaMode == .panels {
                    Section {
                        Picker("Camera", selection: $settings.panelMove) {
                            ForEach(ReaderSettings.PanelMove.allCases) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        LabeledContent("Auto-advance pace") {
                            Slider(value: $settings.autoPace, in: 0.5...2).frame(maxWidth: 160)
                        }
                        Toggle("Haptics on big moments", isOn: $settings.haptics)
                    } header: {
                        Text("Panels")
                    } footer: {
                        Text("Each page shows whole first, then panel by panel. Double-tap for the whole page at any time. "
                             + "Haptics fire on splash panels; Melete's sound-effect tags will mark real impacts later.")
                    }
                }

                Section {
                    Toggle("Two-page spreads when wide", isOn: $settings.spreads)
                    if settings.spreads {
                        Toggle("Shift spreads by one page", isOn: $model.spreadOffset)
                    }
                    Toggle("Blend margins into the screen", isOn: $settings.matchMargins)
                    Toggle("Trim white margins", isOn: $settings.trimMargins)
                    Picker("Page tint", selection: $settings.pageFilter) {
                        ForEach(ReaderSettings.PageFilter.allCases) { Text($0.name).tag($0) }
                    }
                    Toggle("Dim pages with the Night theme", isOn: $settings.dimWithNight)
                    Toggle("Strip stops at page edges", isOn: $settings.stripSnap)
                } header: {
                    Text("Page")
                } footer: {
                    Text("When your books use Night, manga pages are dimmed too, so white paper doesn't glare in the dark. Strip stops at page edges for printed manga; webtoons always scroll freely.")
                }

                Section {
                    Toggle("Ambient sound", isOn: $settings.ambientSound)
                    if settings.ambientSound {
                        Slider(value: $settings.ambientVolume, in: 0...1).accessibilityLabel("Ambient volume")
                    }
                } header: {
                    Text("Sound")
                } footer: {
                    Text("Quiet room tone that changes only between chapters. For now it follows how dark the chapter's pages are; Melete's mood tags will replace that.")
                }
            }
            .navigationTitle("Reading settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
