// Copyright © 2026 Mastodon gGmbH. All rights reserved.

import SwiftUI
import WebKit
import MastodonSDK
import MastodonCore
import MastodonLocalization
import MastodonUI

enum MastodonNavigationDestination: Identifiable {
    case timeline(MastodonTimelineType)
    case existingTimeline(TimelineListViewModel, title: String?)
    case myProfile(ProfileViewModel)
    case profile(account: Mastodon.Entity.Account, relationship: MastodonAccount.Relationship?)
    case existingProfile(ProfileViewModel, guid: String)
    case settings(SettingsDestinationType)
    case donations(DonationFlowDestination)
    case editProfile(profileViewModel: ProfileViewModel)
    case editProfileNavigation(destination: ProfileEditDestinationType)
    case collectionEditor(CreateCollectionViewModel, step: CreateCollectionStep)
    case collectionLanguagePicker(CreateCollectionViewModel)
    case wrapstodon(Mastodon.Entity.AnnualReport, URL)
    case legacy(scene: SceneCoordinator.Scene, transition: SceneCoordinator.Transition)
    
    var id: String { description }
}

/// Views requiring navigation support should include this class as an @Environment var:
///  @Environment(MastodonNavigationRouter.self) private var router
/// And then bind it in the body like so:
/// var body: some View {
///    @Bindable var router = router
///     <...view content>
/// }
/// See https://azamsharp.com/2024/07/29/navigation-patterns-in-swiftui.html, the section titled "Global Routing in SwiftUI"
@MainActor
@Observable class MastodonNavigationRouter {
    var navigationPath: [MastodonNavigationDestination] = []
    let authenticationBox: MastodonAuthenticationBox?
    
    init(authenticationBox: MastodonAuthenticationBox?) {
        self.authenticationBox = authenticationBox
    }
    
    let uuid = UUID()
    
    // Action Sheets
    /// public set is allowed so that this can be easily bindable, but callers should avoid setting this directly, use presentModal(_,afterDeconflictionDelay:) or dismissCurrentModal() instead.
    var presentedSheet: MastodonSheet?
    var isPresentingSheet: Bool {
        get {
            presentedSheet != nil
        }
        set {
            if newValue == false {
                presentedSheet = nil
            }
        }
    }
    
    // Alerts
    var errorsWaitingToDisplay = [Error]()
    var activeAlert: MastodonPostMenuAction.AlertType? {
        didSet {
            displayNextErrorIfPossible()
        }
    }
    var alertIsPresented: Binding<Bool> {
        Binding(get: { [weak self] in
            self?.activeAlert != nil
        }, set: { [weak self] isPresenting in
            if !isPresenting {
                self?.activeAlert = nil
            }
        })
    }
    
