import AVFoundation
import SwiftUI

struct BookReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MeleteClient.self) private var client
    @Environment(ReaderSettings.self) private var settings
    @Environment(ProgressStore.self) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: LibraryEntry
    var openOther: (LibraryEntry) -> Void = { _ in }

    @State private var model: BookReaderModel?
    @State private var speech = ReadAloud()
    @State private var chrome = false
    @State private var sheet: Sheet?
    /// The position the slider shows while it moves; cleared once the jump is made.
    @State private var scrub: Double?
    @State private var scrubCommit: Task<Void, Never>?

    enum Sheet: String, Identifiable {
        case contents, style
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                settings.theme.background.ignoresSafeArea()
                if let model {
                    switch model.state {
                    case .loading:
                        ProgressView().tint(settings.theme.muted)
                    case .failed(let message):
                        failure(message)
                    case .ready:
                        reader(model)
                    }
                } else {
                    ProgressView().tint(settings.theme.muted)
                }
            }
            .ignoresSafeArea()
            .onAppear { setUp(geo) }
            .onChange(of: geo.size) { setUp(geo) }
        }
        .statusBarHidden(!chrome)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(settings.theme.colorScheme)
        .tint(settings.theme.accent)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            speech.stop()
            Ambience.shared.stop()
            ListenActivityController.shared.end()
            ListenControl.toggle = nil
        }
        .onChange(of: settings.fontSize) { model?.relayout() }
        .onChange(of: settings.leading) { model?.relayout() }
        .onChange(of: settings.typeface) { model?.relayout() }
        .onChange(of: settings.justify) { model?.relayout() }
        .onChange(of: settings.theme) { model?.relayout() }
        .onChange(of: settings.chapterCards) { model?.refreshPages() }
        .onChange(of: settings.lineGuide) { model?.refreshPages() }
        .onChange(of: settings.twoPages) { model?.updateGeometry() }
        .onChange(of: settings.pageTurn) { model?.updateGeometry() }
        .onChange(of: settings.showTimeLeft) { model?.refreshPages() }
        .onChange(of: settings.ambientSound) { model?.updateAmbience() }
        .onChange(of: settings.ambientVolume) { Ambience.shared.setVolume(settings.ambientVolume) }
        .sheet(item: $sheet) { which in
            if let model {
                switch which {
                case .contents: BookContentsSheet(model: model) { sheet = nil; chrome = false }
                case .style: BookStyleSheet(mood: model.mood)
                }
            }
        }
    }

    private func setUp(_ geo: GeometryProxy) {
        let insets = geo.safeAreaInsets
        let full = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                          height: geo.size.height + insets.top + insets.bottom)
        let edge = UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
        if model == nil {
            let m = BookReaderModel(entry: entry, client: client, settings: settings, progress: progress)
            m.close = { dismiss() }
            m.openNext = { openOther($0) }
            m.setGeometry(size: full, insets: edge)
            model = m
            Task { await m.start() }
        } else {
            model?.setGeometry(size: full, insets: edge)
        }
    }

    // MARK: Reader

    @ViewBuilder
    private func reader(_ model: BookReaderModel) -> some View {
        ZStack {
            if settings.pageTurn == .scroll {
                BookScrollView(model: model, settings: settings) { toggleChrome() }
                    .ignoresSafeArea()
            } else {
                BookPager(model: model, settings: settings, speech: speech) { toggleChrome() }
                    // A new pager when the spine changes: one page, or two side by side.
                    .id("\(settings.pageTurn.rawValue)-\(model.twoUp)")
                    .ignoresSafeArea()
            }
            atmosphere(model)
            bookEdge(model)
            if let note = model.resumeNote, !chrome {
                resumeCard(note, model: model)
            }
            if chrome { controls(model) }
        }
        .onChange(of: model.position) {
            if model.resumeNote != nil { withAnimation(Tokens.ui) { model.resumeNote = nil } }
        }
    }

    private func toggleChrome() {
        withAnimation(Tokens.ui) { chrome.toggle() }
    }

    /// Light in the room: the page edges lean towards the chapter's mood. Night and Dusk only;
    /// on a light page it would read as a stain, not as light.
    @ViewBuilder
    private func atmosphere(_ model: BookReaderModel) -> some View {
        if settings.atmosphere, settings.theme.isDark {
            RadialGradient(colors: [.clear, .clear, model.mood.glow.opacity(0.85)],
                           center: .center, startRadius: 0, endRadius: max(model.screenSize.width, model.screenSize.height) * 0.75)
                .blendMode(.screen)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 3), value: model.mood)
                .accessibilityHidden(true)
        }
    }

    /// A hairline at the foot of the screen showing how far through the book you are,
    /// with a notch at each chapter: the sense of place a printed book's thickness gives.
    private func bookEdge(_ model: BookReaderModel) -> some View {
        GeometryReader { geo in
            let fraction = model.fraction(model.position)
            ZStack(alignment: .leading) {
                Rectangle().fill(settings.theme.muted.opacity(0.18))
                Rectangle().fill(settings.theme.muted.opacity(0.55)).frame(width: geo.size.width * fraction)
            }
            .frame(height: 1)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, model.textFrame.minX)
        .padding(.bottom, max(model.insets.bottom - 6, 10))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func resumeCard(_ note: BookReaderModel.ResumeNote, model: BookReaderModel) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            HStack {
                Text("Where you left off")
                    .font(.footnote.weight(.semibold))
                Text(note.when, format: .relative(presentation: .named))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(Tokens.ui) { model.resumeNote = nil }
                } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 32, height: 32)
                }
                .accessibilityLabel("Dismiss")
            }
            Text("…" + note.snippet)
                .font(.system(.callout, design: .serif))
                .italic()
                .lineLimit(4)
        }
        .padding(Tokens.Space.s4)
        .glassEffect(.regular, in: .rect(cornerRadius: Tokens.Radius.card))
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.top, model.insets.top + Tokens.Space.s2)
        .frame(maxWidth: 560, maxHeight: .infinity, alignment: .top)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: Controls

    private func controls(_ model: BookReaderModel) -> some View {
        VStack {
            HStack(spacing: Tokens.Space.s3) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        // Toolbar icons stop growing at the largest standard size so they keep their 44 pt buttons.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .accessibilityLabel("Close book")
                VStack(spacing: 2) {
                    Text(entry.fullTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let chapter = model.chapter(model.position.chapter) {
                        Text(chapter.displayTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                Button { sheet = .contents } label: {
                    Image(systemName: "list.bullet").frame(width: 44, height: 44)
                        // Toolbar icons stop growing at the largest standard size so they keep their 44 pt buttons.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .accessibilityLabel("Contents")
                Button { sheet = .style } label: {
                    Image(systemName: "textformat.size").frame(width: 44, height: 44)
                        // Toolbar icons stop growing at the largest standard size so they keep their 44 pt buttons.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .accessibilityLabel("Reading settings")
            }
            .padding(.horizontal, Tokens.Space.s2)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, model.insets.top + Tokens.Space.s1)

            Spacer()

            VStack(spacing: Tokens.Space.s3) {
                if let back = model.returnPoint {
                    Button {
                        model.goBack()
                    } label: {
                        Label("Back to \(model.chapter(back.chapter)?.displayTitle ?? "where you were")", systemImage: "arrow.uturn.backward")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                }
                VStack(spacing: Tokens.Space.s2) {
                    HStack {
                        listenButton(model)
                        Spacer()
                        Text(scrubLabel(model))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    // The jump is made on release, or once the value rests. iOS can start a second
                    // editing session right after release that never ends, and VoiceOver's adjust
                    // sends values with no session at all, so neither may leave the label stuck.
                    Slider(value: Binding(get: { scrub ?? model.fraction(model.position) },
                                          set: { value in
                                              scrub = value
                                              commitScrub(model, after: .milliseconds(350))
                                          }),
                           in: 0...1) { editing in
                        if !editing { commitScrub(model, after: .zero) }
                    }
                    .accessibilityLabel("Position in book")
                    .accessibilityValue("\(Int((scrub ?? model.fraction(model.position)) * 100)) percent")
                }
                .padding(Tokens.Space.s4)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.bottom, model.insets.bottom + Tokens.Space.s2)
        }
        .frame(maxWidth: 700)
        .foregroundStyle(settings.theme.text)
        .transition(.opacity)
    }

    private func commitScrub(_ model: BookReaderModel, after delay: Duration) {
        scrubCommit?.cancel()
        scrubCommit = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let target = scrub else { return }
            await model.jump(fraction: target)
            // A newer value may have arrived while the chapter loaded; leave that one showing.
            if scrub == target { scrub = nil }
        }
    }

    private func scrubLabel(_ model: BookReaderModel) -> String {
        if let scrub {
            return "\(chapterTitle(at: scrub, model)) · \(Int(scrub * 100))%"
        }
        return "\(TimeText.minutes(model.minutesLeftInBook(model.position))) left in book"
    }

    private func chapterTitle(at fraction: Double, _ model: BookReaderModel) -> String {
        guard let toc = model.manifest?.toc else { return "" }
        let target = Int(Double(model.totalWords) * fraction)
        var words = 0
        for chapter in toc {
            words += chapter.words
            if words >= target { return Int(chapter.title) != nil ? "Chapter \(chapter.title)" : chapter.title }
        }
        return toc.last?.title ?? ""
    }

    /// Narrator and dialogue voices. A second voice for speech in quotes is the first step to a
    /// voice per character, which waits for Melete to say who speaks each line.
    @ViewBuilder
    private var voicePickers: some View {
        @Bindable var settings = settings
        let voices = VoiceChoice.available()
        Picker(selection: Binding(get: { settings.narratorVoice ?? voices.first?.identifier ?? "" },
                                  set: { settings.narratorVoice = $0 })) {
            ForEach(voices, id: \.identifier) { Text(VoiceChoice.label($0)).tag($0.identifier) }
        } label: {
            Label("Narrator", systemImage: "person.wave.2")
        }
        .pickerStyle(.menu)
        Picker(selection: $settings.dialogueVoice) {
            Text("Same as narrator").tag(String?.none)
            ForEach(voices, id: \.identifier) { Text(VoiceChoice.label($0)).tag(Optional($0.identifier)) }
        } label: {
            Label("Dialogue", systemImage: "quote.bubble")
        }
        .pickerStyle(.menu)
        Section {
            Text("For a more natural voice, download a Premium one in Settings.")
        }
    }

    private func listenButton(_ model: BookReaderModel) -> some View {
        Menu {
            Button {
                startReading(model)
            } label: {
                Label("Read aloud with this device's voice", systemImage: "waveform")
            }
            voicePickers
            Section("Narrated audiobook") {
                Text("Melete has no audiobook for this book. When it has one, the narrator reads here and the text follows along.")
            }
        } label: {
            Label(speech.isSpeaking ? "Stop" : "Listen", systemImage: speech.isSpeaking ? "stop.fill" : "headphones")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 32)
        } primaryAction: {
            if speech.isSpeaking { stopReading(model) } else { startReading(model) }
        }
        .accessibilityHint(speech.isSpeaking ? "Stops reading aloud" : "Reads this page aloud and turns pages as it goes")
    }

    /// Reads from the current page on, turning pages as each one finishes.
    private func startReading(_ model: BookReaderModel) {
        var p = model.position
        if p.page == BookPosition.opener { p.page = 0; model.jump(to: p, remember: false) }
        guard p.chapter < model.chapterCount, let layout = model.layout(p.chapter) else { return }
        withAnimation(Tokens.ui) { chrome = false }
        let range = layout.characterRange(page: p.page)
        speech.speak(layout.text(page: p.page), offset: range.location,
                     narrator: VoiceChoice.voice(settings.narratorVoice),
                     dialogue: settings.dialogueVoice.flatMap { AVSpeechSynthesisVoice(identifier: $0) }) {
            guard let next = model.after(model.position), next.chapter < model.chapterCount else {
                stopReading(model)
                return
            }
            model.jump(to: next, remember: false)
            startReading(model)
        }
        showListening(model, playing: true)
    }

    private func stopReading(_ model: BookReaderModel) {
        speech.stop()
        showListening(model, playing: false)
    }

    /// Keeps the Lock Screen's Live Activity in step, and lets its button pause and resume.
    private func showListening(_ model: BookReaderModel, playing: Bool) {
        let p = model.position
        let state = ListenAttributes.ContentState(
            chapter: model.chapter(p.chapter)?.displayTitle ?? "",
            fraction: model.fraction(p),
            minutesLeft: Int(model.minutesLeftInBook(p).rounded()),
            isPlaying: playing)
        ListenActivityController.shared.show(title: model.entry.fullTitle, author: model.entry.author ?? "", state: state)
        ListenControl.toggle = {
            if speech.isSpeaking { stopReading(model) } else { startReading(model) }
        }
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("This book didn't open", systemImage: "book.closed")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") { Task { await model?.start() } }.buttonStyle(.borderedProminent).foregroundStyle(settings.theme.onAccent)
            Button("Close book") { dismiss() }
        }
    }
}
