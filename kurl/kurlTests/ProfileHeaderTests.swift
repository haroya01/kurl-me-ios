import XCTest

@testable import kurl

@MainActor
final class ProfileHeaderTests: XCTestCase {

    private func status(_ json: String) throws -> InteractionsAPI.FollowStatus {
        try JSONDecoder().decode(InteractionsAPI.FollowStatus.self, from: Data(json.utf8))
    }

    private func line(
        _ status: InteractionsAPI.FollowStatus?, posts: Int? = 4, visitor: Bool = true, adjust: Int64 = 0
    ) -> [ProfileCount] {
        ProfileCount.line(status: status, postCount: posts, removedWhenHidden: visitor, followerAdjust: adjust)
    }

    func testLineReadsFollowersFollowingThenPosts() throws {
        let shown = try status(#"{"following":false,"followerCount":14,"followingCount":9}"#)
        XCTAssertEqual(line(shown), [
            ProfileCount(kind: .followers, number: 14),
            ProfileCount(kind: .following, number: 9),
            ProfileCount(kind: .posts, number: 4),
        ])
    }

    func testFollowersOnOtherServersAreCountedIn() throws {
        let shown = try status(
            #"{"followerCount":14,"followingCount":9,"remoteFollowerCount":3,"remoteFollowingCount":2}"#)
        XCTAssertEqual(line(shown).map(\.number), [17, 11, 4])
    }

    func testVisitorOfAHiddenProfileSeesOnlyThePostCount() throws {
        let hidden = try status(#"{"following":false,"hideFollowerCount":true}"#)
        XCTAssertEqual(line(hidden), [ProfileCount(kind: .posts, number: 4)])
        XCTAssertEqual(line(hidden, posts: nil), [])
    }

    func testOwnerOfAHiddenProfileKeepsBothLinksWithoutNumbers() throws {
        let hidden = try status(#"{"following":false,"hideFollowerCount":true}"#)
        XCTAssertEqual(line(hidden, visitor: false), [
            ProfileCount(kind: .followers, number: nil, labelOnly: true),
            ProfileCount(kind: .following, number: nil, labelOnly: true),
            ProfileCount(kind: .posts, number: 4),
        ])
    }

    func testFollowingJustNowMovesOnlyTheFollowerNumber() throws {
        let shown = try status(#"{"following":false,"followerCount":14,"followingCount":9}"#)
        XCTAssertEqual(line(shown, adjust: 1).map(\.number), [15, 9, 4])
        XCTAssertEqual(line(shown, adjust: -1).map(\.number), [13, 9, 4])
        let none = try status(#"{"following":true,"followerCount":0,"followingCount":0}"#)
        XCTAssertEqual(line(none, adjust: -1).map(\.number), [0, 0, 4])
    }

    func testLinksStayWhileTheNumbersAreUnknown() {
        XCTAssertEqual(line(nil), [
            ProfileCount(kind: .followers, number: nil),
            ProfileCount(kind: .following, number: nil),
            ProfileCount(kind: .posts, number: 4),
        ])
    }

    func testBannerKeepsItsShapeButNeverEndsUnderTheBar() {
        XCTAssertEqual(ProfileBanner.height(width: 402, topInset: 106), 178)
        XCTAssertEqual(ProfileBanner.height(width: 1032, topInset: 74), 344)
    }

    func testTitleWaitsUntilTheBannerHasLeftTheScreen() {
        XCTAssertEqual(ProfileBanner.titleThreshold(bannerHeight: nil), 64)
        XCTAssertEqual(ProfileBanner.titleThreshold(bannerHeight: 178), 178)
    }

    func testAuthorCarriesABannerOnlyWhenTheServerSendsOne() throws {
        let with = try JSONDecoder.blog.decode(Author.self, from: Data(
            #"{"id":2,"username":"dahye","bio":null,"avatarUrl":null,"bannerUrl":"https://cdn.kurl.me/banners/2/a.jpg"}"#
                .utf8))
        XCTAssertEqual(with.bannerUrl, "https://cdn.kurl.me/banners/2/a.jpg")
        let without = try JSONDecoder.blog.decode(Author.self, from: Data(
            #"{"id":2,"username":"dahye","bio":null,"avatarUrl":null}"#.utf8))
        XCTAssertNil(without.bannerUrl)
        let null = try JSONDecoder.blog.decode(Author.self, from: Data(
            #"{"id":2,"username":"dahye","bio":null,"avatarUrl":null,"bannerUrl":null}"#.utf8))
        XCTAssertNil(null.bannerUrl)
    }
}
