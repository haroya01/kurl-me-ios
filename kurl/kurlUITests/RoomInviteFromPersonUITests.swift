import XCTest

final class RoomInviteFromPersonUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testInvitingFromAProfileMenuPicksARoomAndSaysSo() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--mocks"]
        app.launch()

        let profile = app.buttons["yuki_dev님 프로필"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15), "홈에 yuki_dev 의 노트가 없음")
        profile.tap()
        let more = app.buttons["더 보기"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15), "프로필에 더 보기 메뉴가 없음")
        more.tap()
        let entry = app.buttons["방에 초대"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 6), "메뉴에 방에 초대가 없음")
        entry.tap()

        let member = app.buttons["roomChooser.room.1"]
        XCTAssertTrue(member.waitForExistence(timeout: 8), "방 고르기에 내 방이 없음")
        member.tap()
        XCTAssertTrue(seen(app, "이미 멤버예요"), "이미 멤버인 방을 눌렀는데 알림이 없음")
        XCTAssertTrue(member.exists, "이미 멤버라는 답에 시트가 닫힘")

        app.buttons["roomChooser.room.2"].tap()
        XCTAssertTrue(seen(app, "대학 동기에 초대했어요"), "초대 뒤 알림이 없음")
        XCTAssertTrue(gone(member), "초대한 뒤에도 시트가 남음")
    }

    private func seen(_ app: XCUIApplication, _ text: String) -> Bool {
        let toast = app.staticTexts[text]
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            if toast.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return false
    }

    private func gone(_ element: XCUIElement) -> Bool {
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            if !element.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }
}