    @ViewBuilder
    func destinationView(_ destination: MastodonNavigationDestination, sceneCoordinator: SceneCoordinator?) -> some View {
        switch destination {
        case .timeline(let timelineType):
            let _ = assertionFailure("this should be converted into a .existingTimeline with view model before being pushed")
            EmptyView()
            
        case .existingTimeline(let model, title: let title):
            TimelineListView()
                .timelineEnvironment(timelineModel: model, contentConcealModel: model.timeline.contentConcealModel, filter: model.timelineQueryFilter, asyncRefreshModel: model.asyncRefreshViewModel)
                .navigationTitle(title ?? model.timeline.navigationTitle ?? "")
            
        case .profile(let account, let relationship):
            let _ = assertionFailure("this should be converted into a .existingProfile with view model before being pushed")
            EmptyView()
        case .existingProfile(let viewModel, _):
            ProfileView()
                .profileEnvironment(viewModel)
        case .myProfile(let viewModel):
            ProfileView()
                .profileEnvironment(viewModel)
                .onDisappear() {
                    viewModel.reloadTimelinesOnNextAppear()
                }
        case .editProfile(let profileViewModel):
            ProfileEditingView()
                .profileEditingEnvironment(profileViewModel)
            
        case .editProfileNavigation(let destination):
            ProfileEditingDestinationView(destinationType: destination)
                .profileEditingDestinationEnvironment(destination)
            
        case .collectionEditor(let model, let step):
            switch step {
            case .addAccounts:
                CollectionAddAccountsView()
                    .environment(model)
            case .details:
                CollectionEditDetailsView()
                    .environment(model)
            }
            
        case .collectionLanguagePicker(let model):
            LanguagePicker(selectedLanguage: model.language, canSelectNil: true) { selectedLanguage in
                model.language = selectedLanguage
                self.pop()
            }
            .navigationTitle(L10nLookup.Scene.CreateCollection.CollectionDetails.languagePlaceholder)
            .toolbarTitleDisplayMode(.inline)
            
        case .wrapstodon(let report, let url):
            if #available(iOS 26, *) {
                WrapstodonView(report: report, shareUrl: url)
            }
            
        case .settings:
            let _ = assertionFailure("SettingsNavigationView handles these")
            EmptyView()
            
        case .donations:
            let _ = assertionFailure("DonationFlowView handles these")
            EmptyView()
            
        case .legacy(let scene, _):
            if let sceneCoordinator {
                LegacyViewControllerWrapper(sceneCoordinator: sceneCoordinator, scene: scene)
            } else {
                Text("no scene coordinator")
            }
        }
    }
    
    @ViewBuilder func sheetContents(_ sheet: MastodonSheet) -> some View {
        switch sheet {
        case .timelineSheet(let activeSheet):
            switch activeSheet {
            case .postInteractionSettingsEdit(let editModel, let owner):
                PostInteractionSettingsView(closeAndSave: { save in
                    if save {
                        Task {
                            do {
                                try await owner.commitCurrentQuotePolicyEdit(navigator: self)
                                owner.clearPendingActions(self)
                            } catch {
                                owner.clearPendingActions(self)
                                self.didReceiveError(error)
                            }
                        }
                    } else {
                        owner.clearPendingActions(self)
                    }
                })
                .environment(editModel)
                .presentationDetents([.fraction(0.5), .medium, .large])
                .presentationDragIndicator(.hidden)
                .interactiveDismissDisabled(true)
            case .boostOrQuoteDialog(let postViewModel, let actionHandler):
                BoostOrQuoteDialog(actionHandler: actionHandler)
                    .environment(postViewModel)
                    .environment(self)
                    .presentationDetents([.fraction(0.3), .medium, .large])
            case .manageListMembership(let viewModel):
                ManageListMembershipView()
                    .environment(viewModel)
                    .environment(self)
            }
        
        case .modalCompose(let model, let contentModel):
            let authBox = model.authenticationBox
            LegacyComposeViewControllerWrapper(authBox: authBox, composeViewModel: model, composeContentViewModel: contentModel)
                .interactiveDismissDisabled()
        
        case .report(let model):
            LegacyReportFlowViewControllerWrapper(viewModel: model)
                .interactiveDismissDisabled()
            
        case .welcome:
            LegacyWelcomeFlowWrapper(onPendingRegistration: { [weak self] pendingRegistration in
                self?.presentedSheet = .pendingRegistration(pendingRegistration)
            })
                .interactiveDismissDisabled()
            
        case .pendingRegistration(let authBox):
            PendingAccountInfoView(pendingRegistration: authBox, allowsUserDismiss: true)
            
        case .contentUrl(let url):
            SafariView(url: url.url)
                .presentationBackground(.clear)
            
        case .settings(let initialDestination):
            if let authenticationBox {
                SettingsNavigationView(authenticationBox: authenticationBox, initialDestination: initialDestination)
            }
            
        case .profileEditingSheet(let profileEditType):
            ProfileEditingDestinationView(destinationType: profileEditType)
                .profileEditingDestinationEnvironment(profileEditType)
            
        case .notificationPolicy(let viewModel):
            NotificationPolicyView(viewModel: viewModel)
            
        case .makeDonation:
            if let authenticationBox {
                DonationFlowView(authenticationBox: authenticationBox, campaign: nil, presentationSource: .menu)
            }
            
        case .shareCollection(let collectionViewModel, let isNewCollection):
            CollectionShareSheet(isNewCollection: isNewCollection)
                .environment(collectionViewModel)
                .environment(self)
        }
    }
    
    func push(_ destination: MastodonNavigationDestination) {
        switch destination {
        case .timeline(let timelineType):
            let model = TimelineListViewModel(timeline: timelineType, navigator: self, asyncRefreshViewModel: AsyncRefreshViewModel())
            navigationPath.append(.existingTimeline(model, title: nil))
        case .profile(let account, let relationship):
            navigationPath.append(.existingProfile(profileViewModel(account, relationship: relationship), guid: account.acctWithDomain))
        case .myProfile(let model):
            model.prepareToPushProfileView()
            navigationPath.append(destination)
        default:
            navigationPath.append(destination)
        }
    }
    
    func pop() {
        guard !navigationPath.isEmpty else { return }
        navigationPath.removeLast()
    }
    
    func popToRoot() {
        guard !navigationPath.isEmpty else { return }
        navigationPath.removeAll()
    }
    
    func popCreateCollectionFlow(_ model: CreateCollectionViewModel) {
        let flowStartIndex = navigationPath.firstIndex { destination in
            switch destination {
            case .collectionEditor(let onScreenModel, _):
                return onScreenModel === model
            default:
                return false
            }
        }
        guard let flowStartIndex else { return }
        navigationPath.removeSubrange(flowStartIndex...)
    }
    
    func popCollection(_ popID: Mastodon.Entity.Collection.ID) {
        switch navigationPath.last {
        case .timeline(.collection(let onScreenCollection)):
            guard onScreenCollection.id == popID else { return }
            pop()
        default:
            return
        }
    }
    
    public func presentSheet(_ sheet: MastodonSheet, afterDeconflictionDelay: Bool) {
        assert(presentedSheet == nil, "caller is responsible for dismissing any modals currently presented")
        if afterDeconflictionDelay {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(400)) { // without this delay, the modal presentation gets tangled up with any dismissing sheet
                self.presentedSheet = sheet
            }
        } else {
            self.presentedSheet = sheet
        }
    }
    
    public func openUrl(_ url: URL, afterDeconflictionDelay: Bool, forceInBrowser: Bool = false) -> LinkTapPolicy.OpenUrlResult {
        guard let scheme = url.scheme?.lowercased() else { return .discarded }
        if forceInBrowser || UserDefaults.shared.preferredUsingDefaultBrowser || !["http", "https"].contains(scheme) {
            return .needsSystemOpen(url)
        } else {
            presentSheet(.contentUrl(ContentURL(url: url)), afterDeconflictionDelay: afterDeconflictionDelay)
            return .handled
        }
    }
    
    public func dismissCurrentModal() {
        if presentedSheet != nil {
            presentedSheet = nil
        }
        if activeAlert != nil {
            activeAlert = nil
        }
    }
    
    private func profileScene(accountEntity: Mastodon.Entity.Account, relationship: MastodonAccount.Relationship?) -> ProfileType? {
        if relationship?.refersToSameAccount(as: .isMe) == true {
            return .me(accountEntity)
        } else {
            guard let me = AuthenticationServiceProvider.shared.currentActiveUser.value?.cachedAccount else { return nil }
            return .notMe(me: me, displayAccount: accountEntity, relationship: relationship?.info?._legacyEntity)
        }
    }
    
    private func profileViewModel(_ account: Mastodon.Entity.Account, relationship: MastodonAccount.Relationship?) -> ProfileViewModel {
        let newModel = ProfileViewModel()
        setUpProfileViewModel(newModel, account: account, relationship: relationship)
        return newModel
    }
    
    private func setUpProfileViewModel(_ viewModel: ProfileViewModel, account: Mastodon.Entity.Account, relationship: MastodonAccount.Relationship?) {
        let account = MastodonAccount.fromEntity(account, authenticatedDomain: AuthenticationServiceProvider.shared.currentActiveUser.value?.domain ?? "")
        if account.globallyUniqueUserIdentifier == AuthenticationServiceProvider.shared.currentActiveUser.value?.globallyUniqueUserIdentifier {
            viewModel.set(account: account, relationship: .isMe, navigator: self)
        } else {
            let relationshipInfo = relationship?.info?.id == account.id ? relationship?.info : nil
            viewModel.set(account: account, relationship: .isNotMe(relationshipInfo), navigator: self)
            
            if relationshipInfo == nil {
                Task {
                    let relationshipFetchID = account.id
                    if let authBox = AuthenticationServiceProvider.shared.currentActiveUser.value {
                        do {
                            let relationship = try await APIService.shared.relationship(forAccountIds: [relationshipFetchID], authenticationBox: authBox)[relationshipFetchID]
                            guard let relationship else { return }
                            viewModel.updateRelationship(.isNotMe(MastodonAccount.RelationshipInfo(relationship, fetchedAt: .now)))
                        } catch {
                            didReceiveError(error)
                        }
                    }
                }
            }
        }
    }
}

