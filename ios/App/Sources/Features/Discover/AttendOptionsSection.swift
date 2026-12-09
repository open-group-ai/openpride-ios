import SwiftUI

/// "Ways to attend" on event detail: the host's options (read-only) and, for a hybrid event, the member's private
/// choice. OpenPride never holds a seat or a meeting link; the host's public page opens only through the in-app
/// browser handoff. The choice is kept in memory only and reset when the session changes.
/// Mirrors the web `AttendOptions` component and Android `AttendPanel` (same strings).
struct AttendOptionsSection: View {
    let event: Event
    /// Opens an https host page in the in-app browser sheet.
    let openExternal: (URL) -> Void
    @Environment(AppModel.self) private var app
    @State private var choice: AttendChoice?
    @State private var busy = false
    @State private var stale = false
    @State private var problem: APIError?

    var body: some View {
        let options = event.attendOptions
        if AttendRules.showPanel(format: event.attendFormat, options: options, withdrawn: event.withdrawn) {
            VStack(alignment: .leading, spacing: OP.S.s) {
                VStack(alignment: .leading, spacing: OP.S.xxs) {
                    Text(L("attend.title")).font(OP.F.h3).accessibilityAddTraits(.isHeader)
                    Text(L(event.attendFormat.labelKey)).font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
                if let choice, !choice.changes.isEmpty { changesNotice(choice.changes) }
                ForEach(event.withdrawn) { w in
                    Label { Text(L(w.mode.withdrawnKey)).font(OP.F.sub).fixedSize(horizontal: false, vertical: true) }
                        icon: { Image(systemName: w.mode.systemImage).foregroundStyle(OP.C.amber).accessibilityHidden(true) }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("event.attend.withdrawn.\(w.mode.rawValue)")
                }
                ForEach(options) { o in
                    Divider().overlay(OP.C.line)
                    optionRow(o)
                }
                if AttendRules.showPicker(signedIn: app.isSignedIn, format: event.attendFormat, options: options, choice: choice) {
                    Divider().overlay(OP.C.line)
                    picker(options)
                }
                Text(L("attend.hostHint")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opCard()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("event.attend")
            .task(id: "\(event.id)|\(app.sessionEpoch)") { await loadChoice() }
        }
    }

    // MARK: Option rows

    @ViewBuilder private func optionRow(_ o: AttendOption) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: OP.S.xs) {
                Label { Text(L(o.mode.labelKey)).font(OP.F.bodyBold) }
                    icon: { Image(systemName: o.mode.systemImage).foregroundStyle(OP.C.accent).accessibilityHidden(true) }
                if let key = o.status.badgeKey {
                    Badge(text: L(key), tone: o.status == .cancelled ? .warning : .neutral)
                }
            }
            Text(AttendRules.facts(o)).font(OP.F.sub).fixedSize(horizontal: false, vertical: true)
            if let cutoff = AttendRules.cutoff(o, eventTz: event.timezone) {
                Text(cutoff).font(OP.F.sub).fixedSize(horizontal: false, vertical: true)
            }
            if let note = o.accessNote {
                Text(note).font(OP.F.caption).foregroundStyle(OP.C.sub).fixedSize(horizontal: false, vertical: true)
            }
            // Only the host's public page (https, never a meeting room link), through the in-app browser.
            if let url = o.hostPage {
                Button { openExternal(url) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: OP.S.xxs) {
                        Text(L("attend.hostPage")).fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "arrow.up.right.square").imageScale(.small).accessibilityHidden(true)
                    }
                    .font(OP.F.subBold).foregroundStyle(OP.C.accent)
                    .frame(minHeight: OP.S.touch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("event.attend.hostPage.\(o.mode.rawValue)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event.attend.option.\(o.mode.rawValue)")
    }

    // MARK: Private choice

    @ViewBuilder private func picker(_ options: [AttendOption]) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(L("attend.myChoice")).font(OP.F.subBold).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(AttendRules.pickable(options, choice: choice)) { o in
                    choiceRow(o)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("attend.myChoice"))
            if let choice, choice.option == nil {
                Text(Lf("attend.choiceGone %@", L(choice.mode.labelKey))).font(OP.F.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if choice != nil {
                Button { Task { await choose(nil) } } label: {
                    Text(L("attend.clear")).font(OP.F.subBold).foregroundStyle(OP.C.accent)
                        .frame(minHeight: OP.S.touch, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("event.attend.clear")
            }
            Label { Text(L("attend.privateHint")).fixedSize(horizontal: false, vertical: true) }
                icon: { Image(systemName: "lock").accessibilityHidden(true) }
                .font(OP.F.caption).foregroundStyle(OP.C.sub)
                .accessibilityElement(children: .combine)
            if stale {
                Text(L("attend.stale")).font(OP.F.sub)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("event.attend.stale")
            } else if let problem {
                InlineError(error: problem)
            }
        }
        // A container, so the identifier stays on the group: on the bare VStack it replaced the identifiers of
        // its children (the Clear button was exposed as "event.attend.picker", not "event.attend.clear").
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event.attend.picker")
    }

    @ViewBuilder private func choiceRow(_ o: AttendOption) -> some View {
        let selected = choice?.mode == o.mode
        let enabled = !busy && o.status != .cancelled
        Button { Task { await choose(o.mode) } } label: {
            HStack(spacing: OP.S.s) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(enabled ? OP.C.accent : OP.C.sub)
                    .imageScale(.large)
                    .accessibilityHidden(true)
                Text(L(o.mode.chooseKey)).font(OP.F.body).foregroundStyle(enabled ? OP.C.ink : OP.C.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("event.attend.choose.\(o.mode.rawValue)")
    }

    @ViewBuilder private func changesNotice(_ changes: [OptionChange]) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) {
            Label(L("attend.changed"), systemImage: "exclamationmark.triangle").font(OP.F.subBold).foregroundStyle(OP.C.amber)
            ForEach(Array(changes.enumerated()), id: \.offset) { _, c in
                Text(AttendRules.changeLine(c, zone: event.timezone)).font(OP.F.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(OP.S.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OP.C.bg3, in: RoundedRectangle(cornerRadius: OP.R.md))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("event.attend.changes")
    }

    // MARK: Loading and saving

    private func loadChoice() async {
        // A new session (sign-in, sign-out, another account) never sees the previous member's choice.
        choice = nil; stale = false; problem = nil
        guard app.isSignedIn, !event.attendOptions.isEmpty else { return }
        // Best effort: the options still show without the member's choice.
        if let c = try? await app.api.eventChoice(eventId: event.id) { choice = c }
    }

    /// Saves (or, with nil, clears) the member's private choice. A 409 shows the newer server copy instead.
    private func choose(_ mode: AttendMode?) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        guard !busy else { return }
        if let mode, choice?.mode == mode { return }
        busy = true; stale = false; problem = nil
        defer { busy = false }
        do {
            let r: ChoiceResult
            if let mode { r = try await app.api.setEventChoice(eventId: event.id, mode: mode, current: choice) }
            else { r = try await app.api.clearEventChoice(eventId: event.id, current: choice) }
            switch r {
            case .saved(let c): choice = c
            case .stale(let c): choice = c; stale = true
            }
        } catch is CancellationError {
        } catch {
            problem = error.asAPIError
        }
    }
}
