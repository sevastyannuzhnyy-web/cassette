// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Переключатель «Держать Любимое в телефоне» с размером; одно и то же в «Загрузках» и в Настройках.
struct FavoritesKeepToggle: View {
    let keeper: FavoritesKeeper
    @State private var removalCount = 0
    @State private var isAskingToRemove = false
    @State private var isTurningOff = false

    var body: some View {
        Toggle(isOn: Binding(
            get: { keeper.isEnabled },
            set: { on in on ? keeper.enable() : askToTurnOff() }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: FavoritesKeep.toggleTitle)
                if !caption.isEmpty {
                    Text(caption)
                        .font(.cassetteCaption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(isTurningOff)
        .confirmationDialog(
            FavoritesKeep.removeQuestion(removalCount),
            isPresented: $isAskingToRemove,
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) { turnOff(removeFiles: true) }
            Button("Оставить скачанными") { turnOff(removeFiles: false) }
            Button("Отменить", role: .cancel) {}
        }
        .task {
            await keeper.refreshCounts()
            await keeper.previewIfNeeded()
        }
    }

    private var caption: String {
        FavoritesKeep.toggleCaption(knowsStarred: keeper.knowsStarred, songs: keeper.starredCount, bytes: keeper.estimatedBytes)
    }

    private func askToTurnOff() {
        Task {
            let count = await keeper.removableCount()
            if count == 0 {
                turnOff(removeFiles: false)
            } else {
                removalCount = count
                isAskingToRemove = true
            }
        }
    }

    private func turnOff(removeFiles: Bool) {
        isTurningOff = true
        Task {
            await keeper.disable(removeFiles: removeFiles)
            isTurningOff = false
        }
    }
}

/// Строка «Любимое · N из M» сверху «Загрузок»; вторая строка объясняет, чего ждёт недокачанное.
struct FavoritesKeepProgressRow: View {
    let keeper: FavoritesKeeper

    var body: some View {
        NavigationLink(value: HomeDestination.libraryFavorites) {
            HStack(spacing: CassetteSpacing.m) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(Color.cassetteAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(FavoritesKeep.progressLine(onDisk: keeper.onDiskCount, total: keeper.starredCount))
                        .font(.cassetteCellTitle)
                        .monospacedDigit()
                    if let line = FavoritesKeep.statusLine(keeper.status, remaining: keeper.remainingCount, total: keeper.starredCount) {
                        Text(line)
                            .font(.cassetteCaption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if keeper.status == .syncing {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.vertical, CassetteSpacing.xs)
        }
    }
}

extension FavoritesKeep {
    /// Название переключателя: на маке и iPad «в телефоне» звучит чужим.
    @MainActor static var toggleTitle: String {
        #if os(macOS)
        "Держать Любимое на Маке"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "Держать Любимое на iPad" : "Держать Любимое в телефоне"
        #endif
    }
}
