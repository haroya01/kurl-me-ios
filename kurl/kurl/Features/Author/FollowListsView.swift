import SwiftUI

/// 작가의 팔로워 / 팔로잉 목록 — 한 화면에서 두 탭(프로필과 같은 밑줄 탭)으로 오간다. 행 = 작가 행
/// (아바타·핸들·소개) + 행별 팔로우 토글(백엔드 followedByMe 로 시드 — 행마다 status 를 조회하는
/// N+1 회피). 행 탭은 그 작가로. 무한 스크롤(hasNext).
struct FollowListsView: View {
    let username: String

    enum FollowTab: String, Identifiable, CaseIterable {
        case followers, following
        var id: String { rawValue }
        var title: LocalizedStringKey { self == .followers ? "팔로워" : "팔로잉" }
    }

    @State private var tab: FollowTab
    @State private var items: [FollowListItem] = []
    /// 지금 보이는 items 가 어느 탭 응답인지 — 실패 시 이전 탭 목록을 새 탭에 남겨두지 않기 위한 표식.
    @State private var itemsTab: FollowTab?
    @State private var page = 0
    @State private var hasNext = false
    @State private var loading = false
    @State private var loadMoreFailed = false
    @State private var loadedOnce = false
    /// 네트워크 실패 — 빈 200 과 구분해 재시도를 노출한다(빈 상태 위장 방지).
    @State private var failed = false
    /// 세대 토큰 — 탭 전환으로 끼어든 reload 뒤에 도착한 옛 응답을 버린다.
    @State private var epoch = 0
    @State private var showLoginPrompt = false

    init(username: String, tab: FollowTab) {
        self.username = username
        _tab = State(initialValue: tab)
    }

