import SwiftUI

// MARK: 유리 캡슐 토글 — 팔로우·구독·정렬 칩이 공유하는 문법

extension View {
    /// prominent = 흰 라벨 + 그린(700) 유리, 아니면 맑은 유리로 가라앉는다.
    /// 켜짐/꺼짐이 아니라 "지금 주행동인가"로 고른다 — 팔로우 전이 prominent, 팔로잉은 조용히.
    /// 투명도 감소가 켜지면 유리를 솔리드로 — 위계(그린 채움 vs 차분한 면)는 그대로 성립(§1.7).
    func glassCapsule(prominent: Bool) -> some View {
        modifier(GlassCapsule(prominent: prominent))
    }
}

/// 팔로우·구독·태그구독이 공유하는 토글 캡슐 한 벌 — 종이 위 컨트롤이라 유리 대신 채움·외곽선,
/// 라벨 타이포(14 semibold, Dynamic Type)·토글 애니메이션을 여기서만 정의한다(#124).
/// 도메인(낙관 토글·햅틱·로그인 프롬프트)은 호출측 몫 — 이 뷰는 "보이는 캡슐"만 책임진다.
struct ToggleCapsuleButton: View {
    var isOn: Bool
    var onLabel: LocalizedStringKey
    var offLabel: LocalizedStringKey
    /// nil = 기본 문법(꺼짐이 주행동 → 채움). 켜짐/꺼짐과 무관하게 외곽선으로 두는
    /// 자리(목록 행·구독 secondary)는 false 를 넘긴다.
    var prominent: Bool?
    /// nil = 기본(채움엔 흰 글자, 외곽선엔 잉크). 구독 secondary 처럼
    /// 자리마다 다른 잉크가 필요하면 호출측이 계산해 넘긴다.
    var labelStyle: AnyShapeStyle?
    /// 캡슐 시각 높이(~33pt)를 유지한 채 탭 영역만 넓힐 때(44pt 규칙).
    var expandTap: CGFloat?
    var fillsWidth: Bool
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var labelSize: CGFloat = 14

    init(
        isOn: Bool, on onLabel: LocalizedStringKey, off offLabel: LocalizedStringKey,
        prominent: Bool? = nil, labelStyle: AnyShapeStyle? = nil, expandTap: CGFloat? = nil,
        fillsWidth: Bool = false, action: @escaping () -> Void
    ) {
        self.isOn = isOn
        self.onLabel = onLabel
        self.offLabel = offLabel
        self.prominent = prominent
        self.labelStyle = labelStyle
        self.expandTap = expandTap
        self.fillsWidth = fillsWidth
        self.action = action
    }

    private var isProminent: Bool { prominent ?? !isOn }

    var body: some View {
        Button(action: action) {
            if let expandTap {
                capsuleLabel.expandTapTarget(expandTap)
            } else {
                capsuleLabel
            }
        }
        .buttonStyle(PaperCapsuleStyle(prominent: isProminent))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isOn)
    }

    private var capsuleLabel: some View {
        HStack(spacing: 5) {
            Text(isOn ? onLabel : offLabel)
                .font(.system(size: labelSize, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(
            labelStyle ?? (isProminent ? AnyShapeStyle(.white) : AnyShapeStyle(Palette.ink))
        )
        .padding(.horizontal, 16)
        .padding(.vertical, fillsWidth ? 0 : 8)
        .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: fillsWidth ? 44 : nil)
        .contentShape(Capsule())
    }
}

struct PaperCapsuleStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        PressLatch(isPressed: configuration.isPressed) { pressed in
            configuration.label
                .background {
                    if prominent {
                        Capsule().fill(Palette.accentFill)
                    } else {
                        Capsule().strokeBorder(Palette.hairlineStrong, lineWidth: 1)
                    }
                }
                .opacity(pressed ? 0.6 : 1)
                .animation(Motion.micro, value: pressed)
        }
    }
}

private struct GlassCapsule: ViewModifier {
    let prominent: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(
                prominent ? Palette.accentFill : Palette.cardBg, in: Capsule())
        } else {
            content.glassEffect(
                prominent
                    ? .regular.tint(GlassTokens.prominentTint).interactive()
                    : .regular.interactive(),
                in: .capsule)
        }
    }
}

// MARK: 떠 있는 유리 세그먼트 — 피드 소스 전환

