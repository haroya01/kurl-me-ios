import Foundation

struct NoteRoom: Decodable, Hashable {
    let id: Int64
    let name: String
}

struct RoomPerson: Decodable, Hashable, Identifiable {
    let id: Int64
    let username: String
    let displayName: String?
    let avatarUrl: String?

    var author: Author {
        Author(id: id, username: username, bio: nil, avatarUrl: avatarUrl, displayName: displayName)
    }
}

struct RoomListItem: Decodable, Hashable, Identifiable {
    let id: Int64
    let name: String
    let memberCount: Int64
    let role: String
    let hiddenFromFeed: Bool
    let unreadCount: Int64
    let lastActivityAt: Date?
    let lastNote: LastNote?
    var faces: [RoomPerson]?
    var pinned: Bool?

    struct LastNote: Decodable, Hashable {
        let id: Int64
        let excerpt: String?
        let author: RoomPerson
        let createdAt: Date?
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, memberCount, role, hiddenFromFeed, unreadCount, lastActivityAt, lastNote, faces, pinned
    }
}

extension RoomListItem {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        memberCount = try container.decode(Int64.self, forKey: .memberCount)
        role = try container.decode(String.self, forKey: .role)
        hiddenFromFeed = try container.decode(Bool.self, forKey: .hiddenFromFeed)
        unreadCount = try container.decode(Int64.self, forKey: .unreadCount)
        lastActivityAt = try container.decodeIfPresent(Date.self, forKey: .lastActivityAt)
        lastNote = try? container.decodeIfPresent(LastNote.self, forKey: .lastNote)
        faces = try container.decodeIfPresent(LossyArray<RoomPerson>.self, forKey: .faces)?.wrappedValue
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned)
    }
}

struct RoomDetail: Decodable, Hashable {
    let id: Int64
    let name: String
    let role: String
    let approvalRequired: Bool
    let hiddenFromFeed: Bool
    let memberCount: Int64
    @LossyArray var members: [Member]

    var isOwner: Bool { role == "OWNER" }

    struct Member: Decodable, Hashable, Identifiable {
        let id: Int64
        let username: String
        let displayName: String?
        let avatarUrl: String?
        let role: String

        var author: Author {
            Author(id: id, username: username, bio: nil, avatarUrl: avatarUrl, displayName: displayName)
        }

        var person: RoomPerson {
            RoomPerson(id: id, username: username, displayName: displayName, avatarUrl: avatarUrl)
        }
    }
}

struct RoomInvite: Decodable, Hashable, Identifiable {
    let id: Int64
    let code: String
    let url: String?
    let pageUrl: String
    let maxUses: Int?
    let uses: Int
    let approval: Bool
    let expiresAt: Date?
    let disabled: Bool

    var shareURL: URL? { AppLink.inviteURL(code: code) }
}

struct RoomInviteLanding: Decodable, Hashable {
    let roomName: String
    let inviter: RoomPerson?
    let memberCount: Int64
    let members: [RoomPerson]
    let approval: Bool
    let usable: Bool
    let reason: String?
}

enum RoomInviteBlock: String, CaseIterable {
    case expired, disabled, usedUp = "used_up", full, removed, missing

    /// 서버 계약: 404 없는 초대, 403 내보내진 사람, 409 가득 참, 410 은 detail 끝에 못 쓰는 까닭이 붙는다.
    /// 같은 상태로 오는 다른 거절(정지된 계정의 403 등)은 초대 탓이 아니다.
    init?(status: Int, code: String? = nil, detail: String? = nil) {
        if let code, !code.hasPrefix("ROOM_") { return nil }
        switch status {
        case 404: self = .missing
        case 403: self = .removed
        case 409: self = .full
        case 410:
            let reason = (detail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self = [.disabled, .expired, .usedUp, .full].first { reason.hasSuffix($0.rawValue) } ?? .disabled
        default: return nil
        }
    }

    init?(error: Error) {
        guard let error = error as? APIError, let status = error.statusCode else { return nil }
        if case .server(_, let code, let detail) = error {
            self.init(status: status, code: code, detail: detail)
        } else {
            self.init(status: status)
        }
    }

    init?(landing: RoomInviteLanding) {
        guard !landing.usable else { return nil }
        self = landing.reason.flatMap { RoomInviteBlock(rawValue: $0) } ?? .disabled
    }
}

struct RoomJoinRequest: Decodable, Hashable, Identifiable {
    let person: RoomPerson
    let requestedAt: Date?

