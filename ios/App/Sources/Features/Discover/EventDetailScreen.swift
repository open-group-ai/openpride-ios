import SwiftUI

struct EventDetailScreen: View {
    let ref: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<EventDetailResponse> = .idle
    @State private var rsvp: String?
    @State private var saved = false
    @State private var followingSeries = false
    @State private var showDates = false
    @State private var seriesBusy = false
    @State private var seriesError: APIError?
    @State private var busy = false
    @State private var actionError: APIError?
    /// Reused when the same RSVP intent is retried after a failure, so the server applies it once.
    @State private var pendingKey: (going: Bool, key: String)?
    @State private var showReport = false
    @State private var safari: IdentifiableURL?
    @State private var showAddToPlan = false
    @State private var calendarOutcome: CalendarWriter.Outcome?
    /// Volunteer role with a signup/leave request in flight.
    @State private var volunteerBusy: String?
    @State private var volunteerError: APIError?

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { d in
                VStack(spacing: 0) {
                    EventCover(event: d.event).frame(height: 230)
                    content(d)
                        .padding(OP.S.gutter)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityIdentifier("event.detail")
        .background(OP.C.bg)
        .safeAreaInset(edge: .bottom, spacing: 0) { if let d = state.value { attendBar(d) } }
        // The title stands under the picture; repeating it in the bar would only cut it off.
        .navigationTitle(L("event.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar { if let e = state.value?.event { ToolbarItemGroup(placement: .topBarTrailing) { saveButton(e); shareButton(e) } } }
        .task(id: app.sessionEpoch) { state = .loading; seriesError = nil; followingSeries = false; await load() }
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

    @ViewBuilder private func eventBadges(_ e: Event) -> some View {
        if let c = e.category { Badge(text: L10n.category(c), tone: .accent) }
        if e.isDemo == true { DemoBadge() }
        if e.isCancelled { Badge(text: L("event.cancelled"), tone: .warning) }
    }

    @ViewBuilder private func content(_ d: EventDetailResponse) -> some View {
        let e = d.event
        VStack(alignment: .leading, spacing: OP.S.l) {
            Flow { eventBadges(e) }
            Text(e.title).font(OP.F.hero).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if e.isCancelled, let r = e.cancelReason, !r.isEmpty {
                Text(r).font(OP.F.sub).foregroundStyle(OP.C.red)
            }
            if e.staleUnlisted == true {
                Label(L("event.staleUnlisted"), systemImage: "clock.badge.exclamationmark")
                    .font(OP.F.sub).foregroundStyle(OP.C.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("event.staleUnlisted")
            }

            if let slug = e.orgSlug, let name = e.orgName {
                NavigationLink(value: Route.organization(slug)) {
                    HStack(spacing: OP.S.s) {
                        InitialsAvatar(name: name, size: 36)
                        Text(name).font(OP.F.bodyBold).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                        if e.orgVerification == "verified" { Image(systemName: "checkmark.seal.fill").foregroundStyle(OP.C.accent).accessibilityLabel(L("org.verified")) }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(OP.C.sub).accessibilityHidden(true)
                    }
                    .frame(minHeight: OP.S.touch)
                    .contentShape(Rectangle())
                }.buttonStyle(.opPress)
            }

            VStack(alignment: .leading, spacing: OP.S.m) {
                info("calendar", dateRange(e))
                if let place = [e.venueName, e.city].compactMap({ $0 }).filter({ !$0.isEmpty }).joined(separator: ", ").nilIfEmpty {
                    info("mappin.and.ellipse", place)
                }
                if let addr = e.addressPrivate, !addr.isEmpty { info("lock.open", addr) }
                else if e.hasPrivateAddress == true { info("lock", L("event.addressAfterRSVP")) }
            }.opCard()

            actions(d)

            Flow {
                FactChip(text: L10n.price(e), symbol: "eurosign.circle")
                if e.isExternal { FactChip(text: L(e.sourceKind == "openparty" ? "event.source.openparty" : "event.source.external"), symbol: "arrow.up.right.square") }
                if let age = e.ageSuitability, age != "all" { FactChip(text: Lf("event.age %@", age), symbol: "person.badge.shield.checkmark") }
                else { FactChip(text: L("event.allAges"), symbol: "person.2") }
                if e.familyFriendly == true { FactChip(text: L("event.family"), symbol: "figure.2.and.child.holdinghands") }
                if e.alcoholFree == true { FactChip(text: L("event.alcoholFree"), symbol: "drop") }
                if let langs = e.languages, !langs.isEmpty { FactChip(text: L10n.languages(langs), symbol: "character.bubble") }
                ForEach(e.accessibility ?? [], id: \.self) { FactChip(text: L10n.accessibility($0), symbol: "figure.roll") }
                if e.capacity == nil, let n = e.goingCount, n > 0 { FactChip(text: Lf("event.going %lld", n), symbol: "checkmark.circle") }
            }

            if let s = e.summary, !s.isEmpty { Text(s).font(OP.F.bodyBold) }
            if let desc = e.description, !desc.isEmpty { Text(desc).font(OP.F.body).foregroundStyle(OP.C.ink) }

            // Ways to attend: hidden when the format is unknown, or for a plain in-person event without options.
            if !e.isCancelled { AttendOptionsSection(event: e) { safari = IdentifiableURL(url: $0) } }

            if let series = d.series { seriesOptions(series) }

            // Absent (switched off) or empty → nothing is shown.
            if let p = e.practical, !p.isEmpty {
                BeforeYouGoSection(practical: p) { safari = IdentifiableURL(url: $0) }
            }

            if let roles = d.volunteerRoles, !roles.isEmpty {
                SectionHeader(title: L("event.volunteer"))
                Text(Self.volunteerNote(e)).font(OP.F.sub).foregroundStyle(OP.C.sub)
                if let volunteerError { InlineError(error: volunteerError) }
                ForEach(roles) { r in volunteerRole(r, event: e) }
            }

            if let sources = e.alsoListedBy, !sources.isEmpty { alsoListedBy(sources) }

            Button { showReport = true } label: {
                Label(L("report.action"), systemImage: "flag").font(OP.F.sub).frame(minHeight: OP.S.touch)
            }
            .foregroundStyle(OP.C.sub)
        }
    }

    /// Cap note when the event limits shifts per member, otherwise the no-overlap rule.
    static func volunteerNote(_ e: Event) -> String {
        if let cap = e.volunteerShiftCap { return Lf("event.volunteerCap %lld", cap) }
        return L("event.volunteerNoOverlap")
    }

    @ViewBuilder private func alsoListedBy(_ sources: [EventListingSource]) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) {
            Text(L("event.alsoListedBy")).font(OP.F.subBold).foregroundStyle(OP.C.sub)
            ForEach(Array(sources.enumerated()), id: \.offset) { _, src in
                if let link = src.url.flatMap(URL.init(string:)), link.scheme == "https" || link.scheme == "http" {
                    Button { safari = IdentifiableURL(url: link) } label: {
                        Label(src.name, systemImage: "arrow.up.right.square").font(OP.F.sub)
                            .frame(minHeight: OP.S.touch, alignment: .leading)
                    }
                    .foregroundStyle(OP.C.accent)
                    .accessibilityAddTraits(.isLink)
                } else {
                    Text(src.name).font(OP.F.sub)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("event.alsoListedBy")
    }

    @ViewBuilder private func volunteerRole(_ r: VolunteerRole, event e: Event) -> some View {
        let mine = r.mine == true
        let full = !mine && (r.slots ?? Int.max) <= (r.filled ?? 0)
        VStack(alignment: .leading, spacing: OP.S.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(r.title).font(OP.F.headline)
                Spacer()
                if mine { Badge(text: L("event.volunteer.signedUp"), systemImage: "checkmark", tone: .success) }
                else if full { Badge(text: L("event.volunteer.full"), tone: .neutral) }
            }
            if let desc = r.description, !desc.isEmpty { Text(desc).font(OP.F.sub).foregroundStyle(OP.C.sub) }
            if let s = OPJSON.date(r.shiftStart) {
                let end = OPJSON.date(r.shiftEnd).map { " – \(L10n.time($0, tz: e.timezone))" } ?? ""
                Text(L10n.dateTime(s, tz: e.timezone) + end).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            Text(Lf("event.volunteer.slots %lld %lld", r.filled ?? 0, r.slots ?? 0)).font(OP.F.caption).foregroundStyle(OP.C.sub)
            // Signed-out members see no button; external and cancelled events take no signups here.
            if app.isSignedIn && !e.isCancelled && !e.isExternal {
                if mine {
                    Button { Task { await volunteer(r, leave: true) } } label: {
                        if volunteerBusy == r.id { ProgressView() } else { Text(L("event.volunteer.leave")) }
                    }
                    .buttonStyle(.opSecondary)
                    .disabled(volunteerBusy != nil)
                    .accessibilityLabel(Lf("event.volunteer.leave.a11y %@", r.title))
                    .accessibilityIdentifier("event.volunteer.leave")
                } else {
                    Button { Task { await volunteer(r, leave: false) } } label: {
                        if volunteerBusy == r.id { ProgressView().tint(OP.C.onAccent) } else { Text(L("event.volunteer.signUp")) }
                    }
                    .buttonStyle(.opPrimary)
                    .disabled(full || volunteerBusy != nil)
                    .accessibilityLabel(Lf("event.volunteer.signUp.a11y %@", r.title))
                    .accessibilityIdentifier("event.volunteer.signUp")
                }
            }
        }.opCard()
    }

    /// Two quiet choices under the facts. Attending stays in the bar at the bottom.
    @ViewBuilder private func actions(_ d: EventDetailResponse) -> some View {
        let e = d.event
        if let actionError { InlineError(error: actionError) }
        if !e.isCancelled {
            TileRow {
                calendarMenu(d)
                if app.isSignedIn {
                    Button { showAddToPlan = true } label: { ActionTile(title: L("addToPlan.action"), symbol: "list.bullet.rectangle.portrait") }
                        .accessibilityIdentifier("event.addToPlan")
                }
            }
        }
    }

    private func saveButton(_ e: Event) -> some View {
        Button {
            Task { await toggleSave(e) }
        } label: {
            Image(systemName: saved ? "bookmark.fill" : "bookmark")
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
        }
        .sensoryFeedback(.selection, trigger: saved)
        .accessibilityLabel(L("event.save"))
        .accessibilityValue(saved ? L("a11y.on") : L("a11y.off"))
        .accessibilityIdentifier("event.save")
    }

    private func calendarMenu(_ d: EventDetailResponse) -> some View {
        let e = d.event
        return Menu {
            if e.startDate != nil {
                Button { Task { await addToCalendar(d) } } label: { Label(L("calendar.addToCalendar"), systemImage: "calendar.badge.plus") }
                    .accessibilityIdentifier("event.calendar.add")
            }
            ShareLink(item: app.api.calendarURL(eventId: e.id)) {
                Label(L("calendar.shareIcs"), systemImage: "doc.badge.arrow.up")
            }
        } label: { ActionTile(title: L("event.calendar"), symbol: "calendar.badge.plus") }
        .accessibilityIdentifier("event.calendar")
    }

    private func shareButton(_ e: Event) -> some View {
        ShareLink(item: app.environment.web("/events/\(e.slug)")) {
            Image(systemName: "square.and.arrow.up").frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
        }
        .accessibilityLabel(L("common.share"))
    }

    /// The one main action, always within reach of the thumb.
    @ViewBuilder private func attendBar(_ d: EventDetailResponse) -> some View {
        let e = d.event
        if !e.isCancelled, !e.isExternal || (e.ticketUrl ?? e.sourceUrl).flatMap(URL.init(string:)) != nil {
            VStack(spacing: OP.S.xs) {
                if e.isExternal {
                    if let link = (e.ticketUrl ?? e.sourceUrl).flatMap(URL.init(string:)) {
                        Button { safari = IdentifiableURL(url: link) } label: { Label(L("event.source.open"), systemImage: "arrow.up.right.square") }
                            .buttonStyle(.opPrimary)
                    }
                } else { rsvpBlock(d) }
            }
            .padding(.horizontal, OP.S.gutter).padding(.vertical, OP.S.s)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .background(.bar)
            .overlay(alignment: .top) { Rectangle().fill(OP.C.line).frame(height: 1) }
        }
    }

    @ViewBuilder private func rsvpBlock(_ d: EventDetailResponse) -> some View {
        let e = d.event
        let going = rsvp == "going", waiting = rsvp == "waitlist"
        AdaptiveRow(spacing: OP.S.m) {
            // Without a line to show, the column would still push the button off centre.
            if going || waiting || e.capacity != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if going {
                        Label(L("rsvp.going"), systemImage: "checkmark.circle.fill").font(OP.F.bodyBold).foregroundStyle(OP.C.green)
                    } else if waiting {
                        Label(L("rsvp.waitlist"), systemImage: "hourglass").font(OP.F.bodyBold).foregroundStyle(OP.C.amber)
                    }
                    if let cap = e.capacity {
                        Text(Lf("event.capacity %lld %lld", e.goingCount ?? 0, cap)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                        if let w = d.waitlist, w > 0 { Text(Lf("event.waitlistCount %lld", w)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if going || waiting {
                Button(waiting ? L("rsvp.leaveWaitlist") : L("rsvp.cancel")) { Task { await setRSVP(e, going: false) } }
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
        .sensoryFeedback(.success, trigger: going) { _, now in now }
        .animation(.snappy, value: rsvp)
    }

    private func info(_ icon: String, _ text: String) -> some View {
        HStack(spacing: OP.S.s) {
            Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(OP.C.accent)
                .frame(width: 40, height: 40).background(OP.C.accentSoft, in: RoundedRectangle(cornerRadius: OP.R.sm))
                .accessibilityHidden(true)
            Text(text).font(OP.F.bodyBold).foregroundStyle(OP.C.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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

    private func refreshAfterDates() {
        Task { await load() }
    }

    private var datesButton: some View {
        Button(L("series.all")) { showDates = true }.frame(minHeight: OP.S.touch)
    }

    private func seriesOptions(_ series: EventSeries) -> some View {
        VStack(alignment: .leading, spacing: OP.S.m) {
            SectionHeader(title: series.title)
            ForEach(series.dates) { date in
                NavigationLink(value: Route.event(date.slug)) {
                    VStack(alignment: .leading, spacing: OP.S.xs) {
                        if date.id == series.nearestEligible?.id { Text(L("series.nearest")).font(OP.F.sub) }
                        if let start = OPJSON.date(date.startsAt) {
                            Text(L10n.occurrence(start, tz: date.timezone, allDay: date.allDay == true)).font(OP.F.bodyBold)
                        }
                        Text(L(date.priceStatus == "free" ? "event.free" : date.priceStatus == "paid" ? "event.paid" : "attend.priceUnknown"))
                            .font(OP.F.sub).foregroundStyle(OP.C.sub)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            if UIDevice.current.userInterfaceIdiom == .pad {
                datesButton.fullScreenCover(isPresented: $showDates, onDismiss: refreshAfterDates) { SeriesDatesScreen(series: series) }
            } else {
                datesButton.sheet(isPresented: $showDates, onDismiss: refreshAfterDates) { SeriesDatesScreen(series: series) }
            }
            Text(L("series.note")).font(OP.F.sub).foregroundStyle(OP.C.sub)
            if let seriesError { InlineError(error: seriesError) }
            Button(L(followingSeries ? "series.stop" : "series.start")) {
                guard app.isSignedIn else { app.presentSignIn(); return }
                let epoch = app.sessionEpoch
                let desired = !followingSeries
                seriesBusy = true
                seriesError = nil
                Task {
                    defer { seriesBusy = false }
                    do {
                        let value = try await app.api.setSeriesFollow(publicId: series.publicId, following: desired)
                        if app.sessionEpoch == epoch {
                            followingSeries = value
                            app.followsDidChange()
                            AccessibilityNotification.Announcement(L(value ? "series.started" : "series.stopped")).post()
                        }
                    } catch {
                        if app.sessionEpoch == epoch { seriesError = error.asAPIError }
                    }
                }
            }.disabled(seriesBusy)
        }.opCard()
    }

    private func load() async {
        let epoch = app.sessionEpoch
        if state.value == nil { state = .loading }
        do {
            let d = try await app.api.event(ref)
            guard epoch == app.sessionEpoch && !Task.isCancelled else { return }
            state = .loaded(d)
            followingSeries = d.viewer?.followingSeries ?? false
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

    private func volunteer(_ r: VolunteerRole, leave: Bool) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        volunteerBusy = r.id; volunteerError = nil
        defer { volunteerBusy = nil }
        do {
            _ = try await app.api.volunteerSignup(roleId: r.id, leave: leave)
        } catch is CancellationError {
            return
        } catch {
            volunteerError = error.asAPIError
        }
        await load()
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

private struct SeriesDatesScreen: View {
    let series: EventSeries
    @Environment(AppModel.self) private var app
    @State private var dates: [SeriesOccurrence] = []
    @State private var cursor: String?
    @State private var busy = false
    @State private var error: APIError?

    @Environment(\.dismiss) private var dismiss
    @State private var selection: String?

    var body: some View {
        NavigationSplitView {
            datesList
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("common.done")) { dismiss() }
                    }
                }
        } detail: {
            NavigationStack {
                Group {
                    if let selection {
                        EventDetailScreen(ref: selection)
                    } else {
                        ContentUnavailableView(L("series.selectDate"), systemImage: "calendar")
                    }
                }
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var datesList: some View {
        List(selection: $selection) {
            ForEach(dates) { date in
                NavigationLink(value: date.slug) {
                    VStack(alignment: .leading, spacing: OP.S.xs) {
                        if let start = OPJSON.date(date.startsAt) {
                            Text(L10n.occurrence(start, tz: date.timezone, allDay: date.allDay == true))
                        }
                        Text(L(date.priceStatus == "free" ? "event.free" : date.priceStatus == "paid" ? "event.paid" : "attend.priceUnknown"))
                            .font(OP.F.sub).foregroundStyle(OP.C.sub)
                    }
                }
            }
            if busy { LoadingView() }
            else if let error { ErrorStateView(error: error, retry: load) }
            else if cursor != nil { Button(L("series.more")) { Task { await load() } } }
            else if dates.isEmpty { Text(L("series.noDates")) }
        }
        .opReadableListWidth()
        .navigationTitle(series.title)
        .task { if dates.isEmpty { await load() } }
    }

    private func load() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let page = try await app.api.seriesDates(series.publicId, cursor: cursor)
            var seen = Set(dates.map { $0.id })
            dates.append(contentsOf: page.dates.filter { seen.insert($0.id).inserted })
            cursor = page.nextCursor
        } catch is CancellationError {}
        catch { self.error = error.asAPIError }
    }
}