/// 상단 고정 스트립을 대체하는 떠 있는 유리 캡슐. 콘텐츠는 이 밑으로 흐른다.
/// 위계는 색 채움이 아니라 무게+잉크 대비가 진다 — 선택 알약은 유리 위로 살짝 들린 중립
/// 표면이고, matchedGeometry 로 오버슈트 없이 조용히 활주한다.
struct GlassSegmentSwitcher<T: Hashable & Identifiable, More: View>: View {
    let items: [T]
    @Binding var selection: T
    let label: (T) -> String
    /// 내비바(유리) 안에 들 때 true — 자기 유리 배경을 빼서 glass-on-glass(§1.4)를 피한다.
    var bare = false
    var moreChoice: SegmentMoreChoice?
    var moreLabel: LocalizedStringKey = ""
    var moreIdentifier = ""
    var moreSymbol: String?
    var showsMore = true
    @ViewBuilder var more: More
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 14pt 고정이 Dynamic Type 를 무시하던 것 — 텍스트 스타일에 묶어 글자 크기 설정을 따른다.
    /// 단 접근성 크기에선 네 CJK 라벨이 캡슐 폭을 넘어 "구…"로 잘린다 — 탭바처럼 자리가 고정된
    /// 크롬이라 xxLarge 상당(약 16pt)에서 성장 상한. 환경 캡(.dynamicTypeSize)은 @ScaledMetric
    /// 이 자기 뷰의 env 를 읽는 탓에 여기 안 먹혀, 메트릭을 직접 클램프한다.
    @ScaledMetric(relativeTo: .subheadline) private var rawLabelSize: CGFloat = 14
    private var labelSize: CGFloat { min(rawLabelSize, 16) }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                menu
            } else {
                // 라벨마다 따로 줄이면(minimumScaleFactor) 크기가 제각각이고 그래도 잘린다 — 한 줄에
                // 다 들어가는 첫 단계를 고르고, 가장 작은 단계로도 넘치면 메뉴로 접는다.
                ViewThatFits(in: .horizontal) {
                    row(scale: 1, padding: 13)
                    row(scale: 0.93, padding: 10)
                    row(scale: 0.86, padding: 8)
                    if moreChoice != nil { row(scale: 0.86, padding: 8, named: false) }
                    menu
                }
            }
        }
        // 분면 선택 = selection 햅틱 — 토글(.impact)·결과(.success)와 구분되는 세 번째 어휘.
        .sensoryFeedback(.selection, trigger: selection)
        .sensoryFeedback(.selection, trigger: moreChoice)
    }

    @ViewBuilder
    private func row(scale: CGFloat, padding: CGFloat, named: Bool = true) -> some View {
        // 높이 44pt — 헤더 영역의 유리 원형 버튼(벨 등)과 같은 키로 맞춘다.
        let row = HStack(spacing: 2) {
            ForEach(items) { item in
                let active = item == selection && moreChoice == nil
                Button {
                    selection = item
                } label: {
                    Text(label(item))
                        .font(.system(size: labelSize * scale, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize()
                        // 위계는 무게+잉크 대비가 진다 — 선택=.primary, 비선택=.secondary. 유리 위
                        // 글자는 시맨틱 스타일이라 vibrancy 가 가독을 만든다(§1.2, slate 고정색 금지).
                        .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .padding(.horizontal, padding)
                        .padding(.vertical, bare ? 6 : 10)
                        .background {
                            if active {
                                // 선택 알약 = 유리 위로 살짝 들린 중립 표면(라이트 slate-200·다크 slate-700).
                                // 잉크 반전 슬래브의 소란을 걷고 은은한 lift 만 남긴다 — 위계는 라벨이 진다.
                                Capsule()
                                    .fill(Palette.hairlineStrong)
                                    .matchedGeometryEffect(id: "thumb", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(SegmentPressStyle())
                .accessibilityAddTraits(active ? [.isSelected] : [])
                .accessibilityIdentifier("segment.\(item.id)")
            }
            if hasMore { moreMenu(scale: scale, padding: padding, named: named) }
        }
        .padding(bare ? 0 : 4)
        // 알약은 selection 이 어떻게 바뀌든(탭이든 스와이프든) 항상 미끄러진다 — 호출측
        // withAnimation 에 기대지 않고 자체 애니메이션으로 matchedGeometry 를 굴린다.
        .animation(reduceMotion ? nil : Motion.move, value: selection)
        .animation(reduceMotion ? nil : Motion.move, value: moreChoice)

        if bare {
            row // 내비바 유리가 배경 — 자기 유리는 얹지 않는다.
        } else {
            row
                .glassEffect(.regular.interactive(), in: .capsule)
                // 콘텐츠 위로 떠 있는 크롬 — 닿는 면 한 겹 + 옅은 앰비언트로 종이에서 들어 올린다.
                .shadow(color: Palette.shadow.opacity(0.05), radius: 1.5, y: 1)
                .shadow(color: Palette.shadow.opacity(0.08), radius: 12, y: 5)
        }
    }

    @ViewBuilder
    private var menu: some View {
        let menu = Menu {
            Picker(selection: $selection) {
                ForEach(items) { item in
                    Text(label(item)).tag(item)
                }
            } label: {
                EmptyView()
            }
        } label: {
            HStack(spacing: 6) {
                Text(label(selection)).font(.body.weight(.semibold))
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
            }
            .foregroundStyle(moreChoice == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .tint(.primary)
        .accessibilityIdentifier("segment.menu")

        let collapsed = HStack(spacing: 0) {
            menu
            if hasMore { moreMenu(scale: 1, padding: 13, named: false, collapsed: true) }
        }

        if bare { collapsed } else { collapsed.glassEffect(.regular.interactive(), in: .capsule) }
    }

    private var hasMore: Bool { More.self != EmptyView.self && showsMore }

    private func moreMenu(scale: CGFloat, padding: CGFloat, named: Bool, collapsed: Bool = false) -> some View {
        let active = moreChoice != nil
        let slopX = 6 + (13 - padding)
        let slopY: CGFloat = bare ? 12 : 8
        return Menu {
            more
        } label: {
            HStack(spacing: 5 * scale) {
                if let choice = moreChoice {
                    Image(systemName: choice.symbol)
                    if named {
                        Text(choice.title).lineLimit(1).fixedSize()
                    }
                } else if collapsed {
                    Image(systemName: moreSymbol ?? "ellipsis")
                }
                if !collapsed {
                    Image(systemName: moreSymbol ?? "chevron.down")
                        .font(.system(size: labelSize * scale * (moreSymbol == nil ? 0.8 : 1), weight: .semibold))
                }
            }
            .font(.system(size: labelSize * scale, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, active ? padding : padding - 2)
            .padding(.vertical, bare ? 6 : 10)
            .background {
                if active {
                    Capsule()
                        .fill(Palette.hairlineStrong)
                        .matchedGeometryEffect(id: "thumb", in: ns)
                }
            }
            .contentShape(Capsule())
            .padding(.horizontal, slopX)
            .padding(.vertical, slopY)
            .contentShape(Rectangle())
        }
        .menuHitSlop(horizontal: slopX, vertical: slopY)
        .menuOrder(.fixed)
        // ViewThatFits 후보 안의 Menu 에 buttonStyle 을 달면 iOS 27 에서 처음 그리는 탭의 레이아웃이 끝나지 않는다.
        .tint(active ? Color.primary : Color.secondary)
        .accessibilityLabel(moreChoice.map { Text(verbatim: $0.title) } ?? Text(moreLabel))
        .accessibilityHint(active ? Text(moreLabel) : Text(""))
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier(moreIdentifier)
    }
}

extension GlassSegmentSwitcher where More == EmptyView {
    init(items: [T], selection: Binding<T>, label: @escaping (T) -> String, bare: Bool = false) {
        self.init(items: items, selection: selection, label: label, bare: bare) { EmptyView() }
    }
}

struct SegmentMoreChoice: Equatable {
    let title: String
    let symbol: String
}

/// 세그먼트 탭의 눌림 피드백 — 카드 press(스케일+스프링)와 같은 어휘의 작은 판. 좁은 타깃이라
/// 조금 더 눌러(0.94) 손끝에 잡히게 하고, reduce-motion 이면 스케일 대신 옅은 흐림으로 답한다.
/// 랜딩 tick 은 스위처의 selection 햅틱이 맡는다(press-down 햅틱은 중복이라 얹지 않는다).
private struct SegmentPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Press(configuration: configuration)
    }

    private struct Press: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
                .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
                .animation(
                    reduceMotion
                        ? .easeOut(duration: 0.12)
                        : .spring(response: 0.32, dampingFraction: 0.72),
                    value: configuration.isPressed)
        }
    }
}
