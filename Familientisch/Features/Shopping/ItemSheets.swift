import SwiftUI

/// Artikel bearbeiten: Name, Menge, Einheit, davon vorhanden, Notiz.
struct ItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    let item: ShoppingItem
    let onSave: (ShoppingItemDraft) -> Void

    @State private var name: String
    @State private var quantity: Double?
    @State private var unit: String
    @State private var have: Double?
    @State private var note: String

    init(item: ShoppingItem, onSave: @escaping (ShoppingItemDraft) -> Void) {
        self.item = item
        self.onSave = onSave
        _name = State(initialValue: item.name)
        _quantity = State(initialValue: item.quantity)
        _unit = State(initialValue: item.unit ?? "")
        _have = State(initialValue: item.haveQuantity)
        _note = State(initialValue: item.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Artikel") {
                    TextField("Name", text: $name)
                }
                Section {
                    HStack {
                        TextField("Menge", value: $quantity, format: .number)
                            .keyboardType(.decimalPad)
                        UnitField(unit: $unit)
                    }
                    if quantity != nil {
                        HStack {
                            Text("Davon schon da")
                            Spacer()
                            TextField("0", value: $have, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 90)
                            Text(unit).foregroundStyle(.secondary)
                        }
                        if let q = quantity, let h = have, h > 0 {
                            Text(h >= q ? "Alles da – wird abgehakt."
                                        : "Noch kaufen: \(Quantity(value: q - h, unit: unit).formatted)")
                                .font(.footnote)
                                .foregroundStyle(h >= q ? Color.green : Color.orange)
                        }
                    }
                } header: {
                    Text("Menge")
                } footer: {
                    Text("Beispiel: Wir brauchen 1 l Milch, ½ l ist noch da – dann steht „noch 0,5 l“ auf der Liste.")
                }
                Section("Notiz") {
                    TextField("z. B. Bio, die große Packung", text: $note, axis: .vertical)
                }
            }
            .navigationTitle("Bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        // 0 bzw. leerer Text heißt „entfernen“ (siehe docs/API-CONTRACT.md)
        var draft = ShoppingItemDraft(
            name: name.trimmingCharacters(in: .whitespaces),
            quantity: quantity ?? 0,
            unit: unit.trimmingCharacters(in: .whitespaces),
            haveQuantity: quantity == nil ? 0 : (have ?? 0),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        if let q = quantity, let h = have, h >= q {
            // Alles da: abhaken statt „vorhanden ≥ benötigt“ zu speichern
            draft.haveQuantity = 0
            draft.done = true
        }
        onSave(draft)
        dismiss()
    }
}

/// Einheit frei eingeben oder aus den häufigsten wählen.
struct UnitField: View {
    @Binding var unit: String
    static let common = ["", "g", "kg", "ml", "l", "Stück", "Packung", "Dose", "Bund", "EL", "TL"]

    var body: some View {
        Menu {
            ForEach(Self.common, id: \.self) { u in
                Button(u.isEmpty ? "ohne Einheit" : u) { unit = u }
            }
        } label: {
            HStack(spacing: 4) {
                Text(unit.isEmpty ? "Einheit" : unit)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
        }
    }
}

struct PartialTarget: Identifiable {
    enum Source {
        case item(ShoppingItem)
        case suggestion(IngredientSuggestion)
    }
    let source: Source

    var id: String {
        switch source {
        case .item(let i): return "item-\(i.id)"
        case .suggestion(let s): return "suggestion-\(s.id)"
        }
    }
    var name: String {
        switch source {
        case .item(let i): return i.name
        case .suggestion(let s): return s.name
        }
    }
    var needed: Double {
        switch source {
        case .item(let i): return i.quantity ?? 0
        case .suggestion(let s): return s.quantity ?? 0
        }
    }
    var unit: String? {
        switch source {
        case .item(let i): return i.unit
        case .suggestion(let s): return s.unit
        }
    }
    var currentHave: Double? {
        if case .item(let i) = source { return i.haveQuantity }
        return nil
    }
}

/// „Wie viel ist noch da?“ – für das teilweise Auffüllen (1 l gebraucht, ½ l da).
struct PartialSheet: View {
    @Environment(\.dismiss) private var dismiss
    let target: PartialTarget
    let onDone: (Double) -> Void
    @State private var have: Double?

    init(target: PartialTarget, onDone: @escaping (Double) -> Void) {
        self.target = target
        self.onDone = onDone
        _have = State(initialValue: target.currentHave)
    }

    private var needed: Quantity { Quantity(value: target.needed, unit: target.unit) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Gebraucht", value: needed.formatted)
                    HStack {
                        Text("Schon da")
                        Spacer()
                        TextField("0", value: $have, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                        if let u = target.unit { Text(u).foregroundStyle(.secondary) }
                    }
                    HStack {
                        ForEach([0.25, 0.5, 0.75], id: \.self) { fraction in
                            Button(fractionLabel(fraction)) { have = (target.needed * fraction * 100).rounded() / 100 }
                                .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } header: {
                    Text(target.name)
                }
                Section {
                    let missing = max(0, target.needed - (have ?? 0))
                    if missing == 0 {
                        Label("Alles da – nichts zu kaufen", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    } else {
                        Label("Noch kaufen: \(Quantity(value: missing, unit: target.unit).formatted)",
                              systemImage: "cart")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Teilweise da")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        onDone(have ?? 0)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func fractionLabel(_ f: Double) -> String {
        switch f {
        case 0.25: return "¼"
        case 0.5: return "½"
        default: return "¾"
        }
    }
}

/// Einkaufstermin setzen (nur Eltern). Danach können nur noch Eltern eintragen.
struct DeadlineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let current: Date?
    let onSave: (Date?) -> Void
    @State private var date: Date

    init(current: Date?, onSave: @escaping (Date?) -> Void) {
        self.current = current
        self.onSave = onSave
        let fallback = Calendar.current.date(byAdding: .day, value: 2, to: Date()).flatMap {
            Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: $0)
        } ?? Date()
        _date = State(initialValue: current ?? fallback)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Eintragen bis", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                } footer: {
                    Text("Bis zu diesem Zeitpunkt können alle etwas eintragen. Danach nur noch Eltern.")
                }
                if current != nil {
                    Section {
                        Button("Ohne Frist öffnen") {
                            onSave(nil)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Einkaufstermin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        onSave(date)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
