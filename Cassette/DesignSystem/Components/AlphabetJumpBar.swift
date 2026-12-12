// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Полоса букв справа от списка: только буквы, что есть в списке (латиница, кириллица, «#»),
/// сжатая точками, когда все не влезают по высоте. Правило букв в `AlphabetIndex`.
struct AlphabetJumpBar: View {
    let availableLetters: Set<String>
    let onLetterTap: (String) -> Void

    @State private var selectedLetter: String?
    /// Высота раскладки: не растёт от сворачивания заголовка и не меняется под пальцем (`AlphabetBarRegion`).
    @State private var region = AlphabetBarRegion()
    @State private var lastFrame: CGRect = .zero
    /// GestureState, а не State: прерванный системой жест (звонок, алерт) сбрасывает его сам, без onEnded.
    @GestureState private var isTouching = false
    #if os(iOS)
    /// Буква под пальцем в текущем проведении; сбрасывается в конце, чтобы повторный тап снова листал.
    @State private var dragLetter: String?
    @State private var lastHapticTime: Date = .distantPast
    #endif

    private static let verticalPadding: CGFloat = 8

    private var letters: [String] { AlphabetIndex.ordered(availableLetters) }

    var body: some View {
        GeometryReader { geo in
            let height = region.height > 0 ? region.height : geo.size.height
            let layout = AlphabetBarLayout(letters: letters, height: height - 2 * Self.verticalPadding)
            Group {
                #if os(iOS)
                iOSBar(layout)
                #else
                macOSBar(layout)
                #endif
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            // Прижата к низу: прибавка высоты сверху (свернулся заголовок) полосу не сдвигает.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            lastFrame = frame
            applyFrame()
        }
        .frame(width: 22)
        #if os(iOS)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Указатель букв")
        .accessibilityValue(selectedLetter ?? letters.first ?? "")
        .accessibilityAdjustableAction { direction in
            let all = letters
            guard !all.isEmpty else { return }
            let current = selectedLetter.flatMap { all.firstIndex(of: $0) }
            let next: Int
            switch direction {
            case .increment: next = current.map { min($0 + 1, all.count - 1) } ?? 0
            case .decrement: next = current.map { max($0 - 1, 0) } ?? 0
            @unknown default: return
            }
            select(all[next])
        }
        #endif
    }

    private func applyFrame() {
        region = region.updated(bottom: lastFrame.maxY, height: lastFrame.height, isTouching: isTouching)
    }

    private func select(_ letter: String) {
        selectedLetter = letter
        onLetterTap(letter)
    }

    @ViewBuilder
    private func itemView(_ item: AlphabetBarLayout.Item, fontSize: CGFloat) -> some View {
        switch item {
        case .letter(let letter):
            Text(verbatim: letter)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(Color.cassetteAccent)
        case .dot:
            Circle()
                .fill(Color.cassetteAccent)
                .frame(width: 4, height: 4)
        }
    }

    #if os(iOS)
    private func iOSBar(_ layout: AlphabetBarLayout) -> some View {
        VStack(spacing: 2) {
            ForEach(layout.items, id: \.self) { item in
                itemView(item, fontSize: 11)
                    .frame(width: 14, height: 16)
            }
        }
        .padding(.vertical, Self.verticalPadding)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouching) { _, touching, _ in touching = true }
                .onChanged { value in
                    guard let letter = layout.letter(atY: value.location.y - Self.verticalPadding),
                          letter != dragLetter else { return }
                    dragLetter = letter
                    select(letter)
                    let now = Date()
                    if now.timeIntervalSince(lastHapticTime) > 0.04 {
                        lastHapticTime = now
                        HapticFeedback.selection.trigger()
                    }
                }
        )
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            dragLetter = nil
            applyFrame()
        }
    }
    #else
    private func macOSBar(_ layout: AlphabetBarLayout) -> some View {
        VStack(spacing: 2) {
            ForEach(layout.items, id: \.self) { item in
                Button {
                    if let letter = Self.target(of: item, in: layout) { select(letter) }
                } label: {
                    itemView(item, fontSize: 10)
                        .frame(width: 14, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, Self.verticalPadding)
        .padding(.horizontal, 4)
    }

    /// Буква кнопки; точка ведёт к средней из пропущенных.
    private static func target(of item: AlphabetBarLayout.Item, in layout: AlphabetBarLayout) -> String? {
        guard let row = layout.items.firstIndex(of: item) else { return nil }
        return layout.letter(atY: CGFloat(row) * AlphabetBarLayout.pitch + AlphabetBarLayout.pitch / 2)
    }
    #endif
}

// MARK: - Helpers

/// Буква, под которой имя лежит в полосе (`AlphabetIndex.letter`).
/// `nonisolated` so the Songs list can index a whole library off the main actor.
nonisolated func alphabetFirstLetter(of name: String) -> String {
    AlphabetIndex.letter(of: name)
}

extension Collection {
    /// Computes the set of first letters present in the collection for a given string key path.
    func availableAlphabetLetters(keyPath: KeyPath<Element, String>) -> Set<String> {
        Set(self.map { alphabetFirstLetter(of: $0[keyPath: keyPath]) })
    }
}

/// Returns the ID of the first item whose key-path value starts with `letter`.
func firstAlphabetItemID<T: Identifiable>(
    forLetter letter: String,
    in items: [T],
    keyPath: KeyPath<T, String>
) -> T.ID? {
    items.first { alphabetFirstLetter(of: $0[keyPath: keyPath]) == letter }?.id
}
