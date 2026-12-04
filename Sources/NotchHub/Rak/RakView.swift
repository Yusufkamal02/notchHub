import SwiftUI

enum VisualFilter: String, CaseIterable, Identifiable {
    case all, images, files
    var id: String { rawValue }
    var title: String { L.t("rak.filter.\(rawValue)") }
}

struct RakView: View {
    @EnvironmentObject var store: ClipboardStore
    @EnvironmentObject var settings: AppSettings
    @Local private var filter: VisualFilter = .all
    @Local private var axTrusted = Accessibility.isTrusted

    private var visualItems: [ClipboardItem] {
        store.items.filter(\.isVisual).filter { item in
            switch filter {
            case .all: return true
            case .images: return item.isImageLike
            case .files: return !item.isImageLike
            }
        }
    }

    private var textItems: [ClipboardItem] { store.items.filter(\.isTextual) }

    var body: some View {
        VStack(spacing: 10) {
            if !axTrusted { AccessibilityBanner() }
            HStack(alignment: .top, spacing: 12) {
                filesColumn
                    .frame(width: 556)
                textColumn
                    .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 16)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            axTrusted = Accessibility.isTrusted
        }
    }

    // MARK: Columns

    private var filesColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ColumnTitle(text: L.t("rak.files"), count: visualItems.count)
                Spacer()
                Picker("", selection: $filter) {
                    ForEach(VisualFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
                .controlSize(.small)
                SelectAllButton { store.selectAll(visualItems) }
            }
            if visualItems.isEmpty {
                EmptyColumn(icon: "photo.on.rectangle.angled", text: L.t("rak.empty.files"))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(visualItems) { item in
                            VisualCard(item: item, order: store.selectionIndex(of: item))
                                .overlay(DragSource(onClick: { store.toggle(item) },
                                                    itemsToDrag: { dragItems(for: item) }))
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }

    private var textColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ColumnTitle(text: L.t("rak.texts"), count: textItems.count)
                Spacer()
                SelectAllButton { store.selectAll(textItems) }
            }
            .frame(height: 22)
            if textItems.isEmpty {
                EmptyColumn(icon: "text.alignleft", text: L.t("rak.empty.texts"))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        ForEach(textItems) { item in
                            TextRow(item: item, order: store.selectionIndex(of: item))
                                .overlay(DragSource(onClick: { store.toggle(item) },
                                                    itemsToDrag: { dragItems(for: item) }))
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }

    /// Dragging a selected card drags the whole selection; otherwise only that card.
    private func dragItems(for item: ClipboardItem) -> [ClipboardItem] {
        store.selection.contains(item.id) ? store.selectedItems : [item]
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Label(L.t("rak.hint"), systemImage: "hand.draw")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
                .fixedSize()
            Text(statusText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Picker("", selection: $settings.pasteMode) {
                ForEach(PasteMode.allCases) { Text(L.t($0.titleKey)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            .controlSize(.small)

            Button(L.t("rak.deselect")) { store.clearSelection() }
                .buttonStyle(PillButtonStyle(fill: Theme.cardRaised, foreground: .white))
                .disabled(store.selection.isEmpty)
                .opacity(store.selection.isEmpty ? 0.4 : 1)
            Button(L.t("rak.delete")) { store.deleteSelected() }
                .buttonStyle(PillButtonStyle(fill: Theme.red.opacity(0.18), foreground: Theme.red))
                .disabled(store.selection.isEmpty)
                .opacity(store.selection.isEmpty ? 0.4 : 1)
            Button(store.selection.isEmpty ? L.t("rak.pasteLast") : L.f("rak.pasteN", store.selection.count)) {
                PasteService.shared.pasteSelectionOrLast()
            }
            .buttonStyle(PillButtonStyle(fill: Theme.accent, foreground: .white, bold: true))
            .disabled(store.items.isEmpty)
            .keyboardShortcut(.defaultAction)
        }
        .frame(height: 30)
    }

    private var statusText: String {
        if !store.selection.isEmpty { return L.f("rak.selected", store.selection.count) }
        if let last = store.items.first { return L.f("rak.last", last.shortTitle) }
        return L.t("rak.nothing")
    }
}

// MARK: - Cards

struct VisualCard: View {
    @EnvironmentObject var store: ClipboardStore
    let item: ClipboardItem
    let order: Int?
    @Local private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35))
                if let thumb = store.thumbnail(for: item) {
                    Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                } else {
                    Image(nsImage: store.icon(for: item)).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 48, height: 48)
                }
            }
            .frame(height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.meta)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .padding(6)
        .frame(height: 124)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(hover ? Theme.field.opacity(1.0) : Theme.cardRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(order != nil ? Theme.accent : Theme.stroke, lineWidth: order != nil ? 2 : 1)
        )
        .overlay(alignment: .topTrailing) {
            if let order { OrderBadge(number: order).padding(8) }
        }
        .onHover { hover = $0 }
        .help(item.path ?? item.title)
    }
}

struct TextRow: View {
    let item: ClipboardItem
    let order: Int?
    @Local private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("·").foregroundStyle(Theme.tertiary)
                    Text(sourceLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Text(item.title)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
            }
            SelectionCircle(order: order)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(hover ? Theme.field.opacity(0.6) : Theme.cardRaised))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(order != nil ? Theme.accent.opacity(0.8) : .clear, lineWidth: 1.5))
        .onHover { hover = $0 }
        .help(item.text ?? "")
    }

    private var sourceLine: String {
        let time = RelativeTime.string(for: item.date)
        if let app = item.sourceApp { return "\(app) · \(time)" }
        return time
    }
}

struct SelectionCircle: View {
    let order: Int?
    var body: some View {
        ZStack {
            if let order {
                Circle().fill(Theme.accent)
                Text("\(order)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            } else {
                Circle().stroke(Theme.tertiary, lineWidth: 1.5)
            }
        }
        .frame(width: 20, height: 20)
    }
}

struct OrderBadge: View {
    let number: Int
    var body: some View {
        Text("\(number)")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(minWidth: 20, minHeight: 20)
            .background(Circle().fill(Theme.accent))
            .shadow(color: .black.opacity(0.4), radius: 3)
    }
}

struct ColumnTitle: View {
    let text: String
    let count: Int
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            Text("\(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
    }
}

struct SelectAllButton: View {
    let action: () -> Void
    var body: some View {
        Button(L.t("rak.selectAll"), action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Theme.accent)
    }
}

struct EmptyColumn: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(Theme.tertiary)
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AccessibilityBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill").foregroundStyle(Theme.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(L.t("ax.title")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(L.t("ax.body")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button(L.t("ax.button")) { Accessibility.requestAndOpenSettings() }
                .buttonStyle(PillButtonStyle(fill: Theme.orange, foreground: .black, bold: true))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.orange.opacity(0.12)))
    }
}

struct PillButtonStyle: ButtonStyle {
    var fill: Color
    var foreground: Color
    var bold = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: bold ? .semibold : .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Capsule().fill(fill.opacity(configuration.isPressed ? 0.75 : 1)))
            .fixedSize()
    }
}

enum RelativeTime {
    static func string(for date: Date) -> String {
        let s = Date().timeIntervalSince(date)
        if s < 45 { return L.t("time.now") }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        f.locale = Locale(identifier: AppSettings.shared.language == .id ? "id_ID" : "en_US")
        return f.localizedString(for: date, relativeTo: Date())
    }
}
