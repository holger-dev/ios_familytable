import SwiftUI

/// Einkaufsliste als Kacheln mit Symbolen.
/// Oben ein Eingabefeld: Beim Tippen erscheinen passende Artikel (Gelerntes zuerst), ein Tipp trägt ein.
/// Auf eine Kachel der Liste tippen = gekauft. Lange drücken = bearbeiten, teilweise da, löschen.
struct ShoppingListView: View {
    @Environment(AppModel.self) private var model
    @Bindable var store: ShoppingStore
    let family: FamilyDetail

    @AppStorage("showDoneItems") private var showDone = true
    @State private var query = ""
    @State private var editing: ShoppingItem?
    @State private var partial: PartialTarget?
    @State private var editingDeadline = false
    @State private var lastAdded: String?
    @State private var toast: String?
    @FocusState private var addFocused: Bool

    private var canAdd: Bool { family.isParent || !store.list.locked }
    private var isPicking: Bool { addFocused || !query.isEmpty }
    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.isOffline {
                        OfflineBanner(pending: store.pendingCount)
                    }
                    deadlineRow
                    if !isPicking, let sync = store.planSync, sync.pending, store.canSyncWithPlan {
                        PlanSyncBanner(sync: sync, isWorking: store.isSyncingPlan) { syncWithPlan() }
                    }
                    if canAdd { addField }

                    if isPicking && canAdd {
                        picksGrid
                    } else {
                        if !store.suggestions.isEmpty { suggestionsSection }
                        openGrid
                        if !store.doneItems.isEmpty { doneSection }
                    }