extension MastodonNavigationRouter {
    func didReceiveError(_ error: Error) {
        if let authenticationBox, AuthenticationServiceProvider.shared.isHandledAsUnauthorizedAccountError(error, authBox: authenticationBox) {
            return
        }
        
        if errorsWaitingToDisplay.count < 3 {
            errorsWaitingToDisplay.append(error)
        }
        
        displayNextErrorIfPossible()
    }
    
    func displayNextErrorIfPossible() {
        guard let error = errorsWaitingToDisplay.first else { return }
        guard !AuthenticationObserver.shared.invalidAuthenticationFlowInProgress else { return }
        if activeAlert == nil {
            activeAlert = .error(error)
            _ = errorsWaitingToDisplay.removeFirst()
        }
    }
}

extension Error {
    var isTransientNetworkError: Bool {
        guard let urlError = self as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cancelled:
            return true
        default:
            return false
        }
    }
}

extension MastodonNavigationRouter {
    @ViewBuilder func alertContents(_ alert: MastodonPostMenuAction.AlertType) -> some View {
        switch alert {
        case .confirmBoostOfPost(let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Alerts.BoostAPost.boost)
            }
            
            
        case .confirmRemoveQuote(_, let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Actions.remove)
            }
            
        case .confirmRemoveMeFromCollection(_, let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10nLookup.Scene.Collections.removeMe)
                }
            
        case .confirmDeleteCollection(_, let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Actions.delete)
            }
            
        case .confirmRemoveAccountFromCollection(username: _, let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Actions.remove)
            }
            
        case .confirmDeleteOfPost(let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Actions.delete)
            }
            
        case .confirmUnfollow(_, let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Alerts.UnfollowUser.unfollow)
            }
            
        case .confirmMute(username: let username, didConfirm: let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Friendship.muteUser(username))
            }
        case .confirmUnmute(username: let username, didConfirm: let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Friendship.unmuteUser(username))
            }
            
        case .confirmBlock(username: let username, didConfirm: let didConfirm):
            cancelButton(didConfirm)
            Button(role: .destructive) {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Friendship.blockUser(username))
            }
        case .confirmUnblock(username: let username, didConfirm: let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Controls.Friendship.unblockUser(username))
            }
        case .confirmDomainBlock(_, let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10n.Common.Alerts.BlockDomain.blockEntireDomain)
            }
            
        case .error:
            if UserDefaults.standard.showRateLimitTracker {
                Button("Copy recent requests") {
                    UIPasteboard.general.string = RateLimitViewModel.shared.previousRequestsReport()
                }
            }
            Button(L10n.Common.Controls.Actions.ok) {
            }
        case .confirmUnhideFeatureTabBeforeFeaturing(_, let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10nLookup.MastodonMenuAction.confirmShowFeaturedTabButton)
            }
        case .confirmFollowBeforeAddingToList(_, let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10nLookup.MastodonMenuAction.confirmFollowButton)
            }
        case .confirmRemoveFollower(_, let didConfirm):
            cancelButton(didConfirm)
            Button {
                didConfirm(true)
            } label: {
                Text(L10nLookup.MastodonMenuAction.removeFollower)
            }
        }
    }
    
    @ViewBuilder func cancelButton(_ didConfirm: @escaping (Bool)->()) -> some View {
        Button(role: .cancel) {
            didConfirm(false)
        }
        label: {
            Text(L10n.Common.Controls.Actions.cancel)
        }
    }
}

