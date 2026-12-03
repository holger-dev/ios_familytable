import SwiftUI

/// Kachel mit Symbol und Name – für Artikel auf der Liste und für Vorschläge beim Eintippen.
struct ItemTile: View {
    enum Style { case open, done, pick, newItem, onList }

    let name: String
    let emoji: String?
    let category: ItemCategory
    var detail: String?
    var detailHighlighted = false
    var style: Style = .open
    var isPending = false
    var isFrequent = false
    /// Zutat eines Gerichts aus dem Wochenplan
    var isFromPlan = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if style == .newItem {
                    Image(systemName: "plus")
                        .font(.system(size: 26, weight: .semibold))
                } else if let emoji {
                    Text(emoji).font(.system(size: 34))
                } else {
                    Image(systemName: category.symbol)
                        .font(.system(size: 26, weight: .medium))
                }
            }
            .frame(height: 40)
            .foregroundStyle(iconColor)

            Text(name)
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .strikethrough(style == .done)
            if style == .onList {
                Label("steht drauf", systemImage: "checkmark").font(.caption2).labelStyle(.titleAndIcon)
            }

            if let detail {
                Text(detail)
                    .font(.caption2.weight(detailHighlighted ? .bold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 108)
        .background(background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if isPending {
                Image(systemName: "icloud.and.arrow.up")
                    .font(.caption2)
                    .padding(6)
                    .foregroundStyle(foreground.opacity(0.8))
                    .accessibilityLabel("Noch nicht übertragen")
            } else if isFromPlan {
                Image(systemName: "fork.knife")
                    .font(.caption2)
                    .padding(7)
                    .foregroundStyle(foreground.opacity(0.85))
                    .accessibilityLabel("Aus dem Wochenplan")
            } else if isFrequent {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.caption2)
                    .padding(6)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Häufig eingetragen")
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var iconColor: Color {
        switch style {
        case .open: return .white
        case .done, .onList: return .secondary
        case .pick, .newItem: return category.color
        }
    }

    private var foreground: Color {
        switch style {
        case .open: return .white
        case .done, .onList: return .secondary
        case .pick, .newItem: return .primary
        }
    }

    private var background: AnyShapeStyle {
        switch style {
        case .open: return AnyShapeStyle(category.color.gradient)
        case .done, .onList: return AnyShapeStyle(Color.secondary.opacity(0.12))
        case .pick, .newItem: return AnyShapeStyle(category.color.opacity(0.16))
        }
    }
}

extension ShoppingItem {
    var catalogItem: CatalogItem? { ItemCatalog.match(name) }
    var category: ItemCategory { catalogItem?.category ?? .other }

    /// Text unter dem Namen: „noch 0,5 l“, „1 l“ oder die Notiz.
    var tileDetail: (text: String, highlighted: Bool)? {
        if let q = quantity {
            if isPartiallyAvailable, let missing = missingQuantity {
                return ("noch \(Quantity(value: missing, unit: unit).formatted)", true)
            }
            return (Quantity(value: q, unit: unit).formatted, false)
        }
        if let note, !note.isEmpty { return (note, false) }
        return nil
    }
}
