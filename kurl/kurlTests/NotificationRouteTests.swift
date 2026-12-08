import XCTest
@testable import kurl

final class NotificationRouteTests: XCTestCase {

    func testPostPushOpensThePostOfItsOwner() {
        let route = NotificationRoute.route(push: [
            "type": "LIKE", "actorUsername": "reader_kim",
            "ownerUsername": "honggildong", "postSlug": "p-mock-2",
        ])
        XCTAssertEqual(route, .post(username: "honggildong", slug: "p-mock-2"))
    }

    func testSeriesPushOpensTheSeries() {
        let route = NotificationRoute.route(push: [
            "type": "SERIES_SUBSCRIBE", "actorUsername": "yuki_dev",
            "ownerUsername": "honggildong", "seriesSlug": "tokyo-walks",
        ])
        XCTAssertEqual(route, .series(username: "honggildong", slug: "tokyo-walks"))
    }

    func testCollectionPushWinsOverEverythingElse() {
        let route = NotificationRoute.route(push: [
            "type": "CONNECTED", "actorUsername": "yuki_dev",
            "collectionId": NSNumber(value: 42),
        ])
        XCTAssertEqual(route, .collection(id: 42))
    }

    func testFollowRequestPushOpensTheRequestsNotTheAsker() {
        let route = NotificationRoute.route(push: ["type": "FOLLOW_REQUEST", "actorUsername": "sori"])
        XCTAssertEqual(route, .followRequests)
    }

    func testFollowPushOpensTheActor() {
        let route = NotificationRoute.route(push: ["type": "FOLLOW", "actorUsername": "stranger99"])
        XCTAssertEqual(route, .author(username: "stranger99"))
    }

    func testPostWithoutOwnerFallsBackToActor() {
        let route = NotificationRoute.route(push: [
            "type": "LIKE", "actorUsername": "reader_kim", "postSlug": "p-mock-2", "ownerUsername": "",
        ])
        XCTAssertEqual(route, .author(username: "reader_kim"))
    }

    func testCommentPushOpensThePostAtThatComment() {
        let route = NotificationRoute.route(push: [
            "type": "COMMENT", "actorUsername": "yuki_dev",
            "ownerUsername": "honggildong", "postSlug": "p-mock-2",
            "commentId": NSNumber(value: 506),
        ])
        XCTAssertEqual(route, .postSpot(username: "honggildong", slug: "p-mock-2", spot: .comment(506)))
    }

    func testHighlightReplyPushOpensThePostAtThatHighlight() {
        let route = NotificationRoute.route(push: [
            "type": "REPLY", "actorUsername": "reader_kim",
            "ownerUsername": "honggildong", "postSlug": "p-mock-2",
            "highlightId": NSNumber(value: 6001),
        ])
        XCTAssertEqual(route, .postSpot(username: "honggildong", slug: "p-mock-2", spot: .highlight(6001)))
    }

    func testSpotWithoutAPostOwnerFallsBackToActor() {
        let route = NotificationRoute.route(push: [
            "type": "COMMENT", "actorUsername": "yuki_dev", "postSlug": "p-mock-2",
            "commentId": NSNumber(value: 506),
        ])
        XCTAssertEqual(route, .author(username: "yuki_dev"))
    }

    func testInboxRowCarriesItsSpot() {
        XCTAssertEqual(
            NotificationRoute.route(
                actorUsername: "yuki_dev", ownerUsername: "honggildong", postSlug: "p-mock-2",
                seriesSlug: nil, collectionId: nil, commentId: 506, highlightId: nil),
            .postSpot(username: "honggildong", slug: "p-mock-2", spot: .comment(506)))
        XCTAssertEqual(
            NotificationRoute.route(
                actorUsername: "yuki_dev", ownerUsername: "honggildong", postSlug: "p-mock-2",
                seriesSlug: nil, collectionId: nil, commentId: nil, highlightId: 6001),
            .postSpot(username: "honggildong", slug: "p-mock-2", spot: .highlight(6001)))
    }

