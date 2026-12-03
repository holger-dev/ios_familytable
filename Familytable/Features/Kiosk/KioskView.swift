import SwiftUI

/// Vollbild-Anzeige für ein Tablet am Kühlschrank: links die Woche, rechts die Einkaufsliste.
/// Läuft mit der normalen Anmeldung der App; Verlassen auf Wunsch nur mit Face ID oder Code.
struct KioskView: View {
    @Environment(AppModel.self) private var model
    let family: FamilyDetail
    let plan: PlanStore
    let shopping: ShoppingStore

    @AppStorage(KioskKey.active) private var active = false
    @AppStorage(KioskKey.keepAwake) private var keepAwake = true
    @AppStorage(KioskKey.dimAtNight) private var dimAtNight = true
    @AppStorage(KioskKey.nightStart) private var nightStart = 22
    @AppStorage(KioskKey.nightEnd) private var nightEnd = 6
    @AppStorage(KioskKey.lockExit) private var lockExit = true

    @State private var awakeUntil: Date?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 16) {
                KioskHeader(family: family, offline: shopping.isOffline || plan.isOffline, onExit: exit)
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        KioskWeek(store: plan, family: family, compact: true).frame(maxWidth: .infinity)
                        KioskShopping(store: shopping, family: family).frame(maxWidth: .infinity)
                    }
                } else {
                    KioskWeek(store: plan, family: family, compact: false).frame(maxHeight: .infinity)
                    KioskShopping(store: shopping, family: family).frame(maxHeight: .infinity)
                }
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .overlay { nightOverlay }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = keepAwake
            if plan.week != .current { Task { await plan.show(.current) } }
        }
        .onChange(of: keepAwake) { _, v in UIApplication.shared.isIdleTimerDisabled = v }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private var nightOverlay: some View {
        if dimAtNight {
            TimelineView(.everyMinute) { context in
                if isNight(context.date) && (awakeUntil ?? .distantPast) < context.date {
                    Color.black.opacity(0.75)
                        .ignoresSafeArea()
                        .overlay {
                            Text(context.date.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 72, weight: .thin, design: .rounded))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        .contentShape(Rectangle())
                        // Antippen weckt die Anzeige für zwei Minuten
                        .onTapGesture { awakeUntil = Date().addingTimeInterval(120) }
                        .accessibilityLabel("Nachtmodus, zum Aufwecken tippen")
                }
            }
        }
    }

    private func isNight(_ date: Date) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        return nightStart > nightEnd ? (hour >= nightStart || hour < nightEnd) : (hour >= nightStart && hour < nightEnd)
    }

    private func exit() {
        Task {
            // In der Demo und ohne Sperre sofort verlassen, sonst erst nach Face ID/Code
            if !lockExit || model.isDemo {
                active = false
            } else if await KioskLock.authenticate() {
                active = false
            }
        }
    }
}

private struct KioskHeader: View {
    let family: FamilyDetail
    let offline: Bool
    let onExit: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(family.name).font(.title.bold())
                if let next = family.nextShopping {
                    Label("Einkauf \(DayFormat.deadline(next))", systemImage: "cart")
                        .font(.headline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if offline {
                Label("Offline", systemImage: "wifi.slash").foregroundStyle(.orange).font(.headline)
            }
            TimelineView(.everyMinute) { context in
                VStack(alignment: .trailing, spacing: 0) {
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE"))))
                        .font(.headline).foregroundStyle(.secondary)
                }
            }
            Button(action: onExit) {
                Image(systemName: "lock.fill").font(.title3).padding(10)
            }
            .glassButton()
            .accessibilityLabel("Anzeigemodus verlassen")
            .padding(.leading, 8)
        }
    }
}

/// Die Woche: pro Tag die Mahlzeiten mit festgelegtem Gericht oder Spitzenreiter.
private struct KioskWeek: View {
    let store: PlanStore
    let family: FamilyDetail
    /// Querformat: halbe Breite, „Abstimmen“ nur als Hand
    let compact: Bool
    @State private var selected: ProposalTarget?

