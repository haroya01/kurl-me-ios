import XCTest

/// 받은 kurl 링크가 앱에서 열리는 자리와, 그 링크를 만드는 방 만들기·초대 시트.
/// `--open-url` 은 실제로 링크를 눌렀을 때와 같은 처리 함수를 탄다. 목 백엔드의 초대 코드 mockjoin 은
/// 아직 들어가지 않은 방 8(주말 러닝)로, mockask 는 승인이 필요한 방으로, mockexpired 는 만료된 초대로 이어진다.
final class RoomLinksUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--mocks"] + arguments
        app.launch()
        return app
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func text(_ app: XCUIApplication, containing fragment: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
    }

    /// 토스트는 2.4초만 떠 있어 waitForExistence 의 스냅샷 간격에 놓칠 수 있다. 누른 직후 짧게 여러 번 본다.
    private func sawToast(_ app: XCUIApplication, containing fragment: String) -> Bool {
        let toast = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
        for _ in 0..<40 {
            if toast.exists { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    func testAnInviteLinkShowsTheRoomAndJoiningOpensIt() {
        let app = launch(["--open-url", "https://blog.kurl.me/rooms/join/mockjoin"])
        let name = app.staticTexts["roomJoin.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15), "초대 주소로 열어도 참여 화면이 뜨지 않음")
        XCTAssertEqual(name.label, "주말 러닝")
        XCTAssertTrue(text(app, containing: "민지님이 초대했어요").exists, "누가 초대했는지 없음")
        XCTAssertTrue(text(app, containing: "멤버 3명").exists, "멤버 수가 없음")
        let join = app.buttons["roomJoin.join"]
        XCTAssertEqual(join.label, "들어가기")
        attach("invite-sheet")

        join.tap()
        XCTAssertTrue(app.navigationBars["주말 러닝"].waitForExistence(timeout: 8), "들어가기를 눌러도 방이 열리지 않음")
        XCTAssertTrue(app.buttons["room.compose"].waitForExistence(timeout: 6), "들어간 방에 글을 쓸 수 없음")
        XCTAssertFalse(name.exists, "방이 열렸는데 참여 화면이 남아 있음")
        attach("invite-joined-room")
    }

    func testAnApprovalInviteAsksAndASpentInviteSaysWhy() {
        var app = launch(["--open-url", "https://blog.kurl.me/ko/rooms/join/mockask"])
        let ask = app.buttons["roomJoin.join"]
        XCTAssertTrue(ask.waitForExistence(timeout: 15), "언어가 붙은 초대 주소로 참여 화면이 뜨지 않음")
        XCTAssertEqual(ask.label, "들어가기 요청")
        XCTAssertTrue(text(app, containing: "방장이 받아 줘야 들어갈 수 있어요").exists, "승인이 필요하다는 말이 없음")
        attach("invite-approval")
        ask.tap()
        XCTAssertTrue(sawToast(app, containing: "방장이 승인하면 들어가요"), "요청을 보냈다는 안내가 없음")
        XCTAssertTrue(ask.waitForNonExistence(timeout: 6), "요청한 뒤에도 참여 화면이 남아 있음")
        XCTAssertFalse(app.navigationBars["독서 모임"].exists, "승인 전인데 방이 열림")

        app.terminate()
        app = launch(["--open-url", "https://blog.kurl.me/rooms/join/mockexpired"])
        let blocked = app.staticTexts["roomJoin.blocked"]
        XCTAssertTrue(blocked.waitForExistence(timeout: 15), "만료된 초대가 까닭을 말하지 않음")
        XCTAssertEqual(blocked.label, "초대 링크가 만료됐어요")
        XCTAssertFalse(app.buttons["roomJoin.join"].exists, "만료된 초대에 들어가기가 있음")
        attach("invite-expired")
        app.buttons["appLink.close"].tap()
        XCTAssertTrue(blocked.waitForNonExistence(timeout: 6), "닫기가 시트를 닫지 않음")
    }

    func testAPostLinkOpensThePostAndClosingReturnsToTheTabs() {
        let app = launch(["--open-url", "https://blog.kurl.me/@honggildong/p-mock-2"])
        let readingTime = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '읽는 시간'")).firstMatch
        XCTAssertTrue(readingTime.waitForExistence(timeout: 15), "글 주소로 열어도 글이 열리지 않음")
        XCTAssertTrue(app.buttons["end.like"].waitForExistence(timeout: 8), "링크로 연 글에 좋아요·북마크가 없음")
        attach("post-link")
        app.buttons["뒤로"].firstMatch.tap()
        XCTAssertTrue(readingTime.waitForNonExistence(timeout: 6), "뒤로가 글을 닫지 않음")
        XCTAssertTrue(app.buttons["segment.blog"].waitForExistence(timeout: 6), "글을 닫은 자리가 홈이 아님")
    }

    func testSignedOutAPostLinkStillOpensAndLeavesTheGuestHome() {
        let app = launch(["--logged-out", "--open-url", "https://blog.kurl.me/@honggildong/p-mock-2"])
        let readingTime = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '읽는 시간'")).firstMatch
        XCTAssertTrue(readingTime.waitForExistence(timeout: 15), "로그아웃 상태에서 글 주소가 열리지 않음")
        attach("post-link-signed-out")
        app.buttons["뒤로"].firstMatch.tap()
        XCTAssertTrue(readingTime.waitForNonExistence(timeout: 6), "뒤로가 글을 닫지 않음")
        let guest = app.buttons["로그인 없이 둘러보기"]
        XCTAssertFalse(guest.waitForExistence(timeout: 2), "링크로 들어왔는데 웰컴 막이 덮고 있음")
        XCTAssertTrue(app.buttons["segment.blog"].isHittable, "글을 닫은 자리가 둘러보는 홈이 아님")
    }

    func testSignedOutAnInviteLinkShowsTheRoomAndAsksToSignIn() {
        let app = launch(["--logged-out", "--open-url", "https://blog.kurl.me/rooms/join/mockjoin"])
        let name = app.staticTexts["roomJoin.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15), "로그아웃 상태에서 초대의 방 정보가 보이지 않음")
        let join = app.buttons["roomJoin.join"]
        XCTAssertEqual(join.label, "로그인하고 들어가기")
        attach("invite-signed-out")
        join.tap()
        XCTAssertTrue(
            text(app, containing: "방에 들어가려면 로그인하세요").waitForExistence(timeout: 6), "로그인 안내가 뜨지 않음")
        XCTAssertTrue(app.buttons["Google로 계속하기"].exists, "로그인 시트에 로그인 버튼이 없음")
        attach("invite-signed-out-login")
    }

    func testAProfileLinkAndANoteLinkOpenWithAWayOut() {
        var app = launch(["--open-url", "https://blog.kurl.me/@stranger99"])
        let close = app.buttons["appLink.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 15), "프로필 주소로 열어도 시트가 뜨지 않음")
        XCTAssertTrue(app.buttons["팔로우"].firstMatch.waitForExistence(timeout: 8), "프로필이 열리지 않음")
        attach("profile-link")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 6), "닫기가 프로필을 닫지 않음")

        app.terminate()
        app = launch(["--open-url", "https://blog.kurl.me/@yuki_dev/notes/9501"])
        XCTAssertTrue(app.navigationBars["노트"].waitForExistence(timeout: 15), "노트 주소로 열어도 노트가 열리지 않음")
        XCTAssertTrue(app.buttons["appLink.close"].exists, "노트 시트에 닫기가 없음")
        attach("note-link")
        app.buttons["appLink.close"].tap()
        XCTAssertTrue(app.navigationBars["노트"].waitForNonExistence(timeout: 6), "닫기가 노트를 닫지 않음")
    }

    func testAPastedInviteGoesToTheJoinScreenInsideTheApp() {
        let app = launch(["--tab", "rooms"])
        let menu = app.buttons["rooms.create"]
        XCTAssertTrue(menu.waitForExistence(timeout: 12), "방 만들기 메뉴가 없음")

        XCTAssertTrue(
            app.buttons["rooms.row.1"].waitForExistence(timeout: 8), "방 목록이 뜨지 않음")
        XCTAssertEqual(
            app.buttons.matching(NSPredicate(format: "label == %@", "초대 링크로 들어가기")).count, 0,
            "메뉴를 열기 전인데 방 목록에 초대 링크로 들어가기가 따로 있음")
        let joinItem = app.buttons["초대 링크로 들어가기"]
        menu.tap()
        XCTAssertTrue(joinItem.waitForExistence(timeout: 4), "메뉴에 초대 링크로 들어가기가 없음")
        joinItem.tap()
        let field = app.textFields["roomJoin.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 6), "초대 링크 칸이 없음")
        field.typeText("invite!?")
        app.buttons["roomJoin.open"].tap()
        let unreadable = app.staticTexts["roomJoin.unreadable"]
        XCTAssertTrue(unreadable.waitForExistence(timeout: 4), "못 읽는 글에 안내가 없음")
        XCTAssertEqual(unreadable.label, "초대 링크를 알아보지 못했어요")
        attach("join-box-unreadable")
        app.buttons["취소"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 6), "취소가 시트를 닫지 않음")

        menu.tap()
        XCTAssertTrue(joinItem.waitForExistence(timeout: 4), "메뉴에 초대 링크로 들어가기가 없음")
        joinItem.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6), "초대 링크 칸이 없음")
        field.typeText("https://blog.kurl.me/ko/rooms/join/mockjoin")
        app.buttons["roomJoin.open"].tap()
        let name = app.staticTexts["roomJoin.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8), "붙여 넣은 초대 주소가 앱 안의 참여 화면을 열지 않음")
        XCTAssertEqual(name.label, "주말 러닝")
        attach("join-box-landing")
        app.buttons["roomJoin.join"].tap()
        XCTAssertTrue(app.navigationBars["주말 러닝"].waitForExistence(timeout: 8), "들어가기를 눌러도 방이 열리지 않음")
        XCTAssertFalse(field.exists, "방이 열렸는데 초대 링크 시트가 남아 있음")
    }

    func testABareInviteCodeGoesToTheJoinScreenToo() {
        let app = launch(["--tab", "rooms"])
        let menu = app.buttons["rooms.create"]
        XCTAssertTrue(menu.waitForExistence(timeout: 12), "방 만들기 메뉴가 없음")
        menu.tap()
        let joinItem = app.buttons["초대 링크로 들어가기"]
        XCTAssertTrue(joinItem.waitForExistence(timeout: 4), "메뉴에 초대 링크로 들어가기가 없음")
        joinItem.tap()
        let field = app.textFields["roomJoin.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 6), "초대 링크 칸이 없음")
        field.typeText("mockask")
        app.buttons["roomJoin.open"].tap()
        let name = app.staticTexts["roomJoin.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8), "코드만 넣으면 참여 화면이 열리지 않음")
        XCTAssertEqual(name.label, "독서 모임")
        XCTAssertEqual(app.buttons["roomJoin.join"].label, "들어가기 요청")
        XCTAssertFalse(app.staticTexts["roomJoin.unreadable"].exists, "읽은 코드에 못 읽었다는 말이 떠 있음")
        attach("join-box-code")
    }

    func testAProfileTabLinkOpensTheProfileOnThatTab() {
        var app = launch(["--open-url", "https://blog.kurl.me/@stranger99/series"])
        var series = app.buttons["author.tab.series"]
        XCTAssertTrue(series.waitForExistence(timeout: 15), "시리즈 탭 주소로 열어도 프로필이 뜨지 않음")
        XCTAssertTrue(series.isSelected, "시리즈 탭 주소인데 다른 탭이 골라져 있음")
        XCTAssertFalse(app.buttons["author.tab.posts"].isSelected, "글 탭도 같이 골라져 있음")
        XCTAssertTrue(text(app, containing: "헥사고날 전환기").waitForExistence(timeout: 6), "시리즈 목록이 보이지 않음")
        XCTAssertTrue(app.buttons["appLink.close"].exists, "프로필 시트에 닫기가 없음")
        attach("profile-tab-series")

        app.terminate()
        app = launch(["--open-url", "https://blog.kurl.me/ko/@stranger99/replies"])
        let replies = app.buttons["author.tab.replies"]
        XCTAssertTrue(replies.waitForExistence(timeout: 15), "답글 탭 주소로 열어도 프로필이 뜨지 않음")
        XCTAssertTrue(replies.isSelected, "답글 탭 주소인데 다른 탭이 골라져 있음")
        attach("profile-tab-replies")

        app.terminate()
        app = launch(["--open-url", "https://blog.kurl.me/@newcomer/series"])
        let posts = app.buttons["author.tab.posts"]
        XCTAssertTrue(posts.waitForExistence(timeout: 15), "시리즈가 없는 사람의 시리즈 주소로 프로필이 뜨지 않음")
        XCTAssertTrue(posts.isSelected, "시리즈가 없는 사람인데 글 탭이 골라져 있지 않음")
        series = app.buttons["author.tab.series"]
        XCTAssertFalse(series.exists, "시리즈가 없는 사람에게 시리즈 탭이 보임")
        attach("profile-tab-series-missing")
    }

    func testASeriesLinkOpensTheSeriesWithAWayOut() {
        let app = launch(["--open-url", "https://blog.kurl.me/@stranger99/series/hexagonal"])
        XCTAssertTrue(
            text(app, containing: "포트와 어댑터").waitForExistence(timeout: 15), "시리즈 주소로 열어도 회차가 보이지 않음")
        XCTAssertTrue(text(app, containing: "헥사고날 전환기").exists, "시리즈 제목이 없음")
        let close = app.buttons["appLink.close"]
        XCTAssertTrue(close.exists, "시리즈 시트에 닫기가 없음")
        attach("series-link")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 6), "닫기가 시리즈를 닫지 않음")
        XCTAssertTrue(app.buttons["segment.blog"].waitForExistence(timeout: 6), "시리즈를 닫은 자리가 홈이 아님")
    }

    func testTheFirstRoomIsMadeFromTheEmptyStateAndItsLinkIsOnTheLinkedDomain() {
        let app = launch(["--tab", "rooms", "--rooms-empty"])
        let create = app.buttons["rooms.empty.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 12), "방이 없을 때 링크 만들기가 없음")
        XCTAssertTrue(
            text(app, containing: "blog.kurl.me/rooms/join/").exists, "빈 화면의 주소 꼴이 실제 초대 주소와 다름")
        attach("rooms-empty")
        create.tap()
        let field = app.textFields["quickRoom.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 6), "방 이름 칸이 없음")
        let make = app.buttons["quickRoom.make"]
        XCTAssertFalse(make.isEnabled, "이름이 비었는데 만들기가 켜져 있음")
        field.typeText("uitest first room")
        XCTAssertTrue(make.isEnabled, "이름을 적어도 만들기가 켜지지 않음")
        make.tap()
        XCTAssertTrue(
            text(app, containing: "방이 생겼어요").waitForExistence(timeout: 8), "만들기를 눌러도 방이 생기지 않음")
        XCTAssertTrue(text(app, containing: "uitest first room").exists, "생긴 방 이름이 적은 이름이 아님")
        XCTAssertTrue(
            text(app, containing: "https://blog.kurl.me/rooms/join/").exists, "보낼 링크가 앱으로 열리는 주소가 아님")
        XCTAssertTrue(app.buttons["quickRoom.share"].exists, "링크 보내기가 없음")
        attach("quick-room-made")
        app.buttons["방으로 가기"].tap()
        XCTAssertTrue(app.navigationBars["uitest first room"].waitForExistence(timeout: 8), "방으로 가기가 방을 열지 않음")
    }

    func testARoomIsMadeFromTheHeaderMenuAndOpens() {
        let app = launch(["--tab", "rooms"])
        let menu = app.buttons["rooms.create"]
        XCTAssertTrue(menu.waitForExistence(timeout: 12), "방 만들기 메뉴가 없음")
        menu.tap()
        let item = app.buttons["새 방 만들기"]
        XCTAssertTrue(item.waitForExistence(timeout: 4), "메뉴에 새 방 만들기가 없음")
        item.tap()
        let field = app.textFields["createRoom.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 6), "방 만들기 시트가 뜨지 않음")
        let submit = app.buttons["createRoom.submit"]
        XCTAssertFalse(submit.isEnabled, "이름이 비었는데 만들기가 켜져 있음")
        field.typeText("uitest menu room")
        XCTAssertTrue(submit.isEnabled, "이름을 적어도 만들기가 켜지지 않음")
        attach("create-room-sheet")
        submit.tap()
        XCTAssertTrue(app.navigationBars["uitest menu room"].waitForExistence(timeout: 8), "만들기를 눌러도 방이 열리지 않음")
        XCTAssertTrue(app.buttons["room.compose"].waitForExistence(timeout: 6), "만든 방에 글을 쓸 수 없음")
    }

    func testTheInviteSheetHasALiveLinkAndPeopleToPick() {
        let app = launch(["--tab", "rooms", "--room", "1", "--room-sheet", "invite"])
        let copy = app.buttons["roomInvite.copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 15), "초대 시트가 뜨지 않음")
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: copy)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.buttons["roomInvite.share"].isEnabled, "공유가 꺼져 있음")
        XCTAssertTrue(app.buttons["roomInvite.qr"].isEnabled, "QR 이 꺼져 있음")
        let candidate = app.buttons["roomInvite.person.haneul"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 8), "팔로잉 목록이 보이지 않음")
        XCTAssertTrue(app.buttons["roomInvite.person.minji"].exists, "이미 멤버인 사람이 목록에서 빠짐")
        XCTAssertFalse(app.buttons["roomInvite.person.minji"].isEnabled, "이미 멤버인 사람을 고를 수 있음")
        let send = app.buttons["roomInvite.send"]
        XCTAssertFalse(send.isEnabled, "아무도 안 골랐는데 초대가 켜져 있음")
        candidate.tap()
        XCTAssertTrue(send.isEnabled, "사람을 골라도 초대가 켜지지 않음")
        XCTAssertEqual(send.label, "1명 초대")
        attach("invite-sheet-people")

        app.buttons["roomInvite.qr"].tap()
        XCTAssertTrue(
            text(app, containing: "https://blog.kurl.me/rooms/join/").waitForExistence(timeout: 6),
            "QR 시트의 주소가 앱으로 열리는 주소가 아님")
        attach("invite-sheet-qr")
        app.buttons["완료"].tap()
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 8), "초대를 보낸 뒤 시트가 닫히지 않음")
        XCTAssertTrue(app.buttons["room.compose"].waitForExistence(timeout: 6), "시트를 닫은 자리가 그 방이 아님")
    }

    func testAFailedInviteLinkSaysSoAndRecoversOnRetry() {
        let app = launch(["--tab", "rooms", "--room", "1", "--room-sheet", "invite", "--mock-fail-room-invite", "link"])
        let retry = app.buttons["다시 시도"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "링크를 못 불러왔는데 다시 시도가 없음")
        XCTAssertTrue(text(app, containing: "불러오지 못했어요").exists, "실패했다는 말이 없음")
        XCTAssertFalse(app.buttons["roomInvite.copy"].exists, "실패했는데 꺼진 링크 버튼만 보임")
        XCTAssertFalse(text(app, containing: "아직 팔로우하는 사람이 없어요").exists, "실패를 빈 목록으로 보임")
        attach("invite-sheet-failed")

        retry.tap()
        let copy = app.buttons["roomInvite.copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 8), "다시 시도해도 링크 버튼이 나오지 않음")
        XCTAssertTrue(
            app.buttons["roomInvite.person.haneul"].waitForExistence(timeout: 8), "다시 시도해도 팔로잉이 나오지 않음")
        XCTAssertTrue(copy.isEnabled, "링크를 불러왔는데 버튼이 꺼져 있음")
        XCTAssertFalse(retry.exists, "다 불러왔는데 다시 시도가 남아 있음")
    }

    func testAFailedPeopleListSaysSoInsteadOfLookingEmpty() {
        let app = launch(["--tab", "rooms", "--room", "1", "--room-sheet", "invite", "--mock-fail-room-invite", "people"])
        let copy = app.buttons["roomInvite.copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 15), "초대 시트가 뜨지 않음")
        let retry = app.buttons["다시 시도"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8), "팔로잉을 못 불러왔는데 다시 시도가 없음")
        XCTAssertFalse(text(app, containing: "아직 팔로우하는 사람이 없어요").exists, "팔로잉 조회 실패를 빈 목록으로 보임")
        XCTAssertFalse(app.buttons["roomInvite.person.haneul"].exists, "실패했는데 사람이 보임")
        attach("invite-sheet-list-failed")

        retry.tap()
        XCTAssertTrue(
            app.buttons["roomInvite.person.haneul"].waitForExistence(timeout: 8), "다시 시도해도 팔로잉이 나오지 않음")
        XCTAssertFalse(retry.exists, "다 불러왔는데 다시 시도가 남아 있음")
        XCTAssertTrue(copy.isEnabled, "사람 목록 실패가 링크 버튼까지 껐음")
    }
}
