import XCTest

@testable import kurl

@MainActor
final class RoomBandTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func room(_ id: Int64, daysAgo: Double?, pinned: Bool = false) -> RoomListItem {
        let at = daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }
        let last = at.map {
            RoomListItem.LastNote(
                id: id * 10, excerpt: "글", author: RoomPerson(id: 9, username: "minji", displayName: nil, avatarUrl: nil),
                createdAt: $0)
        }
        return RoomListItem(
            id: id, name: "방 \(id)", memberCount: 3, role: "MEMBER", hiddenFromFeed: false, unreadCount: 0,
            lastActivityAt: at, lastNote: last, faces: [], pinned: pinned)
    }

    func testARoomWithAPostThisWeekIsLivelyAndAnOlderOrEmptyOneIsQuiet() {
        XCTAssertTrue(RoomBand.isLively(room(1, daysAgo: 0.1), now: now))
        XCTAssertTrue(RoomBand.isLively(room(2, daysAgo: 6.9), now: now))
        XCTAssertFalse(RoomBand.isLively(room(3, daysAgo: 7.1), now: now))
        XCTAssertFalse(RoomBand.isLively(room(4, daysAgo: nil), now: now))
    }

    func testPinnedRoomsComeFirstWhateverTheirActivity() {
        let bands = RoomBand.split([room(1, daysAgo: 0.1), room(2, daysAgo: 30, pinned: true), room(3, daysAgo: nil)], now: now)
        XCTAssertEqual(bands.map(\.kind), [.pinned, .today, .quiet])
        XCTAssertEqual(bands.first?.rooms.map(\.id), [2])
    }

    func testReadsAreSentOncePerRoomUpToTheNewestSeen() {
        var reads = RoomReads()
        reads.saw(room: 1, note: 10)
        reads.saw(room: 1, note: 12)
        reads.saw(room: 2, note: 5)
        XCTAssertEqual(reads.takeDue(), [1: 12, 2: 5])
        reads.saw(room: 1, note: 11)
        XCTAssertEqual(reads.takeDue(), [:])
        reads.saw(room: 1, note: 13)
        XCTAssertEqual(reads.takeDue(), [1: 13])
    }
}

@MainActor
final class QuoteReachTests: XCTestCase {
    private let club = NoteRoom(id: 1, name: "동아리 사람들")
    private let classmates = NoteRoom(id: 2, name: "대학 동기")

    private func note(_ visibility: String, room: NoteRoom? = nil) -> Note {
        var note = Note(
            id: 9000, body: "", createdAt: nil, editedAt: nil, likeCount: nil, likedByMe: nil,
            author: Author(id: 1, username: "honggildong", bio: nil, avatarUrl: nil), media: [], quotedPost: nil,
            inReplyToId: nil, replyCount: 0, repostCount: nil, repostedByMe: nil, quotedNote: nil)
        note.visibility = visibility
        note.room = room
        return note
    }

    func testAPublicNoteGoesOutsideRoomsAndIntoAnyRoom() {
        for visibility in ["public", "unlisted"] {
            let reach = QuoteReach(note: note(visibility))
            XCTAssertEqual(reach, .anywhere, visibility)
            XCTAssertNil(reach.room, "공개 노트 인용이 한 방에 묶임")
            XCTAssertTrue(reach.allows(roomId: nil))
            XCTAssertTrue(reach.allows(roomId: club.id))
            XCTAssertTrue(reach.allows(roomId: classmates.id))
        }
    }

    func testARoomNoteGoesOnlyIntoItsOwnRoom() {
        let reach = QuoteReach(note: note("room", room: club))
        XCTAssertEqual(reach.room, club, "방 노트 인용이 그 방에 묶이지 않음")
        XCTAssertTrue(reach.allows(roomId: club.id))
        XCTAssertFalse(reach.allows(roomId: nil), "방 노트가 방 밖으로 나감")
        XCTAssertFalse(reach.allows(roomId: classmates.id), "방 노트가 다른 방으로 나감")
    }

    func testAFollowersOnlyOrDirectNoteGoesNowhere() {
        for visibility in ["private", "direct"] {
            let reach = QuoteReach(note: note(visibility))
            XCTAssertEqual(reach, .nowhere, visibility)
            XCTAssertFalse(reach.allows(roomId: nil))
            XCTAssertFalse(reach.allows(roomId: club.id))
        }
    }

