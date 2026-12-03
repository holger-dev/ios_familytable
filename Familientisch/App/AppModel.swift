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

    private(set) var phase: Phase = .loggedOut
    private(set) var api: FamilientischAPI?
    private(set) var credentials: Credentials?
    private(set) var isDemo = false

    private(set) var families: [FamilySummary] = []
    private(set) var family: FamilyDetail?
    private(set) var plan: PlanStore?
    private(set) var shopping: ShoppingStore?
    private(set) var isLoadingFamilies = false
    var errorMessage: String?

    private let monitor = NWPathMonitor()
    private(set) var isNetworkAvailable = true

    private static let selectedFamilyKey = "selectedFamilyId"
    private static let demoKey = "demoMode"

    init() {
        ReminderScheduler.registerDefaults()
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(available) }
        }
        monitor.start(queue: DispatchQueue(label: "Familientisch.Network"))

        if let saved = Keychain.load() {
            use(api: NextcloudAPIClient(credentials: saved), credentials: saved, demo: false)
        } else if UserDefaults.standard.bool(forKey: Self.demoKey) {
            use(api: DemoAPIClient(), credentials: nil, demo: true)
        }
    }

    // MARK: Anmeldung

    func loggedIn(_ credentials: Credentials) {
        try? Keychain.save(credentials)
        UserDefaults.standard.set(false, forKey: Self.demoKey)
        use(api: NextcloudAPIClient(credentials: credentials), credentials: credentials, demo: false)
    }

    func startDemo() {
        UserDefaults.standard.set(true, forKey: Self.demoKey)
        use(api: DemoAPIClient(), credentials: nil, demo: true)
    }

    func logout() async {
        if let credentials { await LoginFlow().revoke(credentials) }
        Keychain.delete()
        OfflineCache.removeAll()
        ReminderScheduler.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.selectedFamilyKey)
        UserDefaults.standard.set(false, forKey: Self.demoKey)
        api = nil
        credentials = nil
        families = []
        family = nil
        plan = nil
        shopping = nil
        isDemo = false
        phase = .loggedOut
    }

    private func use(api: FamilientischAPI, credentials: Credentials?, demo: Bool) {
        self.api = api
        self.credentials = credentials
        self.isDemo = demo
        self.families = OfflineCache.load([FamilySummary].self, name: "families") ?? []
        phase = .loggedIn
        if let id = selectedFamilyId, let cached = OfflineCache.load(FamilyDetail.self, name: "family-\(id)") {
            activate(cached)
        }
        Task { await refreshFamilies() }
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
            if !isDemo { OfflineCache.save(list, name: "families") }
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
            if !isDemo { OfflineCache.save(detail, name: "family-\(familyId)") }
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
        guard let api, let family else { return }
        // Abgestimmt wird für die kommende Woche (Stichtag liegt in der Vorwoche)
        for week in [ISOWeek.current, ISOWeek.current.next] {
            if let p = try? await api.plan(familyId: family.id, week: week) {
                await ReminderScheduler.scheduleVoting(familyId: family.id, familyName: family.name, week: week, deadline: p.deadline)
            }
        }
        await ReminderScheduler.scheduleShopping(familyId: family.id, familyName: family.name,
                                                 deadline: shopping?.list.deadline)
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
