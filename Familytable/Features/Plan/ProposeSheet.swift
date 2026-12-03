import SwiftUI

/// Gericht vorschlagen: als Freitext oder per Suche im Kochbuch.
/// Wer vorschlägt, stimmt automatisch dafür. Gibt es das Gericht schon, zählt es als Stimme.
struct ProposeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: PlanStore
    let target: ProposalTarget

    @State private var text = ""
    @State private var results: [Recipe] = []
    @State private var isSearching = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Gericht, z. B. Spaghetti Bolognese", text: $text)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { propose(title: text, recipe: nil) }
                } footer: {
                    Text("\(DayFormat.title(for: target.date)) · \(target.label)")
                }

                if store.hasCookbook {
                Section {
                    if isSearching && results.isEmpty {
                        ProgressView()
                    } else if results.isEmpty {
                        Text(text.isEmpty ? "Tippe, um im Kochbuch zu suchen." : "Nichts im Kochbuch gefunden.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(results) { recipe in
                        Button {
                            propose(title: recipe.name, recipe: recipe)
                        } label: {
                            Label(recipe.name, systemImage: "book")
                        }
                    }
                } header: {
                    Text("Aus dem Kochbuch")
                }
                }
            }
            .navigationTitle("Vorschlagen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Vorschlagen") { propose(title: text, recipe: nil) }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .task(id: text) {
                guard store.hasCookbook else { return }
                // kurz warten, bis fertig getippt ist
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                isSearching = true
                let found = await store.searchRecipes(text)
                guard !Task.isCancelled else { return }
                results = found
                isSearching = false
            }
            .onAppear { focused = true }
        }
        .presentationDetents(store.hasCookbook ? [.medium, .large] : [.medium])
    }

    private func propose(title: String, recipe: Recipe?) {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        dismiss()
        Task { await store.propose(title: trimmed, recipe: recipe, date: target.date, meal: target.meal) }
    }
}
