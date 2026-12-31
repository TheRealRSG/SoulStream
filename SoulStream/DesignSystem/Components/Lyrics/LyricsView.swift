import SwiftUI
import SwiftSonic

struct LyricsView: View {
    @Bindable var viewModel: LyricsViewModel
    var onShareLine: (Int) -> Void

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .loaded(let structured):
                loadedContent(structured)

            case .empty:
                emptyState

            case .unsupported:
                unsupportedState

            case .error(let message):
                errorState(message)
            }
        }
        .onAppear { viewModel.setVisible(true) }
        .onDisappear { viewModel.setVisible(false) }
        .onChange(of: viewModel.isPlaying) { _, _ in viewModel.reconcileTracking() }
    }

    @ViewBuilder
    private func loadedContent(_ structured: StructuredLyrics) -> some View {
        let displayLines = viewModel.displayLines.count == structured.line.count
            ? viewModel.displayLines
            : LyricsWordHighlight.displayLines(for: structured)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    ForEach(Array(displayLines.enumerated()), id: \.offset) { index, line in
                        VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                            LyricsLineView(
                                value: line.text,
                                words: line.words,
                                index: index,
                                currentIndex: viewModel.currentLineIndex,
                                currentWordIndex: viewModel.currentWordIndex,
                                isSynced: structured.synced,
                                voice: line.voice,
                                isTappable: structured.synced && structured.line[index].start != nil,
                                onTap: { viewModel.userTapped(lineIndex: index) },
                                onShare: { onShareLine(index) }
                            )
                            if viewModel.romanizedLines.indices.contains(index), let pronunciation = viewModel.romanizedLines[index] {
                                Text(pronunciation).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.7))
                            }
                            if viewModel.companionLines.indices.contains(index), let translation = viewModel.companionLines[index] {
                                Text(translation).font(.headline).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 200)
            }
            .scrollIndicators(.hidden)
            .onChange(of: viewModel.currentLineIndex) { _, newIndex in
                guard viewModel.autoScrollEnabled,
                      !viewModel.isUserScrolling,
                      let newIndex else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(newIndex, anchor: .center)
                }
            }
            .onScrollPhaseChange { _, newPhase in
                switch newPhase {
                case .interacting:
                    viewModel.userStartedScrolling()
                case .decelerating, .idle:
                    guard viewModel.isUserScrolling else { return }
                    viewModel.userStoppedScrolling()
                default:
                    break
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                header
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 16) {
            Menu {
                if viewModel.availableLanguages.count > 1 {
                    Section("Lyrics language") {
                        ForEach(viewModel.availableLanguages, id: \.self) { lang in
                            Button(displayName(for: lang)) {
                                viewModel.selectLanguage(lang)
                            }
                        }
                    }
                }
                if !viewModel.companionLanguages.isEmpty {
                    Section("Additional language") {
                        Button("None") { viewModel.companionLanguage = nil }
                        ForEach(viewModel.companionLanguages, id: \.self) { lang in
                            Button(displayName(for: lang)) { viewModel.companionLanguage = lang }
                        }
                    }
                }
                Toggle("Show Romanization", isOn: $viewModel.showRomanization)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                    if viewModel.availableLanguages.count > 1 {
                        Text(displayName(for: viewModel.activeLanguage ?? "und"))
                    }
                }
                .font(.callout)
                .foregroundStyle(.white.opacity(0.8))
            }
            .accessibilityLabel("Lyrics language options")

            Spacer()

            Button {
                viewModel.autoScrollEnabled.toggle()
            } label: {
                Image(systemName: viewModel.autoScrollEnabled
                    ? "arrow.up.arrow.down.circle.fill"
                    : "arrow.up.arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No lyrics available")
                .font(.soulStreamDetailTitle)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unsupportedState: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Lyrics not supported")
                .font(.soulStreamDetailTitle)
                .foregroundStyle(.secondary)
            Text("Update your Navidrome server to enable the songLyrics extension")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.octagon")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Failed to load lyrics")
                .font(.soulStreamDetailTitle)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func displayName(for lang: String) -> String {
        guard lang != "und", lang != "xxx" else { return "—" }
        return Locale.current.localizedString(forLanguageCode: lang)?.capitalized ?? lang.uppercased()
    }
}
