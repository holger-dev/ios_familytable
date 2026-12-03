import Foundation

/// Familytable ganz ohne Server.
/// - `.local`: eigene Familie nur auf diesem Gerät, wird dauerhaft gespeichert („Ohne Nextcloud nutzen“).
/// - `.demo`: Beispieldaten im Speicher, für „Demo ansehen“, die Vorschau in Xcode und Tests.
actor LocalAPIClient: FamilytableAPI {
    enum Mode: String, Codable, Sendable { case local, demo }

    /// Alles, was lokal gespeichert wird.
    struct Database: Codable, Sendable {
        var families: [FamilyDetail] = []
        var proposals: [String: [Proposal]] = [:]     // "fid|date|meal" → Vorschläge
        var decisions: [String: Decision] = [:]       // "fid|date|meal"
        var lists: [Int: ShoppingList] = [:]
        var clientIds: [String: Int] = [:]
        var nextId = 1000
        /// Abgeglichene Festlegungen: "fid|date|meal" → Vorschlags-ID (optional, ältere Dateien haben es nicht)
        var synced: [String: Int]? = nil
        /// Artikel aus dem Plan: Artikel-ID → "fid|date|meal"
        var planItems: [Int: String]? = nil
    }

    nonisolated let mode: Mode
    nonisolated var hasCookbook: Bool { mode == .demo }
    private var db: Database
    private let me = "ich"

    static let defaultMeals = [MealSlot(key: "0", label: "Mittagessen"), MealSlot(key: "1", label: "Abendessen")]

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .local:
            db = Self.load() ?? Self.freshLocal()
        case .demo:
            db = Self.demoData()
        }
    }

    // MARK: Speichern

    private static var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("FamilytableLokal", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("familytable.json")
    }

    private static func load() -> Database? {
        guard let data = try? Data(contentsOf: storeURL) else { return nil }
        return try? NextcloudAPIClient.decoder.decode(Database.self, from: data)
    }

    private func save() {
        guard mode == .local, let data = try? NextcloudAPIClient.encoder.encode(db) else { return }
        try? data.write(to: Self.storeURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Löscht die lokale Familie mit Plan und Liste.
    static func deleteLocalData() {
        try? FileManager.default.removeItem(at: storeURL)
    }

    static var hasLocalData: Bool {
        FileManager.default.fileExists(atPath: storeURL.path)
    }

    private static func freshLocal() -> Database {
        var db = Database()
        db.families = [FamilyDetail(id: 1, name: "Meine Familie", role: .parent,
                                    members: [FamilyMember(userId: "ich", displayName: "Ich", role: .parent)],
                                    meals: defaultMeals, timezone: TimeZone.current.identifier)]
        db.lists[1] = ShoppingList(deadline: nil, locked: false, items: [], suggestions: [])
        return db
    }

    private func newId() -> Int { db.nextId += 1; return db.nextId }
    private func key(_ fid: Int, _ date: String, _ meal: String) -> String { "\(fid)|\(date)|\(meal)" }

    // MARK: Nur lokal: Familie einrichten

    func rename(familyId: Int, to name: String) {
        guard let i = db.families.firstIndex(where: { $0.id == familyId }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        db.families[i].name = trimmed
        save()
    }

    /// 1 bis 6 Mahlzeiten pro Tag.
    func setMeals(familyId: Int, labels: [String]) {
        guard let i = db.families.firstIndex(where: { $0.id == familyId }) else { return }
        let cleaned = labels.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(6)
        guard !cleaned.isEmpty else { return }
        db.families[i].meals = cleaned.enumerated().map { MealSlot(key: String($0.offset), label: $0.element) }
        save()
    }

    // MARK: Familie

    func families() async throws -> [FamilySummary] {
        db.families.map { FamilySummary(id: $0.id, name: $0.name, role: $0.role) }
    }

    func family(_ familyId: Int) async throws -> FamilyDetail {
        guard var f = db.families.first(where: { $0.id == familyId }) else { throw APIError.notFound }
        f.nextShopping = f.shoppingDay?.next()
        return f
    }

    func setShoppingDay(familyId: Int, _ day: ShoppingDay?) async throws {
        guard let i = db.families.firstIndex(where: { $0.id == familyId }) else { throw APIError.notFound }
        guard db.families[i].isParent else { throw APIError.forbidden(nil) }
        db.families[i].shoppingDay = day
        save()
    }

    // MARK: Wochenplan

    func plan(familyId: Int, week: ISOWeek) async throws -> WeekPlan {
        let fam = try await family(familyId)
        let cal = ISOWeek.calendar
        let monday = week.monday(calendar: cal)
        let days: [PlanDay] = (0..<7).map { offset in
            let date = DayFormat.isoDay.string(from: cal.date(byAdding: .day, value: offset, to: monday)!)
            let meals = fam.meals.map { slot in
                var decision = db.decisions[key(familyId, date, slot.key)]
                // Vergangene Tage werden nicht mehr abgeglichen, also auch kein Wagen-Hinweis
                if let d = decision, !ingredients(for: d.title).isEmpty, date >= DayFormat.isoDay.string(from: Date()) {
                    decision?.onShoppingList = db.synced?[key(familyId, date, slot.key)] == d.proposalId
                }
                let byName = Dictionary(fam.members.map { ($0.displayName, $0.userId) }, uniquingKeysWith: { a, _ in a })
                let proposals = (db.proposals[key(familyId, date, slot.key)] ?? []).map { p -> Proposal in
                    var p = p
                    p.voterIds = p.voters?.compactMap { byName[$0] }
                    return p
                }
                return PlanMeal(key: slot.key, label: slot.label,
                         decision: decision,
                         proposals: proposals)
            }
            return PlanDay(date: date, meals: meals)
        }
        // Lokal gibt es keinen Stichtag: wer das Gerät hat, entscheidet.
        // Demo: Abstimmung ist vorbei, damit man „Spitzenreiter übernehmen“ und den Abgleich ausprobieren kann.
        // Kommende Wochen: Abstimmung läuft noch.
        let deadline: Date? = mode != .demo ? nil
            : week <= .current ? cal.date(byAdding: .hour, value: -3, to: Date())
            : cal.date(byAdding: .day, value: -2, to: monday)
        var plan = WeekPlan(week: week.description, deadline: deadline, locked: mode == .demo && fam.role != .parent, days: days)
        plan.shoppingSync = syncState(familyId)
        return plan
    }

    func decideLeaders(familyId: Int, week: ISOWeek) async throws -> Int {
        let fam = try await family(familyId)
        guard fam.isParent else { throw APIError.forbidden(nil) }
        let plan = try await plan(familyId: familyId, week: week)
        var count = 0
        for day in plan.days {
            for meal in day.meals where meal.decision == nil {
                guard let leader = meal.rankedProposals.first, leader.votes > 0 else { continue }
                db.decisions[key(familyId, day.date, meal.key)] =
                    Decision(proposalId: leader.id, title: leader.title, recipeId: leader.recipeId, recipeUrl: nil, decidedBy: "Ich")
                count += 1
            }
        }
        save()
        return count
    }

    // MARK: Abgleich Plan → Einkaufsliste

    /// Zutaten der Beispielrezepte (nur Demo; ohne Nextcloud gibt es keine Rezepte).
    static let demoIngredients: [String: [(String, Double?, String?)]] = [
        "Pfannkuchen": [("Mehl", 250, "g"), ("Milch", 0.5, "l"), ("Eier", 3, nil)],
        "Kartoffelsuppe": [("Kartoffeln", 1, "kg"), ("Möhren", 3, nil), ("Lauch", 1, nil), ("Gemüsebrühe", 1, "l")],
        "Lasagne": [("Lasagneplatten", 250, "g"), ("Hackfleisch", 500, "g"), ("Passierte Tomaten", 500, "g"), ("Mozzarella", 2, nil)],
        "Spaghetti Bolognese": [("Spaghetti", 500, "g"), ("Hackfleisch", 400, "g"), ("Passierte Tomaten", 500, "g"), ("Zwiebeln", 2, nil)],
        "Gemüsecurry": [("Kokosmilch", 400, "ml"), ("Reis", 300, "g"), ("Paprika", 2, nil), ("Currypaste", 1, nil)],
        "Fischstäbchen mit Kartoffelbrei": [("Fischstäbchen", 1, nil), ("Kartoffeln", 1, "kg"), ("Milch", 0.2, "l")],
        "Chili sin Carne": [("Kidneybohnen", 2, nil), ("Mais", 1, nil), ("Paprika", 2, nil), ("Passierte Tomaten", 500, "g")],
        "Flammkuchen": [("Flammkuchenteig", 2, nil), ("Schmand", 200, "g"), ("Zwiebeln", 2, nil)],
        "Wraps": [("Tortillas", 8, nil), ("Salat", 1, nil), ("Tomaten", 4, nil), ("Feta", 200, "g")],
    ]

    private func ingredients(for title: String) -> [(String, Double?, String?)] {
        mode == .demo ? Self.demoIngredients[title] ?? [] : []
    }

    /// Festlegungen mit Zutaten ab heute, die noch nicht abgeglichen sind, und abgeglichene, die es nicht mehr gibt.
    private func syncDiff(_ familyId: Int) -> (new: [(String, Decision)], removed: [String]) {
        let today = DayFormat.isoDay.string(from: Date())
        let prefix = "\(familyId)|"
        let synced = db.synced ?? [:]
        let new = db.decisions
            .filter { $0.key.hasPrefix(prefix) && dateOf($0.key) >= today && synced[$0.key] != $0.value.proposalId
                      && !ingredients(for: $0.value.title).isEmpty }
            .sorted { $0.key < $1.key }
            .map { ($0.key, $0.value) }
        let removed = synced
            .filter { $0.key.hasPrefix(prefix) && db.decisions[$0.key]?.proposalId != $0.value }
            .map(\.key)
        return (new, removed)
    }

    private func dateOf(_ key: String) -> String {
        let parts = key.split(separator: "|")
        return parts.count > 1 ? String(parts[1]) : ""
    }

    private func syncState(_ familyId: Int) -> PlanSyncState? {
        guard mode == .demo else { return nil }
        let diff = syncDiff(familyId)
        return PlanSyncState(pending: !diff.new.isEmpty || !diff.removed.isEmpty,
                             newDishes: diff.new.count, removedDishes: diff.removed.count)
    }

    func syncShoppingWithPlan(familyId: Int, week: ISOWeek?) async throws -> ShoppingSyncResult {
        let diff = syncDiff(familyId)
        var list = db.lists[familyId] ?? emptyList()
        var synced = db.synced ?? [:]
        var planItems = db.planItems ?? [:]
        var removed = 0
        for k in diff.removed {
            let date = dateOf(k), meal = String(k.split(separator: "|").last ?? "")
            let before = list.suggestions.count + list.items.count
            list.suggestions.removeAll { $0.date == date && $0.meal == meal }
            // Nur offene Plan-Artikel dieses Gerichts, nie eigene oder erledigte
            list.items.removeAll { planItems[$0.id] == k && !$0.done }
            removed += before - list.suggestions.count - list.items.count
            synced[k] = nil
        }
        var added = 0
        for (k, decision) in diff.new {
            let date = dateOf(k), meal = String(k.split(separator: "|").last ?? "")
            list.suggestions.removeAll { $0.date == date && $0.meal == meal }
            for (name, q, unit) in ingredients(for: decision.title) {
                let raw = q.map { "\(Quantity(value: $0, unit: unit).formatted) \(name)" } ?? name
                list.suggestions.append(IngredientSuggestion(id: newId(), name: name, quantity: q, unit: unit, raw: raw,
                                                             recipeTitle: decision.title, date: date, meal: meal))
                added += 1
            }
            synced[k] = decision.proposalId
        }
        planItems = planItems.filter { id, _ in list.items.contains { $0.id == id } }
        db.lists[familyId] = list
        db.synced = synced
        db.planItems = planItems
        save()
        return ShoppingSyncResult(added: added, removed: removed, dishes: diff.new.count)
    }

    func addProposal(familyId: Int, _ new: NewProposal) async throws -> Proposal {
        let k = key(familyId, new.date, new.meal)
        var list = db.proposals[k] ?? []
        defer { save() }
        if let idx = list.firstIndex(where: { $0.title.caseInsensitiveCompare(new.title) == .orderedSame }) {
            if !list[idx].myVote { list[idx].votes += 1; list[idx].myVote = true; list[idx].voters = (list[idx].voters ?? []) + ["Ich"] }
            db.proposals[k] = list
            return list[idx]
        }
        let p = Proposal(id: newId(), title: new.title, recipeId: new.recipeId, recipeUrl: nil, createdBy: me,
                         createdByName: "Ich", votes: 1, myVote: true, voters: ["Ich"], canDelete: true)
        list.append(p)
        db.proposals[k] = list
        return p
    }

    private func mutateProposal(_ id: Int, _ change: (inout Proposal) -> Void) {
        for (k, var list) in db.proposals {
            if let idx = list.firstIndex(where: { $0.id == id }) {
                change(&list[idx])
                db.proposals[k] = list
            }
        }
        save()
    }

    func deleteProposal(familyId: Int, proposalId: Int) async throws {
        for (k, list) in db.proposals where k.hasPrefix("\(familyId)|") {
            db.proposals[k] = list.filter { $0.id != proposalId }
        }
        save()
    }

    func vote(familyId: Int, proposalId: Int) async throws {
        mutateProposal(proposalId) {
            if !$0.myVote { $0.myVote = true; $0.votes += 1; $0.voters = ($0.voters ?? []) + ["Ich"] }
        }
    }

    func unvote(familyId: Int, proposalId: Int) async throws {
        mutateProposal(proposalId) {
            if $0.myVote { $0.myVote = false; $0.votes -= 1; $0.voters?.removeAll { $0 == "Ich" } }
        }
    }

    private func memberName(_ familyId: Int, _ uid: String) throws -> String {
        guard let m = db.families.first(where: { $0.id == familyId })?.members.first(where: { $0.userId == uid }) else {
            throw APIError.notFound
        }
        return m.displayName
    }

    func vote(familyId: Int, proposalId: Int, as uid: String) async throws {
        let name = try memberName(familyId, uid)
        mutateProposal(proposalId) {
            guard !($0.voters ?? []).contains(name) else { return }
            $0.voters = ($0.voters ?? []) + [name]
            $0.votes += 1
            if uid == me { $0.myVote = true }
        }
    }

    func unvote(familyId: Int, proposalId: Int, as uid: String) async throws {
        let name = try memberName(familyId, uid)
        mutateProposal(proposalId) {
            guard ($0.voters ?? []).contains(name) else { return }
            $0.voters?.removeAll { $0 == name }
            $0.votes -= 1
            if uid == me { $0.myVote = false }
        }
    }

    func decide(familyId: Int, date: String, meal: String, proposalId: Int) async throws {
        let k = key(familyId, date, meal)
        guard let p = db.proposals[k]?.first(where: { $0.id == proposalId }) else { throw APIError.notFound }
        db.decisions[k] = Decision(proposalId: p.id, title: p.title, recipeId: p.recipeId, recipeUrl: nil, decidedBy: "Ich")
        save()
    }

    func undecide(familyId: Int, date: String, meal: String) async throws {
        db.decisions[key(familyId, date, meal)] = nil
        db.lists[familyId]?.suggestions.removeAll { $0.date == date && $0.meal == meal }
        save()
    }

    func searchRecipes(familyId: Int, query: String) async throws -> [Recipe] {
        guard mode == .demo else { return [] }
        let all = ["Spaghetti Bolognese", "Pfannkuchen", "Kartoffelsuppe", "Gemüsecurry", "Lasagne", "Fischstäbchen mit Kartoffelbrei"]
        return all.enumerated()
            .filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) }
            .map { Recipe(id: String($0.offset + 10), name: $0.element, url: nil) }
    }

    // MARK: Einkaufsliste

    private func emptyList() -> ShoppingList { ShoppingList(deadline: nil, locked: false, items: [], suggestions: []) }

    func shoppingList(familyId: Int) async throws -> ShoppingList {
        var list = db.lists[familyId] ?? emptyList()
        list.planSync = syncState(familyId)
        return list
    }

    func addItem(familyId: Int, _ d: ShoppingItemDraft) async throws -> ShoppingItem {
        if let clientId = d.clientId, let existingId = db.clientIds[clientId],
           let existing = db.lists[familyId]?.items.first(where: { $0.id == existingId }) {
            return existing
        }
        var item = ShoppingItem(id: newId(), name: d.name ?? "", quantity: nil, unit: nil, haveQuantity: nil,
                                note: nil, done: false, createdBy: me, updatedAt: Date())
        ShoppingItemDraft.apply(d, to: &item)
        db.lists[familyId, default: emptyList()].items.append(item)
        if let clientId = d.clientId { db.clientIds[clientId] = item.id }
        save()
        return item
    }

    func updateItem(familyId: Int, itemId: Int, _ d: ShoppingItemDraft) async throws -> ShoppingItem {
        guard var list = db.lists[familyId], let idx = list.items.firstIndex(where: { $0.id == itemId }) else { throw APIError.notFound }
        ShoppingItemDraft.apply(d, to: &list.items[idx])
        list.items[idx].updatedAt = Date()
        db.lists[familyId] = list
        save()
        return list.items[idx]
    }

    func deleteItem(familyId: Int, itemId: Int) async throws {
        db.lists[familyId]?.items.removeAll { $0.id == itemId }
        save()
    }

    func clearDone(familyId: Int) async throws {
        db.lists[familyId]?.items.removeAll { $0.done }
        save()
    }

    func acceptSuggestion(familyId: Int, suggestionId: Int, haveQuantity: Double?) async throws -> ShoppingItem? {
        guard let s = db.lists[familyId]?.suggestions.first(where: { $0.id == suggestionId }) else { throw APIError.notFound }
        db.lists[familyId]?.suggestions.removeAll { $0.id == suggestionId }
        save()
        if let q = s.quantity, let have = haveQuantity, have >= q { return nil }
        let source = s.recipeTitle.map { title in
            s.date.map { "\(title) · \(DayFormat.weekdayShort(for: $0)) \(DayFormat.shortDate(for: $0))" } ?? title
        }
        let planKey = s.date.flatMap { d in s.meal.map { key(familyId, d, $0) } }
        // Gleichnamiger offener Artikel: Menge ergänzen statt doppelt eintragen
        if var list = db.lists[familyId],
           let idx = list.items.firstIndex(where: { !$0.done && ItemCatalog.normalize($0.name) == ItemCatalog.normalize(s.name) }) {
            if let q = s.quantity, list.items[idx].unit == s.unit, let existing = list.items[idx].quantity {
                list.items[idx].quantity = existing + q - (haveQuantity ?? 0)
            }
            list.items[idx].updatedAt = Date()
            db.lists[familyId] = list
            save()
            return list.items[idx]
        }
        var item = try await addItem(familyId: familyId, ShoppingItemDraft(name: s.name, quantity: s.quantity, unit: s.unit,
                                                                           haveQuantity: haveQuantity, note: nil))
        item.fromPlan = true
        item.source = source
        if let idx = db.lists[familyId]?.items.firstIndex(where: { $0.id == item.id }) { db.lists[familyId]?.items[idx] = item }
        if let planKey { db.planItems = (db.planItems ?? [:]).merging([item.id: planKey]) { $1 } }
        save()
        return item
    }

    func dismissSuggestion(familyId: Int, suggestionId: Int) async throws {
        db.lists[familyId]?.suggestions.removeAll { $0.id == suggestionId }
        save()
    }

    func acceptAllSuggestions(familyId: Int) async throws {
        for s in db.lists[familyId]?.suggestions ?? [] {
            _ = try await acceptSuggestion(familyId: familyId, suggestionId: s.id, haveQuantity: nil)
        }
    }

    func setShoppingDeadline(familyId: Int, deadline: Date?) async throws {
        db.lists[familyId, default: emptyList()].deadline = deadline
        save()
    }

    // MARK: Demo-Daten

    private static func demoData() -> Database {
        var db = Database()
        db.families = [
            FamilyDetail(id: 1, name: "Familie Muster", role: .parent,
                         members: [
                            FamilyMember(userId: "ich", displayName: "Ich", role: .parent),
                            FamilyMember(userId: "anna", displayName: "Anna", role: .parent),
                            FamilyMember(userId: "ben", displayName: "Ben", role: .member),
                            FamilyMember(userId: "clara", displayName: "Clara", role: .member),
                         ],
                         meals: defaultMeals, timezone: "Europe/Berlin"),
            FamilyDetail(id: 2, name: "Wochenende bei Papa", role: .member,
                         members: [
                            FamilyMember(userId: "ich", displayName: "Ich", role: .member),
                            FamilyMember(userId: "papa", displayName: "Papa", role: .parent),
                         ],
                         meals: [MealSlot(key: "0", label: "Abendessen")], timezone: "Europe/Berlin"),
        ]
        let today = DayFormat.isoDay.string(from: Date())
        // Für jeden Tag der aktuellen Woche ein paar Vorschläge, einige schon festgelegt
        let cal = ISOWeek.calendar
        let monday = ISOWeek.current.monday(calendar: cal)
        let ideas: [(lunch: [String], dinner: [String], decided: String?)] = [
            (["Kartoffelsuppe", "Linsen-Dal"], ["Käsebrot und Rohkost"], "Kartoffelsuppe"),
            (["Lasagne"], ["Rührei mit Brot", "Tomatensuppe"], "Lasagne"),
            (["Fischstäbchen mit Kartoffelbrei", "Gemüsereis"], ["Wraps"], nil),
            (["Milchreis"], ["Flammkuchen", "Salat mit Feta"], nil),
            (["Chili sin Carne"], ["Pizza"], nil),
            (["Pfannkuchen"], ["Grillgemüse", "Burger"], nil),
            (["Sonntagsbraten", "Gemüselasagne"], ["Brotzeit"], nil),
        ]
        var id = 100
        let people = ["Anna", "Ben", "Clara", "Ich"]
        for (offset, idea) in ideas.enumerated() {
            let date = DayFormat.isoDay.string(from: cal.date(byAdding: .day, value: offset, to: monday)!)
            guard date != today else { continue }
            for (meal, titles) in [("0", idea.lunch), ("1", idea.dinner)] {
                db.proposals["1|\(date)|\(meal)"] = titles.enumerated().map { i, title in
                    id += 1
                    let voters = Array(people.shuffled().prefix(max(1, 3 - i)))
                    return Proposal(id: id, title: title, recipeId: nil, recipeUrl: nil, createdBy: "ben",
                                    createdByName: voters.first, votes: voters.count, myVote: voters.contains("Ich"),
                                    voters: voters, canDelete: true)
                }
                if meal == "0", let decided = idea.decided,
                   let p = db.proposals["1|\(date)|0"]?.first(where: { $0.title == decided }) {
                    db.decisions["1|\(date)|0"] = Decision(proposalId: p.id, title: p.title, recipeId: nil, recipeUrl: nil, decidedBy: "Anna")
                }
            }
        }
        db.proposals["1|\(today)|0"] = [
            Proposal(id: 1, title: "Spaghetti Bolognese", recipeId: "12", recipeUrl: nil, createdBy: "ben",
                     createdByName: "Ben", votes: 3, myVote: true, voters: ["Ben", "Clara", "Ich"], canDelete: true),
            Proposal(id: 2, title: "Gemüsecurry", recipeId: nil, recipeUrl: nil, createdBy: "anna",
                     createdByName: "Anna", votes: 1, myVote: false, voters: ["Anna"], canDelete: true),
        ]
        db.proposals["1|\(today)|1"] = [
            Proposal(id: 3, title: "Pfannkuchen", recipeId: nil, recipeUrl: nil, createdBy: "clara",
                     createdByName: "Clara", votes: 2, myVote: false, voters: ["Clara", "Ben"], canDelete: true),
        ]
        db.decisions["1|\(today)|1"] = Decision(proposalId: 3, title: "Pfannkuchen", recipeId: nil, recipeUrl: nil, decidedBy: "Anna")
        db.lists[1] = ShoppingList(
            deadline: Calendar.current.date(byAdding: .day, value: 2, to: Date()),
            locked: false,
            items: [
                ShoppingItem(id: 10, name: "Milch", quantity: 1, unit: "l", haveQuantity: 0.5, note: nil, done: false, createdBy: "anna", updatedAt: Date()),
                ShoppingItem(id: 11, name: "Eier", quantity: 10, unit: nil, haveQuantity: nil, note: "Bio", done: false, createdBy: "ich", updatedAt: Date()),
                ShoppingItem(id: 12, name: "Brot", quantity: nil, unit: nil, haveQuantity: nil, note: nil, done: true, createdBy: "ben", updatedAt: Date()),
            ],
            suggestions: [
                IngredientSuggestion(id: 20, name: "Mehl", quantity: 250, unit: "g", raw: "250 g Mehl", recipeTitle: "Pfannkuchen", date: today, meal: "1"),
                IngredientSuggestion(id: 21, name: "Milch", quantity: 0.5, unit: "l", raw: "500 ml Milch", recipeTitle: "Pfannkuchen", date: today, meal: "1"),
            ])
        db.lists[2] = ShoppingList(deadline: nil, locked: false, items: [], suggestions: [])
        db.synced = ["1|\(today)|1": 3]
        db.families[0].shoppingDay = ShoppingDay(weekday: 6, time: "10:00")
        return db
    }
}

extension ShoppingItemDraft {
    /// Überträgt die gesetzten Felder auf einen Artikel (auch für Änderungen ohne Netz).
    static func apply(_ d: ShoppingItemDraft, to item: inout ShoppingItem) {
        if let v = d.name { item.name = v }
        if let v = d.quantity { item.quantity = v <= 0 ? nil : v }
        if let v = d.unit { item.unit = v.isEmpty ? nil : v }
        if let v = d.haveQuantity { item.haveQuantity = v <= 0 ? nil : v }
        if let v = d.note { item.note = v.isEmpty ? nil : v }
        if let v = d.done { item.done = v }
    }

    /// Fasst zwei Änderungen am selben Artikel zusammen (neuere Felder gewinnen).
    func merged(with newer: ShoppingItemDraft) -> ShoppingItemDraft {
        ShoppingItemDraft(name: newer.name ?? name, quantity: newer.quantity ?? quantity, unit: newer.unit ?? unit,
                          haveQuantity: newer.haveQuantity ?? haveQuantity, note: newer.note ?? note,
                          done: newer.done ?? done, clientId: newer.clientId ?? clientId)
    }
}
