// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

private typealias L = CassetteRailLayout

/// Рейка: узкая стеклянная колонка разделов и закреплённых, раскрывается до подписей.
///
/// Всё внутри разложено на ширине раскрытой рейки и обрезано по текущей: иконки и обложки
/// не сдвигаются, когда рейка едет, подписи проявляются на месте.
struct RailView: View {
    let model: RailModel
    let selection: SidebarDestination?
    let pinnedItems: [PinnedItem]
    /// Верх кнопки раскрытия от верха рейки.
    let toggleTop: CGFloat
    let onSelect: (SidebarDestination) -> Void

    @Environment(\.appContainer) private var container

    /// Свой порядок, чтобы перестановка была видна сразу, а не после сохранения в SwiftData.
    @State private var pins: [PinnedItem] = []
    @State private var pinsFrame: CGRect = .zero
    @State private var pinsScroll = PinsScroll()
    @State private var scrollPosition = ScrollPosition()
    /// Куда встанет брошенная обложка; не nil — над рейкой что-то тянут.
    @State private var dropIndex: Int?

    private static let space = "rail"
    private var rowWidth: CGFloat { model.width - 2 * L.rowInset }
    private var innerWidth: CGFloat { L.expandedWidth - 2 * L.rowInset }
    private var showsHelp: Bool { !model.isExpanded }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: L.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            toggleButton
                .padding(.top, toggleTop)
            sections
                .padding(.top, L.sectionsTop)
            separator
            pinnedList
            RailFooter(
                rowWidth: rowWidth,
                innerWidth: innerWidth,
                labelOpacity: model.labelOpacity,
                isExpanded: model.isExpanded
            )
        }
        // Строки сами держат раскрытую раскладку внутри видимой ширины, колонка — по видимой.
        .frame(width: model.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .clipShape(shape)
        .contentShape(shape)
        .railGlass(in: shape)
        .overlay {
            if dropIndex != nil {
                shape.strokeBorder(.primary.opacity(L.dropRingOpacity), lineWidth: L.dropRingWidth)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .trailing) { RailEdgeHandle(model: model) }
        .onDrop(of: [.cassettePinRef], delegate: RailDropDelegate(target: updateDropTarget, drop: handleDrop))
        .onChange(of: pinnedItems.map(\.id), initial: true) { old, new in
            if old == new {
                pins = pinnedItems
            } else {
                withAnimation(RailModel.widthAnimation) { pins = pinnedItems }
            }
        }
    }

    // MARK: - Кнопка и разделы

    private var toggleButton: some View {
        Button(action: model.toggle) {
            Image(systemName: "sidebar.left")
                .font(.system(size: L.toggleIconFontSize))
                .frame(width: L.toggleIconSize)
                .padding(.leading, L.iconLeading)
                .frame(width: innerWidth, height: L.toggleHeight, alignment: .leading)
        }
        .buttonStyle(RailRowButtonStyle(isSelected: false, width: rowWidth, cornerRadius: L.toggleCornerRadius))
        .padding(.leading, L.rowInset)
        .help(Text(verbatim: model.isExpanded ? "Только иконки ⌃⌘S" : "Показать названия ⌃⌘S"))
        .accessibilityLabel(Text(verbatim: model.isExpanded ? "Только иконки" : "Показать названия"))
    }

    private var sections: some View {
        let all = SidebarSection.allCases
        return VStack(alignment: .leading, spacing: L.rowSpacing) {
            ForEach(Array(all.enumerated()), id: \.element) { index, section in
                let startsGroup = index > 0 && all[index - 1].group != section.group
                sectionRow(section)
                    .padding(.top, startsGroup ? L.groupGap : 0)
            }
        }
    }

    private func sectionRow(_ section: SidebarSection) -> some View {
        Button { onSelect(.section(section)) } label: {
            HStack(spacing: L.iconLabelSpacing) {
                Image(systemName: section.systemImage)
                    .font(.system(size: L.iconFontSize))
                    .frame(width: L.iconSize, height: L.iconSize)
                Text(verbatim: section.displayLabel)
                    .font(.system(size: L.labelFontSize, weight: .semibold))
                    .lineLimit(1)
                    .opacity(model.labelOpacity)
            }
            .padding(.leading, L.iconLeading)
            .frame(width: innerWidth, height: L.rowHeight, alignment: .leading)
        }
        .buttonStyle(RailRowButtonStyle(
            isSelected: selection == .section(section),
            width: rowWidth,
            cornerRadius: L.rowCornerRadius
        ))
        .padding(.leading, L.rowInset)
        .help(Text(verbatim: showsHelp ? Self.help(for: section) : ""))
        .accessibilityLabel(Text(verbatim: section.displayLabel))
    }

    static func help(for section: SidebarSection) -> String {
        guard let digit = section.shortcutDigit else { return section.displayLabel }
        return "\(section.displayLabel) ⌘\(digit)"
    }

    private var separator: some View {
        Rectangle()
            .fill(.primary.opacity(L.separatorOpacity))
            .frame(width: max(model.width - 2 * L.separatorInset, 0), height: 1)
            .padding(.leading, L.separatorInset)
            .padding(.top, L.separatorTop)
    }

    // MARK: - Закреплённые

    private var pinnedList: some View {
        ScrollView(.vertical) {
            Group {
                if pins.isEmpty {
                    Text(verbatim: "Перетащи альбом сюда")
                        .font(.system(size: L.hintFontSize))
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                        .opacity(model.labelOpacity)
                        .padding(.leading, L.separatorInset)
                        .padding(.top, L.hintTop)
                } else {
                    VStack(alignment: .leading, spacing: L.pinSpacing) {
                        ForEach(pins) { item in
                            RailPinRow(
                                item: item,
                                isSelected: selection == .pinned(item.id),
                                rowWidth: rowWidth,
                                innerWidth: innerWidth,
                                labelOpacity: model.labelOpacity,
                                showsHelp: showsHelp,
                                onOpen: { onSelect(.pinned(item.id)) },
                                onUnpin: { unpin(item) },
                                onMoveUp: step(item, up: true),
                                onMoveDown: step(item, up: false)
                            )
                            .padding(.leading, L.rowInset)
                            .transition(.scale(scale: 0.86).combined(with: .opacity))
                        }
                    }
                    .padding(.top, L.pinsTopPadding)
                    .padding(.bottom, L.pinsBottomPadding)
                }
            }
            // По видимой ширине, а не по раскрытой: иначе невидимая часть прокрутки ловила бы
            // колесо и клики над контентом справа от свёрнутой рейки.
            .frame(width: model.width, alignment: .topLeading)
            .clipped()
            .overlay(alignment: .topLeading) { dropLine }
        }
        .scrollIndicators(.never)
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: PinsScroll.self) { geometry in
            PinsScroll(
                offset: geometry.contentOffset.y + geometry.contentInsets.top,
                maxOffset: max(geometry.contentSize.height - geometry.containerSize.height, 0)
            )
        } action: { _, new in
            pinsScroll = new
        }
        .mask { fadeMask }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { pinsFrame = $0 }
        .frame(maxHeight: .infinity)
    }

    /// Мягкий край только с той стороны, где есть что прокручивать.
    private var fadeMask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: pinsScroll.canScrollUp ? L.pinsFadeTop : 0)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: pinsScroll.canScrollDown ? L.pinsFadeBottom : 0)
        }
    }

    @ViewBuilder
    private var dropLine: some View {
        if let dropIndex {
            Capsule()
                .fill(.primary)
                .frame(width: max(model.width - 2 * L.dropLineInset, 0), height: L.dropLineHeight)
                .offset(x: L.dropLineInset, y: RailState.dropLineY(index: dropIndex) - L.dropLineHeight / 2)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Бросок

    /// `y` броска в системе содержимого закреплённых: от их верха и с учётом прокрутки.
    private func contentY(_ location: CGPoint) -> CGFloat {
        location.y - pinsFrame.minY + pinsScroll.offset
    }

    private func updateDropTarget(_ location: CGPoint?) {
        guard let location else {
            dropIndex = nil
            return
        }
        let index = RailState.dropIndex(y: contentY(location), count: pins.count)
        if dropIndex != index { dropIndex = index }
        autoscroll(at: location.y - pinsFrame.minY)
    }

    /// Обложку поднесли к краю закреплённых: список едет навстречу, чтобы бросить в любое место.
    private func autoscroll(at y: CGFloat) {
        let offset = pinsScroll.offset
        if y > pinsFrame.height - L.autoscrollZone, offset < pinsScroll.maxOffset {
            scrollPosition.scrollTo(y: min(offset + L.autoscrollStep, pinsScroll.maxOffset))
        } else if y > -L.autoscrollZone, y < L.autoscrollZone, offset > 0 {
            scrollPosition.scrollTo(y: max(offset - L.autoscrollStep, 0))
        }
    }

    private func handleDrop(_ ref: PinRef, at location: CGPoint) {
        let index = RailState.dropIndex(y: contentY(location), count: pins.count)
        if let source = pins.firstIndex(where: { $0.id == ref.pinId }) {
            movePin(from: source, to: index)
        } else {
            PinActions.pin(ref, at: index, container: container)
        }
    }

    private func movePin(from source: Int, to index: Int) {
        let reordered = RailState.moving(pins, from: source, to: index)
        guard reordered.map(\.id) != pins.map(\.id) else { return }
        withAnimation(RailModel.widthAnimation) { pins = reordered }
        container?.pinService.reorder(items: reordered)
    }

    /// «Выше»/«Ниже» для VoiceOver: та же перестановка, что тягой. У крайней строки действия нет.
    private func step(_ item: PinnedItem, up: Bool) -> (() -> Void)? {
        guard let source = pins.firstIndex(where: { $0.id == item.id }),
              let index = RailState.stepIndex(from: source, up: up, count: pins.count) else { return nil }
        return { movePin(from: source, to: index) }
    }

    private func unpin(_ item: PinnedItem) {
        guard let type = PinnedItemType(rawValue: item.itemType) else { return }
        PinActions.unpin(itemType: type, itemId: item.itemId, container: container)
    }
}

/// Прокрутка закреплённых: где сейчас и сколько всего.
private struct PinsScroll: Equatable {
    var offset: CGFloat = 0
    var maxOffset: CGFloat = 0
    var canScrollUp: Bool { offset > 0.5 }
    var canScrollDown: Bool { offset < maxOffset - 0.5 }
}

// MARK: - Строки

/// Подложка строки рейки: выделение, наведение, нажатие. Ширина — видимая часть строки,
/// по ней же обрезается и ловится курсор, чтобы невидимый хвост не перехватывал клики контента.
struct RailRowChrome<Content: View>: View {
    let isSelected: Bool
    let isPressed: Bool
    let width: CGFloat
    let cornerRadius: CGFloat
    @ViewBuilder let content: Content

    @State private var isHovered = false

    private var fill: Double {
        if isPressed { return L.pressedFill }
        if isSelected { return L.selectedFill }
        return isHovered ? L.hoverFill : 0
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .frame(width: max(width, 0), alignment: .leading)
            .clipped()
            .foregroundStyle(isSelected || isHovered ? .primary : .secondary)
            .background(shape.fill(.primary.opacity(fill)))
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}

private struct RailRowButtonStyle: ButtonStyle {
    let isSelected: Bool
    let width: CGFloat
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        RailRowChrome(
            isSelected: isSelected,
            isPressed: configuration.isPressed,
            width: width,
            cornerRadius: cornerRadius
        ) {
            configuration.label
        }
    }
}

/// Закреплённый альбом или плейлист. Не `Button`: строку тянут, а кнопка забирает тягу себе.
private struct RailPinRow: View {
    let item: PinnedItem
    let isSelected: Bool
    let rowWidth: CGFloat
    let innerWidth: CGFloat
    let labelOpacity: Double
    let showsHelp: Bool
    let onOpen: () -> Void
    let onUnpin: () -> Void
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?

    private var type: PinnedItemType { PinnedItemType(rawValue: item.itemType) ?? .album }

    /// Меню плейлиста кладёт в подзаголовок английское «Playlist»: в рейке он всегда по-русски.
    private var subtitle: String {
        guard type == .playlist else { return item.displaySubtitle }
        return item.displaySubtitle.hasPrefix("Плейлист") ? item.displaySubtitle : "Плейлист"
    }

    private var helpText: String {
        subtitle.isEmpty ? item.displayName : "\(item.displayName) — \(subtitle)"
    }

    private var ref: PinRef {
        PinRef(
            itemType: type,
            itemId: item.itemId,
            displayName: item.displayName,
            displaySubtitle: item.displaySubtitle,
            coverArtId: item.coverArtId,
            fromRail: true
        )
    }

    var body: some View {
        RailRowChrome(isSelected: isSelected, isPressed: false, width: rowWidth, cornerRadius: L.rowCornerRadius) {
            HStack(spacing: L.pinCoverLabelSpacing) {
                RailPinCover(coverArtId: item.coverArtId, type: type)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: item.displayName)
                        .font(.system(size: L.pinTitleFontSize, weight: .semibold))
                        .foregroundStyle(.primary)
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.system(size: L.pinSubtitleFontSize))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .padding(.trailing, L.rowInset)
                .opacity(labelOpacity)
            }
            .padding(.leading, L.pinLeading)
            .frame(width: innerWidth, height: L.pinHeight, alignment: .leading)
        }
        .onTapGesture(perform: onOpen)
        .draggable(ref) { PinDragPreview(ref: ref) }
        .contextMenu {
            Button(action: onOpen) {
                Label("Открыть", systemImage: "arrow.up.right")
            }
            Divider()
            Button(role: .destructive, action: onUnpin) {
                Label(PinActions.unpinLabel, systemImage: "pin.slash")
            }
        }
        .help(Text(verbatim: showsHelp ? helpText : ""))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: helpText))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onOpen() }
        .accessibilityActions {
            Button(PinActions.unpinLabel, action: onUnpin)
            if let onMoveUp { Button(action: onMoveUp) { Text(verbatim: "Выше") } }
            if let onMoveDown { Button(action: onMoveDown) { Text(verbatim: "Ниже") } }
        }
    }
}

