import SwiftUI

struct ProfileBanner: View {
    let url: URL
    let width: CGFloat

    var body: some View {
        RemoteImage(url: url, maxPixel: width > 0 ? width : nil) { phase in
            Palette.hairline.overlay {
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                }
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