    func testLegacyPayloadHasNoRoute() {
        XCTAssertNil(NotificationRoute.route(push: ["aps": ["alert": ["body": "좋아합니다"]]]))
    }

    private func notice(
        _ type: String, postSlug: String? = nil, postAuthor: String? = nil,
        commentId: Int64? = nil, highlightId: Int64? = nil, noteId: Int64? = nil
    ) -> AppNotification {
        AppNotification(
            id: 1, type: type, actorUsername: "yuki_dev", actorAvatarUrl: nil,
            postId: postSlug == nil ? nil : 9, postSlug: postSlug, postTitle: nil,
            postAuthorUsername: postAuthor, commentId: commentId, highlightId: highlightId,
            seriesId: nil, seriesSlug: nil, seriesTitle: nil, collectionId: nil, collectionName: nil,
            read: false, createdAt: nil, noteId: noteId)
    }

    @MainActor
    func testAQuoteOfMyPostOpensTheQuotingNote() {
        XCTAssertEqual(NotificationRoute.route(for: notice("POST_QUOTE", noteId: 9501)), .note(id: 9501))
    }

    @MainActor
    func testMyNoteQuotedInAPostOpensThatPost() {
        XCTAssertEqual(
            NotificationRoute.route(for: notice("NOTE_EMBED", postSlug: "roundup", postAuthor: "yuki_dev")),
            .post(username: "yuki_dev", slug: "roundup"))
    }

    @MainActor
    func testCommentLikesAndHighlightsOpenTheirSpot() {
        XCTAssertEqual(
            NotificationRoute.route(
                for: notice("COMMENT_LIKE", postSlug: "p", postAuthor: "honggildong", commentId: 506)),
            .postSpot(username: "honggildong", slug: "p", spot: .comment(506)))
        XCTAssertEqual(
            NotificationRoute.route(
                for: notice("HIGHLIGHT", postSlug: "p", postAuthor: "honggildong", highlightId: 6001)),
            .postSpot(username: "honggildong", slug: "p", spot: .highlight(6001)))
    }

