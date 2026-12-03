import SwiftUI

/// Oben im Wochenplan: Wo steht die Woche (1 Abstimmen → 2 Festlegen → 3 Einkaufen),
/// was ist jetzt zu tun, und die passenden Knöpfe.
struct PhaseCard: View {
    let plan: WeekPlan
    let family: FamilyDetail
    let store: PlanStore
    let shopping: ShoppingStore?
    let onMessage: (String) -> Void
    @State private var working = false

    private var phase: PlanPhase { plan.effectivePhase }
    private var stats: PlanStats { plan.effectiveStats }
    private var canSync: Bool { shopping?.canSyncWithPlan ?? false }
    private var syncPending: Bool { plan.shoppingSync?.pending ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if phase != .past { PhaseSteps(phase: phase) }
            Text(explanation)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            if stats.slots > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(stats.decided), total: Double(stats.slots)).tint(.green)
                    Text(progressText).font(.caption).foregroundStyle(.secondary)
                }
            }

            if phase != .past { actions }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var progressText: String {
        var text = "\(stats.decided) von \(stats.slots) Mahlzeiten festgelegt"
        if stats.undecidedWithLeader > 0 { text += " · \(stats.undecidedWithLeader) mit Spitzenreiter" }
        return text
    }

    private var explanation: String {
        switch phase {
        case .voting:
            if let deadline = plan.deadline {
                return "Bis \(DayFormat.deadline(deadline)) schlagen alle Gerichte vor und stimmen ab. Danach legen die Eltern fest, meistens einfach den Spitzenreiter."
            }
            return "Schlag Gerichte für die Tage vor. Festlegen kannst du jederzeit, einzeln oder alle Spitzenreiter auf einmal."
        case .deciding:
            if family.isParent {
                return "Jetzt wird festgelegt. Übernimm alle Spitzenreiter mit einem Tipp oder leg einzelne Tage anders fest."
            }
            return "Die Abstimmung ist vorbei. Jetzt legen die Eltern fest, was gekocht wird."
        case .shopping:
            if canSync {
                return "Die Gerichte stehen. „Einkaufsliste aktualisieren“ holt die Zutaten als Vorschläge auf die Liste. Was ihr selbst eingetragen habt, bleibt."
            }
            return "Die Gerichte stehen. Trag in der Einkaufsliste ein, was ihr dafür braucht."
        case .past:
            return "Diese Woche ist vorbei."
        }
    }

    @ViewBuilder private var actions: some View {
        let showLeaders = family.isParent && stats.undecidedWithLeader > 0
        let showSync = canSync && stats.decided > 0
        if showLeaders || showSync {
            GlassGroup {
                VStack(spacing: 8) {
                    if showLeaders {
                        Button { decideLeaders() } label: {
                            Label(stats.undecidedWithLeader == 1 ? "Spitzenreiter übernehmen"
                                                                 : "\(stats.undecidedWithLeader) Spitzenreiter übernehmen",
                                  systemImage: "crown")
                                .frame(maxWidth: .infinity)
                        }
                        .glassProminentButton()
                    }
                    if showSync {
                        let label = Label("Einkaufsliste aktualisieren", systemImage: "cart.badge.plus")
                            .frame(maxWidth: .infinity)
                        if syncPending && !showLeaders {
                            Button { syncShopping() } label: { label }.glassProminentButton()
                        } else {
                            Button { syncShopping() } label: { label }.glassButton()
                        }
                        if syncPending, let s = plan.shoppingSync {
                            Text(syncHint(s)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(working)
            }
        }
        if let next = family.nextShopping {
            Label("Einkauf: \(DayFormat.deadline(next))", systemImage: "cart")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func syncHint(_ s: PlanSyncState) -> String {
        var parts: [String] = []
        if s.newDishes > 0 { parts.append(s.newDishes == 1 ? "1 Gericht noch nicht auf der Liste" : "\(s.newDishes) Gerichte noch nicht auf der Liste") }
        if s.removedDishes > 0 { parts.append(s.removedDishes == 1 ? "1 abgewähltes Gericht noch auf der Liste" : "\(s.removedDishes) abgewählte Gerichte noch auf der Liste") }
        return parts.joined(separator: " · ")
    }

    private func decideLeaders() {
        working = true
        Task {
            if let message = await store.decideLeaders() { onMessage(message) }
            working = false
        }
    }

    private func syncShopping() {
        guard let shopping else { return }
        working = true
        Task {
            if let message = await shopping.syncWithPlan(week: store.week) { onMessage(message) }
            await store.load()
            working = false
        }
    }
}

/// 1 Abstimmen · 2 Festlegen · 3 Einkaufen
private struct PhaseSteps: View {
    let phase: PlanPhase

    private let steps: [(PlanPhase, String, String)] = [
        (.voting, "Abstimmen", "hand.thumbsup"),
        (.deciding, "Festlegen", "checkmark.seal"),
        (.shopping, "Einkaufen", "cart"),
    ]

    private var currentIndex: Int { steps.firstIndex { $0.0 == phase } ?? 0 }

    var body: some View {
        // Volle Wörter statt „Abstimm…“: erst mit Symbolen, sonst ohne, sonst verkleinert
        ViewThatFits(in: .horizontal) {
            row(showIcons: true)
            row(showIcons: false)
            row(showIcons: false).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(showIcons: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Rectangle()
                        .fill(index <= currentIndex ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(minWidth: 6, maxWidth: 24, maxHeight: 2)
                }
                let isCurrent = index == currentIndex
                let isDone = index < currentIndex
                HStack(spacing: 4) {
                    if showIcons || isDone { Image(systemName: isDone ? "checkmark" : step.2) }
                    Text(step.1).lineLimit(1)
                }
                .font(.caption.weight(isCurrent ? .bold : .medium))
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .foregroundStyle(isCurrent ? Color.white : (isDone ? Color.accentColor : Color.secondary))
                .background(isCurrent ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
                .accessibilityLabel("Schritt \(index + 1): \(step.1)\(isCurrent ? ", jetzt" : isDone ? ", erledigt" : "")")
            }
        }
    }
}