    func testAnOpenPostGoesAnywhereAndARoomPostOnlyIntoItsRoom() {
        for audience in [PostAudience.everyone, .followers, .password] {
            XCTAssertEqual(QuoteReach(post: audience, room: nil), .anywhere, audience.rawValue)
        }
        XCTAssertEqual(QuoteReach(post: nil, room: nil), .anywhere)
        XCTAssertEqual(QuoteReach(post: .unlisted, room: nil), .nowhere)

        let reach = QuoteReach(post: .room, room: club)
        XCTAssertEqual(reach.room, club)
        XCTAssertTrue(reach.allows(roomId: club.id))
        XCTAssertFalse(reach.allows(roomId: nil), "방 글이 방 밖 노트에 인용됨")
        XCTAssertFalse(reach.allows(roomId: classmates.id), "방 글이 다른 방 노트에 인용됨")
        XCTAssertEqual(QuoteReach(post: .room, room: nil), .nowhere, "어느 방 글인지 모르는데 인용을 내놓음")
    }

    func testAQuoteIsListedOnlyInsideTheSameWall() {
        let open = QuoteReach(post: .everyone, room: nil)
        XCTAssertTrue(open.lists(note("public")))
        XCTAssertTrue(open.lists(note("unlisted")))
        XCTAssertFalse(open.lists(note("private")), "팔로워만 보는 인용이 공개 글의 노트 목록에 듦")
        XCTAssertFalse(open.lists(note("room", room: club)), "방 안에서 한 인용이 방 밖 목록에 듦")

        let inRoom = QuoteReach(post: .room, room: club)
        XCTAssertTrue(inRoom.lists(note("room", room: club)))
        XCTAssertFalse(inRoom.lists(note("room", room: classmates)))
        XCTAssertFalse(inRoom.lists(note("public")))
        XCTAssertFalse(QuoteReach.nowhere.lists(note("public")))
    }

    func testANewQuoteJoinsTheListOfTheQuotedNoteOnlyInTheSamePlace() {
        XCTAssertTrue(QuoteReach.landsBeside(note("public"), note("public")))
        XCTAssertTrue(QuoteReach.landsBeside(note("public"), note("private")))
        XCTAssertTrue(QuoteReach.landsBeside(note("room", room: club), note("room", room: club)))
        XCTAssertFalse(
            QuoteReach.landsBeside(note("public"), note("room", room: club)),
            "방에 올린 인용이 공개 목록에 끼어듦")
        XCTAssertFalse(QuoteReach.landsBeside(note("room", room: club), note("room", room: classmates)))
    }
}

