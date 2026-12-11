import SwiftUI

struct BookContentsSheet: View {
    let model: BookReaderModel
    let picked: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(ReaderSettings.self) private var settings

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Section {
                        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                            Label("Story so far", systemImage: "text.book.closed")
                                .font(.body.weight(.semibold))
                            Text("A spoiler-free recap and a who's who, written only from the pages you've read. Arrives with Melete's local model; nothing leaves your server.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, Tokens.Space.s1)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Not available yet")
                    }
                    Section("Chapters") {
                        ForEach(Array((model.manifest?.toc ?? []).enumerated()), id: \.offset) { index, chapter in
                            Button {
                                Task {
                                    await model.jump(chapter: index)
                                    picked()
                                }
                            } label: {
                                row(index: index, chapter: chapter)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(model.position.chapter, anchor: .center) }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(settings.theme.accent)
        .presentationDetents([.medium, .large])
    }

    private func row(index: Int, chapter: BookManifest.Chapter) -> some View {
        let current = index == model.position.chapter
        let title = Int(chapter.title) != nil ? "Chapter \(chapter.title)" : chapter.title
        let minutes = TimeText.minutes(Double(chapter.words) / progress.wordsPerMinute)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(minutes).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if current {
                Text("Reading").font(.caption.weight(.semibold)).foregroundStyle(.tint)
            } else if index < model.position.chapter {
                Image(systemName: "checkmark").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Read")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct BookStyleSheet: View {
    @Environment(ReaderSettings.self) private var settings
    let mood: Mood

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Tokens.Space.s3) {
                        ForEach(PageTheme.allCases) { theme in
                            Button {
                                settings.theme = theme
                            } label: {
                                VStack(spacing: Tokens.Space.s1) {
                                    Text("Aa")
                                        .font(.system(size: 20, design: .serif))
                                        .foregroundStyle(theme.text)
                                        .frame(maxWidth: .infinity, minHeight: 52)
                                        .background(theme.background, in: .rect(cornerRadius: 10))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 10)
                                                .strokeBorder(settings.theme == theme ? settings.theme.accent : Tokens.line,
                                                              lineWidth: settings.theme == theme ? 2.5 : 1)
                                        }
                                    Text(theme.name).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(theme.name) theme")
                            .accessibilityAddTraits(settings.theme == theme ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, Tokens.Space.s1)
                }

                Section {
                    Stepper(value: $settings.fontSize, in: 14...32, step: 1) {
                        HStack {
                            Text("Size")
                            Spacer()
                            Text("\(Int(settings.fontSize)) pt").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    Picker("Typeface", selection: $settings.typeface) {
                        ForEach(ReaderSettings.Typeface.allCases) { face in
                            Text(face.name).font(Font(face.font(size: 17))).tag(face)
                        }
                    }
                    Picker("Line spacing", selection: $settings.leading) {
                        Text("Tight").tag(1.3)
                        Text("Normal").tag(1.5)
                        Text("Airy").tag(1.75)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Justify", isOn: $settings.justify)
                    Toggle("Line Guide", isOn: $settings.lineGuide)
                } footer: {
                    Text("Line Guide dims everything but one line. Tap the sides of the page to move it; the page turns after the last line.")
                }

                Section {
                    Picker("Page turn", selection: $settings.pageTurn) {
                        ForEach(ReaderSettings.PageTurn.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if UIDevice.current.userInterfaceIdiom == .pad, settings.pageTurn != .scroll {
                        Toggle("Two pages in landscape", isOn: $settings.twoPages)
                    }
                    Toggle("Chapter openers", isOn: $settings.chapterCards)
                    Toggle("Show time left", isOn: $settings.showTimeLeft)
                } header: {
                    Text("Pages")
                } footer: {
                    Text("Time left learns from your own reading speed. Turn it off to see page numbers instead.")
                }

                Section {
                    Toggle("Atmosphere", isOn: $settings.atmosphere)
                    Toggle("Ambient sound", isOn: $settings.ambientSound)
                    if settings.ambientSound {
                        HStack {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                            Slider(value: $settings.ambientVolume, in: 0...1)
                                .accessibilityLabel("Ambient volume")
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                    }
                } header: {
                    Text("Immersion")
                } footer: {
                    Text("This chapter feels \(mood.name.lowercased()), judged from its own words. The page edges glow to match on Dusk and Night, and the sound changes only between chapters. Melete's mood model will replace the guess.")
                }
            }
            .navigationTitle("Reading settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(settings.theme.accent)
        .presentationDetents([.medium, .large])
    }
}
