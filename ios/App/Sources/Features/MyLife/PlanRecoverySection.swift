import SwiftUI

/// Change recovery on iOS (OP-EVO-2026-12-08-01 §2.3): what changed at the source since you last looked, with the
/// source link, and the receipts of confirmed revised plans. Building and confirming a revised plan happens on the web
/// (digest-bound preview); this screen reads the same receipts. Nothing here works offline or writes to disk.
struct PlanRecoverySection: View {
    let planId: String
    let isOwner: Bool
    let revision: Int
    let offline: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var changes: [PlanSourceChange] = []
    @State private var receipts: [PlanRecoveryReceipt] = []
    @State private var working = false

    var body: some View {
        Group {
            if !changes.isEmpty {
                FormSection(L("recovery.since")) {
                    ForEach(changes) { c in changeRow(c) }
                    Button { Task { await markSeen() } } label: { Label(L("recovery.markSeen"), systemImage: "checkmark").frame(minHeight: OP.S.touch) }
                        .disabled(offline || working)
                    if isOwner {
                        Button { openURL(app.environment.web("/me/plans/\(planId)")) } label: {
                            Label(L("recovery.onWeb"), systemImage: "arrow.up.right.square").frame(minHeight: OP.S.touch)
                        }
                    }
                }
            }
            if !receipts.isEmpty {
                FormSection(L("recovery.receipts")) {
                    ForEach(receipts) { r in receiptRow(r) }
                }
            }
        }
        .task(id: "\(revision)-\(offline)-\(app.sessionEpoch)") { if !offline { await load() } }
    }

    private func changeRow(_ c: PlanSourceChange) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(c.title ?? "—").font(OP.F.body.weight(.semibold))
            Text(Lf("recovery.revisions", c.fromRevision, c.toRevision)).font(OP.F.caption).foregroundStyle(OP.C.sub)
            ForEach(c.changes, id: \.field) { ch in
                Text("\(Lk("recovery.field", ch.field)): \(Self.value(ch.field, ch.before)) → \(Self.value(ch.field, ch.after))").font(OP.F.sub)
            }
            if let s = c.sourceUrl, let u = URL(string: s), u.scheme == "https" {
                Button { openURL(u) } label: { Label(L("day.source"), systemImage: "arrow.up.right.square").font(OP.F.sub) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func receiptRow(_ r: PlanRecoveryReceipt) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(Lf("recovery.receiptLine", r.previousRevision, r.planRevision, L10n.dateTime(OPJSON.date(r.confirmedAt)))).font(OP.F.caption).foregroundStyle(OP.C.sub)
            if let b = r.buffer { Text(Lf("recovery.buffer", b.from, b.to)).font(OP.F.sub) }
            ForEach(r.replaced, id: \.itemId) { x in Text("\(x.fromTitle ?? "—") → \(x.toTitle)").font(OP.F.sub) }
            ForEach(Array(r.removedTitles.enumerated()), id: \.offset) { _, t in Text(Lf("recovery.removed", t ?? "—")).font(OP.F.sub) }
        }
        .accessibilityElement(children: .combine)
    }

    /// Display text for a changed field; times use the device's locale, and a moved map pin is not shown as coordinates.
    static func value(_ field: String, _ v: JSONValue?) -> String {
        guard let v, let s = v.stringValue ?? v.numberText else { return L("recovery.unknown") }
        if field == "starts_at" || field == "ends_at" { return L10n.dateTime(OPJSON.date(s)) }
        if field == "location" { return L("recovery.locationMoved") }
        if field == "status" && s == "cancelled" { return L("day.status.cancelled") }
        return s
    }

    private func load() async {
        async let c = try? app.api.planChanges(planId)
        async let r = try? app.api.planRecoveryReceipts(planId)
        let (cc, rr) = await (c, r)
        if let cc { changes = cc }
        if let rr { receipts = rr }
    }

    private func markSeen() async {
        working = true; defer { working = false }
        if (try? await app.api.markPlanChangesSeen(planId, itemIds: changes.map(\.itemId))) != nil { changes = [] }
    }
}

private extension JSONValue {
    var numberText: String? { if case .number(let n) = self { return n.rounded() == n ? String(Int(n)) : String(n) } else { return nil } }
}
