import SwiftUI

struct PostCard: View {
    @State var post: Post
    var showGroup: Bool
    /// Members of the post's group can react, vote and comment (server enforces it too).
    var canInteract: Bool = true
    var onChange: () -> Void = {}
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showComments = false
    @State private var showReport = false
    @State private var confirmBlock = false
    @State private var error: APIError?

    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            if typeSize.isAccessibilitySize {
                // Large text: name on its own line, badges and time below, so nothing breaks mid-word.
                HStack(alignment: .top, spacing: OP.S.xs) {
                    VStack(alignment: .leading, spacing: OP.S.xs) {
                        author
                        HStack(spacing: OP.S.xs) { badges }
                        time
                    }
                    Spacer(minLength: 0)
                    menu
                }
            } else {
                HStack(spacing: OP.S.s) {
                    InitialsAvatar(name: post.authorName ?? L("post.member"))
                    VStack(alignment: .leading, spacing: 2) {
                        author
                        time
                    }
                    badges
                    Spacer(minLength: 0)
                    menu
                }
            }
            if showGroup, let g = post.group {
                NavigationLink(value: Route.group(g.slug ?? g.id)) {
                    // Full-width 44pt row so the group is easy to hit; negative padding keeps the card compact.
                    Text(g.name).font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                        .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -OP.S.xs)
            }
            Text(post.body).font(OP.F.body).frame(maxWidth: .infinity, alignment: .leading)
            if let options = post.pollOptions, post.kind == "poll" { poll(options) }
            if let error { InlineError(error: error) }
            HStack(spacing: OP.S.l) {
                Button { Task { await react() } } label: {
                    Label("\(post.reactions ?? 0)", systemImage: post.reacted == true ? "heart.fill" : "heart")
                        .symbolEffect(.bounce, value: post.reacted == true)
                        .frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
                        .contentShape(Rectangle())
                }
                .sensoryFeedback(.selection, trigger: post.reacted == true)
                .foregroundStyle(post.reacted == true ? OP.C.accent : OP.C.sub)
                .accessibilityLabel(Lf("post.reactions %lld", post.reactions ?? 0))
                .accessibilityValue(post.reacted == true ? L("a11y.on") : L("a11y.off"))
                Button { showComments = true } label: {
                    Label("\(post.comments ?? 0)", systemImage: "bubble.left")
                        .frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(OP.C.sub)
                .accessibilityLabel(Lf("post.comments %lld", post.comments ?? 0))
            }
            .font(OP.F.subBold)
            .buttonStyle(.plain)
        }
        .opCard()
        .sheet(isPresented: $showComments) { CommentsSheet(post: post, canComment: canInteract) }
        .sheet(isPresented: $showReport) { ReportSheet(targetKind: "post", targetId: post.id) }
        .confirmationDialog(L("block.confirm.title"), isPresented: $confirmBlock, titleVisibility: .visible) {
            Button(L("block.action"), role: .destructive) { Task { await block() } }
        } message: { Text(L("block.confirm.message")) }
    }

    private var author: some View { Text(post.authorName ?? L("post.member")).font(OP.F.subBold) }
    private var time: some View { Text(L10n.relative(post.createdAt)).font(OP.F.caption).foregroundStyle(OP.C.sub).fixedSize() }
    @ViewBuilder private var badges: some View {
        if post.kind == "announcement" { Badge(text: L("post.announcement"), systemImage: "megaphone", tone: .accent).fixedSize() }
        if post.isDemo == true { DemoBadge().fixedSize() }
    }

    private var menu: some View {
        Menu {
            Button { showReport = true } label: { Label(L("report.action"), systemImage: "flag") }
            if app.isSignedIn, let a = post.authorId, a != app.user?.id {
                Button(role: .destructive) { confirmBlock = true } label: { Label(L("block.action"), systemImage: "hand.raised") }
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: OP.S.touch, height: OP.S.touch).contentShape(Rectangle())
        }
        .foregroundStyle(OP.C.sub)
        .accessibilityLabel(L("post.more"))
    }

    @ViewBuilder private func poll(_ options: [String]) -> some View {
        let total = max(post.totalVotes, 1)
        VStack(spacing: OP.S.xs) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, opt in
                let n = post.votes(for: i)
                Button { Task { await vote(i) } } label: {
                    HStack {
                        Text(opt).font(OP.F.sub)
                        Spacer()
                        if post.myVote == i { Image(systemName: "checkmark.circle.fill").foregroundStyle(OP.C.accent) }
                        Text("\(n)").font(OP.F.subBold)
                    }
                    .padding(.horizontal, OP.S.s)
                    .frame(minHeight: OP.S.touch)
                    .background(alignment: .leading) {
                        GeometryReader { geo in
                            OP.C.accentSoft.frame(width: geo.size.width * CGFloat(n) / CGFloat(total))
                        }
                    }
                    .background(OP.C.bg2)
                    .clipShape(RoundedRectangle(cornerRadius: OP.R.sm))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(opt), \(Lf("poll.votes %lld", n))")
                .accessibilityAddTraits(post.myVote == i ? [.isSelected] : [])
            }
        }
    }

    private func react() async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        error = nil
        do {
            let reacted = try await app.api.react(postId: post.id)
            post.reactions = max(0, (post.reactions ?? 0) + (reacted ? 1 : -1))
            post.reacted = reacted
        } catch { self.error = error.asAPIError }
    }

    private func vote(_ i: Int) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        error = nil
        do { try await app.api.vote(postId: post.id, option: i); onChange() } catch { self.error = error.asAPIError }
    }

    private func block() async {
        guard let a = post.authorId else { return }
        error = nil
        do { try await app.api.block(userId: a); onChange() } catch { self.error = error.asAPIError }
    }
}

