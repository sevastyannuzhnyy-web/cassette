// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Карточка итогов года: 360×640 pt, картинкой 1080×1920 (`WrappedShareCardRenderer`).
/// Один и тот же вид стоит на последнем экране истории и уходит в «Поделиться». Кегли фиксированные,
/// настройки шрифта и темы устройства на картинку не влияют.
struct WrappedShareCardView: View {
    static let size = CGSize(width: 360, height: 640)

    let year: Int
    let data: WrappedData
    var cover: PlatformImage?

    /// Киноварь Moozig: акцент светлой темы, белый текст на нём читается.
    private static let background = Color(hex: "#D63A0C")
    private static let inset: CGFloat = 24
    /// Вместе с пустым полем последней цифры: краска кончается не ближе 10 pt от края карточки.
    static let numberWidth: CGFloat = 340
    private static let artFrame = CGRect(x: 48, y: 164, width: 312, height: 312)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Self.background
            art
            number
            side
            artistLines
            brand
        }
        .foregroundStyle(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
        .environment(\.legibilityWeight, .regular)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spokenText))
    }

    // MARK: - Content

    /// Часы как на слайде минут (вниз до целого); год короче часа считается в минутах, а не «0 часов».
    var total: (value: Int, unit: String) {
        let minutes = max(0, Int(data.totalSecondsListened / 60))
        let hours = minutes / 60
        return hours > 0 || minutes == 0
            ? (hours, hours.ruForm("час", "часа", "часов"))
            : (minutes, minutes.ruForm("минута", "минуты", "минут"))
    }

    var caption: String { "\(total.unit) музыки в \(String(year))" }

    var artistName: String? {
        let name = data.topArtists.first?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }

    /// Под обложкой стоит имя исполнителя года, поэтому она его: альбом, а без альбома в топе портрет.
    static func coverArtId(_ data: WrappedData) -> String? {
        guard let artist = data.topArtists.first, !artist.name.isEmpty else { return data.topAlbums.first?.albumId }
        return data.topAlbums.first { $0.artistName == artist.name }?.albumId ?? artist.coverArtId
    }

    private var spokenText: String {
        let hours = "\(total.value) \(caption)"
        return artistName.map { "\(hours). Исполнитель года \($0)" } ?? hours
    }

    // MARK: - Layers

    private var art: some View {
        ZStack {
            Color.white.opacity(0.1)
            if let cover {
                Image(platformImage: cover)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 96, weight: .medium))
                    .foregroundStyle(.white.opacity(0.22))
            }
        }
        .frame(width: Self.artFrame.width, height: Self.artFrame.height)
        .clipped()
        .offset(x: Self.artFrame.minX, y: Self.artFrame.minY)
    }

    private var number: some View {
        let text = String(total.value)
        let size = WrappedCardFit.numberSize(text, maxWidth: Self.numberWidth)
        // Вес 900 из макета в SF выглядит как heavy: black шире и упирается в край карточки.
        return Text(verbatim: text)
            .font(.system(size: size, weight: .heavy))
            .tracking(size * WrappedCardFit.numberTracking)
            .fixedSize()
            // На фоне тень не видна, а на светлой обложке держит низ белых цифр.
            .shadow(color: Self.background, radius: 3)
            .shadow(color: Self.background, radius: 3)
            .cardPosition(x: 14, baseline: 174)
    }

    private var side: some View {
        Text(verbatim: caption)
            .font(.system(size: 19, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: 286, height: 24, alignment: .trailing)
            .rotationEffect(.degrees(-90))
            .position(x: 26, y: 333)
    }

    @ViewBuilder
    private var artistLines: some View {
        if let artistName {
            let width = Self.size.width - Self.inset * 2
            let fit = WrappedCardFit.artist(artistName, maxWidth: width)
            ForEach(Array(fit.lines.enumerated()), id: \.offset) { index, line in
                Text(verbatim: line)
                    .font(.system(size: fit.size, weight: .heavy))
                    .tracking(fit.size * WrappedCardFit.artistTracking)
                    .lineLimit(1)
                    .frame(maxWidth: width, alignment: .leading)
                    .cardPosition(x: Self.inset, baseline: 564.5 - fit.size * CGFloat(fit.lines.count - 1 - index))
            }
        }
    }

    private var brand: some View {
        HStack(spacing: CassetteSpacing.s) {
            MoozigMark()
                .frame(width: 26, height: 26)
            Text(verbatim: "Moozig")
                .font(.system(size: 17, weight: .bold))
        }
        .offset(x: Self.inset, y: 590)
    }
}