                    if let last = store.lastSync, !isPicking, model.mode == .nextcloud {
                        Text("Zuletzt abgeglichen: \(last.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.snappy, value: store.openItems.map(\.id))
                .animation(.snappy, value: isPicking)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Einkauf")
            .familySwitcher()
            .toolbar {
                if store.canSyncWithPlan {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { syncWithPlan() } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        .disabled(store.isSyncingPlan)
                        .accessibilityLabel("Einkaufsliste mit dem Wochenplan abgleichen")
                    }
                }
            }
            .toast($toast)
            .task { await store.sync() }   // beim Öffnen des Tabs: Stand des Plans frisch holen
            .refreshable { await store.sync() }
            .sensoryFeedback(.success, trigger: store.doneItems.count)
            .sensoryFeedback(.impact(weight: .light), trigger: lastAdded)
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

    private func syncWithPlan() {
        Task {
            if let message = await store.syncWithPlan() { toast = message }
        }
    }

    // MARK: Eingabe

    private var addField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Was brauchen wir? z. B. 1 l Milch", text: $query)
                .focused($addFocused)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .onSubmit(addTyped)
            if isPicking {
                Button {
                    query = ""
                    addFocused = false
                } label: {
                    Text("Fertig").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassSurface(Capsule(), interactive: true)
    }

    private func addTyped() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { addFocused = false; return }
        // Passt die Eingabe genau zu einem Vorschlag, den nehmen (mit Symbol und gelernter Menge)
        let picks = store.picks(for: text)
        let (_, rest) = Quantity.parseLeading(text)
        if let exact = picks.first(where: { $0.id == ItemCatalog.normalize(rest.isEmpty ? text : rest) }) {
            store.add(exact)
        } else {
            store.addParsing(text)
        }
        lastAdded = text + UUID().uuidString
        query = ""
        addFocused = true
    }

    private var picksGrid: some View {
        let picks = store.picks(for: query)
        let (q, rest) = Quantity.parseLeading(query)
        let typed = (q == nil ? query : rest).trimmingCharacters(in: .whitespaces)
        let hasExact = picks.contains { $0.id == ItemCatalog.normalize(typed) }
            || store.openItems.contains { ItemCatalog.normalize($0.name) == ItemCatalog.normalize(typed) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(query.isEmpty ? (store.usage.entries.isEmpty ? "Oft gebraucht" : "Häufig bei euch") : "Vorschläge")
                .font(.headline)
            LazyVGrid(columns: columns, spacing: 10) {
                if !typed.isEmpty && !hasExact {
                    Button(action: addTyped) {
                        ItemTile(name: typed, emoji: nil, category: ItemCatalog.match(typed)?.category ?? .other,
                                 detail: q.map(\.formatted) ?? "neu", style: .newItem)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(onListMatches(typed)) { item in
                    ItemTile(name: item.name, emoji: item.icon ?? item.catalogItem?.emoji, category: item.category,
                             detail: nil, style: .onList)
                        .accessibilityHint("Steht schon auf der Einkaufsliste")
                }
                ForEach(picks) { pick in
                    Button {
                        store.add(pick)
                        lastAdded = pick.id + UUID().uuidString
                        query = ""
                    } label: {
                        ItemTile(name: pick.name, emoji: pick.emoji, category: pick.category,
                                 detail: pick.amountText, style: .pick, isFrequent: pick.isFrequent)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if pick.isFrequent || store.usage.entries[pick.id] != nil {
                            Button("Nicht mehr vorschlagen", systemImage: "eye.slash") { store.forget(pick) }
                        }
                    }
                }
            }
            if !store.openItems.isEmpty && query.isEmpty {
                Text("Schon auf der Liste: " + store.openItems.map(\.name).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
    }

    /// Offene Artikel, die zur Eingabe passen (damit klar ist, warum sie bei den Vorschlägen fehlen).
    private func onListMatches(_ typed: String) -> [ShoppingItem] {
        let q = ItemCatalog.normalize(typed)
        guard !q.isEmpty else { return [] }
        return store.openItems.filter { ItemCatalog.normalize($0.name).hasPrefix(q) }
    }

    // MARK: Liste

    private var sortedOpen: [ShoppingItem] {
        store.openItems.sorted {
            if $0.category.order != $1.category.order { return $0.category.order < $1.category.order }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    @ViewBuilder private var openGrid: some View {
        if store.openItems.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "cart").font(.largeTitle).foregroundStyle(.secondary)
                Text(store.doneItems.isEmpty ? "Die Liste ist leer." : "Alles eingekauft 🎉")
                    .font(.headline)
                if canAdd {
                    Text("Tippe oben, was ihr braucht.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Einkaufsliste").font(.headline)
                    Text("\(store.openItems.count)").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text("Antippen = gekauft").font(.caption).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(sortedOpen) { item in
                        let detail = item.tileDetail
                        Button {
                            store.toggle(item)
                        } label: {
                            ItemTile(name: item.name, emoji: item.icon ?? item.catalogItem?.emoji, category: item.category,
                                     detail: detail?.text, detailHighlighted: detail?.highlighted ?? false,
                                     style: .open, isPending: item.id < 0, isFromPlan: item.fromPlan == true)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { itemMenu(item) }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
    }

    @ViewBuilder private func itemMenu(_ item: ShoppingItem) -> some View {
        Button("Bearbeiten", systemImage: "pencil") { editing = item }
        if item.quantity != nil && !item.done {
            Button("Teilweise da …", systemImage: "circle.lefthalf.filled") {
                partial = PartialTarget(source: .item(item))
            }
        }
        Button(item.done ? "Wieder auf die Liste" : "Gekauft", systemImage: item.done ? "arrow.uturn.backward" : "checkmark") {
            store.toggle(item)
        }
        Button("Löschen", systemImage: "trash", role: .destructive) { store.delete(item) }
    }

    private var doneSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    withAnimation { showDone.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text("Zuletzt gekauft").font(.headline)
                        Text("\(store.doneItems.count)").font(.subheadline).foregroundStyle(.secondary)
                        Image(systemName: showDone ? "chevron.down" : "chevron.right").font(.caption)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if showDone {
                    Button("Entfernen", role: .destructive) { store.clearDone() }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
            if showDone {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(store.doneItems) { item in
                        Button {
                            store.toggle(item)
                        } label: {
                            ItemTile(name: item.name, emoji: item.icon ?? item.catalogItem?.emoji, category: item.category,
                                     detail: item.amount?.formatted, style: .done, isPending: item.id < 0)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { itemMenu(item) }
                    }
                }
                Text("Antippen legt den Artikel wieder auf die Liste.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Einkaufstermin

    @ViewBuilder private var deadlineRow: some View {
        if let next = family.nextShopping {
            Label("Nächster Einkauf: \(DayFormat.deadline(next))", systemImage: "cart.badge.clock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        let deadline = store.list.deadline
        if deadline != nil || family.isParent {
            HStack {
                Label {
                    if let deadline {
                        Text(deadline < Date() ? "Einkaufstermin war \(DayFormat.deadline(deadline))"
                                               : "Eintragen bis \(DayFormat.deadline(deadline))")
                    } else {
                        Text("Kein Einkaufstermin")
                    }
                } icon: {
                    Image(systemName: store.list.locked ? "lock.fill" : "calendar.badge.clock")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                Spacer()
                if family.isParent {
                    Button(deadline == nil ? "Festlegen" : "Ändern") { editingDeadline = true }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
            if store.list.locked && !family.isParent {
                Text("Die Frist ist vorbei. Jetzt können nur noch Eltern etwas eintragen.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Zutaten aus dem Wochenplan

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Haben wir das schon?").font(.headline)
                Spacer()
                if canAdd {
                    Button("Alle übernehmen") { store.acceptAll() }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
            Text("Zutaten der festgelegten Gerichte. Was ihr noch habt, landet nicht auf der Liste.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(store.suggestions) { s in
                let c = ItemCatalog.match(s.name)
                HStack(alignment: .center, spacing: 12) {
                    Text(c?.emoji ?? "🛒").font(.title2)
                        .frame(width: 40, height: 40)
                        .background((c?.category ?? .other).color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(s.name).font(.body.weight(.medium))
                            if let q = s.quantity {
                                Text(Quantity(value: q, unit: s.unit).formatted).foregroundStyle(.secondary)
                            }
                        }
                        if let recipe = s.recipeTitle {
                            Text(s.date.map { "\(recipe) · \(DayFormat.weekdayShort(for: $0)) \(DayFormat.shortDate(for: $0))" } ?? recipe).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                GlassGroup {
                    HStack(spacing: 6) {
                        Button { store.accept(s) } label: {
                            Text("Brauchen wir").lineLimit(1).frame(maxWidth: .infinity)
                        }
                        .glassProminentButton()
                        if s.quantity != nil {
                            Button { partial = PartialTarget(source: .suggestion(s)) } label: {
                                Text("Teilweise").lineLimit(1).frame(maxWidth: .infinity)
                            }
                            .glassButton()
                        }
                        Button { store.dismiss(s) } label: {
                            Text("Haben wir").lineLimit(1).frame(maxWidth: .infinity)
                        }
                        .glassButton()
                    }
                    .controlSize(.small)
                    .font(.footnote.weight(.semibold))
                    .disabled(!canAdd)
                }
                .padding(.bottom, 4)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// „Der Wochenplan hat sich geändert“ mit Knopf zum Abgleichen.
struct PlanSyncBanner: View {
    let sync: PlanSyncState
    let isWorking: Bool
    let action: () -> Void

    private var detail: String {
        var parts: [String] = []
        if sync.newDishes > 0 { parts.append(sync.newDishes == 1 ? "1 neues Gericht" : "\(sync.newDishes) neue Gerichte") }
        if sync.removedDishes > 0 { parts.append(sync.removedDishes == 1 ? "1 Gericht abgewählt" : "\(sync.removedDishes) Gerichte abgewählt") }
        return parts.isEmpty ? "Der Wochenplan hat sich geändert." : parts.joined(separator: ", ") + "."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "fork.knife.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Neues im Wochenplan").font(.subheadline.weight(.semibold))
                    Text(detail + " Eigene Einträge bleiben, wie sie sind.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button(action: action) {
                HStack {
                    if isWorking { ProgressView().controlSize(.small) }
                    Text("Einkaufsliste aktualisieren").frame(maxWidth: .infinity)
                }
            }
            .glassProminentButton()
            .disabled(isWorking)
        }
        .padding(14)
        .glassSurface(RoundedRectangle(cornerRadius: 20, style: .continuous), tint: Color.accentColor.opacity(0.12))
    }
}
