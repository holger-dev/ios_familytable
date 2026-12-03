import SwiftUI

struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Bindable var store: PlanStore
    let family: FamilyDetail
    @State private var proposing: ProposalTarget?

    private var canEdit: Bool { family.isParent || !(store.plan?.locked ?? false) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WeekHeader(store: store)
                    if store.isOffline { OfflineBanner() }
                    if let plan = store.plan {
                        DeadlineInfo(plan: plan, isParent: family.isParent)
                    }
                }
                .listRowSeparator(.hidden)

                if let plan = store.plan {
                    ForEach(plan.days) { day in
                        Section {
                            ForEach(day.meals) { meal in
                                MealCard(store: store, family: family, day: day, meal: meal, canEdit: canEdit) {
                                    proposing = ProposalTarget(date: day.date, meal: meal.key, label: meal.label)
                                }
                            }
                        } header: {
                            HStack {
                                Text(DayFormat.title(for: day.date))
                                if DayFormat.isToday(day.date) {
                                    Text("Heute")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(.tint, in: Capsule())
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                    }
                } else if store.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Wochenplan")
            .toolbar { FamilySwitcher() }
            .refreshable { await store.load() }
            .sheet(item: $proposing) { target in
                ProposeSheet(store: store, target: target)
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
}

struct ProposalTarget: Identifiable {
    let date: String
    let meal: String
    let label: String
    var id: String { "\(date)|\(meal)" }
}

private struct WeekHeader: View {
    let store: PlanStore

    var body: some View {
        HStack {
            Button {
                Task { await store.show(store.week.previous) }
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Vorherige Woche")
            Spacer()
            Text(store.week.title).font(.headline)
            Spacer()
            Button {
                Task { await store.show(store.week.next) }
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel("Nächste Woche")
        }
        .buttonStyle(.borderless)
        .overlay(alignment: .bottom) {
            if store.week != .current {
                Button("Heute") { Task { await store.show(.current) } }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .offset(y: 18)
            }
        }
        .padding(.bottom, store.week != .current ? 14 : 0)
    }
}

private struct DeadlineInfo: View {
    let plan: WeekPlan
    let isParent: Bool

    var body: some View {
        if let deadline = plan.deadline {
            let passed = deadline < Date()
            Label {
                if passed {
                    Text(isParent
                         ? "Abstimmung beendet (\(DayFormat.deadline(deadline))). Als Elternteil kannst du weiter ändern."
                         : "Abstimmung beendet (\(DayFormat.deadline(deadline))). Jetzt entscheiden die Eltern.")
                } else {
                    Text("Vorschlagen und abstimmen bis \(DayFormat.deadline(deadline))")
                }
            } icon: {
                Image(systemName: passed ? "lock.fill" : "clock")
            }
            .font(.footnote)
            .foregroundStyle(passed ? Color.secondary : Color.primary)
        }
    }
}

private struct MealCard: View {
    @Environment(AppModel.self) private var model
    let store: PlanStore
    let family: FamilyDetail
    let day: PlanDay
    let meal: PlanMeal
    let canEdit: Bool
    let onPropose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(meal.label).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if canEdit && meal.decision == nil {
                    Button(action: onPropose) {
                        Label("Vorschlagen", systemImage: "plus.circle")
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                }
            }

            if let decision = meal.decision {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(decision.title).font(.body.weight(.semibold))
                        if let by = decision.decidedBy {
                            Text("festgelegt von \(by)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    RecipeLink(recipeId: decision.recipeId, recipeUrl: decision.recipeUrl)
                    if family.isParent {
                        Button("Ändern") {
                            Task { await store.undecide(date: day.date, meal: meal.key) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else if meal.proposals.isEmpty {
                Text("Noch keine Vorschläge").font(.callout).foregroundStyle(.tertiary)
            } else {
                ForEach(meal.rankedProposals) { proposal in
                    ProposalRow(store: store, family: family, day: day, meal: meal,
                                proposal: proposal, isLeader: proposal.id == meal.leaderId, canEdit: canEdit)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct ProposalRow: View {
    let store: PlanStore
    let family: FamilyDetail
    let day: PlanDay
    let meal: PlanMeal
    let proposal: Proposal
    let isLeader: Bool
    let canEdit: Bool
    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                Task { await store.toggleVote(proposal) }
            } label: {
                HStack(spacing: 4) {
                    Text("👍")
                    Text("\(proposal.votes)").monospacedDigit()
                }
                .font(.callout)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(proposal.myVote ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1),
                            in: Capsule())
                .overlay(Capsule().stroke(proposal.myVote ? Color.accentColor : .clear, lineWidth: 1))
            }
            .buttonStyle(.borderless)
            .disabled(!canEdit)
            .accessibilityLabel(proposal.myVote ? "Stimme zurücknehmen" : "Dafür stimmen")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if isLeader { Image(systemName: "crown.fill").foregroundStyle(.yellow).font(.caption) }
                    Text(proposal.title).fontWeight(isLeader ? .semibold : .regular)
                }
                if let voters = proposal.voters, !voters.isEmpty {
                    Text(voters.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                } else if let by = proposal.createdByName {
                    Text("von \(by)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            RecipeLink(recipeId: proposal.recipeId, recipeUrl: proposal.recipeUrl)

            if family.isParent || (proposal.canDelete && canEdit) {
                Menu {
                    if family.isParent {
                        Button {
                            Task { await store.decide(proposal, date: day.date, meal: meal.key) }
                        } label: {
                            Label("Festlegen", systemImage: "checkmark.seal")
                        }
                    }
                    if proposal.canDelete && canEdit {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("Löschen", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").imageScale(.large)
                }
                .buttonStyle(.borderless)
            }
        }
        .confirmationDialog("„\(proposal.title)“ löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { Task { await store.delete(proposal) } }
        }
    }
}

/// 📖 öffnet das Rezept in der Cookbook-App der Nextcloud.
struct RecipeLink: View {
    @Environment(AppModel.self) private var model
    let recipeId: String?
    let recipeUrl: URL?

    var url: URL? {
        if let recipeUrl { return recipeUrl }
        guard let recipeId, let server = model.credentials?.server else { return nil }
        return URL(string: server.appendingPathComponent("index.php/apps/cookbook/").absoluteString + "#/recipe/\(recipeId)")
    }

    var body: some View {
        if let url {
            Link(destination: url) { Text("📖") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Rezept öffnen")
        }
    }
}
