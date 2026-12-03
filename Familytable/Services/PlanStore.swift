import Foundation
import Observation

/// Wochenplan einer Familie: Vorschläge, Abstimmung, Festlegung.
/// Der Plan wird für die Offline-Ansicht zwischengespeichert, Änderungen brauchen Netz.
@MainActor
@Observable
final class PlanStore {
    let familyId: Int
    private let api: FamilytableAPI

    var week: ISOWeek = .current
    private(set) var plan: WeekPlan?
    private(set) var isLoading = false
    private(set) var isOffline = false
    var errorMessage: String?

    init(familyId: Int, api: FamilytableAPI) {
        self.familyId = familyId
        self.api = api
        self.plan = OfflineCache.load(WeekPlan.self, name: "plan-\(familyId)-\(ISOWeek.current)")
    }

    private func cacheName(_ week: ISOWeek) -> String { "plan-\(familyId)-\(week)" }

    func show(_ newWeek: ISOWeek) async {
        week = newWeek
        plan = OfflineCache.load(WeekPlan.self, name: cacheName(newWeek))
        await load()
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        let requested = week
        do {
            let fresh = try await api.plan(familyId: familyId, week: requested)
            guard requested == week else { return }
            plan = fresh
            isOffline = false
            OfflineCache.save(fresh, name: cacheName(requested))
        } catch let error as APIError where error.isTransient {
            isOffline = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Aktionen (danach wird der Plan neu geladen)

    private func run(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }

    func propose(title: String, recipe: Recipe?, date: String, meal: String) async {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        await run {
            _ = try await api.addProposal(familyId: familyId,
                                          NewProposal(date: date, meal: meal, title: text, recipeId: recipe?.id))
        }
    }

    func toggleVote(_ proposal: Proposal) async {
        // Sofort anzeigen, dann senden
        mutate(proposal.id) {
            $0.myVote.toggle()
            $0.votes += $0.myVote ? 1 : -1
        }
        await run {
            if proposal.myVote {
                try await api.unvote(familyId: familyId, proposalId: proposal.id)
            } else {
                try await api.vote(familyId: familyId, proposalId: proposal.id)
            }
        }
    }

    /// Stimme eines Mitglieds umschalten (Eltern am Anzeige-iPad).
    func toggleVote(_ proposal: Proposal, for member: FamilyMember) async {
        let voted = proposal.voterIds?.contains(member.userId) ?? false
        mutate(proposal.id) {
            $0.votes += voted ? -1 : 1
            if voted {
                $0.voterIds?.removeAll { $0 == member.userId }
                $0.voters?.removeAll { $0 == member.displayName }
            } else {
                $0.voterIds = ($0.voterIds ?? []) + [member.userId]
                $0.voters = ($0.voters ?? []) + [member.displayName]
            }
        }
        await run {
            if voted {
                try await api.unvote(familyId: familyId, proposalId: proposal.id, as: member.userId)
            } else {
                try await api.vote(familyId: familyId, proposalId: proposal.id, as: member.userId)
            }
        }
    }

    func delete(_ proposal: Proposal) async {
        await run { try await api.deleteProposal(familyId: familyId, proposalId: proposal.id) }
    }

    func decide(_ proposal: Proposal, date: String, meal: String) async {
        await run { try await api.decide(familyId: familyId, date: date, meal: meal, proposalId: proposal.id) }
    }

    func undecide(date: String, meal: String) async {
        await run { try await api.undecide(familyId: familyId, date: date, meal: meal) }
    }

    /// Legt alle offenen Mahlzeiten mit Spitzenreiter fest (Eltern). Gibt eine Meldung zurück.
    func decideLeaders() async -> String? {
        var message: String?
        await run {
            let n = try await api.decideLeaders(familyId: familyId, week: week)
            message = n == 0 ? "Es gab nichts festzulegen."
                : n == 1 ? "1 Mahlzeit festgelegt." : "\(n) Mahlzeiten festgelegt."
        }
        return message
    }

    var hasCookbook: Bool { api.hasCookbook }

    func searchRecipes(_ query: String) async -> [Recipe] {
        (try? await api.searchRecipes(familyId: familyId, query: query)) ?? []
    }

    private func mutate(_ proposalId: Int, _ change: (inout Proposal) -> Void) {
        guard var plan else { return }
        for d in plan.days.indices {
            for m in plan.days[d].meals.indices {
                if let p = plan.days[d].meals[m].proposals.firstIndex(where: { $0.id == proposalId }) {
                    change(&plan.days[d].meals[m].proposals[p])
                }
            }
        }
        self.plan = plan
    }
}
