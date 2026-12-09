import SwiftUI

struct NoteMarks: Equatable {
    var liked: Bool?
    var likeCount: Int64?
    var reposted: Bool?
    var repostCount: Int64?
    var bookmarked: Bool?
    var conversationMuted: Bool?
}

@MainActor
@Observable
final class NoteMarkStore {
    static let shared = NoteMarkStore()

    private var marks: [Int64: NoteMarks] = [:]
    @ObservationIgnored private var order: [Int64] = []
    @ObservationIgnored private let limit: Int

    init(limit: Int = 500) {
        self.limit = limit
    }

    subscript(id: Int64) -> NoteMarks? { marks[id] }

    func update(_ id: Int64, _ change: (inout NoteMarks) -> Void) {
        var next = marks[id] ?? NoteMarks()
        change(&next)
        marks[id] = next
        order.removeAll { $0 == id }
        order.append(id)
        if order.count > limit { marks[order.removeFirst()] = nil }
    }

    func reset() {
        marks = [:]
        order = []
    }
}

@Observable
nonisolated final class NoteEngagement {
    enum Outcome: Equatable {
        case done
        case signIn
        case failed(String)
    }

    private var notedLiked: Bool
    private var notedLikeCount: Int64?
    private var notedReposted: Bool
    private var notedRepostCount: Int64?
    @ObservationIgnored private var noteId: Int64
    @ObservationIgnored private let marks: NoteMarkStore
    @ObservationIgnored private let signedIn: @MainActor () -> Bool
    @ObservationIgnored private let like: (Int64, Bool) async throws -> Int64
    @ObservationIgnored private let repost: (Int64, Bool) async throws -> Int64

    @MainActor init(
        _ note: Note,
        marks: NoteMarkStore = .shared,
        signedIn: @escaping @MainActor () -> Bool = { AuthStore.shared.isSignedIn },
        like: @escaping (Int64, Bool) async throws -> Int64 = { try await NoteAPI.setLike(id: $0, on: $1).likeCount },
        repost: @escaping (Int64, Bool) async throws -> Int64 = {
            try await NoteAPI.setRepost(id: $0, on: $1).repostCount
        }
    ) {
        noteId = note.id
        notedLiked = note.likedByMe == true
        notedLikeCount = note.likeCount
        notedReposted = note.repostedByMe == true
        notedRepostCount = note.repostCount
        self.marks = marks
        self.signedIn = signedIn
        self.like = like
        self.repost = repost
    }

    @MainActor var liked: Bool { marks[noteId]?.liked ?? notedLiked }

    @MainActor var likeCount: Int64? {
        guard let mine = marks[noteId], let pressed = mine.liked, pressed != notedLiked else { return notedLikeCount }
        return mine.likeCount
    }

    @MainActor var reposted: Bool { marks[noteId]?.reposted ?? notedReposted }

    @MainActor var repostCount: Int64? {
        guard let mine = marks[noteId], let pressed = mine.reposted, pressed != notedReposted
        else { return notedRepostCount }
        return mine.repostCount
    }

    @MainActor func sync(_ note: Note) {
        noteId = note.id
        notedLiked = note.likedByMe == true
        notedLikeCount = note.likeCount
        notedReposted = note.repostedByMe == true
        notedRepostCount = note.repostCount
    }

    @MainActor func toggleLike() async -> Outcome {
        guard signedIn() else { return .signIn }
        let id = noteId
        let target = !liked
        let previous = likeCount
        withMotion(Motion.micro) {
            marks.update(id) {
                $0.liked = target
                $0.likeCount = max((previous ?? 0) + (target ? 1 : -1), 0)
            }
        }
        do {
            let count = try await like(id, target)
            withMotion(Motion.micro) { marks.update(id) { $0.likeCount = count } }
            return .done
        } catch {
            marks.update(id) {
                $0.liked = !target
                $0.likeCount = previous
            }
            return .failed(String(localized: "좋아요를 반영하지 못했어요"))
        }
    }

    @MainActor func toggleRepost() async -> Outcome {
        guard signedIn() else { return .signIn }
        let id = noteId
        let target = !reposted
        let previous = repostCount
        withMotion(Motion.micro) {
            marks.update(id) {
                $0.reposted = target
                $0.repostCount = max((previous ?? 0) + (target ? 1 : -1), 0)
            }
        }
        do {
            let count = try await repost(id, target)
            withMotion(Motion.micro) { marks.update(id) { $0.repostCount = count } }
            return .done
        } catch {
            marks.update(id) {
                $0.reposted = !target
                $0.repostCount = previous
            }
            return .failed(String(localized: "리포스트하지 못했어요"))
        }
    }
}
