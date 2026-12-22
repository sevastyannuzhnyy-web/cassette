// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import AppIntents
import SwiftUI
import WidgetKit

struct PicksWidgetView: View {
    let entry: PicksEntry

    /// Устаревшие строки и пустой виджет без кнопок: тап по ним сам открывает приложение.
    private static let openHint = "Открой, чтобы обновить"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: SharedPicks.moment(entry.date))
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(height: 24)
            if entry.rows.isEmpty {
                Text(verbatim: Self.openHint)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ForEach(entry.rows) { row in
                    if entry.isStale {
                        rowLabel(row)
                    } else {
                        Button(intent: PlayPickIntent(pick: row.pick)) { rowLabel(row) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 6, trailing: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if entry.hasMore, !entry.isStale { moreButton }
        }
        .containerBackground(for: .widget) { Color(uiColor: .secondarySystemBackground) }
    }

    /// Область 44 pt по центру шапки, поэтому лежит поверх верха первой строки.
    private var moreButton: some View {
        Button(intent: NextPicksIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 2)
        .accessibilityLabel(Text(verbatim: "Другие треки"))
    }

    private func rowLabel(_ row: PicksEntry.Row) -> some View {
        let isPlaying = !entry.isStale && row.id == entry.playingId
        return HStack(spacing: 10) {
            cover(row.cover)
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .opacity(entry.isStale ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: row.pick.shownTitle)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(entry.isStale ? .secondary : .primary)
                subtitle(row.pick, isPlaying: isPlaying)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if isPlaying {
                Image(systemName: "waveform")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color("CassetteAccent"))
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
        }
        // Меньше 39 на маленьких iPhone: там средний виджет ниже 158 pt.
        .frame(maxWidth: .infinity, maxHeight: 39)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func subtitle(_ pick: SharedPick, isPlaying: Bool) -> Text {
        if entry.isStale { return Text(verbatim: Self.openHint) }
        if isPlaying { return Text(verbatim: entry.isWavePlaying ? "Играет, дальше волна" : "Играет") }
        guard pick.loved else { return Text(verbatim: pick.artist) }
        return Text(verbatim: "★ \(pick.artist)").accessibilityLabel(Text(verbatim: "\(pick.artist), в любимом"))
    }

    @ViewBuilder
    private func cover(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFill()
        } else {
            Image(systemName: "music.note")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary)
        }
    }
}
#endif
