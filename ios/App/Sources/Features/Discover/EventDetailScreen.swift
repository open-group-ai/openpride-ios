import SwiftUI

struct EventDetailScreen: View {
    let ref: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<EventDetailResponse> = .idle
    @State private var rsvp: String?
    @State private var saved = false
    @State private var busy = false
    @State private var actionError: APIError?
    /// Reused when the same RSVP intent is retried after a failure, so the server applies it once.
    @State private var pendingKey: (going: Bool, key: String)?
    @State private var showReport = false
    @State private var safari: IdentifiableURL?
    @State private var showAddToPlan = false
    @State private var calendarOutcome: CalendarWriter.Outcome?

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { d in content(d) }
                .padding(OP.S.gutter)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }
        .background(OP.C.bg)
        .navigationTitle(state.value?.event.title ?? L("event.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.sessionEpoch) { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showReport) {
            if let e = state.value?.event { ReportSheet(targetKind: "event", targetId: e.id) }
        }
        .safariSheet($safari)
        .sheet(isPresented: $showAddToPlan) {
            if let e = state.value?.event { AddToPlanSheet(kind: .event, refId: e.id, itemTitle: e.title) }
        }
        .calendarOutcomeAlert($calendarOutcome)
    }

    @ViewBuilder private func content(_ d: EventDetailResponse) -> some View {
        let e = d.event
        VStack(alignment: .leading, spacing: OP.S.l) {
            if let s = e.imageUrl, let url = URL(string: s) {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { OP.C.bg3 }
                    .frame(height: 200).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: OP.R.lg))
                    .accessibilityLabel(e.imageAlt ?? "")
                    .accessibilityHidden(e.imageAlt == nil)
            }
            HStack(spacing: OP.S.xs) {
                if let c = e.category { Badge(text: L10n.category(c), tone: .accent) }
                if e.isDemo == true { DemoBadge() }
                if e.isCancelled { Badge(text: L("event.cancelled"), tone: .warning) }
            }
            Text(e.title).font(OP.F.h1).accessibilityAddTraits(.isHeader)
            if e.isDemo == true {
                Text(L("event.demoNote")).font(OP.F.sub).foregroundStyle(OP.C.amber)
            }
            if e.isCancelled, let r = e.cancelReason, !r.isEmpty {
                Text(r).font(OP.F.sub).foregroundStyle(OP.C.red)
            }

            VStack(alignment: .leading, spacing: OP.S.s) {
                info("calendar", dateRange(e))
                if let place = [e.venueName, e.city, e.country].compactMap({ $0 }).filter({ !$0.isEmpty }).joined(separator: ", ").nilIfEmpty {
                    info("mappin.and.ellipse", place)
                }
                if let addr = e.addressPrivate, !addr.isEmpty { info("lock.open", addr) }
                else if e.hasPrivateAddress == true { info("lock", L("event.addressAfterRSVP")) }
                info("eurosign.circle", L10n.price(e))
                if let age = e.ageSuitability, age != "all" { info("person.badge.shield.checkmark", Lf("event.age %@", age)) }
                else { info("person.3", L("event.allAges")) }
                if let langs = e.languages, !langs.isEmpty { info("character.bubble", langs.joined(separator: ", ")) }
                if let acc = e.accessibility, !acc.isEmpty { info("figure.roll", acc.map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: ", ")) }
                if e.familyFriendly == true { info("figure.2.and.child.holdinghands", L("event.family")) }
                if e.alcoholFree == true { info("drop", L("event.alcoholFree")) }
                if let n = e.goingCount, n > 0 { info("person.2", Lf("event.going %lld", n)) }
            }.opCard()

            if let slug = e.orgSlug, let name = e.orgName {
                NavigationLink(value: Route.organization(slug)) {
                    HStack {
                        Label(name, systemImage: "building.2").font(OP.F.bodyBold)
                        if e.orgVerification == "verified" { Image(systemName: "checkmark.seal.fill").foregroundStyle(OP.C.accent).accessibilityLabel(L("org.verified")) }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(OP.C.sub)
                    }.opCard()
                }.buttonStyle(.plain)
            }

            actions(d)

            if let s = e.summary, !s.isEmpty { Text(s).font(OP.F.bodyBold) }
            if let desc = e.description, !desc.isEmpty { Text(desc).font(OP.F.body).foregroundStyle(OP.C.ink) }

            if let roles = d.volunteerRoles, !roles.isEmpty {
                SectionHeader(title: L("event.volunteer"))
                ForEach(roles) { r in
                    VStack(alignment: .leading, spacing: OP.S.xxs) {
                        Text(r.title).font(OP.F.headline)
                        if let desc = r.description, !desc.isEmpty { Text(desc).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                        Text(Lf("event.volunteer.slots %lld %lld", r.filled ?? 0, r.slots ?? 0)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                    }.opCard()
                }
            }

            Button { showReport = true } label: {
                Label(L("report.action"), systemImage: "flag").font(OP.F.sub).frame(minHeight: OP.S.touch)
            }
            .foregroundStyle(OP.C.sub)
        }
    }

    @ViewBuilder private func actions(_ d: EventDetailResponse) -> some View {
        let e = d.event
        VStack(alignment: .leading, spacing: OP.S.s) {
            if e.isExternal {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    Label(e.sourceKind == "openparty" ? L("event.source.openparty") : L("event.source.external"), systemImage: "arrow.up.right.square")
                        .font(OP.F.subBold)
                    Text(L("event.source.rsvpThere")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                    if let link = (e.ticketUrl ?? e.sourceUrl).flatMap(URL.init(string:)) {
                        Button(L("event.source.open")) { safari = IdentifiableURL(url: link) }.buttonStyle(.opSecondary)
                    }
                }.opCard()
            } else if !e.isCancelled {
                rsvpBlock(d)
            }
            if let actionError { InlineError(error: actionError) }
            if app.isSignedIn {
                Button { showAddToPlan = true } label: { Label(L("addToPlan.action"), systemImage: "list.bullet.rectangle.portrait") }
                    .buttonStyle(.opSecondary)
                    .accessibilityIdentifier("event.addToPlan")
            }
            HStack(spacing: OP.S.s) {
                Button {
                    Task { await toggleSave(e) }
                } label: {
                    Label(saved ? L("event.saved") : L("event.save"), systemImage: saved ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(.opSecondary)
                .accessibilityValue(saved ? L("a11y.on") : L("a11y.off"))
                Menu {
                    if e.startDate != nil {
                        Button { Task { await addToCalendar(d) } } label: { Label(L("calendar.addToCalendar"), systemImage: "calendar.badge.plus") }
                            .accessibilityIdentifier("event.calendar.add")
                    }
                    ShareLink(item: app.api.calendarURL(eventId: e.id)) {
                        Label(L("calendar.shareIcs"), systemImage: "doc.badge.arrow.up")
                    }
                } label: {
                    Label(L("event.calendar"), systemImage: "calendar.badge.plus")
                }
                .buttonStyle(.opSecondary)
                .accessibilityIdentifier("event.calendar")
                ShareLink(item: app.environment.web("/events/\(e.slug)")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.opSecondary)
                // The style adds horizontal padding; size the whole button so it never overflows the row.
                .frame(width: OP.S.touch + 2 * OP.S.m)
                .accessibilityLabel(L("common.share"))
            }
        }
    }

    @ViewBuilder private func rsvpBlock(_ d: EventDetailResponse) -> some View {
        let e = d.event
        VStack(alignment: .leading, spacing: OP.S.xs) {
            if let rsvp, rsvp == "going" {
                Label(L("rsvp.going"), systemImage: "checkmark.circle.fill").font(OP.F.bodyBold).foregroundStyle(OP.C.green)
            } else if rsvp == "waitlist" {
                Label(L("rsvp.waitlist"), systemImage: "hourglass").font(OP.F.bodyBold).foregroundStyle(OP.C.amber)
            }
            if let cap = e.capacity {
                Text(Lf("event.capacity %lld %lld", e.goingCount ?? 0, cap)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                if let w = d.waitlist, w > 0 { Text(Lf("event.waitlistCount %lld", w)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            }
            if rsvp == "going" || rsvp == "waitlist" {
                Button(rsvp == "waitlist" ? L("rsvp.leaveWaitlist") : L("rsvp.cancel")) { Task { await setRSVP(e, going: false) } }
                    .buttonStyle(.opSecondary).disabled(busy)
            } else {
                let full = (e.capacity ?? Int.max) <= (e.goingCount ?? 0)
                Button {
                    Task { await setRSVP(e, going: true) }
                } label: {
                    if busy { ProgressView().tint(OP.C.onAccent) } else { Text(full ? L("rsvp.joinWaitlist") : L("rsvp.attend")) }
                }
                .buttonStyle(.opPrimary).disabled(busy)
                .accessibilityIdentifier("event.rsvp")
            }
        }
    }

    private func info(_ icon: String, _ text: String) -> some View {
        Label { Text(text).font(OP.F.body) } icon: { Image(systemName: icon).foregroundStyle(OP.C.accent) }
    }

    private func dateRange(_ e: Event) -> String {
        guard let s = e.startDate else { return "" }
        if let end = e.endDate {
            var cal = Calendar.current
            if let tz = e.timezone, let zone = TimeZone(identifier: tz) { cal.timeZone = zone }
            let sameDay = cal.isDate(s, inSameDayAs: end)
            return "\(L10n.dateTime(s, tz: e.timezone)) – \(sameDay ? L10n.time(end, tz: e.timezone) : L10n.dateTime(end, tz: e.timezone))"
        }
        return L10n.dateTime(s, tz: e.timezone)
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            let d = try await app.api.event(ref)
            state = .loaded(d)
            rsvp = d.viewer?.rsvp
            saved = d.viewer?.saved ?? false
        } catch is CancellationError {
        } catch { state = .failed(error.asAPIError) }
    }

    private func setRSVP(_ e: Event, going: Bool) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        let key = (pendingKey?.going == going ? pendingKey?.key : nil) ?? APIClient.newIdempotencyKey()
        pendingKey = (going, key)
        busy = true; actionError = nil
        defer { busy = false }
        do {
            let r = try await app.api.rsvp(eventId: e.id, going: going, idempotencyKey: key)
            rsvp = r.status
            pendingKey = nil
            await load()
        } catch {
            actionError = error.asAPIError
            if case .conflict = error.asAPIError { pendingKey = nil }
        }
    }

    /// EventKit write-only access is requested here, only after the member taps "Add to Calendar".
    private func addToCalendar(_ d: EventDetailResponse) async {
        let fields = CalendarExport.fields(for: d.event, webURL: app.environment.web).map { [$0] } ?? []
        calendarOutcome = await CalendarWriter.add(fields)
    }

    private func toggleSave(_ e: Event) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        actionError = nil
        let want = !saved
        saved = want
        do { saved = try await app.api.setSaved(kind: "event", id: e.id, saved: want) }
        catch { saved = !want; actionError = error.asAPIError }
    }
}