struct CommentsSheet: View {
    let post: Post
    let canComment: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState<[Comment]> = .idle
    @State private var text = ""
    @State private var sending = false
    @State private var error: APIError?
    @State private var reportTarget: Comment?

    var body: some View {
        NavigationStack {
            List {
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("comments.empty"), emptyIcon: "bubble.left", retry: load) { list in
                    ForEach(list) { c in
                        VStack(alignment: .leading, spacing: OP.S.xxs) {
                            HStack {
                                InitialsAvatar(name: c.authorName ?? L("post.member"), size: 28)
                                Text(c.authorName ?? L("post.member")).font(OP.F.subBold)
                                Spacer()
                                Text(L10n.relative(c.createdAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                            }
                            Text(c.body).font(OP.F.body)
                        }
                        .swipeActions { Button(L("report.action")) { reportTarget = c }.tint(OP.C.amber) }
                        .contextMenu { Button { reportTarget = c } label: { Label(L("report.action"), systemImage: "flag") } }
                    }
                }
            }
            .opReadableListWidth()
            .listStyle(.plain)
            .safeAreaInset(edge: .bottom) {
                if app.isSignedIn && canComment {
                    VStack(spacing: OP.S.xs) {
                        if let error { InlineError(error: error) }
                        HStack {
                            TextField(L("comments.placeholder"), text: $text, prompt: .opPrompt(L("comments.placeholder")), axis: .vertical).modifier(FieldStyle())
                            Button { Task { await send() } } label: {
                                Image(systemName: "paperplane.fill").frame(width: OP.S.touch, height: OP.S.touch)
                            }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                            .accessibilityLabel(L("comments.send"))
                        }
                    }
                    .padding(OP.S.s)
                    .background(.bar)
                } else if !app.isSignedIn {
                    Button(L("comments.signIn")) { dismiss(); app.presentSignIn() }.buttonStyle(.opSecondary).padding(OP.S.s).background(.bar)
                }
            }
            .navigationTitle(L("comments.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("common.close")) { dismiss() } } }
            .task { await load() }
            .sheet(item: $reportTarget) { c in ReportSheet(targetKind: "comment", targetId: c.id) }
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.comments(postId: post.id)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }

    private func send() async {
        sending = true; error = nil; defer { sending = false }
        do {
            try await app.api.addComment(postId: post.id, body: text.trimmingCharacters(in: .whitespacesAndNewlines))
            text = ""
            await load()
        } catch { self.error = error.asAPIError }
    }
}

struct PostComposer: View {
    let groupId: String
    var onPosted: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isPoll = false
    @State private var options = ["", ""]
    @State private var sending = false
    @State private var error: APIError?

    private var validOptions: [String] { options.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && (!isPoll || validOptions.count >= 2)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("composer.placeholder"), text: $text, prompt: .opPrompt(L("composer.placeholder")), axis: .vertical).lineLimit(4...10)
                }
                Section {
                    Toggle(L("composer.poll"), isOn: $isPoll).tint(OP.C.accent)
                    if isPoll {
                        ForEach(options.indices, id: \.self) { i in
                            TextField(Lf("composer.option %lld", i + 1), text: $options[i], prompt: .opPrompt(Lf("composer.option %lld", i + 1)))
                        }
                        if options.count < 6 { Button(L("composer.addOption")) { options.append("") } }
                    }
                }
                if let error { Section { InlineError(error: error) } }
                Section { Text(L("composer.guidelines")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            }
            .navigationTitle(L("group.post"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("composer.publish")) { Task { await send() } }.disabled(!canSend)
                }
            }
        }
    }

    private func send() async {
        sending = true; error = nil; defer { sending = false }
        do {
            try await app.api.createPost(groupId: groupId, body: text.trimmingCharacters(in: .whitespacesAndNewlines), pollOptions: isPoll ? validOptions : nil)
            onPosted(); dismiss()
        } catch { self.error = error.asAPIError }
    }
}