extension MastodonNavigationDestination: Hashable {
    static func == (lhs: MastodonNavigationDestination, rhs: MastodonNavigationDestination) -> Bool {
        return lhs.description == rhs.description
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(description)
    }
    
    var description: String {
        switch self {
        case .timeline(let type):
            return "timeline-stub(\(type.id))"
        case .existingTimeline(let model, let title):
            return "existingTimeline-\(title ?? "untitled")(\(ObjectIdentifier(model)))"
        case .profile(let account, let relationship):
            let isMeString = {
                guard let isMyAccount = relationship?.refersToSameAccount(as: .isMe) else { return "ME_UNKNOWN" }
                return isMyAccount ? "isMe" : "notMe"
            }()
            return "profile-stub(\(account.acctWithDomain)-\(isMeString))"
        case .existingProfile(let model, let guid):
            return "existingProfile-\(guid)(\(ObjectIdentifier(model)))"
        case .myProfile:
            return "myProfile"
        case .editProfile:
            return "editProfile"
        case .editProfileNavigation(let destination):
            return "editProfile-\(destination.id)"
        case .collectionEditor(let model, let step):
            return "newCollection-\(step)-\(ObjectIdentifier(model))"
        case .collectionLanguagePicker(let model):
            return "newCollection-languagePicker-\(ObjectIdentifier(model))"
        case .wrapstodon(_, let url):
            return "wrapstodon-\(url.absoluteString)"
        case .settings(let type):
            return "settings-\(type)"
        case .donations(let type):
            return "donations-\(type)"
        case .legacy(let scene, let transition):
            return "LEGACY-\(scene)-\(transition)"
        }
    }
}