@MainActor
final class RoomQuoteMockTests: XCTestCase {
    private func send<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]? = nil) throws -> T {
        let data = try MockBackend.respond(
            path: path, method: method, body: try body.map { try JSONSerialization.data(withJSONObject: $0) })
        return try JSONDecoder.blog.decode(T.self, from: try XCTUnwrap(data, "\(method) \(path) 를 목이 모름"))
    }

    private func post(_ draft: [String: Any]) throws -> Note { try send("POST", "notes", draft) }

    private func refusal(_ path: String = "notes", body: [String: Any]) -> String? {
        do {
            _ = try MockBackend.respond(path: path, method: "POST", body: try JSONSerialization.data(withJSONObject: body))
            return nil
        } catch let APIError.server(_, code, _) {
            return code
        } catch {
            return "\(error)"
        }
    }

    func testARoomNoteIsQuotedInItsOwnRoomAndCountedThere() throws {
        let made = try post(["body": "나도 어제 갔는데", "quotedNoteId": 9901, "roomId": 1])
        XCTAssertEqual(made.room?.id, 1)
        XCTAssertEqual(made.quotedNote?.id, 9901)

        let quotes: NoteFeed = try send("GET", "public/notes/9901/quotes")
        XCTAssertTrue(quotes.items.contains { $0.id == made.id })
        let quoted: NoteThread = try send("GET", "public/notes/9901")
        XCTAssertEqual(quoted.note.quoteCount, Int64(quotes.items.count))
        let timeline: HomeFeedBatch = try send("GET", "rooms/1/items")
        XCTAssertEqual(timeline.items.first?.note?.id, made.id)
    }

    func testARoomNoteIsRefusedOutsideItsRoom() {
        XCTAssertEqual(refusal(body: ["body": "밖으로", "quotedNoteId": 9901]), "NOTE_NOT_SHAREABLE")
        XCTAssertEqual(refusal(body: ["body": "다른 방으로", "quotedNoteId": 9901, "roomId": 2]), "NOTE_NOT_SHAREABLE")
    }

    func testARoomPostIsQuotedInItsOwnRoomAndRefusedElsewhere() throws {
        let made = try post(["body": "이 글 좋았다", "quotedPostId": 8801, "roomId": 1])
        XCTAssertEqual(made.quotedPost?.id, 8801)
        XCTAssertEqual(made.quotedPost?.audience, .room)
        XCTAssertNil(made.quotedPost?.locked)
        XCTAssertEqual(made.quotedPost?.cardMarks.isMarked, false, "방 글 인용 카드에 자물쇠나 표시가 붙음")
        XCTAssertTrue(
            QuotedPost(id: 1, title: "", slug: "", authorUsername: "", audience: .followers).cardMarks.isMarked,
            "팔로워만 글의 인용 카드 표시가 사라짐")
        let quotes: PostQuotesPage = try send("GET", "public/posts/8801/quotes")
        XCTAssertTrue(quotes.items.contains { $0.id == made.id })
        XCTAssertEqual(quotes.total, quotes.items.count)

        XCTAssertEqual(refusal(body: ["body": "밖으로", "quotedPostId": 8801]), "NOTE_QUOTE_NOT_FOUND")
        XCTAssertEqual(refusal(body: ["body": "다른 방으로", "quotedPostId": 8801, "roomId": 2]), "NOTE_QUOTE_NOT_FOUND")
    }

    func testAPublicNoteIsQuotedIntoARoomWithoutBeingCountedOutside() throws {
        let before: NoteThread = try send("GET", "public/notes/9501")
        let made = try post(["body": "방에 가져옴", "quotedNoteId": 9501, "roomId": 2])
        XCTAssertEqual(made.room?.id, 2)
        XCTAssertEqual(made.quotedNote?.id, 9501)

        let after: NoteThread = try send("GET", "public/notes/9501")
        XCTAssertEqual(after.note.quoteCount, before.note.quoteCount, "방 안의 인용이 방 밖 수에 잡힘")
        let quotes: NoteFeed = try send("GET", "public/notes/9501/quotes")
        XCTAssertFalse(quotes.items.contains { $0.id == made.id }, "방 안의 인용이 방 밖 목록에 보임")
        let everyone: NoteFeed = try send("GET", "public/notes")
        XCTAssertFalse(everyone.items.contains { $0.id == made.id }, "방 노트가 공개 피드에 섞임")
    }

    func testAnOpenPostIsQuotedIntoARoom() throws {
        let made = try post(["body": "같이 읽자", "quotedPostId": 9301, "roomId": 1])
        XCTAssertEqual(made.room?.id, 1)
        XCTAssertEqual(made.quotedPost?.slug, "picking-mt-photos")
    }

    func testARoomIAmNotInTakesNoNote() {
        XCTAssertEqual(refusal(body: ["body": "초대만 받은 방", "roomId": 4]), "NOTE_ROOM_NOT_FOUND")
        XCTAssertEqual(
            refusal(body: ["body": "방도 인용도 안 됨", "quotedNoteId": 9901, "roomId": 4]), "NOTE_ROOM_NOT_FOUND",
            "방 확인이 인용 확인보다 먼저가 아님")
    }

    func testAfterLeavingTheRoomMyNoteStillReadsWithoutItsQuotedRoomPost() throws {
        let made = try post(["body": "레시피 고마워", "quotedPostId": 8803, "roomId": 5])
        XCTAssertEqual(made.quotedPost?.id, 8803)

        _ = try MockBackend.respond(path: "rooms/5/leave", method: "POST", body: nil)
        let mine: NoteThread = try send("GET", "public/notes/\(made.id)")
        XCTAssertEqual(mine.note.body, "레시피 고마워")
        XCTAssertNil(mine.note.quotedPost, "방을 나간 사람에게 방 글 카드가 남음")
    }

    func testThreadsAndScheduledNotesGetTheSameAnswer() {
        let outside: [String: Any] = ["body": "밖으로", "quotedNoteId": 9901]
        XCTAssertEqual(refusal("notes/threads", body: ["notes": [outside, ["body": "이어서"]]]), "NOTE_NOT_SHAREABLE")
        XCTAssertEqual(
            refusal("notes/scheduled", body: ["note": outside, "scheduledAt": "2030-01-01T00:00:00Z"]),
            "NOTE_NOT_SHAREABLE")
    }

    func testARoomPostCarriesItsRoomAndANoteOfThatRoom() throws {
        let inside: PublicPostDetail = try send("GET", "public/profiles/yuki_dev/posts/rainy-mt-night")
        XCTAssertEqual(inside.post.room?.id, 1)
        XCTAssertEqual(inside.post.audience, .room)
        let address = try XCTUnwrap(inside.blocks.first { $0.kind == .embed }?.content)
        XCTAssertEqual(NoteURL.id(from: address), 9903)

        let outside: PublicPostDetail = try send("GET", "public/profiles/yuki_dev/posts/picking-mt-photos")
        XCTAssertNil(outside.post.room)
        XCTAssertEqual(outside.blocks.first { $0.kind == .embed }?.content, address)

        let embedded: NoteThread = try send("GET", "public/notes/9903")
        XCTAssertTrue(QuoteReach(note: embedded.note).allows(roomId: inside.post.room?.id), "같은 방 글에서 카드가 아님")
        XCTAssertFalse(QuoteReach(note: embedded.note).allows(roomId: outside.post.room?.id), "방 밖 글에서 카드로 그려짐")
        let carrying: PublicFeedView = try send("GET", "public/notes/9903/posts")
        XCTAssertEqual(carrying.items.map(\.id), [8801])
    }
}

