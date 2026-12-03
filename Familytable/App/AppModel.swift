import Foundation
import Network
import Observation

/// Anmeldung, Familienauswahl und die Stores der gewählten Familie.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case loggedOut
        case loggedIn
    }

    /// Woher die Daten kommen.
    enum DataMode: String {
        case nextcloud
        /// Ohne Login, nur auf diesem Gerät
        case local
        case demo
    }

    private(set) var phase: Phase = .loggedOut
    private(set) var api: FamilytableAPI?
    private(set) var credentials: Credentials?
    private(set) var mode: DataMode?
    var isDemo: Bool { mode == .demo }
    var isLocal: Bool { mode == .local }
    var localAPI: LocalAPIClient? { api as? LocalAPIClient }

    private(set) var families: [FamilySummary] = []
    private(set) var family: FamilyDetail?
    private(set) var plan: PlanStore?
    private(set) var shopping: ShoppingStore?
    private(set) var isLoadingFamilies = false
    var errorMessage: String?

    private let monitor = NWPathMonitor()
    private(set) var isNetworkAvailable = true

    private static let selectedFamilyKey = "selectedFamilyId"
    private static let modeKey = "dataMode"

    init() {
        ReminderScheduler.registerDefaults()
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(available) }
        }
        monitor.start(queue: DispatchQueue(label: "Familytable.Network"))

        let saved = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(DataMode.init(rawValue:))
        if let credentials = Keychain.load(), saved == nil || saved == .nextcloud {
            use(.nextcloud, api: NextcloudAPIClient(credentials: credentials), credentials: credentials)
        } else if saved == .local {
            use(.local, api: LocalAPIClient(mode: .local))
        } else if saved == .demo {
            use(.demo, api: LocalAPIClient(mode: .demo))
        }
    }

    // MARK: Anmeldung und Modus

    func loggedIn(_ credentials: Credentials) {
        try? Keychain.save(credentials)
        use(.nextcloud, api: NextcloudAPIClient(credentials: credentials), credentials: credentials)
    }

    /// Ohne Nextcloud: eigene Familie nur auf diesem Gerät.
    func startLocal() {
        use(.local, api: LocalAPIClient(mode: .local))
    }

    func startDemo() {
        use(.demo, api: LocalAPIClient(mode: .demo))
    }

    /// Zurück zum Startbildschirm. Lokale Daten bleiben erhalten.
    func leave() {
        reset()
    }

    /// Löscht die Familie, die nur auf diesem Gerät liegt.
    func deleteLocalData() {
        LocalAPIClient.deleteLocalData()
        reset()
    }

    func logout() async {
        if let credentials { await LoginFlow().revoke(credentials) }
        Keychain.delete()
        reset()
    }

    private func reset() {
        OfflineCache.removeAll()
        ReminderScheduler.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.selectedFamilyKey)
        UserDefaults.standard.removeObject(forKey: Self.modeKey)
        api = nil
        credentials = nil
        mode = nil
        families = []
        family = nil
        plan = nil
        shopping = nil
        phase = .loggedOut
    }

    private func use(_ mode: DataMode, api: FamilytableAPI, credentials: Credentials? = nil) {
        if self.mode != nil && self.mode != mode {
            OfflineCache.removeAll()
            UserDefaults.standard.removeObject(forKey: Self.selectedFamilyKey)
        }
        UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey)
        OfflineCache.namespace = mode.rawValue
        self.mode = mode
        self.api = api
        self.credentials = credentials
        self.families = OfflineCache.load([FamilySummary].self, name: "families") ?? []
        phase = .loggedIn
        if let id = selectedFamilyId, let cached = OfflineCache.load(FamilyDetail.self, name: "family-\(id)") {
            activate(cached)
        }
        Task { await refreshFamilies() }
    }

    /// Lokale Familie umbenennen oder Mahlzeiten ändern (nur ohne Nextcloud).
    func updateLocalFamily(name: String? = nil, meals: [String]? = nil) async {
        guard let local = localAPI, let id = family?.id else { return }
        if let name { await local.rename(familyId: id, to: name) }
        if let meals { await local.setMeals(familyId: id, labels: meals) }
        await refreshFamilies()
        await plan?.load()
    }

    /// Fester Einkaufstag der Familie (Eltern).
    func setShoppingDay(_ day: ShoppingDay?) async {
        guard let api, let id = family?.id else { return }
        do {
            try await api.setShoppingDay(familyId: id, day)
            await select(id)
            await updateReminders()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Link für die Kühlschrank-Anzeige erzeugen oder widerrufen (Eltern).
    func setDisplayLink(_ enabled: Bool) async {
        guard let api, let id = family?.id else { return }
        do {
            let link = try await api.setDisplayLink(familyId: id, enabled: enabled)
            family?.display = link
            await select(id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// PIN ("" entfernt) und „nur anzeigen“ der Kühlschrank-Anzeige.
    func updateDisplay(pin: String?, readonly: Bool?) async {
        await changeFamily { api, id in
            let link = try await api.updateDisplay(familyId: id, pin: pin, readonly: readonly)
            await MainActor.run { self.family?.display = link }
        }
    }

    func setNickname(_ member: FamilyMember, _ nickname: String?) async {
        await changeFamily { try await $0.setNickname(familyId: $1, uid: member.userId, nickname: nickname) }
    }

    // MARK: Mitglieder

    /// Eigener Eintrag in der Mitgliederliste (Konto-ID = Anmeldename; bei E-Mail-Anmeldung evtl. nicht auffindbar).
    var me: FamilyMember? {
        guard let login = credentials?.loginName.lowercased() else { return nil }
        return family?.members.first { $0.userId.lowercased() == login }
    }

    /// Führt eine Änderung an der Familie aus und lädt sie danach neu.
    private func changeFamily(_ action: (FamilytableAPI, Int) async throws -> Void) async {
        guard let api, let id = family?.id else { return }
        do {
            try await action(api, id)
            await select(id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addMember(_ user: UserMatch, asParent: Bool) async {
        await changeFamily { try await $0.addMember(familyId: $1, uid: user.uid, isParent: asParent) }
    }

    func removeMember(_ member: FamilyMember) async {
        await changeFamily { try await $0.removeMember(familyId: $1, uid: member.userId) }
    }

    func setParent(_ member: FamilyMember, _ isParent: Bool) async {
        guard let family else { return }
        var parents = Set(family.members.filter { $0.role == .parent }.map(\.userId))
        if isParent { parents.insert(member.userId) } else { parents.remove(member.userId) }
        await changeFamily { try await $0.setParents(familyId: $1, uids: parents.sorted()) }
    }

    /// Gibt eine Meldung zurück, z. B. „2 Mitglieder übernommen“.
    func importGroupMembers() async -> String? {
        var message: String?
        await changeFamily {
            let n = try await $0.importGroupMembers(familyId: $1)
            message = n == 0 ? "Alle aus der Gruppe sind schon dabei." : n == 1 ? "1 Mitglied übernommen." : "\(n) Mitglieder übernommen."
        }
        return message
    }

    func searchUsers(_ query: String) async -> [UserMatch] {
        guard let api, let id = family?.id else { return [] }
        return (try? await api.searchUsers(familyId: id, query: query)) ?? []
    }

    /// Selbst austreten; danach die nächste Familie zeigen.
    func leaveFamily() async {
        guard let api, let id = family?.id, let me else { return }
        do {
            try await api.removeMember(familyId: id, uid: me.userId)
            selectedFamilyId = nil
            family = nil; plan = nil; shopping = nil
            await refreshFamilies()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Neue Familie nur mit Namen (Nextcloud); man selbst ist Elternteil.
    func createFamily(name: String) async {
        guard let api else { return }
        do {
            let f = try await api.createFamily(name: name)
            selectedFamilyId = f.id
            await refreshFamilies()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Familien

    var selectedFamilyId: Int? {
        get { UserDefaults.standard.object(forKey: Self.selectedFamilyKey) as? Int }
        set { UserDefaults.standard.set(newValue, forKey: Self.selectedFamilyKey) }
    }

    func refreshFamilies() async {
        guard let api else { return }
        isLoadingFamilies = true
        defer { isLoadingFamilies = false }
        do {
            let list = try await api.families()
            families = list
            OfflineCache.save(list, name: "families")
            let id = list.first(where: { $0.id == selectedFamilyId })?.id ?? list.first?.id
            if let id { await select(id) } else { family = nil; plan = nil; shopping = nil }
        } catch APIError.unauthorized {
            errorMessage = APIError.unauthorized.errorDescription
            await logout()
        } catch let error as APIError where error.isTransient {
            // offline: zwischengespeicherte Familie bleibt sichtbar
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(_ familyId: Int) async {
        guard let api else { return }
        do {
            let detail = try await api.family(familyId)
            OfflineCache.save(detail, name: "family-\(familyId)")
            if family?.id == detail.id {
                family = detail
            } else {
                activate(detail)
            }
        } catch {
            if family?.id != familyId { errorMessage = error.localizedDescription }
        }
    }

    private func activate(_ detail: FamilyDetail) {
        guard let api else { return }
        selectedFamilyId = detail.id
        family = detail
        plan = PlanStore(familyId: detail.id, api: api)
        shopping = ShoppingStore(familyId: detail.id, api: api)
        Task {
            await plan?.load()
            await shopping?.sync()
            await updateReminders()
        }
    }

    // MARK: Erinnerungen

    /// Plant die Erinnerungen für die gewählte Familie neu.
    func updateReminders() async {
        // In der Demo nicht nach Mitteilungen fragen
        guard let api, let family, !isDemo else { return }
        // Abgestimmt wird für die kommende Woche (Stichtag liegt in der Vorwoche)
        for week in [ISOWeek.current, ISOWeek.current.next] {
            if let p = try? await api.plan(familyId: family.id, week: week) {
                await ReminderScheduler.scheduleVoting(familyId: family.id, familyName: family.name, week: week, deadline: p.deadline)
            }
        }
        await ReminderScheduler.scheduleShopping(familyId: family.id, familyName: family.name,
                                                 deadline: shopping?.list.deadline, shoppingDay: family.nextShopping)
    }

    // MARK: Netz

    private func networkChanged(_ available: Bool) {
        let cameBack = available && !isNetworkAvailable
        isNetworkAvailable = available
        if cameBack {
            Task {
                await shopping?.sync()
                await plan?.load()
            }
        }
    }

    /// Beim Wechsel in den Vordergrund und alle 30 Sekunden.
    func refresh() async {
        await shopping?.sync()
        await plan?.load()
    }
}
