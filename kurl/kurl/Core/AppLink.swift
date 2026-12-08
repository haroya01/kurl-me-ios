import Foundation

enum KurlHost {
    static func of(_ url: URL) -> String? {
        guard var host = url.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        return host
    }

    static func isKurl(_ host: String) -> Bool {
        host == "kurl.me" || host.hasSuffix(".kurl.me")
    }
}

/// 이 서버가 주는 노트 주소 — 웹 kurlNoteId, 백엔드 PostNoteQuotes와 같은 규칙(경로 끝 /notes/{id}).
enum NoteURL {
    private static let hosts: Set<String> = Set(
        [Config.blogBase.host, Config.apiBase.host].compactMap { $0?.lowercased() })

    static func id(from raw: String) -> Int64? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = KurlHost.of(url), hosts.contains(host)
        else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count >= 2, parts[parts.count - 2] == "notes" else { return nil }
        return AppLink.digits(String(parts[parts.count - 1]))
    }
}

/// 연결 도메인(blog.kurl.me)으로 들어온 주소가 가리키는 앱 화면. 연결 파일(apple-app-site-association)이
/// 앱으로 넘기는 경로와 같은 표를 읽는다 — 여기서 nil 인 주소는 웹에 남는다.
enum AppLink: Hashable, Identifiable {
    case invite(code: String)
    case author(username: String)
    case authorTab(username: String, tab: AuthorTab)
    case series(username: String, slug: String)
    case post(username: String, slug: String, key: String?, highlightId: Int64?)
    case note(id: Int64)

    var id: Self { self }

    /// 웹 `i18n/routing.ts` 의 언어. 블로그 호스트는 이 다섯만 주소 앞머리로 받는다.
    static let locales: Set<String> = ["en", "ko", "ja", "vi", "hi"]

    /// 글 슬러그로 쓸 수 없는 이름 — 백엔드 `ProfilePathSlugs`, 웹 `app/[locale]/p/[username]/` 의 고정 폴더와 같다.
    static let authorPages: Set<String> = [
        "about", "bookmarks", "collections", "feed", "liked", "media", "notes", "opengraph-image", "replies",
        "reposts", "series",
    ]

    static let authorTabs: [String: AuthorTab] = [
        "notes": .notes, "replies": .replies, "media": .media, "reposts": .reposts, "series": .series,
        "collections": .collections,
    ]

    init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              KurlHost.of(url) == Config.blogBase.host,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        var raw = components.percentEncodedPath.split(separator: "/").map(String.init)
        if let first = raw.first, Self.locales.contains(first) { raw.removeFirst() }
        guard let head = raw.first else { return nil }
        var parts: [String] = []
        for part in raw {
            guard let decoded = part.removingPercentEncoding else { return nil }
            parts.append(decoded)
        }

        if head == "rooms" {
            guard parts.count == 3, parts[1] == "join", Self.isInviteCode(parts[2]) else { return nil }
            self = .invite(code: parts[2])
            return
        }
        guard head.hasPrefix("@") else { return nil }
        let username = String(parts[0].dropFirst())
        guard !username.isEmpty, !username.contains("@") else { return nil }
        let query = components.queryItems ?? []
        switch parts.count {
        case 1:
            self = .author(username: username)
        case 2:
            if let tab = Self.authorTabs[parts[1]] {
                self = .authorTab(username: username, tab: tab)
                return
            }
            // 초안 미리 보기(?preview=토큰)는 웹만 그린다.
            guard Self.isSlug(parts[1]), !Self.authorPages.contains(parts[1]),
                  !query.contains(where: { $0.name == "preview" })
            else { return nil }
            self = .post(
                username: username, slug: parts[1],
                key: Self.value("k", in: query),
                highlightId: Self.value("highlightId", in: query).flatMap { Self.digits($0) })
        case 3:
            if parts[1] == "series", Self.isSlug(parts[2]), (2...200).contains(parts[2].count) {
                self = .series(username: username, slug: parts[2])
                return
            }
            guard parts[1] == "notes", let id = Self.digits(parts[2]), id > 0 else { return nil }
            self = .note(id: id)
        default:
            return nil
        }
    }

    var route: Route? {
        switch self {
        case .invite:
            nil
        case .author(let username):
            .author(username: username)
        case .authorTab(let username, let tab):
            .authorTab(username: username, tab: tab)
        case .series(let username, let slug):
            .series(username: username, slug: slug)
        case .post(let username, let slug, _, let highlightId):
            if let highlightId {
                .postSpot(username: username, slug: slug, spot: .highlight(highlightId))
            } else {
                .post(username: username, slug: slug)
            }
        case .note(let id):
            .note(id: id)
        }
    }

    /// 초대 주소는 연결 도메인 위에 직접 만든다 — 서버가 주는 주소(짧은 주소, apex 의 초대 페이지)는 리다이렉트를
    /// 거쳐 도착하고, 리다이렉트로 닿은 주소는 앱으로 열리지 않는다.
    static func inviteURL(code: String) -> URL? {
        guard !code.isEmpty else { return nil }
        return Config.blogBase.appending(path: "rooms").appending(path: "join").appending(path: code)
    }

    static func digits(_ text: String) -> Int64? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int64(text)
    }

    static func isInviteCode(_ text: String) -> Bool {
        text.range(of: "^[A-Za-z0-9_-]{3,64}$", options: .regularExpression) != nil
    }

    private static func isSlug(_ text: String) -> Bool {
        text.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil
    }

    private static func value(_ name: String, in query: [URLQueryItem]) -> String? {
        query.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// "초대 링크로 들어가기"에 붙여 넣은 글 — 웹 `modules/rooms/lib/invite-target.ts` 와 같은 규칙.
enum InviteEntry: Equatable {
    case code(String)
    case web(URL)

    init?(pasted raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let marker = text.range(of: "/rooms/join/") {
            let code = text[marker.upperBound...].prefix { !"/?#".contains($0) && !$0.isWhitespace }
            if let decoded = String(code).removingPercentEncoding, !decoded.isEmpty {
                self = .code(decoded)
                return
            }
        }
        let address: String?
        if text.range(of: "^[a-z][a-z0-9+.-]*://", options: [.regularExpression, .caseInsensitive]) != nil {
            address = text
        } else if text.range(of: "^[^\\s/]+\\.[a-z]{2,}/", options: [.regularExpression, .caseInsensitive]) != nil {
            address = "https://\(text)"
        } else {
            address = nil
        }
        if let address {
            guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  let host = url.host?.lowercased(), KurlHost.isKurl(host)
            else { return nil }
            self = .web(url)
            return
        }
        guard AppLink.isInviteCode(text) else { return nil }
        self = .code(text)
    }
}
