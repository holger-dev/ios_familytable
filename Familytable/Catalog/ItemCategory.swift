import SwiftUI

/// Abteilungen im Supermarkt, in Laufreihenfolge. Danach wird die Einkaufsliste sortiert.
enum ItemCategory: String, CaseIterable, Codable, Sendable {
    case produce, bakery, dairy, meat, frozen, pantry, spices, drinks, sweets, household, care, other

    var label: String {
        switch self {
        case .produce: return "Obst & Gemüse"
        case .bakery: return "Brot & Backwaren"
        case .dairy: return "Milch, Käse & Eier"
        case .meat: return "Fleisch & Fisch"
        case .frozen: return "Tiefkühl"
        case .pantry: return "Vorrat"
        case .spices: return "Gewürze & Backen"
        case .drinks: return "Getränke"
        case .sweets: return "Süßes & Snacks"
        case .household: return "Haushalt"
        case .care: return "Drogerie"
        case .other: return "Sonstiges"
        }
    }

    /// Ersatz-Symbol, wenn ein Artikel kein eigenes hat.
    var symbol: String {
        switch self {
        case .produce: return "carrot"
        case .bakery: return "birthday.cake"
        case .dairy: return "drop"
        case .meat: return "fish"
        case .frozen: return "snowflake"
        case .pantry: return "takeoutbag.and.cup.and.straw"
        case .spices: return "leaf"
        case .drinks: return "wineglass"
        case .sweets: return "star"
        case .household: return "house"
        case .care: return "heart"
        case .other: return "bag"
        }
    }

    var color: Color {
        switch self {
        case .produce: return .green
        case .bakery: return .brown
        case .dairy: return .blue
        case .meat: return .red
        case .frozen: return .cyan
        case .pantry: return .orange
        case .spices: return .mint
        case .drinks: return .indigo
        case .sweets: return .pink
        case .household: return .teal
        case .care: return .purple
        case .other: return .gray
        }
    }

    var order: Int { Self.allCases.firstIndex(of: self) ?? 99 }
}
