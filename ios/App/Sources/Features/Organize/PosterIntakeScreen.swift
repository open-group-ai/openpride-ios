import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Reads an event poster (photo) or PDF into a draft for Organizer Studio (`POST /api/v1/organize/extract`).
/// The app never creates or publishes an event: the organizer reviews the draft and continues on the web.
struct PosterIntakeScreen: View {
    @Environment(AppModel.self) private var app
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var busy = false
    @State private var error: APIError?
    @State private var result: ExtractResponse?
    @State private var safari: IdentifiableURL?
    @State private var copied = false

    var body: some View {
        MemberOnly {
            List {
                Section {
                    Text(L("intake.intro")).font(OP.F.body)
                    Text(L("organize.extract.fileHint")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                Section {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(L("intake.pickPhoto"), systemImage: "photo.on.rectangle")
                    }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityIdentifier("intake.photo")
                    Button { importing = true } label: { Label(L("intake.pickFile"), systemImage: "doc.richtext") }
                        .frame(minHeight: OP.S.touch)
                        .accessibilityIdentifier("intake.file")
                    if busy {
                        HStack(spacing: OP.S.s) { ProgressView(); Text(L("organize.extract.working")).font(OP.F.sub) }
                    }
                    if let error { InlineError(error: error) }
                }
                .disabled(busy)
                if let result { resultSections(result) }
            }
            .opReadableListWidth()
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task { await run { try await Self.preparePhoto(item) } }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { r in
                switch r {
                case .success(let url): Task { await run { try await Self.prepareFile(url) } }
                case .failure: break // cancelled or unreadable; nothing was sent
                }
            }
            .safariSheet($safari)
        }
        .navigationTitle(L("intake.title"))
        // Inline: the long title was truncated as a large title.
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func resultSections(_ r: ExtractResponse) -> some View {
        Section {
            if let f = r.file {
                Label(f.kind == "pdf" ? Lf("organize.extract.pdfRead %lld", f.pages ?? 0) : L("organize.extract.imageRead"), systemImage: "checkmark.shield")
                    .font(OP.F.sub)
            }
            let unsure = ExtractResponse.fields.filter(r.isUncertain).count
            if unsure > 0 {
                VStack(alignment: .leading, spacing: OP.S.xxs) {
                    Text(L("organize.extract.reviewTitle")).font(OP.F.bodyBold)
                    Text(Lf("organize.extract.reviewBody %lld", unsure)).font(OP.F.sub)
                }
                .padding(.vertical, OP.S.xxs)
                .accessibilityElement(children: .combine)
            } else {
                Text(L("intake.ready")).font(OP.F.sub)
            }
        }
        Section {
            ForEach(ExtractResponse.fields, id: \.self) { f in fieldRow(r, f) }
        } header: { FormHeader(L("organize.extract.evidenceTitle")) } footer: { FormFooter(L("organize.extract.evidenceHint")) }
        Section {
            Button { safari = IdentifiableURL(url: app.environment.web("/organize/events/new")) } label: {
                Label(L("intake.continue"), systemImage: "safari")
            }
            .buttonStyle(.opPrimary)
            .accessibilityHint(L("a11y.opensWebsite"))
            Button {
                UIPasteboard.general.string = r.clipboardText
                copied = true
            } label: { Label(copied ? L("intake.copied") : L("intake.copy"), systemImage: copied ? "checkmark" : "doc.on.doc") }
                .buttonStyle(.opSecondary)
        } footer: { FormFooter(L("intake.continueHint")) }
        .listRowBackground(Color.clear)
    }

    private func fieldRow(_ r: ExtractResponse, _ f: String) -> some View {
        let value = r.value(f)
        let unsure = r.isUncertain(f)
        return VStack(alignment: .leading, spacing: OP.S.xxs) {
            HStack(spacing: OP.S.xs) {
                Text(L("intake.field.\(f)")).font(OP.F.captionBold).foregroundStyle(OP.C.sub)
                Spacer(minLength: 0)
                if value == nil {
                    Badge(text: L("intake.missing"), systemImage: "questionmark.circle", tone: unsure ? .warning : .neutral)
                } else if unsure {
                    Badge(text: L("intake.check"), systemImage: "exclamationmark.triangle", tone: .warning)
                }
            }
            Text(value ?? "—").font(OP.F.body).foregroundStyle(value == nil ? OP.C.sub : OP.C.ink)
            if let q = r.quote(for: f) {
                Text("“\(q)”").font(OP.F.caption).italic().foregroundStyle(OP.C.sub)
            }
        }
        .padding(.vertical, OP.S.xxs)
        .accessibilityElement(children: .combine)
    }

    private func run(_ prepare: @escaping () async throws -> ExtractBody.File) async {
        busy = true; error = nil; result = nil; copied = false
        defer { busy = false; photo = nil }
        do {
            let file = try await prepare()
            result = try await app.api.extractEvent(file)
        } catch is CancellationError {
        } catch { self.error = error.asAPIError }
    }

    /// The photo is redrawn and JPEG-encoded off the main thread; the original (with its metadata) never leaves the device.
    private static func preparePhoto(_ item: PhotosPickerItem) async throws -> ExtractBody.File {
        guard let data = try await item.loadTransferable(type: Data.self) else { throw APIError.invalid("empty_file") }
        let jpeg = try await Task.detached(priority: .userInitiated) { try PosterEncoding.jpeg(fromImageData: data) }.value
        return ExtractBody.File(name: "poster.jpg", mime: "image/jpeg", dataBase64: jpeg.base64EncodedString())
    }

    private static func prepareFile(_ url: URL) async throws -> ExtractBody.File {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let isPDF = UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true
        let data = try await Task.detached(priority: .userInitiated) { () throws -> Data in
            let raw = try Data(contentsOf: url)
            return isPDF ? try PosterEncoding.pdf(raw) : try PosterEncoding.jpeg(fromImageData: raw)
        }.value
        return isPDF ? ExtractBody.File(name: "poster.pdf", mime: "application/pdf", dataBase64: data.base64EncodedString())
                     : ExtractBody.File(name: "poster.jpg", mime: "image/jpeg", dataBase64: data.base64EncodedString())
    }
}