@MainActor
final class RoomInviteMockTests: XCTestCase {
    private func send<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]? = nil) throws -> T {
        let data = try MockBackend.respond(
            path: path, method: method, body: try body.map { try JSONSerialization.data(withJSONObject: $0) })
        return try JSONDecoder.blog.decode(T.self, from: try XCTUnwrap(data, "\(method) \(path) 를 목이 모름"))
    }

    private func landing(_ code: String) throws -> RoomInviteLanding { try send("GET", "public/room-invites/\(code)") }

    private func join(_ code: String) throws -> RoomJoined { try send("POST", "room-invites/\(code)/join", [:]) }

    private func block(_ attempt: () throws -> Void) -> RoomInviteBlock? {
        do {
            try attempt()
            return nil
        } catch {
            return RoomInviteBlock(error: error)
        }
    }

    func testAnOpenInviteShowsTheRoomAndLetsMeIn() throws {
        let shown = try landing("mockjoin")
        XCTAssertEqual(shown.roomName, "주말 러닝")
        XCTAssertEqual(shown.inviter?.username, "minji")
        XCTAssertEqual(shown.memberCount, 3)
        XCTAssertEqual(shown.members.map(\.username), ["minji", "junho", "haneul"])
        XCTAssertFalse(shown.approval)
        XCTAssertNil(RoomInviteBlock(landing: shown))

        let mineBefore: [RoomListItem] = try send("GET", "rooms")
        XCTAssertFalse(mineBefore.contains { $0.id == 8 })
        let result = try join("mockjoin")
        XCTAssertEqual(result.status, "joined")
        XCTAssertEqual(result.roomId, 8)
        XCTAssertTrue(result.joined)

        let mine: [RoomListItem] = try send("GET", "rooms")
        XCTAssertTrue(mine.contains { $0.id == 8 }, "들어간 방이 내 방 목록에 없음")
        let detail: RoomDetail = try send("GET", "rooms/8")
        XCTAssertTrue(detail.members.contains { $0.username == "honggildong" })
        XCTAssertEqual(try landing("mockjoin").memberCount, 4)

        let again = try join("mockjoin")
        XCTAssertEqual(again.status, "already_member")
        XCTAssertTrue(again.joined, "이미 멤버인 방은 그대로 열려야 함")
    }

    func testAnApprovalInviteOnlyAsks() throws {
        let shown = try landing("mockask")
        XCTAssertTrue(shown.approval)
        XCTAssertNil(RoomInviteBlock(landing: shown))

        let result = try join("mockask")
        XCTAssertEqual(result.status, "requested")
        XCTAssertFalse(result.joined)
        XCTAssertEqual(try join("mockask").status, "requested")
        let mine: [RoomListItem] = try send("GET", "rooms")
        XCTAssertFalse(mine.contains { $0.id == result.roomId }, "승인 전인데 방 목록에 들어감")
    }

    func testAnInviteWithoutAnInviterStillShowsTheRoom() throws {
        let shown = try landing("mocknoinviter")
        XCTAssertNil(shown.inviter)
        XCTAssertEqual(shown.roomName, "보드게임")
    }

    func testASpentInviteSaysWhyBeforeAndAfterTrying() throws {
        let spent: [(String, RoomInviteBlock)] = [
            ("mockexpired", .expired), ("mockdisabled", .disabled), ("mockusedup", .usedUp), ("mockfull", .full),
        ]
        for (code, expected) in spent {
            let shown = try landing(code)
            XCTAssertFalse(shown.usable, code)
            XCTAssertEqual(RoomInviteBlock(landing: shown), expected, code)
            XCTAssertEqual(block { _ = try join(code) }, expected, code)
        }
    }

    func testARemovedPersonIsRefusedOnlyWhenTrying() throws {
        XCTAssertNil(RoomInviteBlock(landing: try landing("mockremoved")))
        XCTAssertEqual(block { _ = try join("mockremoved") }, .removed)
    }

    func testAnUnknownCodeIsAMissingInvite() {
        XCTAssertEqual(block { _ = try landing("nope") }, .missing)
        XCTAssertEqual(block { _ = try join("nope") }, .missing)
    }

    func testALinkIMadeLeadsBackToMyOwnRoom() throws {
        let made: RoomInvite = try send("POST", "rooms/1/invites", [:])
        XCTAssertEqual(made.shareURL?.absoluteString, "https://blog.kurl.me/rooms/join/\(made.code)")
        let shown = try landing(made.code)
        XCTAssertEqual(shown.roomName, "동아리 사람들")
        XCTAssertTrue(shown.usable)
        let result = try join(made.code)
        XCTAssertEqual(result.roomId, 1)
        XCTAssertTrue(result.joined)

        let off: RoomInvite = try send("DELETE", "rooms/1/invites/\(made.id)")
        XCTAssertTrue(off.disabled)
        XCTAssertEqual(RoomInviteBlock(landing: try landing(made.code)), .disabled)
    }

    func testOnlyInviteRefusalsAreReadAsBlockedInvites() {
        XCTAssertEqual(RoomInviteBlock(status: 404), .missing)
        XCTAssertEqual(RoomInviteBlock(status: 403, code: "ROOM_REMOVED"), .removed)
        XCTAssertEqual(RoomInviteBlock(status: 409, code: "ROOM_FULL"), .full)
        XCTAssertEqual(
            RoomInviteBlock(status: 410, code: "ROOM_INVITE_UNUSABLE", detail: "this invite lets no one in: used_up"),
            .usedUp)
        XCTAssertEqual(
            RoomInviteBlock(status: 410, code: "ROOM_INVITE_UNUSABLE", detail: "this invite lets no one in: full \n"),
            .full)
        XCTAssertEqual(RoomInviteBlock(status: 410, detail: "gone"), .disabled, "까닭을 못 읽은 410")
        XCTAssertNil(RoomInviteBlock(status: 403, code: "ACCOUNT_SUSPENDED"), "정지된 계정을 내보내진 사람으로 읽음")
        XCTAssertNil(RoomInviteBlock(status: 500))
        XCTAssertNil(RoomInviteBlock(status: 401))
        XCTAssertNil(RoomInviteBlock(error: APIError.transport(URLError(.timedOut))))
        XCTAssertNil(RoomInviteBlock(error: URLError(.timedOut)))
        XCTAssertEqual(RoomInviteBlock(error: APIError.http(status: 404)), .missing)
    }
}