    private var canEdit: Bool { family.isParent || !(store.plan?.locked ?? false) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Diese Woche").font(.title2.bold())
                Spacer()
                if let p = store.plan {
                    Text(phaseText(p)).font(.headline).foregroundStyle(Color.accentColor)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(store.plan?.days ?? []) { day in
                            KioskDay(day: day, compact: compact) { meal in
                                selected = ProposalTarget(date: day.date, meal: meal.key, label: meal.label)
                            }
                            .id(day.date)
                        }
                    }
                }
                .onAppear {
                    // Erst nach dem Layout springen, sonst landet die Liste halb zwischen zwei Tagen
                    guard let today = store.plan?.days.first(where: { DayFormat.isToday($0.date) }) else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        proxy.scrollTo(today.date, anchor: .top)
                    }
                }
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .sheet(item: $selected) { target in
            // Eltern-Konto am iPad: alle stimmen über ihren Namen ab
            if family.isParent && family.members.count > 1 {
                KioskMealSheet(store: store, family: family, target: target)
            } else {
                MealSheet(store: store, family: family, target: target, canEdit: canEdit)
            }
        }
    }

    private func phaseText(_ p: WeekPlan) -> String {
        switch p.effectivePhase {
        case .voting: return p.deadline.map { "Abstimmen bis \(DayFormat.deadline($0))" } ?? "Abstimmen"
        case .deciding: return "Eltern legen fest"
        case .shopping: return "Steht fest"
        case .past: return ""
        }
    }
}

private struct KioskDay: View {
    let day: PlanDay
    let compact: Bool
    let onSelect: (PlanMeal) -> Void