    var body: some View {
        ReadingColumn(spacing: 0) {
            ContentTabBar(
                tabs: FollowTab.allCases, selection: $tab, label: \.title,
                identifier: { "follow.tab.\($0.rawValue)" })
                .padding(.bottom, 8)

            if loading && items.isEmpty {
                KurlLoadingMark()
                    .frame(maxWidth: .infinity, minHeight: 240)
            } else if failed {
                ErrorState(retry: { Task { await reload() } })
                    .padding(.top, 56)
            } else if loadedOnce && items.isEmpty {
                let mine = AuthStore.shared.me?.username == username
                FeedPlaceholder(
                    title: tab == .followers ? "아직 팔로워가 없어요" : "아직 팔로우하는 사람이 없어요",
                    actionTitle: tab == .following && mine ? "검색에서 작가 찾기" : nil,
                    action: tab == .following && mine ? { TabRouter.shared.switchTo(3) } : nil
                )
                .padding(.top, 24)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Group {
                            switch item {
                            case .local(let user):
                                NavigationLink(value: Route.author(username: user.username)) {
                                    row(user)
                                }
                                .buttonStyle(RowButtonStyle())
                            case .remote(let account):
                                RemoteAccountRow(account: remoteBinding(account), inFollowList: true)
                            }
                        }
                        .modifier(QuietAppear(index: index))
                        .task {
                            if index == items.count - 1, !loadMoreFailed { await loadMore() }
                        }
                        if index < items.count - 1 { Hairline() }
                    }
                    if hasNext {
                        LoadMoreTail(loading: true, failed: loadMoreFailed, padding: 18) {
                            loadMoreFailed = false
                            Task { await loadMore() }
                        }
                    }
                }
            }
        }
        .swipeSelects(FollowTab.allCases, selection: $tab)
        .reservesTabBarSpace()
        .navigationTitle(username)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: tab) { await reload() }
        .refreshable { await reload() }
        .loginPrompt(isPresented: $showLoginPrompt, message: "팔로우하려면 로그인하세요") {
            // 로그인 후 followedByMe 시드가 stale — 목록을 다시 받아 행 토글을 새로 시드.
            await reload()
        }
    }

    private func row(_ user: FollowUser) -> some View {
        HStack(spacing: 11) {
            AvatarView(author: user.asAuthor, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(user.username)
                    .typeScale(.titleSmall)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if let bio = user.bio, !bio.isEmpty {
                    Text(bio)
                        .typeScale(.lede)
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            RowFollowToggle(
                username: user.username,
                initialFollowing: user.followedByMe,
                onNeedLogin: { showLoginPrompt = true })
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func remoteBinding(_ account: RemoteAccount) -> Binding<RemoteAccount> {
        Binding(
            get: {
                for case .remote(let current) in items where current.id == account.id { return current }
                return account
            },
            set: { updated in
                guard let index = items.firstIndex(where: { $0.id == FollowListItem.remote(updated).id })
                else { return }
                items[index] = .remote(updated)
            })
    }

    private func reload() async {
        loading = true
        failed = false
        epoch += 1
        loadMoreFailed = false
        let myEpoch = epoch
        do {
            let res = try await fetch(page: 0)
            guard myEpoch == epoch else { return }
            items = res.items
            itemsTab = tab
            page = 0
            hasNext = res.hasNext
        } catch {
            // 탭 전환의 .task(id:) 취소 — 새 탭 reload 가 화면을 맡으니 상태를 건드리지 않는다
            // (여기서 비우면 다음 응답까지 빈 상태 문구가 깜빡인다). URLSession 취소는
            // APIError.transport 로 감싸여 올라오므로 오류 타입 대신 Task.isCancelled 로 판별.
            if Task.isCancelled || error is CancellationError { return }
            guard myEpoch == epoch else { return }
            // 같은 탭의 재조회(당겨서 새로고침·로그인 후) 실패면 보이던 목록을 보존하고,
            // 그 외엔 빈 상태로 위장하는 대신 재시도를 노출한다.
            if itemsTab != tab || items.isEmpty {
                items = []
                itemsTab = nil
                hasNext = false
                failed = true
            }
        }
        loading = false
        loadedOnce = true
    }

    private func loadMore() async {
        guard hasNext, !loading else { return }
        loading = true
        let myEpoch = epoch
        // reload 가 끼어들었으면 옛 세대 응답 — 목록도 loading 도 건드리지 않고 버린다
        // (다른 탭 행이 이어붙거나 page 를 되감는 오염 방지).
        do {
            let res = try await fetch(page: page + 1)
            guard myEpoch == epoch else { return }
            items += res.items
            page = res.page
            hasNext = res.hasNext
        } catch {
            guard myEpoch == epoch else { return }
            if !error.isCancellation { loadMoreFailed = true }
        }
        loading = false
    }

    private func fetch(page: Int) async throws -> FollowListPage {
        tab == .followers
            ? try await FollowListsAPI.followers(username: username, page: page, includeRemote: true)
            : try await FollowListsAPI.following(username: username, page: page, includeRemote: true)
    }
}

struct ProfileCount: Equatable {
    enum Kind: Equatable { case followers, following, posts }

    let kind: Kind
    let number: Int64?
    var labelOnly = false

    static func line(
        status: InteractionsAPI.FollowStatus?, postCount: Int?, removedWhenHidden: Bool, followerAdjust: Int64
    ) -> [ProfileCount] {
        let hidden = status?.hideFollowerCount ?? false
        var items: [ProfileCount] = []
        if !(removedWhenHidden && hidden) {
            items.append(ProfileCount(
                kind: .followers, number: status?.allFollowers.map { max(0, $0 + followerAdjust) }, labelOnly: hidden))
            items.append(ProfileCount(kind: .following, number: status?.allFollowing, labelOnly: hidden))
        }
        if let postCount {
            items.append(ProfileCount(kind: .posts, number: Int64(postCount)))
        }
        return items
    }
}

/// 탭 가능한 "팔로워 N · 팔로잉 N · 글 N" — 작가 헤더에 들어가 팔로워·팔로잉이 해당 목록으로 민다.
/// 숫자 GET 이 실패해도 목록 진입로는 살아 있어야 한다(유일한 문) — 그래서 링크는 항상
/// tappable, 실패 땐 숫자 자리에 "—" 플레이스홀더 + 재시도. FollowButton 과 별개의 공개 status GET.
struct FollowCountsLink: View {
    let username: String
    /// 호출측이 작가 로드 때 이미 받아 둔 수 — 같은 status GET 을 또 치지 않도록 시드.
    var initialStatus: InteractionsAPI.FollowStatus?
    var removedWhenHidden = false
    var followerAdjust: Int64 = 0
    var postCount: Int?
    @State private var loaded: InteractionsAPI.FollowStatus?
    @State private var failed = false

    private var status: InteractionsAPI.FollowStatus? { initialStatus ?? loaded }
    /// 작가가 팔로워 수를 숨겼는지 — 본인에게는 숫자 없이 라벨만(목록 진입로는 유지), 방문자에게는 팔로워·팔로잉을 뺀다.
    private var hidden: Bool { status?.hideFollowerCount ?? false }
    private var items: [ProfileCount] {
        ProfileCount.line(
            status: status, postCount: postCount, removedWhenHidden: removedWhenHidden,
            followerAdjust: followerAdjust)
    }

    var body: some View {
        let items = items
        let followers = items.first { $0.kind == .followers }?.number
        if !items.isEmpty {
            ViewThatFits(in: .horizontal) {
                row(items)
                VStack(alignment: .leading, spacing: 6) {
                    row(items.filter { $0.kind != .posts })
                    row(items.filter { $0.kind == .posts })
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items, id: \.kind) { row([$0]) }
                }
            }
            .typeScale(.lede)
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 로딩 첫 프레임만 숨겨 0→실제값 깜빡임을 막고(실패 땐 플레이스홀더로 보여 줌), 링크 탭은 죽이지 않는다.
            // 숨김이면 첫 프레임부터 라벨만 보여야 하므로 감추지 않는다.
            .opacity(!hidden && followers == nil && !failed ? 0 : 1)
            .animation(Motion.micro, value: followers)
            .task {
                if initialStatus == nil { await load() }
            }
        }
    }

    @ViewBuilder
    private func row(_ items: [ProfileCount]) -> some View {
        if !items.isEmpty {
            HStack(spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.element.kind) { index, item in
                    if index > 0 { Text(verbatim: "·").foregroundStyle(Palette.faint) }
                    entry(item)
                    if item.kind == .following, failed, !hidden {
                        Button { Task { await load() } } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .expandTapTarget(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func entry(_ item: ProfileCount) -> some View {
        switch item.kind {
        case .followers:
            NavigationLink(value: Route.followers(username: username)) { label(item) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("follow.followers")
        case .following:
            NavigationLink(value: Route.following(username: username)) { label(item) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("follow.following")
        case .posts:
            label(item)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("author.postCount")
        }
    }

    private func label(_ item: ProfileCount) -> some View {
        HStack(spacing: 4) {
            Text(word(item.kind))
            if !item.labelOnly {
                Text(verbatim: item.number.map { "\($0)" } ?? "—")
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .padding(.vertical, -13)
    }

    private func word(_ kind: ProfileCount.Kind) -> LocalizedStringKey {
        switch kind {
        case .followers: "팔로워"
        case .following: "팔로잉"
        case .posts: "글"
        }
    }

    private func load() async {
        failed = false
        do {
            loaded = try await InteractionsAPI.followStatus(username: username)
        } catch {
            // 숫자만 못 받았을 뿐 — 링크는 살려 두고, 숫자 자리엔 플레이스홀더 + 재시도.
            if status == nil { failed = true }
        }
    }
}

/// 행별 팔로우 토글 — 목록 행마다. 상태는 백엔드 followedByMe 로 시드(행마다 status 조회 X).
/// 내 행이면 숨기고, 비로그인 탭은 공용 로그인 시트로 올린다. 낙관, 실패 시 되돌리고 토스트.
private struct RowFollowToggle: View {
    let username: String
    /// State(initialValue:) 는 행 identity(user.id) 첫 생성에만 먹는다 — reload 가 items 를
    /// 갈아끼워도 기존 행은 재시드되지 않으므로 onChange 재동기화용으로 시드를 들고 있는다.
    let initialFollowing: Bool
    let onNeedLogin: () -> Void
    @State private var following: Bool
    @State private var busy = false
    /// 햅틱 트리거 — 되돌림이 아닌 사용자 토글에만 증가(헤더 FollowButton 과 같은 어휘).
    @State private var userToggleCount = 0

    init(username: String, initialFollowing: Bool, onNeedLogin: @escaping () -> Void) {
        self.username = username
        self.initialFollowing = initialFollowing
        self.onNeedLogin = onNeedLogin
        _following = State(initialValue: initialFollowing)
    }

    var body: some View {
        if AuthStore.shared.me?.username == username {
            EmptyView()
        } else {
            Button {
                toggle()
            } label: {
                RowFollowCapsuleLabel(title: following ? "팔로잉" : "팔로우")
            }
            .buttonStyle(PaperCapsuleStyle(prominent: false))
            .disabled(busy)
            .sensoryFeedback(.impact(weight: .light), trigger: userToggleCount)
            .onChange(of: initialFollowing) { _, seed in
                // 재조회(로그인 후 등)가 새 followedByMe 를 내려주면 재동기화 —
                // 단 낙관 토글 비행 중엔 setFollow 응답이 최종 진실이라 덮지 않는다.
                guard !busy else { return }
                following = seed
            }
        }
    }

    private func toggle() {
        guard AuthStore.shared.isSignedIn else {
            onNeedLogin()
            return
        }
        guard !busy else { return }
        busy = true
        userToggleCount += 1
        let target = !following
        following = target
        Task {
            defer { busy = false }
            do {
                let status = try await InteractionsAPI.setFollow(username: username, on: target)
                following = status.following
            } catch {
                following = !target
                ToastCenter.shared.show(String(localized: "팔로우를 반영하지 못했어요"))
            }
        }
    }
}

struct RowFollowCapsuleLabel: View {
    let title: LocalizedStringKey
    /// 행 팔로우 알약 라벨(헤더보다 한 급 작은 13) — 사다리 미스매치라 크기 보존 + Dynamic Type.
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 13

    var body: some View {
        Text(title)
            .font(.system(size: labelSize, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .contentShape(Capsule())
            .expandTapTarget(8)  // 캡슐 높이 ~25pt → 탭 영역만 44pt 로(시각 크기 유지)
    }
}