    @MainActor
    private func page(_ items: String) throws -> NotificationsPage {
        try JSONDecoder.blog.decode(
            NotificationsPage.self, from: Data(#"{"items":[\#(items)],"nextCursor":null,"hasMore":false}"#.utf8))
    }

    @MainActor
    func testReaderNoticesDecodeWithoutAnActor() throws {
        let items = try page(
            #"{"id":31,"type":"POST_READ_MILESTONE","postId":9101,"postSlug":"hexagonal","postTitle":"석 달","milestone":1000,"read":false,"createdAt":"2026-10-16T01:00:00Z"},"#
                + #"{"id":32,"type":"POST_FIRST_READER","postId":9002,"postSlug":"p-mock-2","postTitle":"발행된 목 글","read":true,"createdAt":"2026-10-16T00:00:00Z"},"#
                + #"{"id":33,"type":"POST_READ_MILESTONE","postId":9002,"postSlug":"p-mock-2","postTitle":"발행된 목 글","read":false,"createdAt":"2026-10-15T00:00:00Z"},"#
                + #"{"id":34,"type":"SOMETHING_NEWER","read":false,"createdAt":"2026-10-14T00:00:00Z"}"#
        ).items

        XCTAssertEqual(items.map(\.type), ["POST_READ_MILESTONE", "POST_FIRST_READER", "POST_READ_MILESTONE", "SOMETHING_NEWER"])
        XCTAssertEqual(items.map(\.milestone), [1000, nil, nil, nil])
        XCTAssertEqual(items.map(\.postSlug), ["hexagonal", "p-mock-2", "p-mock-2", nil])
        XCTAssertEqual(items[0].postTitle, "석 달")
        for item in items {
            XCTAssertNil(item.actorUsername)
            XCTAssertNil(item.actorAvatarUrl)
            XCTAssertNil(item.actorRemoteId)
            XCTAssertNil(item.postAuthorUsername)
        }
    }

    @MainActor
    func testReaderNoticesOpenMyOwnPost() throws {
        let items = try page(
            #"{"id":31,"type":"POST_READ_MILESTONE","postId":9101,"postSlug":"hexagonal","postTitle":"석 달","milestone":10,"read":false},"#
                + #"{"id":32,"type":"POST_FIRST_READER","postId":9002,"postSlug":"p-mock-2","postTitle":"발행된 목 글","read":false}"#
        ).items

        XCTAssertEqual(
            NotificationRoute.route(for: items[0], mine: "honggildong"), .post(username: "honggildong", slug: "hexagonal"))
        XCTAssertEqual(
            NotificationRoute.route(for: items[1], mine: "honggildong"), .post(username: "honggildong", slug: "p-mock-2"))
    }

    func testReaderPushOpensThePostOfItsOwner() {
        XCTAssertEqual(
            NotificationRoute.route(push: [
                "type": "POST_READ_MILESTONE", "ownerUsername": "honggildong", "postSlug": "hexagonal",
            ]),
            .post(username: "honggildong", slug: "hexagonal"))
        XCTAssertEqual(
            NotificationRoute.route(push: [
                "type": "POST_FIRST_READER", "ownerUsername": "honggildong", "postSlug": "p-mock-2",
            ]),
            .post(username: "honggildong", slug: "p-mock-2"))
    }

    @MainActor
    func testReaderSettingsAppearOnlyWhenTheServerListsThem() {
        let older = NotificationPreferencesAPI.preferences(from: ["LIKE": false])
        XCTAssertNil(older[.postFirstReader])
        XCTAssertNil(older[.postReadMilestone])
        XCTAssertEqual(older[.like], false)
        XCTAssertEqual(older[.comment], true)

        let newer = NotificationPreferencesAPI.preferences(
            from: ["POST_FIRST_READER": true, "POST_READ_MILESTONE": false])
        XCTAssertEqual(newer[.postFirstReader], true)
        XCTAssertEqual(newer[.postReadMilestone], false)
        XCTAssertEqual(newer.count, NotificationKind.allCases.count)
    }

    func testEveryKindSitsInExactlyOneSettingsSection() {
        let placed = NotificationKindSection.allCases.flatMap(\.kinds)
        XCTAssertEqual(placed.count, Set(placed).count)
        XCTAssertEqual(Set(placed), Set(NotificationKind.allCases))
    }
}

@MainActor
final class AppLinkTests: XCTestCase {
    private func link(_ address: String) -> AppLink? {
        URL(string: address).flatMap(AppLink.init(url:))
    }

    private func post(_ username: String, _ slug: String, key: String? = nil, highlight: Int64? = nil) -> AppLink {
        .post(username: username, slug: slug, key: key, highlightId: highlight)
    }

    func testTheFourAddressesOfTheLinkedDomainOpenTheirScreens() {
        XCTAssertEqual(link("https://blog.kurl.me/rooms/join/r100x"), .invite(code: "r100x"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji"), .author(username: "minji"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/first-cup"), post("minji", "first-cup"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/notes/9903"), .note(id: 9903))
    }

    func testALanguagePrefixIsReadPast() {
        XCTAssertEqual(link("https://blog.kurl.me/ko/rooms/join/r100x"), .invite(code: "r100x"))
        XCTAssertEqual(link("https://blog.kurl.me/ja/@minji"), .author(username: "minji"))
        XCTAssertEqual(link("https://blog.kurl.me/en/@minji/first-cup"), post("minji", "first-cup"))
        XCTAssertEqual(link("https://blog.kurl.me/vi/@minji/notes/9903"), .note(id: 9903))
        XCTAssertEqual(link("https://blog.kurl.me/hi/@minji"), .author(username: "minji"))
        XCTAssertNil(link("https://blog.kurl.me/ko"), "언어만 있는 주소는 블로그 첫 화면")
        XCTAssertNil(link("https://blog.kurl.me/zz/@minji"), "웹이 404 로 답하는 두 글자")
        XCTAssertNil(link("https://blog.kurl.me/KO/@minji"))
        XCTAssertNil(link("https://blog.kurl.me/ko/en/@minji"))
    }

    func testHostSpellingsOfTheSameDomainAreTheSameAddress() {
        XCTAssertEqual(link("https://www.blog.kurl.me/@minji"), .author(username: "minji"))
        XCTAssertEqual(link("https://BLOG.KURL.ME/@minji"), .author(username: "minji"))
        XCTAssertEqual(link("http://blog.kurl.me/@minji"), .author(username: "minji"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/"), .author(username: "minji"))
        XCTAssertEqual(link("https://blog.kurl.me/@HONGGILDONG"), .author(username: "HONGGILDONG"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/first-cup/"), post("minji", "first-cup"))
    }

    func testQueryAndFragmentKeepTheScreenAndCarryWhatThePostNeeds() {
        XCTAssertEqual(link("https://blog.kurl.me/rooms/join/r100x?join=1"), .invite(code: "r100x"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji?utm_source=share#top"), .author(username: "minji"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji?tag=swift"), .author(username: "minji"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/first-cup#comment-3"), post("minji", "first-cup"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/first-cup?k=s3cret"), post("minji", "first-cup", key: "s3cret"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/first-cup?k="), post("minji", "first-cup"))
        XCTAssertEqual(
            link("https://blog.kurl.me/@minji/first-cup?highlightId=6001"), post("minji", "first-cup", highlight: 6001))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/first-cup?highlightId=abc"), post("minji", "first-cup"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/notes/9903?ref=x#reply"), .note(id: 9903))
    }

    func testOtherHostsStayOnTheWeb() {
        XCTAssertNil(link("https://kurl.me/R100k"), "짧은 링크")
        XCTAssertNil(link("https://kurl.me/ko/rooms/join/r100x"), "연결하지 않은 apex")
        XCTAssertNil(link("https://kurl.me/u/minji"))
        XCTAssertNil(link("https://example.com/@minji/first-cup"))
        XCTAssertNil(link("https://blog.kurl.me.example.com/@minji"))
        XCTAssertNil(link("https://notblog.kurl.me/@minji"))
        XCTAssertNil(link("kurlwidget://post/minji/first-cup"))
        XCTAssertNil(link("mailto:minji@blog.kurl.me"))
    }

    func testTheSixProfileTabAddressesOpenTheProfileOnThatTab() {
        let tabs: [(String, AuthorTab)] = [
            ("notes", .notes), ("replies", .replies), ("media", .media), ("reposts", .reposts), ("series", .series),
            ("collections", .collections),
        ]
        XCTAssertEqual(AppLink.authorTabs.count, tabs.count)
        for (page, tab) in tabs {
            XCTAssertEqual(link("https://blog.kurl.me/@minji/\(page)"), .authorTab(username: "minji", tab: tab), page)
            XCTAssertEqual(link("https://blog.kurl.me/ja/@minji/\(page)/"), .authorTab(username: "minji", tab: tab), page)
            XCTAssertEqual(
                AppLink.authorTab(username: "minji", tab: tab).route, .authorTab(username: "minji", tab: tab), page)
        }
        XCTAssertEqual(link("https://blog.kurl.me/@minji/series?tag=swift"), .authorTab(username: "minji", tab: .series))
        XCTAssertNil(link("https://blog.kurl.me/@minji/Notes"))
        XCTAssertEqual(link("https://blog.kurl.me/@minji/posts"), post("minji", "posts"), "예약 이름이 아니면 글")
    }

    func testASeriesAddressOpensTheSeries() {
        XCTAssertEqual(
            link("https://blog.kurl.me/@minji/series/tokyo-walks"), .series(username: "minji", slug: "tokyo-walks"))
        XCTAssertEqual(
            link("https://blog.kurl.me/en/@minji/series/tokyo-walks/?ref=x#top"),
            .series(username: "minji", slug: "tokyo-walks"))
        XCTAssertEqual(
            link("https://blog.kurl.me/@minji/series/notes"), .series(username: "minji", slug: "notes"),
            "시리즈 슬러그에는 예약 이름이 없다")
        XCTAssertEqual(link("https://blog.kurl.me/@minji/series/ab"), .series(username: "minji", slug: "ab"))
        XCTAssertEqual(
            AppLink.series(username: "minji", slug: "tokyo-walks").route, .series(username: "minji", slug: "tokyo-walks"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/series/a"), "시리즈 슬러그는 두 글자부터")
        XCTAssertNil(link("https://blog.kurl.me/@minji/series/\(String(repeating: "a", count: 201))"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/series/Tokyo-Walks"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/series/tokyo_walks"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/series/tokyo-walks/3"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/collections/12"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/replies/9903"))
    }

    func testPagesTheAppDoesNotDrawStayOnTheWeb() {
        XCTAssertEqual(AppLink.authorPages.count, 11)
        let webOnly = AppLink.authorPages.subtracting(AppLink.authorTabs.keys).union(["tag_filter"])
        XCTAssertEqual(webOnly, ["about", "bookmarks", "liked", "feed", "tag_filter", "opengraph-image"])
        for page in webOnly {
            XCTAssertNil(link("https://blog.kurl.me/@minji/\(page)"), page)
            XCTAssertNil(link("https://blog.kurl.me/ko/@minji/\(page)"), page)
        }
        XCTAssertNil(link("https://blog.kurl.me/"))
        XCTAssertNil(link("https://blog.kurl.me/write"))
        XCTAssertNil(link("https://blog.kurl.me/tags/swift"))
        XCTAssertNil(link("https://blog.kurl.me/remote/12/notes/9903"), "다른 서버 사람의 노트")
        XCTAssertNil(link("https://blog.kurl.me/rooms"))
        XCTAssertNil(link("https://blog.kurl.me/rooms/5"))
        XCTAssertNil(link("https://blog.kurl.me/rooms/join"))
        XCTAssertNil(link("https://blog.kurl.me/rooms/join/r100x/extra"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/notes/9903/quotes"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/first-cup/opengraph-image"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/first-cup?preview=token"), "초안 미리 보기는 웹만 그린다")
        XCTAssertNil(link("https://blog.kurl.me/minji/first-cup"), "@ 없는 경로는 블로그 자체 화면")
    }

    func testAddressesOutsideTheGrammarStayOnTheWeb() {
        XCTAssertNil(link("https://blog.kurl.me/%40minji/first-cup"), "@ 는 글자 그대로만")
        XCTAssertNil(link("https://blog.kurl.me/@"))
        XCTAssertNil(link("https://blog.kurl.me/@minji@example.social"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/First-Cup"), "슬러그는 소문자")
        XCTAssertNil(link("https://blog.kurl.me/@minji/first--cup"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/first_cup"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/%ED%95%9C%EA%B0%95"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/notes/latest"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/notes/0"))
        XCTAssertNil(link("https://blog.kurl.me/@minji/notes/-3"))
        XCTAssertNil(link("https://blog.kurl.me/rooms/join/ab"), "코드는 세 글자부터")
        XCTAssertNil(link("https://blog.kurl.me/rooms/join/r100.x"))
        XCTAssertNil(link("https://blog.kurl.me/rooms/join/\(String(repeating: "a", count: 65))"))
        XCTAssertEqual(link("https://blog.kurl.me/rooms/join/A1_b-2"), .invite(code: "A1_b-2"))
    }

    func testEachLinkNamesTheScreenItOpens() {
        XCTAssertNil(AppLink.invite(code: "r100x").route)
        XCTAssertEqual(AppLink.author(username: "minji").route, .author(username: "minji"))
        XCTAssertEqual(post("minji", "first-cup", key: "s3cret").route, .post(username: "minji", slug: "first-cup"))
        XCTAssertEqual(
            post("minji", "first-cup", highlight: 6001).route,
            .postSpot(username: "minji", slug: "first-cup", spot: .highlight(6001)))
        XCTAssertEqual(AppLink.note(id: 9903).route, .note(id: 9903))
    }

    func testOpeningALinkQueuesItsSheetAndRegistersThePostKey() {
        let router = TabRouter.shared
        let before = router.linkOpens
        defer {
            router.pendingLink = nil
            PostAccess.shared.reset()
        }
        router.open(post("minji", "first-cup", key: "s3cret"))
        XCTAssertEqual(router.pendingLink, post("minji", "first-cup", key: "s3cret"))
        XCTAssertEqual(router.linkOpens, before + 1)
        XCTAssertEqual(PostAccess.shared.credential(username: "minji", slug: "first-cup")?.key, "s3cret")

        router.open(.invite(code: "r100x"))
        XCTAssertEqual(router.pendingLink, .invite(code: "r100x"))
        XCTAssertEqual(router.linkOpens, before + 2)
    }

    func testTheSharedInviteAddressIsBuiltOnTheLinkedDomainWhateverTheServerSends() throws {
        let invite = try JSONDecoder.blog.decode(
            RoomInvite.self,
            from: Data(
                #"""
                {"id": 100, "code": "r100x", "url": "https://kurl.me/R100k",
                 "pageUrl": "https://kurl.me/rooms/join/r100x", "maxUses": null, "uses": 0,
                 "approval": false, "expiresAt": null, "disabled": false}
                """#.utf8))
        let shared = try XCTUnwrap(invite.shareURL)
        XCTAssertEqual(shared.absoluteString, "https://blog.kurl.me/rooms/join/r100x")
        XCTAssertEqual(AppLink(url: shared), .invite(code: "r100x"), "앱이 내보낸 초대 주소를 앱이 못 읽음")
        XCTAssertNil(AppLink.inviteURL(code: ""))
    }

    func testAPastedInviteIsReadLikeTheWebJoinBox() {
        XCTAssertEqual(InviteEntry(pasted: "r100x"), .code("r100x"))
        XCTAssertEqual(InviteEntry(pasted: "  r100x\n"), .code("r100x"))
        XCTAssertEqual(InviteEntry(pasted: "https://blog.kurl.me/rooms/join/r100x"), .code("r100x"))
        XCTAssertEqual(InviteEntry(pasted: "https://blog.kurl.me/ko/rooms/join/r100x?join=1"), .code("r100x"))
        XCTAssertEqual(InviteEntry(pasted: "https://kurl.me/ko/rooms/join/r100x#x"), .code("r100x"))
        XCTAssertEqual(InviteEntry(pasted: "blog.kurl.me/rooms/join/r100x/"), .code("r100x"))
        XCTAssertEqual(InviteEntry(pasted: "https://kurl.me/R100k"), .web(URL(string: "https://kurl.me/R100k")!))
        XCTAssertEqual(InviteEntry(pasted: "kurl.me/R100k"), .web(URL(string: "https://kurl.me/R100k")!))
        XCTAssertEqual(
            InviteEntry(pasted: "https://blog.kurl.me/@minji"), .web(URL(string: "https://blog.kurl.me/@minji")!))
        XCTAssertNil(InviteEntry(pasted: ""))
        XCTAssertNil(InviteEntry(pasted: "   "))
        XCTAssertNil(InviteEntry(pasted: "ab"), "세 글자보다 짧은 코드")
        XCTAssertNil(InviteEntry(pasted: "방 초대 링크"))
        XCTAssertNil(InviteEntry(pasted: "https://example.com/R100k"))
        XCTAssertNil(InviteEntry(pasted: "example.com/abc"))
        XCTAssertNil(InviteEntry(pasted: "ftp://kurl.me/R100k"))
        XCTAssertNil(InviteEntry(pasted: "https://kurl.me.example.com/R100k"))
    }

    func testNoteAddressesInPostsAreStillReadOnBothHosts() {
        XCTAssertEqual(NoteURL.id(from: "https://blog.kurl.me/@yuki_dev/notes/9903"), 9903)
        XCTAssertEqual(NoteURL.id(from: " https://www.kurl.me/ko/p/yuki_dev/notes/9903 "), 9903)
        XCTAssertNil(NoteURL.id(from: "https://example.com/@yuki_dev/notes/9903"))
        XCTAssertNil(NoteURL.id(from: "https://blog.kurl.me/@yuki_dev/notes/abc"))
        XCTAssertNil(NoteURL.id(from: "https://blog.kurl.me/@yuki_dev/notes"))
    }
}
