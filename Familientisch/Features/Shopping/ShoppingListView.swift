import SwiftUI

struct ShoppingListView: View {
    @Bindable var store: ShoppingStore
    let family: FamilyDetail

    @AppStorage("showDoneItems") private var showDone = false
    @State private var newItem = ""
    @State private var editing: ShoppingItem?
    @State private var partial: PartialTarget?
    @State private var editingDeadline = false
    @FocusState private var addFocused: Bool

    private var canAdd: Bool { family.isParent || !store.list.locked }

    var body: some View {
        NavigationStack {
            List {
                if store.isOffline {
                    OfflineBanner(pending: store.pendingCount)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }

                deadlineSection

                if canAdd {
                    Section {
                        HStack {
                            Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                            TextField("Artikel, z. B. 1 l Milch", text: $newItem)
                                .focused($addFocused)
                                .submitLabel(.done)
                                .onSubmit(addItem)
                        }
                    }
                }

                if !store.suggestions.isEmpty {
                    suggestionsSection
                }

                Section {
                    if store.openItems.isEmpty {
                        Text("Alles erledigt 🎉").foregroundStyle(.secondary)
                    }
                    ForEach(store.openItems) { item in
                        itemRow(item)
                    }
                } header: {
                    Text("Einkaufsliste")
                }

                if !store.doneItems.isEmpty {
                    Section {
                        if showDone {
                            ForEach(store.doneItems) { item in
                                itemRow(item)
                            }
                            Button("Erledigte entfernen", role: .destructive) { store.clearDone() }
                        }
                    } header: {
                        Button {
                            withAnimation { showDone.toggle() }
                        } label: {
                            HStack {
                                Text("Erledigt (\(store.doneItems.count))")
                                Spacer()
                                Image(systemName: showDone ? "chevron.down" : "chevron.right")
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }

                if let last = store.lastSync {
                    Text("Zuletzt abgeglichen: \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Einkauf")
            .toolbar { FamilySwitcher() }
            .refreshable { await store.sync() }
            .sheet(item: $editing) { item in
                ItemEditor(item: item) { draft in store.update(item, draft) }
            }
            .sheet(item: $partial) { target in
                PartialSheet(target: target) { have in
                    switch target.source {
                    case .item(let item): store.setHave(item, have)
                    case .suggestion(let s): store.accept(s, have: have)
                    }
                }
            }
            .sheet(isPresented: $editingDeadline) {
                DeadlineSheet(current: store.list.deadline) { date in
                    Task { await store.setDeadline(date) }
                }
            }
            .alert("Hinweis", isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
        }
    }

    private func addItem() {
        store.addParsing(newItem)
        newItem = ""
        addFocused = true
    }

    // MARK: Abschnitte

    @ViewBuilder private var deadlineSection: some View {
        let deadline = store.list.deadline
        if deadline != nil || family.isParent {
            Section {
                HStack {
                    Label {
                        if let deadline {
                            if deadline < Date() {
                                Text("Einkaufstermin war \(DayFormat.deadline(deadline))")
                            } else {
                                Text("Eintragen bis \(DayFormat.deadline(deadline))")
                            }
                        } else {
                            Text("Kein Einkaufstermin")
                        }
                    } icon: {
                        Image(systemName: store.list.locked ? "lock.fill" : "calendar.badge.clock")
                    }
                    .font(.subheadline)
                    Spacer()
                    if family.isParent {
                        Button(deadline == nil ? "Festlegen" : "Ändern") { editingDeadline = true }
                            .buttonStyle(.borderless)
                    }
                }
                if store.list.locked && !family.isParent {
                    Text("Die Frist ist vorbei. Jetzt können nur noch Eltern etwas eintragen.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var suggestionsSection: some View {
        Section {
            ForEach(store.suggestions) { s in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(s.name).font(.body.weight(.medium))
                        if let q = s.quantity {
                            Text(Quantity(value: q, unit: s.unit).formatted).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    if let recipe = s.recipeTitle {
                        Text("für \(recipe)").font(.caption).foregroundStyle(.secondary)
                    }
                    GlassGroup {
                        HStack(spacing: 8) {
                            Button("Brauchen wir") { store.accept(s) }
                                .glassProminentButton()
                            if s.quantity != nil {
                                Button("Teilweise") { partial = PartialTarget(source: .suggestion(s)) }
                                    .glassButton()
                            }
                            Button("Haben wir") { store.dismiss(s) }
                                .glassButton()
                        }
                    }
                    .controlSize(.small)
                    .disabled(!canAdd)
                }
                .padding(.vertical, 2)
            }
        } header: {
            HStack {
                Text("Aus dem Wochenplan – haben wir das schon?")
                Spacer()
                if canAdd {
                    Button("Alle übernehmen") { store.acceptAll() }
                        .font(.caption)
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private func itemRow(_ item: ShoppingItem) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation { store.toggle(item) }
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.done ? Color.green : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.done ? "Nicht erledigt" : "Erledigt")

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .strikethrough(item.done)
                    .foregroundStyle(item.done ? Color.secondary : Color.primary)
                AmountLine(item: item)
                if let note = item.note, !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if item.id < 0 {
                Image(systemName: "icloud.and.arrow.up")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Noch nicht übertragen")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editing = item }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { store.delete(item) } label: { Label("Löschen", systemImage: "trash") }
            if item.quantity != nil && !item.done {
                Button { partial = PartialTarget(source: .item(item)) } label: {
                    Label("Teilweise da", systemImage: "circle.lefthalf.filled")
                }
                .tint(.orange)
            }
        }
        .swipeActions(edge: .leading) {
            Button { store.toggle(item) } label: {
                Label(item.done ? "Offen" : "Erledigt", systemImage: item.done ? "arrow.uturn.backward" : "checkmark")
            }
            .tint(.green)
        }
    }
}

/// „noch 0,5 l · 0,5 von 1 l da“
struct AmountLine: View {
    let item: ShoppingItem

    var body: some View {
        if let q = item.quantity {
            if let missing = item.missingQuantity, item.isPartiallyAvailable {
                HStack(spacing: 6) {
                    Text("noch \(Quantity(value: missing, unit: item.unit).formatted)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text("· \(Quantity.format(item.haveQuantity ?? 0)) von \(Quantity(value: q, unit: item.unit).formatted) da")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(Quantity(value: q, unit: item.unit).formatted)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
