import SwiftUI

struct AuthorBlogView: View {
    let username: String
    private let showsOwnerTools: Bool

    @State private var tab: AuthorTab
    @State private var notes: NotesViewModel
    @State private var viewingAvatar: AvatarTarget?
    @State private var reposts: NotesViewModel
    @State private var replies: ProfilePager<ProfileReplies.Item>
    @State private var media: ProfilePager<ProfileMedia.Item>
    @State private var composingNote = false
    @State private var notesPosted = 0

    @State private var phase: LoadState<PublicPostListView> = .idle
    @State private var series: [SeriesListItem] = []
    /// 이 작가가 공개로 엮은 컬렉션 — 큐레이션을 프로필 표면으로. 미로그인도 목록은 본다.
    @State private var collections: [CollectionSummary] = []
    /// 미로그인이 컬렉션을 누르면 — 상세는 인증 면이라 로그인으로 잇는다(막다른 길 금지).
    @State private var showCollectionLogin = false
    /// 작가 로드 때 한 번 받아 두는 follow status — 헤더의 팔로우 버튼·카운트 링크가 공유한다(중복 GET 제거).
    @State private var followStatus: InteractionsAPI.FollowStatus?
    @ScaledMetric(relativeTo: .title3) private var lockSize: CGFloat = 13
    @State private var following = false
    @State private var repostsHidden: Bool?
    @State private var muteStatus: InteractionsAPI.MuteStatus?
    @State private var muting = false
    @State private var addingToList = false
    @State private var invitingToRoom = false
    @State private var showNavTitle = false
    @State private var showReport = false
    @State private var showBlockConfirm = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition()
    @State private var onScreen = false
    /// "명함" 버튼 라벨 — 사다리에 딱 맞는 롤이 없어 크기 보존 + Dynamic Type.
    @ScaledMetric(relativeTo: .headline) private var cardLabelSize: CGFloat = 14

    init(username: String, initialTab: AuthorTab = .posts, showsOwnerTools: Bool = false) {
        self.username = username
        self.showsOwnerTools = showsOwnerTools
        _tab = State(initialValue: initialTab)
        _notes = State(initialValue: NotesViewModel(author: username))
        _reposts = State(initialValue: NotesViewModel(repostsBy: username))
        _replies = State(initialValue: .replies(of: username))
        _media = State(initialValue: .media(of: username))
    }

    /// 로드된 작가 id — 신고 대상. 내가 아닐 때만 신고를 노출한다.
    private var author: Author? {
        if case .loaded(let view) = phase { return view.author }
        return nil
    }
    private var isOwnAuthor: Bool {
        guard let myId = AuthStore.shared.me?.id, let author else { return false }
        return author.id == myId
    }
    private var ownerToolsShown: Bool { showsOwnerTools && isOwnAuthor }
    private var followerAdjust: Int64 {
        (following ? 1 : 0) - (followStatus?.following == true ? 1 : 0)
    }

