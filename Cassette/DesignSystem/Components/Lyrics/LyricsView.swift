// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftSonic
import Translation

/// Full-player lyrics panel. Displays all five ViewModel states with tiered blur on lines.
struct LyricsView: View {
    @Bindable var viewModel: LyricsViewModel
    /// Lines fade out above `LyricsTransportBar`, which the caller puts over the bottom of the screen.
    var fadesAboveBar = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsTranslation = false
    /// Lines are growing or shrinking right now: the current one is held in place on every frame.
    @State private var isResizing = false

    private var translation: LyricsTranslationModel { viewModel.translation }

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
        // A track change hands this view a brand-new view model, which starts out believing it is
        // not on screen — and `onAppear` does not fire again, because the view itself never left.
        // Without this, the line tracking stopped at the end of the first song and only came back
        // by hiding and showing the panel.
        .onChange(of: viewModel.songId) { _, _ in viewModel.setVisible(true) }
        .onChange(of: viewModel.isPlaying) { _, _ in viewModel.reconcileTracking() }
    }

    // MARK: - Loaded

    @ViewBuilder
    private func loadedContent(_ structured: StructuredLyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    ForEach(Array(structured.line.enumerated()), id: \.offset) { index, line in
                        LyricsLineView(
                            value: line.value,
                            translation: translation.translations?[index],
                            showsTranslation: showsTranslation,
                            index: index,
                            currentIndex: viewModel.currentLineIndex,
                            isSynced: structured.synced,
                            isTappable: structured.synced && line.start != nil,
                            onTap: { viewModel.userTapped(lineIndex: index) }
                        )
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 200)
            }
            .scrollIndicators(.hidden)
            // Lines fade out below the header instead of running under its buttons.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 36)
                    Color.black
                    if fadesAboveBar {
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: LyricsTransportBar.fadeStart - LyricsTransportBar.fadeEnd)
                        Color.clear
                            .frame(height: LyricsTransportBar.fadeEnd)
                    }
                }
                .ignoresSafeArea(edges: .bottom)
            }
            .onAppear { follow(viewModel.currentLineIndex, proxy: proxy, animation: nil) }
            .onChange(of: viewModel.currentLineIndex) { _, newIndex in
                follow(newIndex, proxy: proxy, animation: .easeInOut(duration: 0.3))
            }
            .onChange(of: viewModel.recenterRequest) {
                follow(viewModel.recenterIndex, proxy: proxy, animation: .easeInOut(duration: 0.3))
            }
            .onChange(of: translation.isShown, initial: true) { _, isShown in
                guard isShown != showsTranslation else { return }
                isResizing = true
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    showsTranslation = isShown
                } completion: {
                    isResizing = false
                }
            }
            .onScrollGeometryChange(for: CGFloat.self, of: \.contentSize.height) { _, _ in
                if isResizing { follow(viewModel.currentLineIndex, proxy: proxy, animation: nil) }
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
                    .overlay(alignment: .bottom) {
                        translationStatus.alignmentGuide(.bottom) { $0[.top] }
                    }
            }
            .background {
                if let request = translation.request {
                    LyricsTranslationRunner(model: translation, request: request)
                        .id(request.id)
                }
            }
        }
        // Cached lyrics can replace the old ones within a frame: a new song still starts from its first line.
        .id(viewModel.songId)
    }

    private func follow(_ index: Int?, proxy: ScrollViewProxy, animation: Animation?) {
        guard viewModel.autoScrollEnabled, !viewModel.isUserScrolling, let index else { return }
        withAnimation(animation) {
            proxy.scrollTo(index, anchor: .center)
        }
    }

    // MARK: - Translation

    private var translationButton: some View {
        Button {
            translation.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: translation.isOn ? "character.bubble.fill" : "character.bubble")
                    .symbolEffect(.pulse, isActive: translation.isWorking && !reduceMotion)
                Text(verbatim: "Перевод")
                    .lineLimit(1)
            }
            .font(.callout)
            .foregroundStyle(.white.opacity(translation.isOn ? 1 : 0.6))
            .cassetteHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "Перевод"))
        .accessibilityValue(Text(verbatim: translation.isOn ? "Включён" : "Выключен"))
    }

    private var statusMessage: String? {
        switch translation.phase {
        case .downloading: "Скачиваю перевод…"
        case .failed(let message): message
        case .off, .translating, .shown: nil
        }
    }

    /// Поверх текста, а не в шапке: выросшая шапка сдвинула бы строки.
    private var translationStatus: some View {
        ZStack {
            if let statusMessage {
                Text(verbatim: statusMessage)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, CassetteSpacing.l)
                    .padding(.vertical, CassetteSpacing.s)
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: CassetteCornerRadius.hero))
                    .environment(\.colorScheme, .dark)
                    .padding(.horizontal, CassetteSpacing.l)
                    .transition(.opacity)
                    .task(id: statusMessage) {
                        AccessibilityNotification.Announcement(statusMessage).post()
                        try? await Task.sleep(for: .seconds(6))
                        if !Task.isCancelled { translation.dismissFailure() }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: statusMessage)
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 16) {
            if viewModel.availableLanguages.count > 1 {
                Menu {
                    ForEach(viewModel.availableLanguages, id: \.self) { lang in
                        Button(displayName(for: lang)) {
                            viewModel.selectLanguage(lang)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                        Text(displayName(for: viewModel.selectedLanguage ?? "und"))
                    }
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
                }
            }

            if translation.isAvailable {
                translationButton
            }

            Spacer()

            Button {
                viewModel.autoScrollEnabled.toggle()
            } label: {
                Image(systemName: viewModel.autoScrollEnabled
                    ? "arrow.up.arrow.down.circle.fill"
                    : "arrow.up.arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Прокрутка за песней"))
            .accessibilityValue(Text(verbatim: viewModel.autoScrollEnabled ? "Включена" : "Выключена"))
        }
        .padding(.horizontal, CassetteSpacing.l)
        .padding(.vertical, 12)
    }

    // MARK: - Empty states

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No lyrics available")
                .font(.cassetteDetailTitle)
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
                .font(.cassetteDetailTitle)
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
                .font(.cassetteDetailTitle)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { Task { await viewModel.load() } } label: { Text(verbatim: "Повторить") }
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func displayName(for lang: String) -> String {
        guard lang != "und", lang != "xxx" else { return "—" }
        return Locale.current.localizedString(forLanguageCode: lang)?.capitalized ?? lang.uppercased()
    }
}

/// Держит задачу перевода, пока текст на экране и запрос тот же.
private struct LyricsTranslationRunner: View {
    let model: LyricsTranslationModel
    let request: LyricsTranslationModel.Request

    var body: some View {
        if let translate = model.translator.translate {
            Color.clear.task { await model.run(request, with: translate) }
        } else {
            Color.clear.translationTask(source: request.source, target: LyricsTranslator.target) { session in
                await model.run(request) { texts in
                    try await session.translations(from: texts.map { .init(sourceText: $0) }).map(\.targetText)
                }
            }
        }
    }
}
