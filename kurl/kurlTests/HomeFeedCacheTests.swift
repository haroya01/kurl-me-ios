import XCTest

@testable import kurl

@MainActor
final class HomeFeedCacheTests: XCTestCase {
    private static var kept: [AnyObject] = []

    private static func note(_ id: Int64, author: String = "author", room: String = "null") -> String {
        #"{"kind":"note","note":{"id":\#(id),"body":"n\#(id)","createdAt":"2026-10-22T01:00:00Z","editedAt":null,"likeCount":null,"likedByMe":null,"author":{"id":1,"username":"\#(author)","bio":null,"avatarUrl":null},"media":[],"quotedPost":null,"inReplyToId":null,"replyCount":0,"repostCount":null,"repostedByMe":null,"quotedNote":null,"room":\#(room)}}"#
    }

    private static func post(_ id: Int64) -> String {
        #"{"kind":"post","post":{"id":\#(id),"author":{"id":2,"username":"writer","bio":null,"avatarUrl":null},"slug":"p\#(id)","title":"글 \#(id)","excerpt":"요약","ogImageUrl":null,"languageTag":"ko","tags":[],"publishedAt":"2026-10-22T00:00:00Z","viewCount":3,"likeCount":5}}"#
    }

    private static func remote(_ id: Int64, author: String = "far") -> String {
        note(id, author: author).replacingOccurrences(
            of: #"{"kind":"note","note":{"#,
            with: #"{"kind":"remote","remote":{"uri":"https://far.example/n/\#(id)","#)
    }

    private static func page(_ items: [String], next: String? = "1.1") -> Data {
        Data(#"{"items":[\#(items.joined(separator: ","))],"next":\#(next.map { "\"\($0)\"" } ?? "null"),"newest":"0.9"}"#.utf8)
    }

    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func cache(now: @escaping () -> Date = Date.init) -> HomeFeedCache {
        let cache = HomeFeedCache(directory: directory, now: now)
        Self.kept.append(cache)
        return cache
    }

    private func store(
        _ cache: HomeFeedCache, _ data: Data, tab: HomeFeedTab = .forYou,
        ticket: HomeFeedCache.Ticket? = nil, withheld: @escaping (HomeFeedItem) -> Bool = { _ in false }
    ) async throws {
        let batch = try JSONDecoder.blog.decode(HomeFeedBatch.self, from: data)
        cache.store(data, batch: batch, tab: tab, ticket: ticket ?? cache.ticket(), withheld: withheld)
        await cache.settle()
    }

    func testTheLastFirstPageComesBackPerTab() async throws {
        let cache = cache()
        try await store(cache, Self.page([Self.note(2), Self.post(7)]))

        let forYou = await cache.read(.forYou)
        XCTAssertEqual(forYou?.items.map(\.id), ["note-2", "post-7"])
        XCTAssertEqual(forYou?.next, "1.1")
        XCTAssertEqual(forYou?.newest, "0.9")
        let following = await cache.read(.following)
        XCTAssertNil(following)
        let blog = await cache.read(.blog)
        XCTAssertNil(blog)
    }

    func testOtherServerRowsComeBackUnlessWithheld() async throws {
        let cache = cache()
        try await store(cache, Self.page([Self.remote(9700), Self.note(1), Self.remote(9701, author: "blocked")])) {
            $0.keptNote?.author.username == "blocked"
        }
        let saved = await cache.read(.forYou)
        XCTAssertEqual(saved?.items.map(\.id), ["remote-n-9700", "note-1"])
    }

    func testRoomNotesNeverReachTheDisk() async throws {
        let cache = cache()
        let data = Self.page([Self.note(1), Self.note(2, room: #"{"id":5,"name":"우리 가족"}"#), Self.note(3)])
        try await store(cache, data, withheld: HomeFeedCache.withheld)

        let saved = await cache.read(.forYou)
        XCTAssertEqual(saved?.items.map(\.id), ["note-1", "note-3"])
        let raw = try String(contentsOf: directory.appendingPathComponent("guest-for-you.json"), encoding: .utf8)
        XCTAssertFalse(raw.contains("우리 가족"))
    }

    func testWithheldItemsAreLeftOut() async throws {
        let cache = cache()
        try await store(cache, Self.page([Self.note(1, author: "kim"), Self.note(2, author: "blocked")])) {
            $0.note?.author.username == "blocked"
        }
        let saved = await cache.read(.forYou)
        XCTAssertEqual(saved?.items.map(\.id), ["note-1"])
    }

    func testAWipeDropsEverythingAndAnAnswerAskedBeforeItIsNotSaved() async throws {
        let cache = cache()
        try await store(cache, Self.page([Self.note(1)]))
        let before = cache.ticket()

        cache.wipe()
        try await store(cache, Self.page([Self.note(2)]), ticket: before)

        let saved = await cache.read(.forYou)
        XCTAssertNil(saved, "a page asked for by the account before the wipe never lands for the next one")
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testADayOldPageIsNotShown() async throws {
        var clock = Date()
        let cache = cache(now: { clock })
        try await store(cache, Self.page([Self.note(1)]))

        clock += HomeFeedCache.maxAge - 60
        let fresh = await cache.read(.forYou)
        XCTAssertNotNil(fresh)
        clock += 120
        let stale = await cache.read(.forYou)
        XCTAssertNil(stale)
    }

    func testSigningOutWipesTheHomeCache() {
        let before = HomeFeedCache.shared.generation
        AuthStore.shared.signOut()
        XCTAssertGreaterThan(HomeFeedCache.shared.generation, before)
    }

    func testBlockingAndUnblockingWipeTheHomeCache() async throws {
        let store = BlockStore(api: BlockStore.API(list: { [] }, block: { _ in }, unblock: { _ in }))
        Self.kept.append(store)
        let before = HomeFeedCache.shared.generation
        try await store.block(id: 9, username: "spam")
        XCTAssertEqual(HomeFeedCache.shared.generation, before + 1)
        try await store.unblock(id: 9, username: "spam")
        XCTAssertEqual(HomeFeedCache.shared.generation, before + 2)
    }

    func testDeletingANoteWipesTheHomeCache() {
        let model = HomeFeedViewModel(tab: .forYou, cached: { _ in nil })
        Self.kept.append(model)
        let before = HomeFeedCache.shared.generation
        model.removed(7)
        XCTAssertGreaterThan(HomeFeedCache.shared.generation, before)
    }

    func testMutingWipesTheHomeCache() {
        let before = HomeFeedCache.shared.generation
        NoteFeedPreferences.shared.mutesChanged()
        XCTAssertGreaterThan(HomeFeedCache.shared.generation, before)
    }

    func testTheSavedPageShowsAtOnceAndTheNetworkReplacesIt() async throws {
        let saved = try JSONDecoder.blog.decode(HomeFeedBatch.self, from: Self.page([Self.note(1), Self.note(2)]))
        let fresh = try JSONDecoder.blog.decode(HomeFeedBatch.self, from: Self.page([Self.note(3), Self.note(1)], next: nil))
        var shownBeforeNetwork: [String] = []
        var settledCount = 0
        var settledBeforeNetwork = 0
        var model: HomeFeedViewModel!
        model = HomeFeedViewModel(
            tab: .forYou,
            settled: { settledCount += 1 },
            cached: { _ in saved },
            load: { _, _ in
                shownBeforeNetwork = model.items.map(\.id)
                settledBeforeNetwork = settledCount
                return fresh
            })
        Self.kept.append(model)

        await model.reload(settlesLaunch: true)

        XCTAssertEqual(shownBeforeNetwork, ["note-1", "note-2"])
        XCTAssertEqual(model.items.map(\.id), ["note-3", "note-1"])
        XCTAssertNil(model.next)
        XCTAssertEqual(settledBeforeNetwork, 1, "the splash lifts on the saved page, not on the network")
    }

    func testOfflineKeepsTheSavedPage() async throws {
        let saved = try JSONDecoder.blog.decode(HomeFeedBatch.self, from: Self.page([Self.note(1)]))
        let model = HomeFeedViewModel(
            tab: .forYou, cached: { _ in saved },
            load: { _, _ in throw APIError.transport(URLError(.notConnectedToInternet)) })
        Self.kept.append(model)

        await model.reload()

        XCTAssertEqual(model.items.map(\.id), ["note-1"])
        guard case .loaded = model.phase else { return XCTFail("offline with a saved page still shows it") }
    }
}

final class LossyListDecodingTests: XCTestCase {
    private func post(_ id: Int, username: String?) -> String {
        let name = username.map { "\"\($0)\"" } ?? "null"
        return #"{"id":\#(id),"author":{"id":\#(id + 40),"username":\#(name),"bio":null,"avatarUrl":null},"slug":"p\#(id)","title":"글 \#(id)","excerpt":null,"ogImageUrl":null,"languageTag":"ko","tags":["Java"],"publishedAt":"2026-11-28T07:27:00Z","viewCount":3,"likeCount":5}"#
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder.blog.decode(type, from: Data(json.utf8))
    }

    func testAFeedPageDropsOnlyTheRowWhoseAuthorHasNoUsername() throws {
        let page = try decode(PublicFeedView.self, """
            {"items":[\(post(159, username: "eunseong")),\(post(160, username: nil)),\(post(161, username: "honggildong"))],
             "page":0,"size":20,"hasNext":true}
            """)

        XCTAssertEqual(page.items.map(\.id), [159, 161])
        XCTAssertTrue(page.hasNext)
    }

    func testTheHomeFeedDropsOnlyTheRowWhoseAuthorHasNoUsername() throws {
        let batch = try decode(HomeFeedBatch.self, """
            {"items":[{"kind":"post","post":\(post(1, username: "a"))},{"kind":"post","post":\(post(160, username: nil))},
                      {"kind":"post","post":\(post(2, username: "b"))}],"next":"1.1"}
            """)

        XCTAssertEqual(batch.items.map(\.id), ["post-1", "post-2"])
        XCTAssertEqual(batch.next, "1.1")
    }

    func testSuggestedAuthorsDropOnlyTheOneWithoutAUsername() throws {
        let authors = try decode(LossyArray<SuggestedAuthor>.self, """
            [{"author":{"id":1,"username":"a","bio":null,"avatarUrl":null},"postCount":3},
             {"author":{"id":49,"username":null,"bio":null,"avatarUrl":null},"postCount":1},
             {"author":{"id":2,"username":"b","bio":null,"avatarUrl":null},"postCount":2}]
            """).wrappedValue

        XCTAssertEqual(authors.map(\.author.username), ["a", "b"])
    }

    func testARoomKeepsItsOtherMembersWhenOneHasNoUsername() throws {
        let room = try decode(RoomDetail.self, """
            {"id":7,"name":"주말 등산","role":"OWNER","approvalRequired":false,"hiddenFromFeed":false,"memberCount":3,
             "members":[{"id":1,"username":"honggildong","displayName":null,"avatarUrl":null,"role":"OWNER"},
                        {"id":49,"username":null,"displayName":null,"avatarUrl":null,"role":"MEMBER"},
                        {"id":2,"username":"minji","displayName":"민지","avatarUrl":null,"role":"MEMBER"}]}
            """)

        XCTAssertEqual(room.members.map(\.username), ["honggildong", "minji"])
        XCTAssertEqual(room.memberCount, 3)
    }

    func testTheRoomListKeepsARoomWhoseFaceOrLastAuthorHasNoUsername() throws {
        let rooms = try decode(LossyArray<RoomListItem>.self, """
            [{"id":7,"name":"주말 등산","memberCount":3,"role":"OWNER","hiddenFromFeed":false,"unreadCount":2,
              "lastActivityAt":"2026-11-28T07:27:00Z",
              "lastNote":{"id":90,"excerpt":"토요일 9시","author":{"id":49,"username":null,"displayName":null,"avatarUrl":null},
                          "createdAt":"2026-11-28T07:27:00Z"},
              "faces":[{"id":49,"username":null,"displayName":null,"avatarUrl":null},
                       {"id":2,"username":"minji","displayName":"민지","avatarUrl":null}],
              "pinned":true},
             {"id":8,"name":"독서","memberCount":2,"role":"MEMBER","hiddenFromFeed":false,"unreadCount":0,
              "lastActivityAt":null,"lastNote":null}]
            """).wrappedValue

        XCTAssertEqual(rooms.map(\.id), [7, 8])
        XCTAssertNil(rooms[0].lastNote)
        XCTAssertEqual(rooms[0].faces?.map(\.username), ["minji"])
        XCTAssertEqual(rooms[0].pinned, true)
        XCTAssertNil(rooms[1].faces)
    }

    func testAPageThatIsNotAListStillFails() {
        XCTAssertThrowsError(try decode(PublicFeedView.self, #"{"items":null,"page":0,"size":20,"hasNext":false}"#))
        XCTAssertThrowsError(try decode(PublicFeedView.self, #"{"page":0,"size":20,"hasNext":false}"#))
    }
}