    var id: Int64 { person.id }
}

struct RoomSuggestions: Decodable, Hashable {
    @LossyArray var friends: [RoomPerson]
}

struct RoomInvitee: Decodable, Hashable, Identifiable {
    let person: RoomPerson
    let inviterId: Int64
    let invitedAt: Date?

    var id: Int64 { person.id }
}

struct RoomInvitation: Decodable, Hashable, Identifiable {
    let roomId: Int64
    let roomName: String
    let memberCount: Int64
    let inviter: RoomPerson
    let approvalRequired: Bool
    let invitedAt: Date?

    var id: Int64 { roomId }
}

struct RoomJoined: Decodable, Hashable {
    let status: String
    let roomId: Int64

    var joined: Bool { status != "requested" }
}

private struct RoomName: Encodable { let name: String }
private struct RoomApproval: Encodable { let approvalRequired: Bool }
private struct RoomInviteOptions: Encodable {
    let maxUses: Int?
    let expiresInSeconds: Int64?
    let approval: Bool?
}
private struct RoomLeave: Encodable { let deleteMyNotes: Bool }
private struct RoomRead: Encodable { let noteId: Int64 }
private struct RoomDismiss: Encodable { let userIds: [Int64] }
private struct RoomInvitePeople: Encodable { let userIds: [Int64] }
private struct RoomFeedHidden: Decodable { let hiddenFromFeed: Bool }

enum RoomAPI {
    static var client = APIClient.shared

    static func mine() async throws -> [RoomListItem] {
        try await client.get("/rooms", as: LossyArray<RoomListItem>.self, authenticated: true).wrappedValue
    }

    static func create(name: String) async throws -> RoomDetail {
        try await client.post("/rooms", body: RoomName(name: name), authenticated: true)
    }

    static func detail(_ id: Int64) async throws -> RoomDetail {
        try await client.get("/rooms/\(id)", authenticated: true)
    }

    static func rename(_ id: Int64, name: String) async throws -> RoomDetail {
        try await client.patch("/rooms/\(id)", body: RoomName(name: name), authenticated: true)
    }

    static func setApproval(_ id: Int64, _ on: Bool) async throws -> RoomDetail {
        try await client.patch("/rooms/\(id)", body: RoomApproval(approvalRequired: on), authenticated: true)
    }

    static func notes(room id: Int64, page: Int) async throws -> NoteFeed {
        try await client.get(
            "/rooms/\(id)/notes", query: ["page": String(page), "size": "20"], authenticated: true)
    }

    static func items(room id: Int64, cursor: String?) async throws -> HomeFeedBatch {
        try await client.get("/rooms/\(id)/items", query: ["limit": "20", "cursor": cursor], authenticated: true)
    }

    static func allItems(cursor: String?, limit: Int = 20) async throws -> HomeFeedBatch {
        try await client.get("/rooms/items", query: ["limit": String(limit), "cursor": cursor], authenticated: true)
    }

    static func feed(page: Int, size: Int = 20) async throws -> NoteFeed {
        try await client.get("/rooms/feed", query: ["page": String(page), "size": String(size)], authenticated: true)
    }

    static func read(_ id: Int64, upTo noteId: Int64) async throws {
        try await client.post("/rooms/\(id)/read", body: RoomRead(noteId: noteId), authenticated: true)
    }

    static func setHiddenFromFeed(_ id: Int64, hidden: Bool) async throws -> Bool {
        let result: RoomFeedHidden = hidden
            ? try await client.put("/rooms/\(id)/feed-hidden", authenticated: true)
            : try await client.delete("/rooms/\(id)/feed-hidden", authenticated: true)
        return result.hiddenFromFeed
    }