enum MastodonSheet: Identifiable {
    case timelineSheet(MastodonTimelineSheet)
    case profileEditingSheet(ProfileEditDestinationType)
    case modalCompose(ComposeViewModel, ComposeContentViewModel?)
    case settings(opening: SettingsDestinationType? = nil)
    case report(ReportViewModel)
    case welcome
    case pendingRegistration(MastodonAuthenticationBox)
    case contentUrl(ContentURL)
    case notificationPolicy(NotificationPolicyViewModel)
    case makeDonation
    case shareCollection(CollectionViewModel, isNewCollection: Bool = false)
    
    var id: String {
        switch self {
        case .timelineSheet(let sheet):
            return sheet.id
        case .profileEditingSheet(let type):
            return type.id
        case .modalCompose:
            return "modal-compose"
        case .settings:
            return "settings"
        case .report(let model):
            return "report-\(model.account.id)"
        case .welcome:
            return "welcome"
        case .pendingRegistration(let authBox):
            return "pending-registration-\(authBox.globallyUniqueUserIdentifier)"
        case .contentUrl(let url):
            return "url-\(url.url.absoluteString)"
        case .notificationPolicy:
            return "notification-policy"
        case .makeDonation:
            return "make-donation"
        case .shareCollection(let viewModel, _):
            return "share-collection-\(viewModel.id)"
        }
    }
}

/// The init is fileprivate so that callers cannot present a .url sheet without going through the MastodonNavigationRouter's openURL method
struct ContentURL {
    let url: URL
    
    fileprivate init(url: URL) {
        self.url = url
    }
}

@MainActor
protocol AccountLinkHandler {
    func showAccount(_ account: Mastodon.Entity.Account, relationship: MastodonAccount.Relationship?)
}

extension MastodonNavigationRouter: AccountLinkHandler {
    func showAccount(_ account: MastodonSDK.Mastodon.Entity.Account, relationship: MastodonAccount.Relationship?) {
        push(.profile(account: account, relationship: relationship))
    }
}

enum LinkTapPolicy {
    case inert
    case navigate(MastodonNavigationRouter, MastodonPostViewModel?)
    case forceSystemBrowserRegardlessOfUserPreference
    
    @MainActor
    func openUrlResult(_ url: URL) -> OpenURLAction.Result {
        let result = openUrl(url)
        switch result {
        case .discarded:
            return .discarded
        case .handled:
            return .handled
        case .needsSystemOpen(let returnedUrl):
            return .systemAction(returnedUrl)
        }
    }
    
    @MainActor
    func openUrl(_ url: URL) -> OpenUrlResult {
        switch self {
        case .inert:
            return .discarded
        case .forceSystemBrowserRegardlessOfUserPreference:
            return .needsSystemOpen(url)
        case .navigate(let navigator, let viewModel):
            if let viewModel {
                return viewModel.openURLResult(url, navigator: navigator)
            } else {
                return navigator.openUrl(url, afterDeconflictionDelay: true)
            }
        }
    }
    
    enum OpenUrlResult {
        case discarded
        case handled
        case needsSystemOpen(URL)
        
        @MainActor
        func completeIfNeeded() {
            switch self {
            case .needsSystemOpen(let url):
                UIApplication.shared.open(url)
            default:
                break
            }
        }
    }
}

struct NavigatorPresentations: ViewModifier {
    @Bindable var navigator: MastodonNavigationRouter
    
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $navigator.isPresentingSheet) {
                if let sheet = navigator.presentedSheet {
                    navigator.sheetContents(sheet)
                }
            }
            .alert(navigator.activeAlert?.title ?? "", isPresented: navigator.alertIsPresented, presenting: navigator.activeAlert) { alert in
                navigator.alertContents(alert)
            } message: { alert in
                if let messageText = alert.messageText {
                    Text(messageText)
                }
            }
    }
}
