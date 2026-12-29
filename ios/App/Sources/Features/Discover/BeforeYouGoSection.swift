import SwiftUI

/// "Before you go" on event detail: event-specific evidence first, venue claims shown apart,
/// uncertainty in plain language. Read-only — nothing about the member's own needs is asked,
/// stored or sent. Mirrors the web's `BeforeYouGo` component (same strings).
struct BeforeYouGoSection: View {
    let practical: PracticalSummary
    /// Opens an https link in the in-app browser sheet (event sources, the public site).
    let openExternal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            Text(L("practical.title")).font(OP.F.h3).accessibilityAddTraits(.isHeader)
            if !known.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(known.enumerated()), id: \.element.id) { i, f in
                        if i > 0 { Divider().overlay(OP.C.line) }
                        BeforeYouGoRow(field: f, openExternal: openExternal)
                    }
                }
            }
            // Said once for all of them, instead of one "Not confirmed" row each.
            if !open.isEmpty {
                Text(L("practical.status.unknown")).font(OP.F.subBold).foregroundStyle(OP.C.sub)
                Flow {
                    ForEach(open) { f in
                        Text(L(f.field.labelKey)).font(OP.F.sub).foregroundStyle(OP.C.ink)
                            .padding(.horizontal, OP.S.s).padding(.vertical, OP.S.xs)
                            .background(OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.lg))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(BeforeYouGoRow.lines(f).map(\.text).joined(separator: ". "))
                            .accessibilityIdentifier("event.beforeYouGo.\(f.field.rawValue)")
                    }
                }
            }
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event.beforeYouGo")
    }

    /// Nothing is known beyond the name of the field.
    private var open: [PracticalFieldSummary] { practical.fields.filter { BeforeYouGoRow.lines($0).count == 2 && $0.status == .unknown } }
    private var known: [PracticalFieldSummary] { practical.fields.filter { f in !open.contains { $0.id == f.id } } }

    @ViewBuilder private var footer: some View {
        if practical.uncertainCount > 0 {
            VStack(alignment: .leading, spacing: OP.S.xxs) {
                if let action = practical.nextAction { nextAction(action) }
            }
        } else {
            Text(L("practical.allConfirmed")).font(OP.F.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func nextAction(_ action: PracticalNextAction) -> some View {
        let label = L(action.labelKey)
        if let url = action.resolvedURL() {
            // Site paths that the app shows natively (an organiser page) open in the app.
            if action.kind != .source, case .route(let route)? = DeepLinks.resolve(url) {
                NavigationLink(value: route) { linkLabel(label, external: false) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("event.beforeYouGo.nextAction")
            } else {
                Button { openExternal(url) } label: { linkLabel(label, external: true) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("event.beforeYouGo.nextAction")
            }
        }
    }

    private func linkLabel(_ text: String, external: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OP.S.xxs) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Image(systemName: external ? "arrow.up.right.square" : "chevron.right")
                .imageScale(.small).accessibilityHidden(true)
        }
        .font(OP.F.subBold)
        .foregroundStyle(OP.C.accent)
        .frame(minHeight: OP.S.touch, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// One field: name, status (in words), note, source + date, and the venue's general claim.
/// VoiceOver reads the whole row as one element; when the source has an https link, activating
/// the row opens it.
struct BeforeYouGoRow: View {
    let field: PracticalFieldSummary
    let openExternal: (URL) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OP.S.s) {
            Image(systemName: field.status.systemImage)
                .font(OP.F.body)
                .foregroundStyle(Self.tint(field.status))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: OP.S.xxs) {
                ForEach(Array(Self.lines(field).enumerated()), id: \.offset) { _, line in
                    lineView(line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, OP.S.s)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.lines(field).map(\.text).joined(separator: ". "))
        .modifier(SourceLinkA11y(url: field.sourceLink, open: openExternal))
        .accessibilityIdentifier("event.beforeYouGo.\(field.field.rawValue)")
    }

    enum Kind { case title, status, note, source, venue }
    struct Line { let kind: Kind; let text: String }

    /// The row's text, in reading order (also the spoken label).
    static func lines(_ f: PracticalFieldSummary, locale: Locale = .current) -> [Line] {
        var out = [Line(kind: .title, text: L(f.field.labelKey)), Line(kind: .status, text: L(f.status.labelKey))]
        if let note = f.note { out.append(Line(kind: .note, text: note)) }
        if let source = f.sourceLabel, let date = Practical.formatted(f.observedAt, locale: locale) {
            out.append(Line(kind: .source, text: Lf("practical.byOn %@ %@", source, date)))
        }
        if f.showsVenueClaim, let venue = f.venue {
            if let evidence = venue.evidence {
                let claim = Lf("practical.venueClaim %@", evidence)
                if let checked = Practical.formatted(venue.checkedAt, locale: locale) {
                    out.append(Line(kind: .venue, text: Lf("practical.byOn %@ %@", claim, checked)))
                } else {
                    out.append(Line(kind: .venue, text: claim))
                }
            } else {
                out.append(Line(kind: .venue, text: L("practical.venueClaimNoEvidence")))
            }
        }
        return out
    }

    @ViewBuilder private func lineView(_ line: Line) -> some View {
        switch line.kind {
        case .title:
            Text(line.text).font(OP.F.bodyBold).fixedSize(horizontal: false, vertical: true)
        case .status:
            Text(line.text).font(OP.F.sub).fixedSize(horizontal: false, vertical: true)
        case .note, .venue:
            Text(line.text).font(OP.F.sub).foregroundStyle(OP.C.sub).fixedSize(horizontal: false, vertical: true)
        case .source:
            if let url = field.sourceLink {
                Button { openExternal(url) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: OP.S.xxs) {
                        Text(line.text).fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "arrow.up.right.square").imageScale(.small)
                    }
                    .font(OP.F.caption)
                    .foregroundStyle(OP.C.accent)
                    .frame(minHeight: OP.S.touch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text(line.text).font(OP.F.caption).foregroundStyle(OP.C.sub).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static func tint(_ s: PracticalStatus) -> Color {
        switch s {
        case .confirmed: OP.C.green
        case .notAvailable: OP.C.red
        case .partial, .stale, .conflicting: OP.C.amber
        case .venueOnly, .unknown: OP.C.sub
        }
    }
}

/// When the row has an https source link, the combined element is a link that opens it.
private struct SourceLinkA11y: ViewModifier {
    let url: URL?
    let open: (URL) -> Void
    func body(content: Content) -> some View {
        if let url {
            content
                .accessibilityAddTraits(.isLink)
                .accessibilityAction { open(url) }
        } else {
            content
        }
    }
}

#Preview("Before you go") {
    ScrollView {
        BeforeYouGoSection(practical: .preview, openExternal: { _ in }).padding()
    }
}

extension PracticalSummary {
    /// Sample covering every status (previews and screenshot checks only).
    static let preview = PracticalSummary(fields: [
        .init(field: .stepFree, status: .confirmed, value: "yes", note: "Lift to the first floor.",
              sourceLabel: "Organiser", sourceUrl: "https://example.org/access", observedAt: "2026-11-30T10:00:00Z"),
        .init(field: .accessibleToilet, status: .venueOnly,
              venue: PracticalVenue(value: true, evidence: "Venue accessibility statement", checkedAt: "2026-11-20")),
        .init(field: .seating, status: .partial, value: "partial", note: "Some chairs at the back."),
        .init(field: .quietSpace, status: .stale),
        .init(field: .captions, status: .notAvailable, value: "no"),
        .init(field: .signLanguage, status: .unknown),
    ], nextAction: PracticalNextAction(kind: .organizer, url: "/organizations/demo-collective"))
}