private struct RailPinCover: View {
    let coverArtId: String?
    let type: PinnedItemType

    private var placeholder: String { type == .album ? "square.stack" : "music.note.list" }

    var body: some View {
        if let coverArtId {
            CoverArtCard(
                id: coverArtId,
                size: L.pinCover,
                cornerRadius: L.pinCoverRadius,
                placeholderSystemImage: placeholder
            )
        } else {
            RoundedRectangle(cornerRadius: L.pinCoverRadius, style: .continuous)
                .fill(.primary.opacity(L.selectedFill))
                .frame(width: L.pinCover, height: L.pinCover)
                .overlay {
                    Image(systemName: placeholder)
                        .foregroundStyle(.secondary)
                }
        }
    }
}

// MARK: - Подвал

/// Библиотека и сервер внизу рейки. Выбор библиотеки только в раскрытой: в свёрнутой ему
/// негде показать, какая выбрана.
private struct RailFooter: View {
    let rowWidth: CGFloat
    let innerWidth: CGFloat
    let labelOpacity: Double
    let isExpanded: Bool

    @Environment(\.appContainer) private var container

    var body: some View {
        VStack(alignment: .leading, spacing: L.rowSpacing) {
            if isExpanded {
                // Ничего не рисует, если у сервера одна библиотека.
                MusicFolderScopePicker()
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .opacity(labelOpacity)
                    .padding(.leading, L.rowInset + L.iconLeading)
                    .frame(width: rowWidth, alignment: .leading)
                    .padding(.leading, L.rowInset)
            }
            if let server = container?.serverState.activeServer {
                serverRow(server)
            }
        }
        .padding(.bottom, L.rowInset)
    }