    private var isToday: Bool { DayFormat.isToday(day.date) }
    private var isPast: Bool { day.date < DayFormat.isoDay.string(from: Date()) }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text(DayFormat.weekdayShort(for: day.date)).font(.title3.bold())
                Text(DayFormat.shortDate(for: day.date)).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 56)
            .padding(.vertical, 6)
            .background(isToday ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 8) {
                ForEach(day.meals) { meal in
                    Button { onSelect(meal) } label: { row(meal) }
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(isToday ? Color.accentColor.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 16))
        .opacity(isPast ? 0.45 : 1)
    }

    private func voteBadge(_ label: Text) -> some View {
        label
            .font(.subheadline.bold())
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
            .foregroundStyle(Color.accentColor)
            .fixedSize()
    }

    @ViewBuilder private func row(_ meal: PlanMeal) -> some View {
        HStack(spacing: 10) {
            Text(meal.label).font(.subheadline).foregroundStyle(.secondary).frame(width: 110, alignment: .leading).lineLimit(1)
            if let d = meal.decision {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(d.title).font(.title3.weight(.semibold)).lineLimit(2)
            } else if let leader = meal.rankedProposals.first {
                Text(leader.title).font(.title3).lineLimit(2).layoutPriority(1)
                Label("\(leader.votes)", systemImage: "hand.thumbsup.fill").font(.subheadline).foregroundStyle(.secondary)
                if meal.proposals.count > 1 {
                    Text("+\(meal.proposals.count - 1)").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                // Im Querformat ist die Spalte schmal: dann nur die Hand, damit der Gerichtname ganz bleibt
                voteBadge(compact ? Text(Image(systemName: "hand.raised.fill")) : Text("Abstimmen"))
                    .accessibilityLabel("Abstimmen")
            } else {
                Text("noch offen").font(.title3).foregroundStyle(.tertiary)
            }
        }
        // Nur ein Spacer pro Zeile: „Abstimmen“ steht so bündig rechts statt mitten in der Zeile
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Einkaufsliste als große Kacheln.
private struct KioskShopping: View {
    let store: ShoppingStore
    let family: FamilyDetail
    @AppStorage(KioskKey.allowTicking) private var allowTicking = true
    @AppStorage(KioskKey.allowAdding) private var allowAdding = true
    @State private var text = ""

    private let columns = [GridItem(.adaptive(minimum: 120, maximum: 170), spacing: 12)]
    private var canAdd: Bool { family.isParent || !store.list.locked }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Einkaufsliste").font(.title2.bold())
                Text("\(store.openItems.count)").font(.title3).foregroundStyle(.secondary)
                Spacer()
                if !store.suggestions.isEmpty {
                    Label("\(store.suggestions.count) Zutaten zu prüfen", systemImage: "fork.knife")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if allowAdding && canAdd {
                HStack {
                    Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                    TextField("Was ist alle? z. B. Milch", text: $text)
                        .font(.title3)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .onSubmit {
                            store.addParsing(text)
                            text = ""
                        }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .glassSurface(Capsule(), interactive: true)
            }
            ScrollView {
                if store.openItems.isEmpty {
                    Text("Nichts zu kaufen 🎉").font(.title2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(sorted) { item in
                        let detail = item.tileDetail
                        Button {
                            if allowTicking { store.toggle(item) }
                        } label: {
                            ItemTile(name: item.name, emoji: item.icon ?? item.catalogItem?.emoji, category: item.category,
                                     detail: detail?.text, detailHighlighted: detail?.highlighted ?? false,
                                     style: .open, isPending: item.id < 0, isFromPlan: item.fromPlan == true)
                        }
                        .buttonStyle(.plain)
                        .disabled(!allowTicking)
                    }
                }
            }
            .animation(.snappy, value: store.openItems.map(\.id))
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .sensoryFeedback(.success, trigger: store.doneItems.count)
    }

    private var sorted: [ShoppingItem] {
        store.openItems.sorted {
            if $0.category.order != $1.category.order { return $0.category.order < $1.category.order }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

/// Abstimmen am Kühlschrank: Jede Person tippt auf ihren Namen beim Gericht, das sie möchte.
/// Das angemeldete Elternkonto gibt die Stimme im Namen des Mitglieds ab.
struct KioskMealSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: PlanStore
    let family: FamilyDetail
    let target: ProposalTarget
    @State private var proposing: ProposalTarget?

    private var meal: PlanMeal? {
        store.plan?.days.first { $0.date == target.date }?.meals.first { $0.key == target.meal }
    }
    private let columns = [GridItem(.adaptive(minimum: 120), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let meal {
                        if let d = meal.decision {
                            Label("Festgelegt: \(d.title)", systemImage: "checkmark.seal.fill")
                                .font(.title2.bold()).foregroundStyle(.green)
                        }
                        if meal.proposals.isEmpty {
                            Text("Noch keine Vorschläge.").font(.title3).foregroundStyle(.secondary)
                        } else if meal.decision == nil {
                            Text("Tippe auf deinen Namen beim Gericht, das du möchtest.")
                                .font(.title3).foregroundStyle(.secondary)
                        }
                        ForEach(meal.rankedProposals) { p in proposalCard(p, meal: meal) }
                    }
                }
                .padding(24)
            }
            .navigationTitle("\(DayFormat.weekday(for: target.date)) · \(target.label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
                if meal?.decision == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Vorschlagen", systemImage: "plus") { proposing = target }
                    }
                }
            }
            .sheet(item: $proposing) { t in ProposeSheet(store: store, target: t) }
        }
    }

    private func proposalCard(_ p: Proposal, meal: PlanMeal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if p.id == meal.leaderId { Image(systemName: "crown.fill").foregroundStyle(.yellow) }
                Text(p.title).font(.title2.weight(.semibold))
                Spacer()
                Label("\(p.votes)", systemImage: "hand.thumbsup.fill").font(.title3).foregroundStyle(.secondary)
                if family.isParent && meal.decision == nil {
                    Button("Festlegen") {
                        Task { await store.decide(p, date: target.date, meal: target.meal) }
                    }
                    .glassButton()
                }
            }
            if meal.decision == nil {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(family.members) { member in
                        let voted = p.voterIds?.contains(member.userId) ?? false
                        Button {
                            Task { await store.toggleVote(p, for: member) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: voted ? "hand.thumbsup.fill" : "hand.thumbsup")
                                Text(member.nickname?.isEmpty == false ? member.nickname! : member.displayName)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(voted ? Color.white : Color.primary)
                            .background(voted ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(member.displayName): \(voted ? "Stimme zurücknehmen" : "dafür stimmen")")
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
