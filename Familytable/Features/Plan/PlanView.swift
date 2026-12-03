import SwiftUI

/// Wochenübersicht: pro Tag eine Karte, pro Mahlzeit eine Zeile mit dem Stand
/// (festgelegt, Spitzenreiter oder offen). Antippen öffnet Vorschläge und Abstimmung.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Bindable var store: PlanStore
    let family: FamilyDetail
    @State private var selected: ProposalTarget?

    private var canEdit: Bool { family.isParent || !(store.plan?.locked ?? false) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        WeekHeader(store: store)
                        if store.isOffline { OfflineBanner() }
                        if let plan = store.plan {
                            DeadlineInfo(plan: plan, isParent: family.isParent)
                            WeekProgress(plan: plan)
                            ForEach(plan.days) { day in
                                DayCard(day: day, canEdit: canEdit) { meal in
                                    selected = ProposalTarget(date: day.date, meal: meal.key, label: meal.label)
                                }
                                .id(day.date)
                            }
                        } else if store.isLoading {
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .background(Color(.systemGroupedBackground))
                .onChange(of: store.plan?.week) { _, _ in scrollToToday(proxy) }
                .onAppear { scrollToToday(proxy) }
            }
            .navigationTitle("Wochenplan")
            .familySwitcher()
            .refreshable { await store.load() }
            .sheet(item: $selected) { target in
                MealSheet(store: store, family: family, target: target, canEdit: canEdit)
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

    private func scrollToToday(_ proxy: ScrollViewProxy) {
        guard let today = store.plan?.days.first(where: { DayFormat.isToday($0.date) }) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation { proxy.scrollTo(today.date, anchor: .top) }
        }
    }
}

/// „5 von 14 Mahlzeiten festgelegt“
private struct WeekProgress: View {
    let plan: WeekPlan

    var body: some View {
        let meals = plan.days.flatMap(\.meals)
        let decided = meals.filter { $0.decision != nil }.count
        let open = meals.filter { $0.decision == nil && !$0.proposals.isEmpty }.count
        if !meals.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(decided), total: Double(meals.count))
                    .tint(.green)
                Text("\(decided) von \(meals.count) Mahlzeiten festgelegt" + (open > 0 ? " · \(open) in Abstimmung" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DayCard: View {
    let day: PlanDay
    let canEdit: Bool
    let onSelect: (PlanMeal) -> Void

    private var isToday: Bool { DayFormat.isToday(day.date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(DayFormat.weekday(for: day.date)).font(.headline)
                Text(DayFormat.shortDate(for: day.date)).font(.subheadline).foregroundStyle(.secondary)
                if isToday {
                    Text("Heute")
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)

            ForEach(Array(day.meals.enumerated()), id: \.element.id) { index, meal in
                if index > 0 { Divider().padding(.leading, 14) }
                Button { onSelect(meal) } label: {
                    MealSummaryRow(meal: meal, canEdit: canEdit)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.accentColor, lineWidth: 2)
            }
        }
    }
}

/// Eine Zeile: Mahlzeit links, Stand rechts.
private struct MealSummaryRow: View {
    let meal: PlanMeal
    let canEdit: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(meal.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 80, alignment: .leading)

            if let decision = meal.decision {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(decision.title).font(.body.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 4)
                if decision.recipeId != nil || decision.recipeUrl != nil {
                    Image(systemName: "book").foregroundStyle(.secondary).font(.caption)
                }
            } else if let leader = meal.rankedProposals.first {
                VStack(alignment: .leading, spacing: 2) {
                    Text(leader.title).lineLimit(2)
                    HStack(spacing: 6) {
                        Label("\(leader.votes)", systemImage: leader.myVote ? "hand.thumbsup.fill" : "hand.thumbsup")
                        if meal.proposals.count > 1 {
                            Text("+\(meal.proposals.count - 1)")
                                .accessibilityLabel("\(meal.proposals.count - 1) weitere Vorschläge")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text("Abstimmen")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                    .fixedSize()
            } else {
                Text(canEdit ? "Noch offen" : "Nichts geplant").foregroundStyle(.tertiary)
                Spacer(minLength: 4)
                if canEdit {
                    Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor).font(.title3)
                }
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Vorschläge, Abstimmung und Festlegen für eine Mahlzeit.
private struct MealSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: PlanStore
    let family: FamilyDetail
    let target: ProposalTarget
    let canEdit: Bool
    @State private var proposing: ProposalTarget?

    private var day: PlanDay? { store.plan?.days.first { $0.date == target.date } }
    private var meal: PlanMeal? { day?.meals.first { $0.key == target.meal } }

    var body: some View {
        NavigationStack {
            List {
                if let day, let meal {
                    MealCard(store: store, family: family, day: day, meal: meal, canEdit: canEdit) {
                        proposing = target
                    }
                } else {
                    ProgressView()
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.top, 4, for: .scrollContent)
            .listSectionSpacing(.compact)
            .navigationTitle("\(DayFormat.weekday(for: target.date)) · \(target.label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
            .sheet(item: $proposing) { t in
                ProposeSheet(store: store, target: t)
            }
        }
        .presentationDetents([.medium, .large])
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
                        .glassButton()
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
                    Image(systemName: proposal.myVote ? "hand.thumbsup.fill" : "hand.thumbsup")
                    Text("\(proposal.votes)").monospacedDigit()
                }
                .font(.callout)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .glassSurface(Capsule(), tint: proposal.myVote ? Color.accentColor.opacity(0.45) : nil, interactive: true)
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