    private func serverRow(_ server: ServerSnapshot) -> some View {
        HStack(spacing: L.iconLabelSpacing) {
            Image(systemName: "server.rack")
                .font(.system(size: L.toggleIconFontSize))
                .frame(width: L.iconSize, height: L.iconSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: server.displayName)
                    .font(.system(size: L.pinTitleFontSize, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: server.username)
                    .font(.system(size: L.pinSubtitleFontSize))
            }
            .lineLimit(1)
            .opacity(labelOpacity)
        }
        .foregroundStyle(.secondary)
        .padding(.leading, L.iconLeading)
        .frame(width: innerWidth, height: L.rowHeight, alignment: .leading)
        .frame(width: max(rowWidth, 0), alignment: .leading)
        .clipped()
        .contentShape(Rectangle())
        .padding(.leading, L.rowInset)
        .help(Text(verbatim: isExpanded ? "" : "\(server.displayName) — \(server.username)"))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Край

/// Полоса у правого края: тянешь — рейка едет за курсором, отпустил — доезжает до ближайшего.
private struct RailEdgeHandle: View {
    let model: RailModel
    @State private var isHovered = false

    var body: some View {
        Color.clear
            .frame(width: L.edgeHandleWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .overlay(alignment: .trailing) {
                Capsule()
                    .fill(.primary.opacity(L.gripOpacity))
                    .frame(width: L.edgeGripWidth, height: L.edgeGripHeight)
                    .padding(.trailing, (L.edgeHandleWidth - L.edgeGripWidth) / 2)
                    .opacity(isHovered || model.isDraggingEdge ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: isHovered || model.isDraggingEdge)
            }
            .onHover { isHovered = $0 }
            .pointerStyle(.columnResize)
            // В глобальных координатах: сама полоса едет вместе с краем.
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { model.edgeDragChanged(translation: $0.translation.width) }
                    .onEnded { model.edgeDragEnded(translation: $0.translation.width) }
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Бросок в рейку

/// Принимает альбом или плейлист: новое закрепляет на месте линии, уже закреплённое переставляет.
private struct RailDropDelegate: DropDelegate {
    /// Где сейчас курсор; nil — ушёл или бросил.
    let target: (CGPoint?) -> Void
    let drop: (PinRef, CGPoint) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.cassettePinRef])
    }

    func dropEntered(info: DropInfo) { target(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        target(info.location)
        return DropProposal(operation: info.hasItemsConforming(to: [.cassetteRailPin]) ? .move : .copy)
    }

    func dropExited(info: DropInfo) { target(nil) }

    func performDrop(info: DropInfo) -> Bool {
        let location = info.location
        target(nil)
        guard let provider = info.itemProviders(for: [.cassettePinRef]).first else { return false }
        let drop = drop
        _ = provider.loadTransferable(type: PinRef.self) { result in
            guard case .success(let ref) = result else { return }
            DispatchQueue.main.async { drop(ref, location) }
        }
        return true
    }
}

/// Контент принимает только то, что вытащили из рейки, и открепляет его.
struct RailUnpinDropDelegate: DropDelegate {
    let unpin: (PinRef) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.cassetteRailPin])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.cassetteRailPin]).first else { return false }
        let unpin = unpin
        _ = provider.loadTransferable(type: PinRef.self) { result in
            guard case .success(let ref) = result else { return }
            DispatchQueue.main.async { unpin(ref) }
        }
        return true
    }
}

// MARK: - Стекло

private extension View {
    /// Liquid Glass на macOS 26, иначе материал. Без `.interactive()`: на 26.5 он уходит в рекурсию.
    @ViewBuilder
    func railGlass(in shape: some Shape) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}
#endif
