import SwiftUI

/// Route 값을 화면으로 분기한다.
struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case let .post(username, slug):
            PostDetailView(username: username, slug: slug)
        case let .postFocusQuote(username, slug, quote):
            PostDetailView(username: username, slug: slug, focusQuote: quote)
        case let .postSpot(username, slug, spot):
            PostDetailView(username: username, slug: slug, focusSpot: spot)
        case let .author(username):
            AuthorBlogView(username: username)
        case let .authorNotes(username):
            AuthorBlogView(username: username, initialTab: .notes)
        case let .authorTab(username, tab):
            AuthorBlogView(username: username, initialTab: tab)
        case let .businessCard(username):
            BusinessCardView(username: username)
        case let .series(username, slug):
            SeriesDetailView(username: username, slug: slug)
        case let .tag(tag):
            TagFeedView(tag: tag)
        case let .noteTag(tag):
            TagFeedView(tag: tag, initialTab: .notes)
        case let .followers(username):
            FollowListsView(username: username, tab: .followers)
        case let .following(username):
            FollowListsView(username: username, tab: .following)
        case let .collection(id):
            CollectionDetailView(collectionId: id)
        case .notifications:
            NotificationsView()
        case let .note(id):
            NoteDetailView(noteId: id)
        case let .noteQuotes(id):
            NoteQuotesView(noteId: id)
        case let .remoteAccount(id):
            RemoteAccountView(accountId: id)
        case .followRequests:
            FollowRequestsView()
        case .filteredNotifications:
            FilteredNotificationsView()
        case let .noteLink(url, title):
            LinkNotesView(url: url, title: title)
        case let .noteFeed(feed):
            NoteFeedScreen(feed: feed)
        case .topics:
            TopicListView()
        case let .account(screen):
            AccountScreenView(screen: screen)
        }
    }
}

struct AccountScreenView: View {
    let screen: AccountScreen

    var body: some View {
        switch screen {
        case .studio: StudioView()
        case .library: LibraryView()
        case .settings: SettingsView()
        case let .postAnalytics(post): PostAnalyticsView(post: post)
        case let .seriesAnalytics(id, title): SeriesAnalyticsDetailView(seriesId: id, seriesTitle: title)
        case .bookmarks: BookmarksView()
        case .noteLists: NoteListsView()
        case .likedPosts: LikedPostsView()
        case .subscribedSeries: SubscribedSeriesView()
        case .subscribedTags: SubscribedTagsView()
        case .highlights: MyHighlightsView()
        case .collections: CollectionsListView()
        case .readingHistory: MyReadingHistoryView()
        case .profileEdit: ProfileEditView(currentAvatarUrl: AuthStore.shared.me?.avatarUrl)
        case .notificationPreferences: NotificationPreferencesView()
        case .notificationPolicy: NotificationPolicyView()
        case .noteLanguages: NoteLanguagesView()
        case .scheduledNotes: ScheduledNotesView()
        case .remoteFollowing: RemoteFollowingView()
        case .dataExport: DataExportView()
        case .blockedUsers: BlockedUsersView()
        case .mutedUsers: MutedUsersView()
        case .domainBlocks: DomainBlocksView()
        case .noteFilters: NoteFiltersView()
        case .serverBlocks: ServerBlocksView()
        }
    }
}