@MainActor
final class RoomInviteRequestTests: XCTestCase {
    override func setUp() async throws {
        InviteServer.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [InviteServer.self]
        RoomAPI.client = APIClient(
            session: URLSession(configuration: config), viewerToken: { nil }, bearerToken: { "token-1" })
    }

    override func tearDown() async throws {
        RoomAPI.client = .shared
        InviteServer.reset()
    }

    func testTheLandingIsReadWithoutSigningInAndJoiningCarriesTheToken() async throws {
        InviteServer.script(
            "GET /public/room-invites/r100x", 200,
            #"{"roomName":"동아리 사람들","inviter":null,"memberCount":4,"members":[],"approval":true,"usable":true,"reason":null}"#)
        InviteServer.script("POST /room-invites/r100x/join", 200, #"{"status":"requested","roomId":1}"#)

        let shown = try await RoomAPI.landing(code: "r100x")
        XCTAssertEqual(shown.roomName, "동아리 사람들")
        XCTAssertTrue(shown.approval)
        let result = try await RoomAPI.join(code: "r100x")
        XCTAssertFalse(result.joined)

        let sent = InviteServer.requests
        XCTAssertEqual(sent.map(\.route), ["GET /public/room-invites/r100x", "POST /room-invites/r100x/join"])
        XCTAssertNil(sent[0].authorization, "초대 화면을 보는 데 로그인을 요구함")
        XCTAssertEqual(sent[1].authorization, "Bearer token-1")
    }

    func testServerRefusalsArriveAsBlockedInvites() async {
        let refusals: [(Int, String, RoomInviteBlock)] = [
            (404, #"{"status":404,"code":"ROOM_INVITE_NOT_FOUND","detail":"invite not found"}"#, .missing),
            (403, #"{"status":403,"code":"ROOM_REMOVED","detail":"the owner removed you from this room"}"#, .removed),
            (409, #"{"status":409,"code":"ROOM_FULL","detail":"a room holds at most 50 members","reason":"full"}"#, .full),
            (410, #"{"status":410,"code":"ROOM_INVITE_UNUSABLE","detail":"this invite lets no one in: expired","reason":"expired"}"#, .expired),
        ]
        for (status, body, expected) in refusals {
            InviteServer.script("POST /room-invites/r100x/join", status, body)
            do {
                _ = try await RoomAPI.join(code: "r100x")
                XCTFail("\(status) 가 성공으로 읽힘")
            } catch {
                XCTAssertEqual(RoomInviteBlock(error: error), expected, "\(status)")
            }
        }
        InviteServer.script("POST /room-invites/r100x/join", 503, "{}")
        do {
            _ = try await RoomAPI.join(code: "r100x")
            XCTFail("503 이 성공으로 읽힘")
        } catch {
            XCTAssertNil(RoomInviteBlock(error: error), "서버 장애를 막힌 초대로 읽음")
        }
    }
}

@MainActor
final class RoomChooserTests: XCTestCase {
    private static var kept: [AnyObject] = []

    private enum Failure: Error {
        case offline
    }

    private final class Calls {
        var asked: [String] = []
    }

    private let yuki = RoomPerson(id: 2, username: "yuki_dev", displayName: nil, avatarUrl: nil)
    private let room = RoomListItem(
        id: 2, name: "대학 동기", memberCount: 3, role: "MEMBER", hiddenFromFeed: false, unreadCount: 0,
        lastActivityAt: nil, lastNote: nil, faces: nil, pinned: nil)

    private func waiting(_ person: RoomPerson) -> RoomInvitee {
        RoomInvitee(person: person, inviterId: 1, invitedAt: nil)
    }

    private func detail(members: [Int64]) throws -> RoomDetail {
        let rows = members.map { #"{"id":\#($0),"username":"u\#($0)","displayName":null,"avatarUrl":null,"role":"MEMBER"}"# }
        let json = #"""
        {"id":2,"name":"대학 동기","role":"MEMBER","approvalRequired":false,"hiddenFromFeed":false,
         "memberCount":\#(members.count),"members":[\#(rows.joined(separator: ","))]}
        """#
        return try JSONDecoder.blog.decode(RoomDetail.self, from: Data(json.utf8))
    }

    private func model(
        _ calls: Calls, waiting: [RoomInvitee] = [], sent: [RoomInvitee] = [], members: [Int64] = [],
        fails: Bool = false
    ) -> RoomChooserModel {
        let model = RoomChooserModel(
            person: yuki,
            mine: { [room] in [room] },
            waiting: { _ in
                calls.asked.append("waiting")
                if fails { throw Failure.offline }
                return waiting
            },
            send: { _, ids in
                calls.asked.append("send \(ids)")
                return sent
            },
            detail: { [self] _ in
                calls.asked.append("detail")
                return try detail(members: members)
            })
        Self.kept.append(model)
        return model
    }

    func testTheEntryShowsForAnotherKurlAccountOnlyWhenSignedInAndNotBlocked() {
        let other = Author(id: 2, username: "yuki_dev", bio: nil, avatarUrl: nil)
        let remote = Author(
            id: -9800, username: "mina@mastodon.social", bio: nil, avatarUrl: nil, displayName: "Mina",
            remoteId: 9800)

        XCTAssertTrue(RoomInviteEntry.shows(for: other, me: 1, blocked: false))
        XCTAssertFalse(RoomInviteEntry.shows(for: other, me: nil, blocked: false))
        XCTAssertFalse(RoomInviteEntry.shows(for: other, me: 2, blocked: false))
        XCTAssertFalse(RoomInviteEntry.shows(for: other, me: 1, blocked: true))
        XCTAssertFalse(RoomInviteEntry.shows(for: remote, me: 1, blocked: false))
    }

    func testSomeoneAlreadyWaitingIsNotInvitedAgain() async throws {
        let calls = Calls()
        let subject = model(calls, waiting: [waiting(yuki)])

        let answer = try await subject.invite(to: room)

        XCTAssertEqual(answer, .alreadyInvited)
        XCTAssertEqual(calls.asked, ["waiting"])
        XCTAssertEqual(subject.answers[room.id], .alreadyInvited)
        XCTAssertNil(subject.sending)
    }

    func testAnInviteThatLandsInTheWaitingListIsSent() async throws {
        let calls = Calls()
        let subject = model(calls, sent: [waiting(yuki)])

        let answer = try await subject.invite(to: room)

        XCTAssertEqual(answer, .invited)
        XCTAssertEqual(calls.asked, ["waiting", "send [2]"])
    }

    func testAnInviteTheServerSkippedIsAMemberOrSomeoneWhoCannotBeInvited() async throws {
        let inside = Calls()
        let member = try await model(inside, members: [1, 2]).invite(to: room)
        let outside = Calls()
        let skipped = try await model(outside, members: [1, 3]).invite(to: room)

        XCTAssertEqual(member, .alreadyMember)
        XCTAssertEqual(skipped, .unreachable)
        XCTAssertEqual(inside.asked, ["waiting", "send [2]", "detail"])
        XCTAssertEqual(outside.asked, ["waiting", "send [2]", "detail"])
    }

    func testAFailureLeavesTheRoomUnmarked() async {
        let calls = Calls()
        let subject = model(calls, fails: true)

        do {
            _ = try await subject.invite(to: room)
            XCTFail("실패가 성공으로 읽힘")
        } catch {
            XCTAssertNil(subject.answers[room.id])
            XCTAssertNil(subject.sending)
        }
    }

    func testEachAnswerHasItsOwnLineAndWord() {
        XCTAssertEqual(
            RoomInviteAnswer.invited.message(room: "대학 동기"), String(localized: "\("대학 동기")에 초대했어요"))
        XCTAssertEqual(RoomInviteAnswer.alreadyInvited.message(room: "x"), String(localized: "이미 초대했어요"))
        XCTAssertEqual(RoomInviteAnswer.alreadyMember.message(room: "x"), String(localized: "이미 멤버예요"))
        XCTAssertEqual(
            RoomInviteAnswer.unreachable.message(room: "x"), String(localized: "초대할 수 없는 사람이에요"))
        XCTAssertNil(RoomInviteAnswer.unreachable.word)
        XCTAssertNotNil(RoomInviteAnswer.alreadyMember.word)
    }

    func testLoadingListsMyRooms() async {
        let subject = model(Calls())

        await subject.load()

        XCTAssertEqual(subject.rooms.map(\.name), ["대학 동기"])
    }
}

private final class InviteServer: URLProtocol, @unchecked Sendable {
    struct Sent {
        let route: String
        let authorization: String?
    }

    nonisolated(unsafe) private static var replies: [String: [(status: Int, body: String)]] = [:]
    nonisolated(unsafe) private static var sent: [Sent] = []
    private static let lock = NSLock()

    static func script(_ route: String, _ status: Int, _ body: String) {
        lock.lock()
        replies[route, default: []].append((status, body))
        lock.unlock()
    }

    static var requests: [Sent] {
        lock.lock()
        defer { lock.unlock() }
        return sent
    }

    static func reset() {
        lock.lock()
        replies = [:]
        sent = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path.replacingOccurrences(of: "/api/v1", with: "") ?? ""
        let route = "\(request.httpMethod ?? "GET") \(path)"
        Self.lock.lock()
        Self.sent.append(Sent(route: route, authorization: request.value(forHTTPHeaderField: "Authorization")))
        let reply = Self.replies[route]?.isEmpty == false ? Self.replies[route]!.removeFirst() : nil
        Self.lock.unlock()
        let answer = reply ?? (status: 500, body: "{}")
        let response = HTTPURLResponse(
            url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