    private var ownerTools: some View {
        (dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))) {
            Button {
                TabRouter.shared.openStudio()
            } label: {
                ownerToolLabel("스튜디오")
            }
            .buttonStyle(.plain)
            .glassCapsule(prominent: false)
            .accessibilityIdentifier("account.studio")
            NavigationLink(value: Route.account(.library)) {
                ownerToolLabel("서재")
            }
            .buttonStyle(.plain)
            .glassCapsule(prominent: false)
            .accessibilityIdentifier("account.library")
            NavigationLink(value: Route.businessCard(username: username)) {
                ownerToolLabel("명함")
            }
            .buttonStyle(.plain)
            .glassCapsule(prominent: false)
            .accessibilityIdentifier("author.card")
        }
    }

    private func ownerToolLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: cardLabelSize, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Capsule())
    }
    private var tabs: [AuthorTab] {
        var all: [AuthorTab] = [.posts, .notes, .replies, .media, .reposts]
        if !series.isEmpty { all.append(.series) }
        if !collections.isEmpty { all.append(.collections) }
        return all
    }
    private var shownTab: AuthorTab { tabs.contains(tab) ? tab : .posts }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                switch phase {
                case .idle, .loading:
                    KurlLoadingMark()
                        .frame(maxWidth: .infinity, minHeight: 320)
                case .failed(let message):
                    ErrorState(message: message, retry: { Task { await load() } })
                        .padding(.top, 80)
                    if showsOwnerTools {
                        OfflineCopiesLink().padding(.top, 20)
                    }
                case .loaded(let view):
                    content(view)
                }
            }
            .frame(maxWidth: Metrics.readingColumn)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.gutter)
        }
        .scrollPosition($position)
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .onTabReselect(TabRouter.accountTab) {
            guard showsOwnerTools, onScreen else { return }
            withAnimation(reduceMotion ? nil : Motion.move) { position.scrollTo(edge: .top) }
        }
        .swipeSelects(tabs, selection: Binding(get: { shownTab }, set: { tab = $0 }))
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(Palette.readingBg)
        .reservesTabBarSpace()
        .overlay(alignment: .top) {
            if showNavTitle {
                Color.clear
                    .frame(height: 1)
                    .background(alignment: .bottom) {
                        Palette.readingBg.ignoresSafeArea(edges: .top)
                    }
                    .transition(.opacity)
            }
        }
        // 계정 탭 루트로 임베드됐을 때만 탭바 숨김을 몬다 — 환경에 손잡이가 있을 때만
        // 동작하고(스레드식), 작가 프로필로 푸시될 땐 env 가 nil 이라 조용하다(탭 루트 전용).
        .tracksTabBarVisibility()
        .noteTextLinks()
        // 헤더를 지나면 작가 이름이 내비바로 스민다 — 상단 중복 제거(태그·글 상세와 같은 결).
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 64
        } action: { _, passed in
            withAnimation(reduceMotion ? nil : Motion.micro) { showNavTitle = passed }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(username)
                    .typeScale(.titleSmall)
                    .opacity(showNavTitle ? 1 : 0)
            }
            if let author, !isOwnAuthor {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if RoomInviteEntry.shows(
                            for: author, me: AuthStore.shared.me?.id,
                            blocked: BlockStore.shared.isBlocked(id: author.id)) {
                            Button {
                                invitingToRoom = true
                            } label: {
                                Label("방에 초대", systemImage: "person.badge.plus")
                            }
                        }
                        if AuthStore.shared.isSignedIn {
                            Button {
                                addingToList = true
                            } label: {
                                Label("리스트에 추가…", systemImage: "list.bullet")
                            }
                        }
                        if let hidden = repostsHidden {
                            Button {
                                Task { await setRepostsHidden(!hidden) }
                            } label: {
                                Label(
                                    hidden ? "리포스트 다시 보기" : "리포스트 숨기기",
                                    systemImage: hidden ? "eye" : "eye.slash")
                            }
                        }
                        if let muteStatus {
                            if muteStatus.muted {
                                Button {
                                    Task { await unmute() }
                                } label: {
                                    Label("뮤트 해제", systemImage: "speaker.wave.2")
                                }
                            } else {
                                Button { muting = true } label: {
                                    Label("뮤트…", systemImage: "speaker.slash")
                                }
                            }
                        }
                        if BlockStore.shared.isBlocked(id: author.id) {
                            Button {
                                Task {
                                    await BlockStore.shared.unblockAndAnnounce(
                                        id: author.id, username: author.username)
                                }
                            } label: {
                                Label("차단 해제", systemImage: "hand.raised.slash")
                            }
                        } else {
                            Button(role: .destructive) { showBlockConfirm = true } label: {
                                Label("차단", systemImage: "hand.raised")
                            }
                        }
                        Button(role: .destructive) { showReport = true } label: {
                            Label("신고", systemImage: "flag")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .tint(.primary)
                    .accessibilityLabel("더 보기")
                    .id(author.id)
                }
            }
        }
        .loginPrompt(isPresented: $showCollectionLogin, message: "컬렉션을 열려면 로그인하세요")
        .sheet(isPresented: $addingToList) {
            NoteListMembershipSheet(username: username)
        }
        .sheet(isPresented: $invitingToRoom) {
            if let author { RoomChooserSheet(person: RoomPerson(author)) }
        }
        .sheet(isPresented: $muting) {
            MuteSheet(username: username) { status in
                muteStatus = status
                NoteFeedPreferences.shared.mutesChanged()
            }
        }
        .reportDialog(isPresented: $showReport, subjectType: "USER", subjectId: author?.id ?? 0)
        .blockDialog(
            isPresented: $showBlockConfirm,
            username: author?.username ?? "", userId: author?.id ?? 0)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarRole(.editor)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
            await BlockStore.shared.hydrateIfNeeded()
        }
        .brandRefreshable {
            await load()
            if shownTab == .notes { await notes.reload() }
            if shownTab == .replies { await replies.reload() }
            if shownTab == .media { await media.reload() }
            if shownTab == .reposts { await reposts.reload() }
        }
        .task(id: shownTab) {
            if shownTab == .notes, case .idle = notes.phase { await notes.reload() }
            if shownTab == .replies, case .idle = replies.phase { await replies.reload() }
            if shownTab == .media, case .idle = media.phase { await media.reload() }
            if shownTab == .reposts, case .idle = reposts.phase { await reposts.reload() }
        }
        .sheet(isPresented: $composingNote) {
            NoteComposeSheet(mode: .new(quote: nil, inReplyToId: nil)) { note in
                notes.inserted(note)
                notesPosted += 1
            }
        }
        .sensoryFeedback(.success, trigger: notesPosted)
        .fullScreenCover(item: $viewingAvatar) { target in
            AvatarViewer(url: target.url, name: username)
        }
        // 계정 탭은 상주 임베드라 세션 내내 살아 있다 — 앱 복귀 때 내 블로그를 조용히
        // 갱신해 발행·프로필 수정이 묵지 않게(남의 페이지는 당겨서 새로고침으로 충분).
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, case .loaded = phase,
               AuthStore.shared.me?.username == username {
                Task { await load() }
            }
        }
    }

    @ViewBuilder
    private func content(_ view: PublicPostListView) -> some View {
        // 정체 헤더 = 작가 랜딩 마스트헤드(태그·시리즈와 같은 family — eyebrow + 히어로).
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                if let avatar = view.author.avatarUrl.flatMap(URL.init(string:)) {
                    Button { viewingAvatar = AvatarTarget(url: avatar) } label: {
                        AvatarView(author: view.author, size: 76)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("프로필 사진 크게 보기")
                    .accessibilityIdentifier("author.avatar")
                } else {
                    AvatarView(author: view.author, size: 76)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(view.author.shownName)
                            .typeScale(.name)
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        if followStatus?.locked == true {
                            Image(systemName: "lock.fill")
                                .font(.system(size: lockSize, weight: .semibold))
                                .foregroundStyle(Palette.secondary)
                                .accessibilityLabel("팔로우를 직접 승인하는 계정")
                                .accessibilityIdentifier("author.locked")
                        }
                    }
                    if view.author.hasDisplayName {
                        Text(verbatim: "@\(view.author.username)")
                            .typeScale(.meta)
                            .foregroundStyle(Palette.secondary)
                    }
                    HStack(spacing: 6) {
                        Text("글 \(view.posts.count)")
                        if !series.isEmpty {
                            Text("·").foregroundStyle(Palette.faint)
                            Text("시리즈 \(series.count)")
                        }
                    }
                    .typeScale(.meta)
                    .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
            }
            if let bio = view.author.bio, !bio.isEmpty {
                Text(bio)
                    .typeScale(.lede)
                    .foregroundStyle(Palette.secondary)
                    .padding(.top, 12)
            }
            (dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HeaderActionsLayout(spacing: 10))) {
                if isOwnAuthor {
                    FollowCountsLink(username: view.author.username, initialStatus: followStatus)
                } else {
                    if gate(view) == .open {
                        FollowButton(
                            username: view.author.username, showCount: false, initialStatus: followStatus,
                            showsBell: true
                        ) { now in
                            guard now != following else { return }
                            following = now
                            Task { await loadRepostVisibility() }
                        }
                    }
                    FollowCountsLink(
                        username: view.author.username, initialStatus: followStatus, removedWhenHidden: true,
                        followerAdjust: followerAdjust)
                }
                if !ownerToolsShown {
                    NavigationLink(value: Route.businessCard(username: username)) {
                        HStack(spacing: 5) {
                            Text("명함")
                                .font(.system(size: cardLabelSize, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassCapsule(prominent: false)
                    .accessibilityIdentifier("author.card")
                }
            }
            .padding(.top, 14)
            if ownerToolsShown {
                ownerTools
                    .padding(.top, 12)
            }
        }
        .padding(.vertical, 18)

        Section {
            switch gate(view) {
            case .blockedByViewer:
                FeedPlaceholder(
                    title: "차단한 사용자예요",
                    actionTitle: "차단 해제",
                    action: { Task { await unblock(view.author) } }
                )
                .padding(.top, 24)
                .padding(.bottom, 8)
                .accessibilityIdentifier("author.blockedByViewer")
            case .blocksViewer:
                FeedPlaceholder(title: "이 사용자의 글을 볼 수 없어요")
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("author.blocksViewer")
            case .open:
                switch shownTab {
                case .posts: postsTab(view)
                case .notes: notesTab
                case .replies: repliesTab
                case .media: mediaTab
                case .reposts: repostsTab
                case .series: seriesTab
                case .collections: collectionsTab
                }
            }
            Color.clear.frame(height: 40)
        } header: {
            ContentTabBar(
                tabs: tabs, selection: Binding(get: { shownTab }, set: { tab = $0 }), label: \.label,
                identifier: { "author.tab.\($0.key)" },
                background: Palette.readingBg)
        }
    }

    @ViewBuilder
    private func postsTab(_ view: PublicPostListView) -> some View {
        if view.posts.isEmpty {
            // 0편 = 빈 공간 대신 자리표 — 내 페이지면 글쓰기로, 남의 페이지면 그냥 안내.
            if isOwnAuthor {
                FeedPlaceholder(
                    title: "아직 발행한 글이 없어요",
                    actionTitle: "글쓰기",
                    action: { TabRouter.shared.openStudio(compose: true) }
                )
                .padding(.top, 24)
                .padding(.bottom, 8)
            } else {
                FeedPlaceholder(
                    title: "아직 발행한 글이 없어요",
                    actionTitle: "피드에서 읽을 글 찾기",
                    action: { TabRouter.shared.switchTo(TabRouter.homeTab, reduceMotion: reduceMotion) }
                )
                .padding(.top, 24)
                .padding(.bottom, 8)
            }
        } else {
            // 작가 글 목록 = 카탈로그(작가의 책장) — 카드가 아니라 깔끔한 글 행(PostRow).
            LazyVStack(spacing: 0) {
                ForEach(Array(view.posts.enumerated()), id: \.element.id) { index, post in
                    NavigationLink(value: Route.post(username: username, slug: post.slug)) {
                        PostRow(item: post)
                    }
                    .buttonStyle(RowButtonStyle())
                    .modifier(QuietAppear(index: index))
                    if index < view.posts.count - 1 { Hairline() }
                }
            }
        }
    }

    @ViewBuilder
    private var notesTab: some View {
        switch notes.phase {
        case .idle, .loading:
            NoteSkeleton()
        case .failed(let message):
            ErrorState(message: message, retry: { Task { await notes.reload() } })
                .padding(.top, 48)
        case .loaded:
            if notes.items.isEmpty {
                if isOwnAuthor {
                    FeedPlaceholder(
                        title: "아직 노트가 없어요",
                        actionTitle: "첫 노트 쓰기",
                        action: { composingNote = true }
                    )
                    .padding(.top, 24)
                } else {
                    FeedPlaceholder(
                        title: "아직 노트가 없어요",
                        actionTitle: "노트 둘러보기",
                        action: { TabRouter.shared.selection = TabRouter.homeTab }
                    )
                    .padding(.top, 24)
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(notes.items.enumerated()), id: \.element.id) { index, note in
                        NoteFeedItem(
                            note: note,
                            onChange: { changed in
                                let repins = changed.pinned != note.pinned
                                notes.replaced(changed)
                                if repins { Task { await notes.reload() } }
                            },
                            onDelete: { notes.removed($0) },
                            onQuoted: isOwnAuthor ? { notes.inserted($0) } : nil,
                            showsPin: true
                        )
                        .modifier(QuietAppear(index: index))
                        .task { await notes.loadMoreIfNeeded(current: note) }
                        if index < notes.items.count - 1 { Hairline().padding(.horizontal, -Metrics.gutter) }
                    }
                    LoadMoreTail(loading: notes.isLoadingMore, failed: notes.loadMoreFailed) {
                        Task { await notes.retryLoadMore() }
                    }
                }
                .environment(\.noteFilterContext, notes.filterContext)
            }
        }
    }

    @ViewBuilder
    private var repliesTab: some View {
        switch replies.phase {
        case .idle, .loading:
            NoteSkeleton()
        case .failed(let message):
            ErrorState(message: message, retry: { Task { await replies.reload() } })
                .padding(.top, 48)
        case .loaded:
            let shown = replies.items.filter {
                NoteFilterStore.shared.verdict(for: $0.note, in: .account) != .hide
            }
            if shown.isEmpty {
                FeedPlaceholder(title: "아직 단 답글이 없어요")
                    .padding(.top, 24)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                        NoteFeedItem(
                            note: item.note,
                            onChange: { replies.replace(.init(note: $0, replyingTo: item.replyingTo)) },
                            onDelete: { id in replies.remove { $0.id == id } },
                            replyHeader: ReplyHeader(item.replyingTo)
                        )
                        .modifier(QuietAppear(index: index))
                        .task { await replies.loadMoreIfNeeded(current: item) }
                        if index < shown.count - 1 { Hairline().padding(.horizontal, -Metrics.gutter) }
                    }
                    LoadMoreTail(loading: replies.isLoadingMore, failed: replies.loadMoreFailed) {
                        Task { await replies.retryLoadMore() }
                    }
                }
                .environment(\.noteFilterContext, .account)
            }
        }
    }

    @ViewBuilder
    private var mediaTab: some View {
        switch media.phase {
        case .idle, .loading:
            KurlLoadingMark()
                .frame(maxWidth: .infinity, minHeight: 200)
        case .failed(let message):
            ErrorState(message: message, retry: { Task { await media.reload() } })
                .padding(.top, 48)
        case .loaded:
            if media.items.isEmpty {
                FeedPlaceholder(title: "아직 올린 사진이 없어요")
                    .padding(.top, 24)
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3),
                    spacing: 2
                ) {
                    ForEach(media.items) { item in
                        ProfileMediaCell(item: item)
                            .task { await media.loadMoreIfNeeded(current: item) }
                    }
                }
                .padding(.top, 2)
                .accessibilityIdentifier("profile.media.grid")
                LoadMoreTail(loading: media.isLoadingMore, failed: media.loadMoreFailed) {
                    Task { await media.retryLoadMore() }
                }
            }
        }
    }

    @ViewBuilder
    private var repostsTab: some View {
        switch reposts.phase {
        case .idle, .loading:
            NoteSkeleton()
        case .failed(let message):
            ErrorState(message: message, retry: { Task { await reposts.reload() } })
                .padding(.top, 48)
        case .loaded:
            if reposts.items.isEmpty {
                FeedPlaceholder(
                    title: "아직 리포스트가 없어요",
                    actionTitle: "노트 둘러보기",
                    action: { TabRouter.shared.selection = TabRouter.homeTab }
                )
                .padding(.top, 24)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(reposts.items.enumerated()), id: \.element.id) { index, note in
                        NoteFeedItem(
                            note: note,
                            onChange: { reposts.replaced($0) },
                            onDelete: { reposts.removed($0) },
                            repostedBy: username
                        )
                        .modifier(QuietAppear(index: index))
                        .task { await reposts.loadMoreIfNeeded(current: note) }
                        if index < reposts.items.count - 1 { Hairline().padding(.horizontal, -Metrics.gutter) }
                    }
                    LoadMoreTail(loading: reposts.isLoadingMore, failed: reposts.loadMoreFailed) {
                        Task { await reposts.retryLoadMore() }
                    }
                }
                .environment(\.noteFilterContext, reposts.filterContext)
            }
        }
    }

    private var seriesTab: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                NavigationLink(value: Route.series(username: username, slug: item.slug)) {
                    catalogRow(title: item.title, detail: Text("\(item.episodeCount)편"), systemImage: nil)
                }
                .buttonStyle(RowButtonStyle())
                .modifier(QuietAppear(index: index))
                if index < series.count - 1 { Hairline() }
            }
        }
    }

    // 공개 컬렉션 — 상세는 인증 면이라 미로그인 탭은 로그인으로 잇는다(막다른 길 금지).
    private var collectionsTab: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(collections.enumerated()), id: \.element.id) { index, item in
                let row = catalogRow(
                    title: item.title,
                    detail: item.isOrdered
                        ? Text("순서대로 읽기") + Text(verbatim: " · ") + Text("\(item.count)개")
                        : Text("\(item.count)개"),
                    systemImage: "folder")
                Group {
                    if AuthStore.shared.isSignedIn {
                        NavigationLink(value: Route.collection(id: item.id)) { row }
                    } else {
                        Button { showCollectionLogin = true } label: { row }
                    }
                }
                .buttonStyle(RowButtonStyle())
                .modifier(QuietAppear(index: index))
                if index < collections.count - 1 { Hairline() }
            }
        }
    }

    private func catalogRow(title: String, detail: Text, systemImage: String?) -> some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .typeScale(.titleSmall)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                detail
                    .typeScale(.meta)
                    .foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.faint)
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func gate(_ view: PublicPostListView) -> AuthorBlockGate {
        AuthorBlockGate.of(view, blockedHere: BlockStore.shared.isBlocked(id: view.author.id))
    }

    private func unblock(_ author: Author) async {
        guard await BlockStore.shared.unblockAndAnnounce(id: author.id, username: author.username) else { return }
        await load()
    }

    private func load() async {
        // 이미 로드된 화면은 유지한 채 조용히 다시 받는다 — 당겨서 새로고침·재방문·복귀.
        if case .loaded = phase {} else { phase = .loading }
        do {
            // 글·시리즈를 병렬로 받아 한 호흡에 반영 — 시리즈 레일이 뒤늦게 끼어들며
            // 글 목록을 밀어내지 않고, 첫 페인트도 직렬 왕복만큼 빨라진다.
            async let viewReq = BlogAPI.authorPosts(username: username)
            async let seriesReq = BlogAPI.authorSeries(username: username)
            // 공개 컬렉션도 같은 호흡에 — 실패해도(없거나 오류) 조용히 빈 채로 두고 나머지를 그린다.
            async let collectionsReq = CollectionsAPI.publicByUsername(username)
            // 본인 페이지는 팔로우 표면이 안 떠 status 가 필요 없다 — 그 외에만 한 번 받아 두 컴포넌트에 시드.
            if AuthStore.shared.me?.username != username {
                async let statusReq = InteractionsAPI.followStatus(username: username)
                followStatus = try? await statusReq
                following = followStatus?.following ?? false
            }
            let view = try await viewReq
            series = (try? await seriesReq)?.series ?? series
            collections = (try? await collectionsReq) ?? collections
            phase = .loaded(view)
            await loadRepostVisibility()
            await loadMuteStatus()
        } catch {
            // 보이던 화면을 에러로 대체하지 않는다 — 비었을 때만 실패 표시.
            if case .loaded = phase { return }
            phase = .failed((error as? APIError)?.localizedDescription ?? error.localizedDescription)
        }
    }
}

