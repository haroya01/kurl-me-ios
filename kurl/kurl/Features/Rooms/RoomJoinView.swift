import SwiftUI

extension RoomInviteBlock {
    var title: LocalizedStringKey {
        switch self {
        case .expired: "초대 링크가 만료됐어요"
        case .disabled: "초대 링크가 꺼져 있어요"
        case .usedUp: "초대 링크를 쓸 수 있는 횟수가 다 찼어요"
        case .full: "방이 가득 찼어요"
        case .removed: "이 방에서 내보내져 들어갈 수 없어요"
        case .missing: "없는 초대 링크예요"
        }
    }
}

struct RoomJoinView: View {
    let code: String
    let close: () -> Void

    private enum Stage {
        case loading
        case failed(String)
        case blocked(RoomInviteBlock, RoomInviteLanding?)
        case open(RoomInviteLanding)
    }

    @State private var stage: Stage = .loading
    @State private var joining = false
    @State private var showLogin = false
    @State private var joinAfterLogin = false
    @State private var joined = 0

    var body: some View {
        content
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.readingBg)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if case .open(let landing) = stage {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            if AuthStore.shared.isSignedIn {
                                Task { await join() }
                            } else {
                                showLogin = true
                            }
                        } label: {
                            if joining { ProgressView() } else { Text(actionTitle(landing)) }
                        }
                        .buttonStyle(.glassProminent)
                        .tint(GlassTokens.prominentTint)
                        .disabled(joining)
                        .accessibilityIdentifier("roomJoin.join")
                    }
                }
            }
            .task { await load() }
            .loginPrompt(isPresented: $showLogin, message: "방에 들어가려면 로그인하세요") { joinAfterLogin = true }
            .onChange(of: showLogin) { _, open in
                guard !open, joinAfterLogin else { return }
                joinAfterLogin = false
                Task { await join() }
            }
            .sensoryFeedback(.success, trigger: joined)
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .loading:
            KurlLoadingMark().frame(maxWidth: .infinity, minHeight: 200)
        case .failed(let message):
            ErrorState(title: "들어가지 못했어요", message: message) { Task { await load() } }
                .padding(.top, 12)
        case .blocked(let block, let landing):
            VStack(alignment: .leading, spacing: 0) {
                if let landing {
                    AvatarStack(people: landing.members, size: 44, limit: 8)
                        .opacity(0.6)
                    Text(verbatim: landing.roomName)
                        .typeScale(.titleSmall)
                        .foregroundStyle(Palette.secondary)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                }
                FeedPlaceholder(title: block.title)
                    .accessibilityIdentifier("roomJoin.blocked")
            }
        case .open(let landing):
            VStack(alignment: .leading, spacing: 0) {
                AvatarStack(people: landing.members, size: 44, limit: 8)
                Text(verbatim: landing.roomName)
                    .typeScale(.featured)
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 18)
                    .accessibilityIdentifier("roomJoin.name")
                Text(verbatim: byline(landing))
                    .typeScale(.body)
                    .foregroundStyle(Palette.secondary)
                    .padding(.top, 6)
                if landing.approval {
                    Text("방장이 받아 줘야 들어갈 수 있어요.")
                        .typeScale(.meta)
                        .foregroundStyle(Palette.secondary)
                        .padding(.top, 14)
                }
            }
        }
    }

    private func byline(_ landing: RoomInviteLanding) -> String {
        let members = String(localized: "멤버 \(landing.memberCount)명")
        guard let inviter = landing.inviter else { return members }
        let name = inviter.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? inviter.username
        return String(localized: "\(name)님이 초대했어요") + " · " + members
    }

    private func actionTitle(_ landing: RoomInviteLanding) -> LocalizedStringKey {
        if !AuthStore.shared.isSignedIn { return "로그인하고 들어가기" }
        return landing.approval ? "들어가기 요청" : "들어가기"
    }

    private func load() async {
        stage = .loading
        do {
            let landing = try await RoomAPI.landing(code: code)
            stage = RoomInviteBlock(landing: landing).map { .blocked($0, landing) } ?? .open(landing)
        } catch {
            stage = RoomInviteBlock(error: error).map { .blocked($0, nil) } ?? .failed(error.localizedDescription)
        }
    }

    private func join() async {
        guard !joining, case .open(let landing) = stage else { return }
        joining = true
        defer { joining = false }
        do {
            let result = try await RoomAPI.join(code: code)
            joined += 1
            close()
            if result.joined {
                RoomsRouter.shared.changed()
                RoomsRouter.shared.open(result.roomId)
            } else {
                ToastCenter.shared.show(String(localized: "방장이 승인하면 들어가요"))
            }
        } catch {
            stage = RoomInviteBlock(error: error).map { .blocked($0, landing) } ?? .failed(error.localizedDescription)
        }
    }
}