    static func leave(_ id: Int64, deleteMyNotes: Bool) async throws {
        try await client.post("/rooms/\(id)/leave", body: RoomLeave(deleteMyNotes: deleteMyNotes), authenticated: true)
    }

    static func remove(_ id: Int64, member memberId: Int64) async throws {
        try await client.deleteVoid("/rooms/\(id)/members/\(memberId)", authenticated: true)
    }

    static func invites(_ id: Int64) async throws -> [RoomInvite] {
        try await client.get("/rooms/\(id)/invites", authenticated: true)
    }

    static func invite(_ id: Int64, maxUses: Int? = nil, expiresIn: Int64? = nil, approval: Bool? = nil) async throws -> RoomInvite {
        try await client.post(
            "/rooms/\(id)/invites",
            body: RoomInviteOptions(maxUses: maxUses, expiresInSeconds: expiresIn, approval: approval),
            authenticated: true)
    }

    static func disable(_ id: Int64, invite inviteId: Int64) async throws -> RoomInvite {
        try await client.delete("/rooms/\(id)/invites/\(inviteId)", authenticated: true)
    }

    static func requests(_ id: Int64) async throws -> [RoomJoinRequest] {
        try await client.get(
            "/rooms/\(id)/requests", as: LossyArray<RoomJoinRequest>.self, authenticated: true
        ).wrappedValue
    }

    static func approve(_ id: Int64, member memberId: Int64) async throws {
        try await client.post("/rooms/\(id)/requests/\(memberId)", body: [String: String](), authenticated: true)
    }

    static func reject(_ id: Int64, member memberId: Int64) async throws {
        try await client.deleteVoid("/rooms/\(id)/requests/\(memberId)", authenticated: true)
    }

    static func suggestions() async throws -> RoomSuggestions {
        try await client.get("/rooms/suggestions", authenticated: true)
    }

    static func dismissSuggestions(_ userIds: [Int64]) async throws {
        try await client.post("/rooms/suggestions/dismiss", body: RoomDismiss(userIds: userIds), authenticated: true)
    }

    static func pin(_ id: Int64, _ pinned: Bool) async throws {
        if pinned {
            try await client.putVoid("/rooms/\(id)/pin", authenticated: true)
        } else {
            try await client.deleteVoid("/rooms/\(id)/pin", authenticated: true)
        }
    }

    static func invitations() async throws -> [RoomInvitation] {
        try await client.get(
            "/rooms/invitations", as: LossyArray<RoomInvitation>.self, authenticated: true
        ).wrappedValue
    }

    static func accept(_ roomId: Int64) async throws -> RoomJoined {
        try await client.post("/rooms/invitations/\(roomId)/accept", body: [String: String](), authenticated: true)
    }

    static func decline(_ roomId: Int64) async throws {
        try await client.post("/rooms/invitations/\(roomId)/decline", body: [String: String](), authenticated: true)
    }

    static func invitees(_ id: Int64) async throws -> [RoomInvitee] {
        try await client.get(
            "/rooms/\(id)/invitations", as: LossyArray<RoomInvitee>.self, authenticated: true
        ).wrappedValue
    }

    static func invite(_ id: Int64, people userIds: [Int64]) async throws -> [RoomInvitee] {
        try await client.post(
            "/rooms/\(id)/invitations", body: RoomInvitePeople(userIds: userIds),
            as: LossyArray<RoomInvitee>.self, authenticated: true
        ).wrappedValue
    }

    static func cancelInvitation(_ id: Int64, person userId: Int64) async throws {
        try await client.deleteVoid("/rooms/\(id)/invitations/\(userId)", authenticated: true)
    }

    static func landing(code: String) async throws -> RoomInviteLanding {
        try await client.get("/public/room-invites/\(code)")
    }

    static func join(code: String) async throws -> RoomJoined {
        try await client.post("/room-invites/\(code)/join", body: [String: String](), authenticated: true)
    }
}