private extension View {
    /// Ставит строку по базовой линии: ужатый кегль не сдвигает её с обложки.
    func cardPosition(x: CGFloat, baseline: CGFloat) -> some View {
        alignmentGuide(.leading) { _ in -x }
            .alignmentGuide(.top) { $0[.firstTextBaseline] - baseline }
    }
}

/// Знак «m» без плитки, по сетке 336 картинки LaunchScreen.
private struct MoozigMark: Shape {
    func path(in rect: CGRect) -> Path {
        let line = Path { p in
            p.move(to: CGPoint(x: 86, y: 226))
            for x in [CGFloat(86), 168] {
                p.addLine(to: CGPoint(x: x, y: 154))
                p.addArc(center: CGPoint(x: x + 41, y: 154), radius: 41,
                         startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addLine(to: CGPoint(x: x + 82, y: 226))
            }
        }
        let scale = min(rect.width, rect.height) / 336
        return line.strokedPath(StrokeStyle(lineWidth: 34, lineCap: .round, lineJoin: .round))
            .applying(CGAffineTransform(scaleX: scale, y: scale))
    }
}

/// Подбор кегля по ширине строки: у картинки размер постоянный, поэтому считается до раскладки.
enum WrappedCardFit {
    static let numberTracking: CGFloat = -0.055
    static let artistTracking: CGFloat = -0.02

    static func numberSize(_ text: String, maxWidth: CGFloat) -> CGFloat {
        stride(from: 178, through: 80, by: -1).first {
            width(text, size: $0, weight: .heavy, tracking: numberTracking) <= maxWidth
        } ?? 80
    }

    /// Одна строка, иначе две ровные; не влезло и так, кегль меньше.
    static func artist(_ name: String, maxWidth: CGFloat) -> (lines: [String], size: CGFloat) {
        let words = name.split(whereSeparator: \.isWhitespace).map(String.init)
        let splits = [[words.joined(separator: " ")]] + words.indices.dropFirst().map {
            [words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")]
        }
        let minimum: CGFloat = 17
        // Почти ровный выбор решается в пользу короткой первой строки: «Red Hot / Chili Peppers».
        func cost(_ widths: [CGFloat]) -> CGFloat { widths.count == 2 ? max(widths[0] * 1.05, widths[1]) : widths[0] }
        var best = splits[0]
        for size in stride(from: CGFloat(38), through: minimum, by: -1) {
            let widths = splits.map { lines in
                lines.map { width($0, size: size, weight: .heavy, tracking: artistTracking) }
            }
            if widths[0][0] <= maxWidth { return (splits[0], size) }
            guard let index = widths.indices.dropFirst().min(by: { cost(widths[$0]) < cost(widths[$1]) }) else { continue }
            best = splits[index]
            if widths[index].allSatisfy({ $0 <= maxWidth }) { return (best, size) }
        }
        return (best, minimum)
    }

    #if canImport(UIKit)
    private typealias PlatformFont = UIFont
    #else
    private typealias PlatformFont = NSFont
    #endif

    private static func width(_ text: String, size: CGFloat, weight: PlatformFont.Weight, tracking: CGFloat) -> CGFloat {
        let kern = size * tracking
        let string = NSAttributedString(string: text, attributes: [
            .font: PlatformFont.systemFont(ofSize: size, weight: weight), .kern: kern,
        ])
        // Отрицательный трекинг после последней буквы сужает рамку, но не саму букву.
        return string.size().width - kern
    }
}
