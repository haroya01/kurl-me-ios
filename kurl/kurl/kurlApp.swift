import SwiftUI

@main
struct kurlApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSplash = true
    @State private var showWelcome = false
    /// 스플래시가 걷히는 순간 true — 웰컴 엔트런스가 이때 시작된다(t0 가 아니라).
    @State private var welcomeRevealed = false
    @State private var bottomInset: CGFloat = 0
    /// 스플래시 → 웰컴 마크 핸드오프용 — 마크가 스플래시 자리에서 웰컴 자리로 이어진다.
    @Namespace private var launchNS

    var body: some Scene {
        WindowGroup {
            if Config.isUnitTestHost {
                Color.clear
            } else if Config.launchValue(after: "--screen") == "editor2" {
                // 격리 WYSIWYG 에디터 하네스 진입로(스크린샷 검증 전용) — 다른 UI 를 전혀 안 태운다.
                editorHarness
            } else {
            ZStack {
                // 스플래시가 걷힐 때 본 화면이 1.5% 에서 제자리로 — 막이 오르는 한 호흡(실크).
                RootView()
                    .environment(\.windowBottomInset, bottomInset)
                    .scaleEffect(showSplash && !reduceMotion ? 1.015 : 1)
                    .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.6), value: showSplash)
                    // 위젯 탭(kurlwidget://…) — 분석·서재·저장 글로 바로. 웰컴이 덮여 있어도
                    // 라우팅은 밑에서 준비되고, 로그인/둘러보기로 막이 걷히면 그 자리다.
                    .onOpenURL { url in IncomingURL.open(url) }
                    .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                        if let url = activity.webpageURL { IncomingURL.open(url) }
                    }
                // 첫 실행 1회 웰컴 — 스플래시 뒤에 깔려 있다가 막이 걷히면 드러난다.
                if showWelcome {
                    WelcomeView(
                        revealed: welcomeRevealed,
                        launchNS: launchNS,
                        onContinueAsGuest: { dismissWelcome() },
                        onSignedIn: { dismissWelcome() })
                        .zIndex(1)
                        .transition(.opacity)
                }
                if showSplash {
                    SplashView(launchNS: launchNS)
                        .zIndex(2)
                        // 걷힐 때 마크·워드마크가 위로 떠오르며 사라진다 — 매일 보는 로그인
                        // 커튼의 마무리 한 획(웰컴 경로에선 마크 글라이드와 자연히 겹친다).
                        .transition(.opacity.combined(with: .offset(y: -12)))
                }
            }
            // RootView 의 scaleEffect 안에서 재면 막이 걷히는 동안 안전영역 값이 프레임마다 흔들린다.
            .background {
                Color.clear
                    .ignoresSafeArea(.keyboard)
                    .background {
                        Color.clear
                            .ignoresSafeArea()
                            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
                    }
            }
            .task {
                // `--reset-recovery` — 컴포즈 UITest 격리: 앞선 테스트가 남긴 복구 스태시를 지워
                // 새 컴포즈에서 복구 다이얼로그가 떠 캔버스를 덮는 오염을 막는다(DEBUG 전용).
                if Config.resetRecovery { ComposeRecoveryStore.wipeAll() }
                #if DEBUG
                MockSelfTest.runIfRequested()
                #endif
                // 비로그인이면 매 실행 웰컴이 먼저다 — 둘러보기는 그 화면의 1급 출구로 늘 열려
                // 있으니(5.1.1(v)) 읽기가 로그인 뒤에 갇히지 않는다. 로그인하면 더는 안 뜬다.
                // (`--screen welcome` 은 simctl 터치 불가 우회 — 스크린샷 검증 진입로.)
                let forceWelcome = Config.launchValue(after: "--screen") == "welcome"
                // 검증용 딥링크(--post 등)는 목적지가 명확하니 웰컴 막을 띄우지 않는다 —
                // 안 그러면 웰컴이 목적 화면을 덮어 터치를 삼킨다.
                showWelcome = forceWelcome
                    || (!AuthStore.shared.isSignedIn && !Config.hasDeepLinkEntry && TabRouter.shared.linkOpens == 0)
                // 첫 피드가 도착하면 바로, 늦어도 상한에 걷는다 — 고정 1.15s 는 피드가 이미 와 있어도 매
                // 실행에 바닥을 깔았다. 마크 드로잉은 걷히는 페이드와 겹쳐 끝난다.
                let cap = ContinuousClock.now + .seconds(reduceMotion ? 0.3 : 0.4)
                while ContinuousClock.now < cap, !LaunchReadiness.shared.firstFeedSettled {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                // 막이 걷히며 마크가 스플래시 자리에서 웰컴 자리로 글라이드한다(matched). 같은
                // 트랜잭션에서 reveal 을 켜 마크 핸드오프와 텍스트 스태거가 한 호흡으로 이어진다.
                withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: reduceMotion ? 0.35 : 0.6)) {
                    showSplash = false
                    welcomeRevealed = true
                }
            }
            .onChange(of: TabRouter.shared.linkOpens) { dismissWelcome() }
            // 로그아웃하면 로그인 화면(웰컴)으로 — 페이드로 올라오고 마크 엔트런스가 다시 재생된다.
            .onChange(of: AuthStore.shared.isSignedIn) { wasSignedIn, signedIn in
                if wasSignedIn && !signedIn {
                    welcomeRevealed = true
                    withAnimation(.easeOut(duration: 0.4)) { showWelcome = true }
                }
            }
            }
        }
    }

    @ViewBuilder private var editorHarness: some View {
        #if DEBUG
        EditorHarnessRoot()
        #endif
    }

    private func dismissWelcome() {
        withAnimation(.easeOut(duration: 0.3)) { showWelcome = false }
    }
}