extension AuthorBlogView {
    fileprivate func loadRepostVisibility() async {
        guard AuthStore.shared.isSignedIn, following else {
            repostsHidden = nil
            return
        }
        repostsHidden = (try? await NoteAPI.repostVisibility(of: username))?.hidden
    }

    fileprivate func loadMuteStatus() async {
        guard AuthStore.shared.isSignedIn, AuthStore.shared.me?.username != username else {
            muteStatus = nil
            return
        }
        muteStatus = try? await InteractionsAPI.muteStatus(username: username)
    }

    fileprivate func unmute() async {
        do {
            try await InteractionsAPI.unmute(username: username)
            muteStatus = InteractionsAPI.MuteStatus(muted: false, notifications: false, expiresAt: nil)
            NoteFeedPreferences.shared.mutesChanged()
            ToastCenter.shared.show(String(localized: "뮤트를 해제했어요"))
        } catch {
            ToastCenter.shared.show(String(localized: "해제하지 못했어요"))
        }
    }

    fileprivate func setRepostsHidden(_ hidden: Bool) async {
        let before = repostsHidden
        repostsHidden = hidden
        do {
            repostsHidden = try await NoteAPI.setRepostsHidden(of: username, hidden: hidden).hidden
            NoteFeedPreferences.shared.followingFeedChanged()
            ToastCenter.shared.show(
                hidden
                    ? String(localized: "팔로잉 피드에서 \(username)님의 리포스트를 숨겨요")
                    : String(localized: "\(username)님의 리포스트를 다시 보여 줘요"))
        } catch {
            repostsHidden = before
            ToastCenter.shared.show(String(localized: "설정을 바꾸지 못했어요"))
        }
    }
}

