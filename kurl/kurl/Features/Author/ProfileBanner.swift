import SwiftUI

struct ProfileBanner: View {
    let url: URL
    let width: CGFloat
    let topInset: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RemoteImage(url: url, maxPixel: width > 0 ? width : nil) { phase in
            Palette.hairline.overlay {
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                }
            }
        }
        // 밝은 모드에서는 시스템이 밑에 깔린 사진의 밝기를 보고 상태 표시줄 글자색을 바꾸지만,
        // 어두운 모드에서는 밝은 사진 위에서도 흰 글자로 둔다.
        .overlay(alignment: .top) {
            if colorScheme == .dark {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.55), location: 0),
                        .init(color: .black.opacity(0.55), location: 0.4),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: topInset)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

extension ProfileBanner {
    struct Space: Equatable {
        var width: CGFloat = 0
        var topInset: CGFloat = 0
        var pastHeader = false
    }

    static let belowBar: CGFloat = 72
    static let avatarSize: CGFloat = 76
    static let avatarRing: CGFloat = 3
    static let gap: CGFloat = 12

    static func height(width: CGFloat, topInset: CGFloat) -> CGFloat {
        max(width / 3, topInset + belowBar)
    }

    static var avatarRise: CGFloat { avatarSize / 2 + avatarRing + gap }

    static func titleThreshold(bannerHeight: CGFloat?) -> CGFloat {
        bannerHeight ?? 64
    }
}
