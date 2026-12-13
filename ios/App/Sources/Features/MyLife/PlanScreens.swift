import SwiftUI

/// Collaborative plan: items with votes, invite links (owner), visibility prefs and leave (member),
/// and calendar export (.ics) or EventKit write-only access requested only when the member taps it.
struct PlanDetailScreen: View {
    let planId: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState<PlanDetailResponse> = .idle
    @State private var newInvite: InviteCreated?           // shown once, never persisted
    @State private var actionError: APIError?
    @State private var info: String?
    @State private var showAddNote = false
    @State private var confirmLeave = false
    @State private var confirmCalendar = false
    @State private var icsFile: URL?
    @State private var working = false
    @State private var calendarOutcome: CalendarWriter.Outcome?
    @State private var offline = false                     // last refresh failed for lack of network
    @State private var connectivity = Connectivity()
    @State private var loadedEpoch: Int?
    @State private var request = UUID()
    @State private var swapping: PlanItem?

    var body: some View {
        MemberOnly {
            List {
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let d):
                    if offline && !DayItinerary.offlineUsable(stops: DayItinerary.stops(d.items, planTimeZone: d.plan.timezone, now: .now), checkedAt: OPJSON.date(d.checkedAt), now: .now) {
                        Section { Label(L("day.offlineExpired"), systemImage: "wifi.slash").font(OP.F.sub) }
                    } else {
                        content(d)
                    }
                }
            }
            .opReadableListWidth()
            .task(id: app.sessionEpoch) {
                // A different session (sign-out, account switch, deletion) never sees the previous copy.
                if loadedEpoch != app.sessionEpoch { state = .idle; offline = false; loadedEpoch = app.sessionEpoch }
                await load()
            }
            .refreshable { await load() }
            .onChange(of: connectivity.online) { _, now in if now && offline { Task { await load() } } }
            .toolbar {
                if let d = state.value, d.role != "invited" {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showAddNote = true } label: { Image(systemName: "plus") }.accessibilityLabel(L("plan.addNote")).disabled(offline)
                    }
                }
            }
            .sheet(item: $swapping) { item in
                if let d = state.value, d.role == "owner", !offline, loadedEpoch == app.sessionEpoch {
                    PlanSwapScreen(plan: d.plan, item: item, epoch: app.sessionEpoch, refresh: load)
                }
            }
            .sheet(isPresented: $showAddNote) { AddNoteSheet(planId: planId) { await load() } }
            .alert(info ?? "", isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) { Button(L("common.ok"), role: .cancel) {} }
            .confirmationDialog(L("plan.leave.confirm"), isPresented: $confirmLeave, titleVisibility: .visible) {
                Button(L("plan.leave"), role: .destructive) { Task { await leave() } }
            }
            .confirmationDialog(L("plan.calendar.confirm"), isPresented: $confirmCalendar, titleVisibility: .visible) {
                Button(L("plan.calendar.add")) { Task { await addToCalendar() } }
            } message: { Text(L("plan.calendar.explain")) }
            .calendarOutcomeAlert($calendarOutcome)
        }
        .navigationTitle(state.value?.plan.title ?? L("mylife.plans"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func content(_ d: PlanDetailResponse) -> some View {
        Section {
            VStack(alignment: .leading, spacing: OP.S.xs) {
                HStack(spacing: OP.S.xs) {
                    Badge(text: Lk("plan.role", d.role), tone: .accent)
                    if d.plan.byAssistant == true { Badge(text: L("plans.byConcierge"), systemImage: "sparkles") }
                    Badge(text: L("plan.private"), systemImage: "lock")
                }
                Text(d.plan.title).font(OP.F.h2)
                if let s = OPJSON.date(d.plan.startsOn) {
                    let e = OPJSON.date(d.plan.endsOn)
                    Text(e.map { "\(L10n.day(s)) – \(L10n.day($0))" } ?? L10n.day(s)).font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
                if let n = d.plan.notes?.nilIfEmpty { Text(n).font(OP.F.sub) }
            }
        }
        if d.role == "invited" {
            Section { Text(L("plan.invited.message")).font(OP.F.sub) }
        } else {
            NextStopSection(detail: d, offline: offline)
            PlanRecoverySection(planId: planId, isOwner: d.role == "owner", revision: d.plan.revision ?? 1, offline: offline)
            if let enabled = d.alerts {
                Section {
                    Button(L(enabled ? "swap.disable" : "swap.enable")) {
                        Task { await run { try await app.api.planAlerts(planId, enabled: !enabled); await load() } }
                    }.disabled(working || offline)
                    NavigationLink(L("quiet.title")) { QuietHoursScreen(epoch: app.sessionEpoch) }
                }
            }
            FormSection(L("plan.items")) {
                if d.items.isEmpty { Text(L("plan.items.empty")).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                ForEach(d.items) { item in
                    itemRow(item, d)
                    if d.role == "owner", item.kind == "event", item.refId != nil, d.plan.revision != nil {
                        HStack {
                            if item.continuity?.state == "changed" {
                                Button(L("swap.keep")) {
                                    Task {
                                        await run {
                                            try await app.api.sendIgnoringBody(.post, "/api/v1/plans/\(planId)/items/\(item.id)/acknowledge")
                                            await load()
                                        }
                                    }
                                }
                            }
                            Button(L("swap.title")) { swapping = item }
                                .accessibilityHint(item.displayTitle)
                        }.buttonStyle(.borderless).disabled(working || offline)
                    }
                }
            }
            FormSection(L("plan.members")) {
                ForEach(d.members) { m in
                    HStack {
                        Image(systemName: m.isOwner == true ? "crown" : "person.crop.circle").foregroundStyle(OP.C.sub).accessibilityHidden(true)
                        Text(m.displayName ?? Lf("plan.member.hidden", m.participant)).font(OP.F.body)
                        if m.isSelf == true { Text(L("plan.member.you")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                        Spacer()
                        Text(m.status.map { Lk("plan.status", $0) } ?? L("plan.status.hidden")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                    }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityElement(children: .combine)
                }
            }
            calendarSection
            if d.role == "owner" { invitesSection(d) }
            if d.role == "member", let me = d.me { prefsSection(me) }
            if let actionError { Section { InlineError(error: actionError) } }
        }
    }

    private func itemRow(_ i: PlanItem, _ d: PlanDetailResponse) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            HStack(spacing: OP.S.xs) {
                Badge(text: Lk("plan.itemKind", i.kind), systemImage: i.kind == "event" ? "calendar" : i.kind == "place" ? "mappin" : "note.text")
                if i.eventStatus == "cancelled" { Badge(text: L("event.cancelled"), tone: .warning) }
                if i.isFree == true { Badge(text: L("event.free"), tone: .success) }
            }
            if let status = i.continuity?.state, ["changed", "stale", "past", "unavailable"].contains(status) {
                Badge(text: Lk("swap", status), tone: .warning)
            }
            ForEach(i.continuity?.changes ?? [], id: \.field) { change in
                let before = PlanRecoverySection.value(change.field, change.before)
                let after = PlanRecoverySection.value(change.field, change.after)
                Text("\(Lk("recovery.field", change.field)) · \(before) → \(after)").font(OP.F.sub)
            }
            ForEach(d.items.filter { i.continuity?.conflictsWith?.contains($0.id) == true }) { other in
                Label(L("swap.overlap") + " · " + other.displayTitle, systemImage: "clock.badge.exclamationmark")
                    .font(OP.F.sub)
            }
            if let slug = i.slug, i.kind != "note" {
                NavigationLink(value: i.kind == "event" ? Route.event(slug) : Route.place(slug)) { Text(i.displayTitle).font(OP.F.headline) }
            } else {
                Text(i.displayTitle).font(OP.F.headline)
            }
            if let s = i.start { Text(L10n.dateTime(s)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            if let loc = i.location { Text(loc).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            if i.kind != "note", let n = i.note?.nilIfEmpty { Text(n).font(OP.F.sub) }
            HStack(spacing: OP.S.m) {
                voteButton(i, value: 1, icon: "hand.thumbsup", count: i.up ?? 0)
                voteButton(i, value: -1, icon: "hand.thumbsdown", count: i.down ?? 0)
                Text(Lf("plan.score", i.score ?? 0)).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            .buttonStyle(.borderless)
            .disabled(offline)
        }
        .padding(.vertical, OP.S.xxs)
        .swipeActions {
            if d.role == "owner" || i.addedByMe == true {
                Button(role: .destructive) { Task { await removeItem(i) } } label: { Label(L("common.delete"), systemImage: "trash") }
            }
        }
    }

    private func voteButton(_ i: PlanItem, value: Int, icon: String, count: Int) -> some View {
        let mine = i.myVote == value
        return Button { Task { await vote(i, value: mine ? 0 : value) } } label: {
            Label("\(count)", systemImage: mine ? icon + ".fill" : icon).font(OP.F.subBold)
                .frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
        }
        .foregroundStyle(mine ? OP.C.accent : OP.C.ink)
        .accessibilityLabel(L(value > 0 ? "plan.vote.up" : "plan.vote.down"))
        .accessibilityValue(Lf("plan.vote.count", count))
        .accessibilityAddTraits(mine ? [.isSelected] : [])
    }

    private var calendarSection: some View {
        Section {
            Button { confirmCalendar = true } label: { Label(L("plan.calendar.add"), systemImage: "calendar.badge.plus") }
                .disabled(working)
            if let icsFile {
                ShareLink(item: icsFile) { Label(L("plan.calendar.shareIcs"), systemImage: "square.and.arrow.up") }
            } else {
                Button { Task { await exportICS() } } label: { Label(L("plan.calendar.ics"), systemImage: "doc.badge.arrow.up") }.disabled(working)
            }
        } header: { FormHeader(L("plan.calendar")) } footer: { FormFooter(L("plan.calendar.footer")) }
    }

    @ViewBuilder private func invitesSection(_ d: PlanDetailResponse) -> some View {
        Section {
            if let inv = newInvite, let url = URL(string: inv.url) {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    ShareLink(item: url, subject: Text(d.plan.title), message: Text(L("plan.invite.message"))) {
                        Label(L("plan.invite.share"), systemImage: "square.and.arrow.up")
                    }
                    Text(L("plan.invite.once")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
            }
            Button { Task { await createInvite() } } label: { Label(L("plan.invite.create"), systemImage: "link.badge.plus") }
                .disabled(working)
            ForEach(d.invites ?? []) { inv in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Lk("plan.inviteState", inv.state ?? "ok")).font(OP.F.subBold)
                        Text(inviteLine(inv)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                    }
                    Spacer()
                    if inv.state == "ok" {
                        Button(L("plan.invite.revoke"), role: .destructive) { Task { await revoke(inv) } }.buttonStyle(.borderless)
                    }
                }
                .frame(minHeight: OP.S.touch)
            }
        } header: { FormHeader(L("plan.invites")) } footer: { FormFooter(L("plan.invites.footer")) }
    }

    private func inviteLine(_ i: PlanInvite) -> String {
        let exp = OPJSON.date(i.expiresAt).map { L10n.dateTime($0) } ?? "—"
        return Lf("plan.invite.line", i.uses ?? 0, i.maxUses ?? 0, exp)
    }

    private func prefsSection(_ me: PlanMemberPrefs) -> some View {
        Section {
            Toggle(L("plan.prefs.profile"), isOn: Binding(get: { me.showProfile ?? true }, set: { v in Task { await prefs(profile: v, attendance: nil) } }))
            Toggle(L("plan.prefs.attendance"), isOn: Binding(get: { me.showAttendance ?? true }, set: { v in Task { await prefs(profile: nil, attendance: v) } }))
            Button(L("plan.leave"), role: .destructive) { confirmLeave = true }
        } header: { FormHeader(L("plan.prefs")) } footer: { FormFooter(L("plan.prefs.footer")) }
    }

    // MARK: Actions

    private func run(_ f: () async throws -> Void) async {
        working = true; actionError = nil; defer { working = false }
        do { try await f() } catch { actionError = error.asAPIError }
    }
    private func vote(_ i: PlanItem, value: Int) async {
        await run { _ = try await app.api.votePlanItem(planId: planId, itemId: i.id, value: value); await load() }
    }
    private func removeItem(_ i: PlanItem) async { await run { try await app.api.deletePlanItem(planId: planId, itemId: i.id); await load() } }
    private func createInvite() async { await run { newInvite = try await app.api.createPlanInvite(planId: planId); await load() } }
    private func revoke(_ inv: PlanInvite) async { await run { try await app.api.revokePlanInvite(planId: planId, inviteId: inv.id); await load() } }
    private func prefs(profile: Bool?, attendance: Bool?) async {
        await run { _ = try await app.api.updatePlanPrefs(planId: planId, showProfile: profile, showAttendance: attendance); await load() }
    }
    private func leave() async { await run { try await app.api.leavePlan(planId); dismiss() } }

    private func exportICS() async {
        await run {
            let data = try await app.api.planCalendar(planId)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("openpride-plan.ics")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            app.privateTempFiles.append(url)
            icsFile = url
        }
    }

    /// Write-only calendar access, requested only after the member confirms. Untimed items are skipped.
    private func addToCalendar() async {
        guard let d = state.value else { return }
        let timed = d.items.compactMap { i in
            CalendarExport.fields(for: i, planTimeZone: d.plan.timezone, webURL: app.environment.web).flatMap { f in CalendarWriter.key(planId: planId, item: i).map { ($0, f) } }
        }
        let fresh = timed.filter { !app.calendarAdded.contains($0.0) }
        if !timed.isEmpty && fresh.isEmpty { calendarOutcome = .alreadyAdded; return }
        working = true; defer { working = false }
        let outcome = await CalendarWriter.add(fresh.map(\.1))
        if case .added = outcome { app.calendarAdded.formUnion(fresh.map(\.0)) }
        calendarOutcome = outcome
    }

    private func load() async {
        if state.value == nil { state = .loading }
        let token = UUID(), epoch = app.sessionEpoch
        request = token
        do {
            let detail = try await app.api.planDetail(planId)
            guard token == request, epoch == app.sessionEpoch else { return }
            state = .loaded(detail); offline = false
        }
        catch is CancellationError {}
        catch {
            guard token == request, epoch == app.sessionEpoch else { return }
            let e = error.asAPIError
            // Keep the copy already in memory when only the network is missing; access errors still clear it.
            if case .offline = e, state.value != nil { offline = true } else { state = .failed(e); offline = false }
        }
    }
}

private struct AddNoteSheet: View {
    let planId: String
    var onSaved: () async -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var error: APIError?
    @State private var saving = false
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField(L("plan.note.placeholder"), text: $note, prompt: .opPrompt(L("plan.note.placeholder")), axis: .vertical).lineLimit(2...6) } footer: { FormFooter(L("plan.note.footer")) }
                if let error { Section { InlineError(error: error) } }
            }
            .navigationTitle(L("plan.addNote"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.save")) {
                        Task {
                            saving = true; defer { saving = false }
                            do { try await app.api.addPlanNote(planId: planId, note: String(note.prefix(1000))); await onSaved(); dismiss() }
                            catch { self.error = error.asAPIError }
                        }
                    }.disabled(saving || note.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// Opened from an invite link. Shows only the title and validity until the member chooses to join.
struct PlanInviteScreen: View {
    let token: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<InvitePreview> = .idle
    @State private var joining = false
    @State private var error: APIError?

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { p in
                VStack(alignment: .leading, spacing: OP.S.m) {
                    PrideBar()
                    if p.state == "ok", let plan = p.plan {
                        Text(L("plan.invite.title")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                        Text(plan.title).font(OP.F.h1)
                        if let d = OPJSON.date(plan.startsOn) { Label(L10n.day(d), systemImage: "calendar").font(OP.F.sub) }
                        if let e = OPJSON.date(p.expiresAt) { Text(Lf("plan.invite.expires", L10n.dateTime(e))).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                        Text(L("plan.invite.privacy")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                        if app.isSignedIn {
                            Button { Task { await join() } } label: {
                                HStack { if joining { ProgressView() }; Text(L("plan.invite.join")) }
                            }
                            .buttonStyle(.opPrimary).disabled(joining)
                            .accessibilityIdentifier("plan.invite.join")
                        } else {
                            Button(L("plan.invite.signIn")) { app.presentSignIn() }.buttonStyle(.opPrimary)
                        }
                        if let error { InlineError(error: error) }
                    } else {
                        EmptyStateView(title: Lk("plan.inviteState", p.state), message: L("plan.invite.invalid"), systemImage: "link.badge.plus")
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .padding(OP.S.gutter)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("plan.invite.nav"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func join() async {
        joining = true; error = nil; defer { joining = false }
        do {
            let r = try await app.api.joinPlan(token: token)
            // Replace the invite screen with the plan so Back does not reopen a used link.
            var path = app.myLifePath
            if !path.isEmpty { path.removeLast() }
            path.append(Route.plan(r.planId))
            app.selectedTab = .myLife
            app.myLifePath = path
        } catch { self.error = error.asAPIError }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.planInvitePreview(token)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}
