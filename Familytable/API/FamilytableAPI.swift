import Foundation

/// Alles, was die App vom Server braucht. Die echte Umsetzung ist `NextcloudAPIClient`,
/// ohne Server (lokal oder Demo) `LocalAPIClient`.
/// Die Schnittstelle ist in nc_familytable/docs/API.md beschrieben (Kurzfassung: docs/API-CONTRACT.md).
protocol FamilytableAPI: Sendable {
    /// Gibt es eine Rezeptsuche (Cookbook)?
    var hasCookbook: Bool { get }

    // Familie
    func families() async throws -> [FamilySummary]
    func family(_ familyId: Int) async throws -> FamilyDetail

    // Wochenplan
    func plan(familyId: Int, week: ISOWeek) async throws -> WeekPlan
    func addProposal(familyId: Int, _ proposal: NewProposal) async throws -> Proposal
    func deleteProposal(familyId: Int, proposalId: Int) async throws
    func vote(familyId: Int, proposalId: Int) async throws
    func unvote(familyId: Int, proposalId: Int) async throws
    func decide(familyId: Int, date: String, meal: String, proposalId: Int) async throws
    func undecide(familyId: Int, date: String, meal: String) async throws
    func searchRecipes(familyId: Int, query: String) async throws -> [Recipe]

    // Einkaufsliste
    func shoppingList(familyId: Int) async throws -> ShoppingList
    func addItem(familyId: Int, _ draft: ShoppingItemDraft) async throws -> ShoppingItem
    func updateItem(familyId: Int, itemId: Int, _ draft: ShoppingItemDraft) async throws -> ShoppingItem
    func deleteItem(familyId: Int, itemId: Int) async throws
    func clearDone(familyId: Int) async throws
    /// „Brauchen wir“. Mit `haveQuantity` für „haben wir zum Teil“.
    /// `nil`, wenn schon genug da ist (dann fällt der Vorschlag weg).
    func acceptSuggestion(familyId: Int, suggestionId: Int, haveQuantity: Double?) async throws -> ShoppingItem?
    /// „Haben wir“
    func dismissSuggestion(familyId: Int, suggestionId: Int) async throws
    func acceptAllSuggestions(familyId: Int) async throws
    func setShoppingDeadline(familyId: Int, deadline: Date?) async throws

    // Ablauf: Spitzenreiter festlegen, Einkaufsliste mit dem Plan abgleichen, Einkaufstag
    /// Legt jede offene Mahlzeit der Woche mit Spitzenreiter fest (Eltern). Antwort: Anzahl.
    func decideLeaders(familyId: Int, week: ISOWeek) async throws -> Int
    /// Zutaten festgelegter Gerichte als Vorschläge auf die Liste, Zutaten abgewählter Gerichte runter.
    /// Eigene und gekaufte Artikel bleiben unangetastet.
    func syncShoppingWithPlan(familyId: Int, week: ISOWeek?) async throws -> ShoppingSyncResult
    func setShoppingDay(familyId: Int, _ day: ShoppingDay?) async throws
    /// Link für die Kühlschrank-Anzeige erzeugen (neu) oder widerrufen (Eltern, nur mit Nextcloud).
    func setDisplayLink(familyId: Int, enabled: Bool) async throws -> DisplayLink
    /// PIN (4–8 Ziffern; "" entfernt sie) und/oder „nur lesen“; nil lässt den Wert, wie er ist.
    func updateDisplay(familyId: Int, pin: String?, readonly: Bool?) async throws -> DisplayLink
    /// Spitzname setzen (nil oder "" entfernt ihn). Eltern für alle, jede Person für sich.
    func setNickname(familyId: Int, uid: String, nickname: String?) async throws

    // Mitglieder (Eltern; nur mit Nextcloud)
    func createFamily(name: String) async throws -> FamilyDetail
    func searchUsers(familyId: Int, query: String) async throws -> [UserMatch]
    func addMember(familyId: Int, uid: String, isParent: Bool) async throws
    /// Entfernt ein Mitglied; mit der eigenen Konto-ID = Familie verlassen.
    func removeMember(familyId: Int, uid: String) async throws
    /// Vollständige Liste der Eltern
    func setParents(familyId: Int, uids: [String]) async throws
    /// Fehlende Mitglieder der verknüpften Gruppe übernehmen. Antwort: Anzahl.
    func importGroupMembers(familyId: Int) async throws -> Int

    // Gedächtnis der Schnelleingabe (nur mit Server, lokal bleibt es auf dem Gerät)
    func shoppingUsage(familyId: Int) async throws -> [ItemUsage.Entry]
    func forgetUsage(familyId: Int, name: String) async throws
}

extension FamilytableAPI {
    func shoppingUsage(familyId: Int) async throws -> [ItemUsage.Entry] { [] }
    func forgetUsage(familyId: Int, name: String) async throws {}
    func setDisplayLink(familyId: Int, enabled: Bool) async throws -> DisplayLink {
        throw APIError.forbidden("Die Kühlschrank-Anzeige gibt es nur mit Nextcloud.")
    }
    func updateDisplay(familyId: Int, pin: String?, readonly: Bool?) async throws -> DisplayLink {
        throw APIError.forbidden("Die Kühlschrank-Anzeige gibt es nur mit Nextcloud.")
    }
    func setNickname(familyId: Int, uid: String, nickname: String?) async throws { throw onlyNextcloud }
    private var onlyNextcloud: APIError { .forbidden("Mitglieder gibt es nur mit Nextcloud.") }
    func createFamily(name: String) async throws -> FamilyDetail { throw onlyNextcloud }
    func searchUsers(familyId: Int, query: String) async throws -> [UserMatch] { [] }
    func addMember(familyId: Int, uid: String, isParent: Bool) async throws { throw onlyNextcloud }
    func removeMember(familyId: Int, uid: String) async throws { throw onlyNextcloud }
    func setParents(familyId: Int, uids: [String]) async throws { throw onlyNextcloud }
    func importGroupMembers(familyId: Int) async throws -> Int { throw onlyNextcloud }
}

enum APIError: LocalizedError, Equatable {
    case notLoggedIn
    case unauthorized
    case forbidden(String?)
    case notFound
    case server(status: Int, message: String?)
    case offline
    case invalidResponse
    case appMissing

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "Nicht angemeldet."
        case .unauthorized: return "Die Anmeldung ist abgelaufen oder wurde widerrufen. Bitte neu anmelden."
        case .forbidden(let msg): return msg ?? "Das darfst du nicht (mehr) ändern."
        case .notFound: return "Nicht gefunden."
        case .server(let status, let msg): return msg ?? "Serverfehler (\(status))."
        case .offline: return "Keine Verbindung zum Server."
        case .invalidResponse: return "Unerwartete Antwort vom Server."
        case .appMissing: return "Die App „Familytable“ ist auf diesem Nextcloud-Server nicht installiert oder zu alt."
        }
    }

    /// Fehler, bei denen eine Änderung später erneut versucht werden soll.
    var isTransient: Bool {
        switch self {
        case .offline: return true
        case .server(let status, _): return status >= 500
        default: return false
        }
    }
}
