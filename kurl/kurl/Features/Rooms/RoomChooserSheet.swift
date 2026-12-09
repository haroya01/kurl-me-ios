import SwiftUI

enum RoomInviteAnswer: Equatable {
    case invited
    case alreadyInvited
    case alreadyMember
    case unreachable

    var word: LocalizedStringKey? {
        switch self {
        case .invited, .alreadyInvited: "초대함"
        case .alreadyMember: "멤버"
        case .unreachable: nil
        }
    }

    func message(room: String) -> String {
        switch self {
        case .invited: String(localized: "\(room)에 초대했어요")
        case .alreadyInvited: String(localized: "이미 초대했어요")
        case .alreadyMember: String(localized: "이미 멤버예요")
        case .unreachable: String(localized: "초대할 수 없는 사람이에요")
        }
    }
}

enum RoomInviteEntry {
    static func shows(for author: Author, me: Int64?, blocked: Bool) -> Bool {
        guard let me else { return false }
        return author.id != me && !author.isRemote && !blocked
    }
}

extension RoomPerson {
    init(_ author: Author) {
        self.init(
            id: author.id, username: author.username, displayName: author.displayName, avatarUrl: author.avatarUrl)
    }
}

@MainActor
@Observable
final class RoomChooserModel {
    let person: RoomPerson
    private(set) var rooms: [RoomListItem] = []
    private(set) var phase: LoadState<Bool> = .idle
    private(set) var answers: [Int64: RoomInviteAnswer] = [:]
    private(set) var sending: Int64?
    private let mine: () async throws -> [RoomListItem]
    private let waiting: (Int64) async throws -> [RoomInvitee]
    private let send: (Int64, [Int64]) async throws -> [RoomInvitee]
    private let detail: (Int64) async throws -> RoomDetail

    init(
        person: RoomPerson,
        mine: @escaping () async throws -> [RoomListItem] = RoomAPI.mine,
        waiting: @escaping (Int64) async throws -> [RoomInvitee] = RoomAPI.invitees,
        send: @escaping (Int64, [Int64]) async throws -> [RoomInvitee] = { try await RoomAPI.invite($0, people: $1) },
        detail: @escaping (Int64) async throws -> RoomDetail = RoomAPI.detail
    ) {
        self.person = person
        self.mine = mine
        self.waiting = waiting
        self.send = send
        self.detail = detail
    }

    func load() async {
        if rooms.isEmpty { phase = .loading }
        do {
            rooms = try await mine()
            phase = .loaded(true)
        } catch {
            guard !error.isCancellation else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    func invite(to room: RoomListItem) async throws -> RoomInviteAnswer {
        sending = room.id
        defer { sending = nil }
        let answer = try await ask(room.id)
        answers[room.id] = answer
        return answer
    }

    private func ask(_ roomId: Int64) async throws -> RoomInviteAnswer {
        if try await waiting(roomId).contains(where: { $0.id == person.id }) { return .alreadyInvited }
        if try await send(roomId, [person.id]).contains(where: { $0.id == person.id }) { return .invited }
        return try await detail(roomId).members.contains { $0.id == person.id } ? .alreadyMember : .unreachable
    }
}

struct RoomChooserSheet: View {
    @State private var model: RoomChooserModel
    @State private var creating = false
    @Environment(\.dismiss) private var dismiss

    init(person: RoomPerson) {
        _model = State(initialValue: RoomChooserModel(person: person))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("방에 초대")
                .navigationSubtitle(model.person.author.shownName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("닫기") { dismiss() }
                    }
                }
                .task { await model.load() }
                .sheet(isPresented: $creating) {
                    CreateRoomSheet(friends: [model.person]) { _ in
                        creating = false
                        RoomsRouter.shared.changed()
                        dismiss()
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .modifier(ToastHost())
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorState(message: message) { Task { await model.load() } }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .loaded:
            if model.rooms.isEmpty {
                FeedPlaceholder(
                    title: "아직 방이 없어요", actionTitle: "새 방 만들기",
                    actionIdentifier: "roomChooser.create", action: { creating = true }
                )
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                List(model.rooms) { room in
                    row(room)
                }
            }
        }
    }

    private func row(_ room: RoomListItem) -> some View {
        let answer = model.answers[room.id]
        return Button {
            Task { await invite(to: room) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: room.name)
                        .foregroundStyle(Palette.ink)
                    Text("멤버 \(room.memberCount)명")
                        .typeScale(.meta)
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                if model.sending == room.id {
                    ProgressView()
                } else if let word = answer?.word {
                    Text(word)
                        .typeScale(.meta)
                        .foregroundStyle(Palette.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(model.sending != nil || answer != nil)
        .opacity(answer == nil ? 1 : 0.5)
        .accessibilityIdentifier("roomChooser.room.\(room.id)")
    }

    private func invite(to room: RoomListItem) async {
        do {
            let answer = try await model.invite(to: room)
            ToastCenter.shared.show(answer.message(room: room.name))
            if answer == .invited { dismiss() }
        } catch {
            guard !error.isCancellation else { return }
            ToastCenter.shared.show(String(localized: "초대를 보내지 못했어요"))
        }
    }
}
