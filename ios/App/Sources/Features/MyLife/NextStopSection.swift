import SwiftUI
import Network

/// Day-of companion on the plan screen (OP-EVO-2026-12-08-01): the next or current stop with one action,
/// tonight's stops, and an offline banner. The plan is never written to disk: offline, the screen keeps
/// the copy it already loaded in memory until the event window ends.
struct NextStopSection: View {
    let detail: PlanDetailResponse
    let offline: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let stops = DayItinerary.stops(detail.items, planTimeZone: detail.plan.timezone, now: ctx.date)
            content(stops)
        }
    }

    @ViewBuilder private func content(_ stops: [DayItinerary.Stop]) -> some View {
        let timed = stops.filter { $0.start != nil }
        let focus = stops.first { $0.status == .now } ?? stops.first { $0.status == .next }
        let previous = stops.last { $0.status == .past }
        let night = focus?.night ?? previous?.night
        let tonight = timed.filter { $0.night == night }
        if offline, let checked = OPJSON.date(detail.checkedAt) {
            Section {
                Label(Lf("day.offline", L10n.time(checked)), systemImage: "wifi.slash")
                    .font(OP.F.sub)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        if !detail.items.isEmpty {
            Section {
                if timed.isEmpty {
                    Text(L("day.nothingTimed")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                } else if let f = focus {
                    focusView(f)
                } else {
                    Label(L("day.allDone"), systemImage: "checkmark.circle").font(OP.F.headline)
                }
                if tonight.count > 1 {
                    ForEach(tonight) { s in row(s, isFocus: s.id == focus?.id) }
                }
            } header: { Text(L("day.title")) }
        }
    }

    private func focusView(_ s: DayItinerary.Stop) -> some View {
        let i = s.item
        let venue = i.venueName ?? i.placeAddress
        let changed = i.continuity?.state == "changed"
        return VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(s.status == .now ? L("day.now") : L("day.title")).font(OP.F.caption).foregroundStyle(OP.C.accent).textCase(.uppercase)
            Text(i.displayTitle).font(OP.F.h2)
            Label(L10n.dateTime(s.start, tz: s.timeZone), systemImage: "clock").font(OP.F.subBold)
            if s.timeZone != TimeZone.current.identifier {
                Text(Lf("day.tzNote", s.timeZone)).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            Label(venue.map { [$0, i.city].compactMap { $0 }.joined(separator: ", ") } ?? L("day.locationUnknown"), systemImage: "mappin").font(OP.F.sub)
            if changed { Badge(text: L("day.changed"), systemImage: "exclamationmark.triangle", tone: .warning) }
            Text(OPJSON.date(i.lastVerifiedAt).map { Lf("day.sourceChecked", $0.formatted(.relative(presentation: .named))) } ?? L("day.notChecked"))
                .font(OP.F.caption).foregroundStyle(OP.C.sub)
            HStack(spacing: OP.S.s) {
                if let dir = DayItinerary.directionsURL(venue: venue, city: i.city) {
                    Button { openURL(dir) } label: { Label(L("day.directions"), systemImage: "location.fill").frame(minHeight: OP.S.touch) }
                        .buttonStyle(.borderedProminent)
                }
                if let src = i.sourceUrl.flatMap(URL.init(string:)) {
                    Button { openURL(src) } label: { Label(L("day.source"), systemImage: "arrow.up.right.square").frame(minHeight: OP.S.touch) }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.top, OP.S.xxs)
        }
        .padding(.vertical, OP.S.xxs)
    }

    private func row(_ s: DayItinerary.Stop, isFocus: Bool) -> some View {
        HStack(spacing: OP.S.s) {
            Text(s.start.map { L10n.time($0, tz: s.timeZone) } ?? "").font(OP.F.subBold).monospacedDigit()
            Text(s.item.displayTitle).font(OP.F.body).lineLimit(1)
                .strikethrough(s.status == .cancelled)
                .foregroundStyle(s.status == .past || s.status == .cancelled ? OP.C.sub : OP.C.ink)
            Spacer(minLength: OP.S.xs)
            Badge(text: L("day.status.\(s.status.rawValue)"), tone: s.status == .now || s.status == .next ? .accent : s.status == .cancelled ? .warning : .neutral)
        }
        .frame(minHeight: OP.S.touch)
        .fontWeight(isFocus ? .semibold : .regular)
        .accessibilityElement(children: .combine)
    }
}

/// Network reachability for reloading when the connection returns.
@MainActor @Observable final class Connectivity {
    private(set) var online = true
    private let monitor = NWPathMonitor()
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.online = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "run.openpride.connectivity"))
    }
    deinit { monitor.cancel() }
}
