import SwiftUI

extension EnvironmentValues {
    /// 그리고 있는 글이 속한 방. 방 글이 아니면 nil.
    @Entry var postRoomId: Int64? = nil
}

/// 글에 실린 노트. 한 글의 독자가 모두 같은 답을 받게, 누구나 볼 수 있는 노트와 방 글에 실린 같은 방의 노트만 카드로 —
/// 팔로워 공개·다른 방·지워진 노트는 내가 읽을 수 있어도 링크 카드로 둔다.
struct NoteEmbedCard<Fallback: View>: View {
    let noteId: Int64
    @ViewBuilder let fallback: () -> Fallback

    @State private var loaded: Note?
    @State private var failed = false
    @Environment(\.postRoomId) private var postRoomId

    private var carded: Note? {
        guard let loaded, QuoteReach(note: loaded).allows(roomId: postRoomId) else { return nil }
        return loaded
    }

    var body: some View {
        Group {
            if let note = carded {
                NavigationLink(value: Route.note(id: note.id)) {
                    QuotedNoteCard(note: QuotedNote(note), full: true)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 6)
                .accessibilityIdentifier("post.noteEmbed.\(noteId)")
            } else if failed || loaded != nil {
                fallback()
            } else {
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(Palette.hairline)
                    .frame(height: 96)
                    .padding(.vertical, 6)
            }
        }
        .task(id: noteId) {
            guard loaded == nil else { return }
            do {
                loaded = try await NoteAPI.thread(id: noteId).note
            } catch {
                failed = true
            }
        }
    }
}

/// 전체 화면으로 여는 글 에디터의 대상 — 새 글(빈 본문·옮긴 노트 본문) 또는 이어 쓸 초안.
struct PostCover: Identifiable {
    let id = UUID()
    var post: MyPost?
    var markdown = ""
    var isDraft = false
    var room: NoteRoom?
}

/// 탭 스택 밖에서 여는 글 에디터 — 공유 메뉴의 "블로그 글로 인용"(노트 주소가 첫 줄, 발행된 글에서 노트 카드가 된다),
/// 노트 작성기의 "긴 글로 옮기기"(쓰던 본문), 글쓰기 고르기의 새 긴 글·이어 쓰기가 쓴다.
struct PostComposerCover: View {
    var post: MyPost?
    let initialMarkdown: String
    var isDraft = false
    var room: NoteRoom?

    var body: some View {
        RouteStack {
            ComposeView(
                post: post, initialMarkdown: initialMarkdown.isEmpty ? nil : initialMarkdown,
                initialMarkdownIsDraft: isDraft, room: room, onSaved: {})
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .environment(\.readerInSheet, false)
    }
}