/// 작가 페이지 탭 내용 자리에 무엇을 보일지. 이 기기에서 방금 막은 차단(BlockStore)은 서버 플래그보다 먼저 반영한다.
enum AuthorBlockGate: Equatable {
    case open, blockedByViewer, blocksViewer

    static func of(_ view: PublicPostListView, blockedHere: Bool) -> AuthorBlockGate {
        if blockedHere || view.blockedByViewer == true { return .blockedByViewer }
        if view.blocksViewer == true { return .blocksViewer }
        return .open
    }
}

enum AuthorTab: Hashable {
    case posts, notes, replies, media, reposts, series, collections

    var label: LocalizedStringKey {
        switch self {
        case .posts: "글"
        case .notes: "노트"
        case .replies: "tab.replies"
        case .media: "미디어"
        case .reposts: "tab.reposts"
        case .series: "시리즈"
        case .collections: "heading.collections"
        }
    }

    var key: String {
        switch self {
        case .posts: "posts"
        case .notes: "notes"
        case .replies: "replies"
        case .media: "media"
        case .reposts: "reposts"
        case .series: "series"
        case .collections: "collections"
        }
    }
}

/// [앞][가운데…][뒤] 한 줄, 폭이 모자라면 가운데를(없으면 뒤를) 둘째 줄로 내린다. ViewThatFits 는 후보마다
/// 서브뷰를 따로 만들어 팔로우 버튼 상태가 갈라지므로, 한 벌을 자리만 옮겨 놓는다.
struct HeaderActionsLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        Self.arrange(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: proposal.width, spacing: spacing).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = Self.arrange(
            sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: bounds.width, spacing: spacing
        ).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    static func arrange(sizes: [CGSize], width: CGFloat?, spacing: CGFloat) -> (frames: [CGRect], size: CGSize) {
        guard sizes.count > 1, let lead = sizes.first, let trail = sizes.last else {
            return (sizes.map { CGRect(origin: .zero, size: $0) }, sizes.first ?? .zero)
        }
        let middle = Array(sizes.dropFirst().dropLast())
        let shown = middle.filter { $0.width > 0 }
        let oneRow = lead.width + shown.reduce(0) { $0 + spacing + $1.width } + spacing + trail.width
        let available = width.flatMap { $0.isFinite ? $0 : nil } ?? oneRow

        if oneRow <= available {
            let height = sizes.map(\.height).max() ?? 0
            var frames: [CGRect] = []
            var x: CGFloat = 0
            for size in sizes.dropLast() {
                frames.append(CGRect(x: x, y: (height - size.height) / 2, width: size.width, height: size.height))
                if size.width > 0 { x += size.width + spacing }
            }
            frames.append(CGRect(
                x: available - trail.width, y: (height - trail.height) / 2, width: trail.width, height: trail.height))
            return (frames, CGSize(width: available, height: height))
        }

        if shown.isEmpty {
            var frames = [CGRect(x: 0, y: 0, width: min(lead.width, available), height: lead.height)]
            frames += middle.map { _ in CGRect.zero }
            let trailY = lead.height + spacing
            frames.append(CGRect(x: available - trail.width, y: trailY, width: trail.width, height: trail.height))
            return (frames, CGSize(width: available, height: trailY + trail.height))
        }

        let top = max(lead.height, trail.height)
        let bottom = shown.map(\.height).max() ?? 0
        let bottomY = top + spacing
        var frames = [CGRect(x: 0, y: (top - lead.height) / 2, width: lead.width, height: lead.height)]
        var x: CGFloat = 0
        for size in middle {
            let width = min(size.width, max(0, available - x))
            frames.append(CGRect(x: x, y: bottomY + (bottom - size.height) / 2, width: width, height: size.height))
            if size.width > 0 { x += width + spacing }
        }
        frames.append(CGRect(
            x: available - trail.width, y: (top - trail.height) / 2, width: trail.width, height: trail.height))
        return (frames, CGSize(width: available, height: bottomY + bottom))
    }
}

private struct AvatarTarget: Identifiable {
    let url: URL
    var id: URL { url }
}

/// 프로필 사진 크게 보기 — 어두운 막 위 큰 원(웹과 같은 문법). 바깥을 누르거나 닫기로 닫는다.
private struct AvatarViewer: View {
    let url: URL
    let name: String
    @State private var appeared = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width * 0.8, 360)
            ZStack {
                Color.black.opacity(0.85)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }
                RemoteImage(url: url, maxPixel: 720) { phase in
                    Palette.hairline.overlay {
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        }
                    }
                }
                .frame(width: side, height: side)
                .clipShape(Circle())
                .scaleEffect(appeared ? 1 : 0.92)
                .opacity(appeared ? 1 : 0)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(Text(name))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, Metrics.gutter)
            .padding(.top, 8)
            .accessibilityLabel(Text("닫기"))
            .accessibilityIdentifier("author.avatar.close")
        }
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(reduceMotion ? nil : Motion.move) { appeared = true }
        }
    }
}
