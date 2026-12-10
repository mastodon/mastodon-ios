// Copyright © 2026 Mastodon gGmbH. All rights reserved.
import SwiftUI
import MastodonAsset
import MastodonCore
import MastodonSDK
import MastodonLocalization
import MastodonUI

struct ProfileMainMenuView: View {
    @Environment(MastodonNavigationRouter.self) private var navigator
    @Environment(ProfileViewModel.self) private var myProfileViewModel: ProfileViewModel?
    @Environment(AuthenticationObserver.self) private var authenticationObserver
    
    var body: some View {
        GeometryReader { geo in
            let fullWidth = min(maxFeedContentWidth, geo.size.width)
            ScrollView {
                LazyVStack(alignment: .leading) {
                    wrapstodonBanner
                    profileButtons
                    Divider()
                    contentButtons
                    Divider()
                    relationshipButtons
                    Divider()
                    alternateAccountButtons
                    pendingRegistrationButtons
                    addAccountButton
                    Divider()
                    logOutActiveUserButton
                }
                .animation(.easeOut, value: wrapstodon)
                .padding()
                .frame(width: fullWidth, alignment: .center)
                .frame(width: geo.size.width, alignment: .center)
            }
            .padding(.leading, geo.safeAreaInsets.leading)
            .padding(.trailing, geo.safeAreaInsets.trailing)
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .task(id: authenticationObserver.currentActiveUser?.globallyUniqueUserIdentifier) {
            await checkWrapstodon()
        }
        .task(id: wrapstodon) {
            await pollForFinishedWrapstodon()
        }
    }
    
    // MARK: Profile buttons
    @ViewBuilder private var profileButtons: some View {
        if let currentActiveUser = authenticationObserver.currentActiveUser, let myProfileViewModel {
            // View Profile
            navigationRow(L10nLookup.Scene.Profile.MainMenu.viewProfile, icon: .avatar(currentActiveUser.cachedAccount?.avatarURL), navigatingTo: .myProfile(myProfileViewModel))
            // Edit Profile
            navigationRow(L10nLookup.Scene.EditProfile.title, icon: .image(Image(phosphor: .user)), navigatingTo: .editProfile(profileViewModel: myProfileViewModel))
        }
        // Settings
        menuRow(L10n.Common.Controls.Actions.settings, icon: .image(Image(phosphor: .gear))) {
            navigator.presentSheet(.settings(), afterDeconflictionDelay: false)
        }
    }
    
    // MARK: Wrapstodon
    @State private var wrapstodon: WrapstodonState?
    @State private var wrapstodonRetryInterval = 2 // seconds
    private var wrapstodonYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }
    
    // MARK: Content buttons
    @ViewBuilder private var contentButtons: some View {
        if let currentUser = authenticationObserver.currentActiveUser, collectionsAreAvailable {
            // Collections
            timelineRow(.collections(.createdBy, userID: currentUser.userID), image: Image(phosphor: .circlesFour))
        }
        // Favourited Posts
        timelineRow(.myFavorites, image: Image(phosphor: .heart))
        // Saved Posts
        timelineRow(.myBookmarks, image: Image(phosphor: .bookmarkSimple))
    }
    
    // MARK: Collections
    private var collectionsAreAvailable: Bool {
        authenticationObserver.currentActiveUser?.authentication.instanceConfiguration?.isAvailable(.collections) == true
    }
    
    // MARK: Relationship buttons
    @ViewBuilder private var relationshipButtons: some View {
        if let currentAcct = authenticationObserver.currentActiveUser?.cachedAccount {
            // Followers
            timelineRow(.followers(ofUserId: currentAcct.id), image: Image(phosphor: .usersThree))
            // Following
            timelineRow(.accountsFollowed(byUserId: currentAcct.id), image: Image(phosphor: .usersFour))
            // Blocked Accounts
            timelineRow(.myBlockedAccounts, image: Image(phosphor: .prohibit))
        }
    }
    
    @State private var isConfirmingLogOut: LogOutConfirmationType?
    @ViewBuilder private var logOutActiveUserButton: some View {
        menuRow(L10n.Scene.AccountList.logout, icon: .image(Image(phosphor: .signOut)), role: .destructive) {
            isConfirmingLogOut = .logOutActiveAccount
        }
        .disabled(isConfirmingLogOut != nil)
        .confirmationDialog(isConfirmingLogOut?.title ?? "",
                            isPresented:
                                Binding<Bool>(
                                    get: { isConfirmingLogOut == .logOutActiveAccount },
                                    set: { newValue in
                                        if !newValue {
                                            isConfirmingLogOut = nil
                                        }
                                    }),
                            presenting: isConfirmingLogOut) { logOutType in
            Button(role: .destructive) {
                isConfirmingLogOut = nil
                guard let currentUser = authenticationObserver.currentActiveUser else { return }
                Task {
                    await AuthenticationServiceProvider.shared.signOutMastodonUser(authentication: currentUser.authentication)
                }
            } label: {
                Text(logOutType.buttonText)
            }
            Button(role: .cancel) {
                isConfirmingLogOut = nil
            } label: {
                Text(L10n.Common.Controls.Actions.cancel)
            }
        } message: { logOutType in
            Text(logOutType.message)
        }
    }
    
    @ViewBuilder private var alternateAccountButtons: some View {
        // List additional logged-in accounts, with their unread notification counts if non-zero
        ForEach(authenticationObserver.allLoggedInUsers.filter({ $0.globallyUniqueUserIdentifier != authenticationObserver.currentActiveUser?.globallyUniqueUserIdentifier }), id: \.self.globallyUniqueUserIdentifier) { authBox in
            
            let account = authBox.cachedAccount
            menuRow(account.map{ "@\($0.acctWithDomain)" } ?? "", icon: .avatar(account?.avatarURL)) {
                authenticationObserver.switchTo(authBox)
            } accessory: {
                let unreadNotificationCount = UnreadNotificationCounts.shared.unreadCount(for: authBox)
                if unreadNotificationCount > 0 {
                    Text(unreadNotificationCount.formatted())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
    
    @ViewBuilder private var pendingRegistrationButtons: some View {
        // List accounts that have been registered using the app but have not yet been verified/approved
        ForEach(authenticationObserver.pendingRegistrations, id: \.self.globallyUniqueUserIdentifier) { authBox in
            let account = authBox.cachedAccount
            menuRow(account.map { "@\($0.acctWithDomain)" } ?? "@\(authBox.authentication.username)@\(authBox.domain)", icon: .avatar(account?.avatarURL)) {
                navigator.presentSheet(.pendingRegistration(authBox), afterDeconflictionDelay: false)
            } accessory: {
                Text(L10nLookup.Scene.Onboarding.AccountNonfunctional.pendingRegistrationTag)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
    
    @ViewBuilder private var addAccountButton: some View {
        menuRow(L10n.Scene.AccountList.addAccount, icon: .image(Image(phosphor: .userPlus))) {
            navigator.presentSheet(.welcome, afterDeconflictionDelay: false)
        }
    }
    
    private enum MenuRowIcon {
        case image(Image)
        case avatar(URL?)
    }
    private let avatarSize = AvatarSize.small
    private var iconSlotSize: CGFloat { avatarSize.rawValue }
    private let iconFontSize: CGFloat = 26
    @ViewBuilder private func rowIcon(_ icon: MenuRowIcon) -> some View {
        switch icon {
        case .image(let image):
            image
                .font(.system(size: iconFontSize))
        case .avatar(let url):
            AvatarView(style: .circular, size: avatarSize, avatarSource: .url(url))
        }
    }
    
    @ViewBuilder private func menuRow<Accessory: View>(_ title: String, icon: MenuRowIcon, role: ButtonRole? = nil, action: @escaping () -> Void, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) -> some View {
        Button(role: role, action: action) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(title)
                        .font(.body)
                } icon: {
                    rowIcon(icon)
                        .frame(width: iconSlotSize, height: iconSlotSize)
                }
                Spacer()
                accessory()
            }
            .contentShape(Rectangle())
        }
        .padding(.horizontal)
        .padding(.vertical, tinySpacing)
    }
    
    @ViewBuilder private func navigationRow(_ title: String, icon: MenuRowIcon, navigatingTo destination: MastodonNavigationDestination) -> some View {
        menuRow(title, icon: icon, role: nil) { navigator.push(destination) }
    }
    
    @ViewBuilder private func timelineRow(_ timelineType: MastodonTimelineType, image: Image) -> some View {
        navigationRow(timelineType.navigationTitle ?? "", icon: .image(image), navigatingTo: .timeline(timelineType))
    }
}

enum WrapstodonState: Equatable {
    case eligible
    case requested
    case generating
    case available(Mastodon.Entity.AnnualReport, URL)
}

// MARK: Wrapstodon
extension ProfileMainMenuView {
    @ViewBuilder private var wrapstodonBanner: some View {
        if let state = wrapstodon {
            VStack(spacing: standardPadding) {
                Text(L10nLookup.Scene.Wrapstodon.hasArrived(year: String(wrapstodonYear)))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                ZStack {
                    switch state {
                    case .eligible:
                        wrapstodonButton(L10nLookup.Scene.Wrapstodon.buildWrapstodon) {
                            wrapstodon = .requested
                            Task { await generateWrapstodon() }
                        }
                    case .requested, .generating:
                        wrapstodonButton(L10nLookup.Scene.Wrapstodon.building, isBuilding: true) {
                            // nothing to do
                        }
                    case .available(let report, let shareUrl):
                        wrapstodonButton(L10nLookup.Scene.Wrapstodon.viewWrapstodon) {
                            navigator.push(.wrapstodon(report, shareUrl))
                        }
                    }
                }
            }
            .padding(.vertical, doublePadding)
            .frame(maxWidth: .infinity)
            .background {
                brandBackgroundColor
                    .padding(.horizontal, -doublePadding)
            }
            .transition(.move(edge: .top))
        }
    }
    
    @ViewBuilder private func wrapstodonButton(_ title: String, isBuilding: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: "giftcard.fill")
                        .imageScale(.large)
                        .padding(.trailing, tinySpacing)
                }
                .labelStyle(.titleAndIcon)
                
                if isBuilding {
                    ProgressView()
                }
            }
        }
        .buttonStyle(CapsuleButtonStyle(isBuilding ? .subtle : .prominent, isLarge: true))
        .disabled(isBuilding)
        .padding(.horizontal)
        .padding(.vertical, tinySpacing)
    }
    
    private func checkWrapstodon() async {
        guard #available(iOS 26, *) /* result will be shown in WebView */,
              Calendar(identifier: .gregorian).component(.month, from: .now) == 12,
              let authBox = authenticationObserver.currentActiveUser,
              authBox.authentication.instanceConfiguration?.isAvailable(.annualReports) == true
                else {
            wrapstodon = nil
            return
        }
        
        do {
            let wrapstodonState = try await APIService.shared.annualReportState(year: wrapstodonYear, authenticationBox: authBox)
            switch wrapstodonState {
            case .eligible:
                wrapstodon = .eligible
            case .generating:
                wrapstodon = .generating
            case .available:
                if let report = try await APIService.shared.annualReport(year: wrapstodonYear, authenticationBox: authBox), let shareUrlString = report.shareUrl, let shareUrl = URL(string: shareUrlString) {
                    wrapstodon = .available(report, shareUrl)
                } else {
                    wrapstodon = nil
                }
            case .ineligible, ._other:
                wrapstodon = nil
            }
        } catch {
            wrapstodon = nil
        }
    }
    
    private func generateWrapstodon() async {
        guard let authBox = authenticationObserver.currentActiveUser else {
            wrapstodon = nil
            return
        }
        do {
            if let retryInterval = try await APIService.shared.generateAnnualReportAndFetchRetryInterval(year: wrapstodonYear, authenticationBox: authBox) {
                wrapstodonRetryInterval = retryInterval
            }
        } catch {
            navigator.didReceiveError(error)
        }
        await checkWrapstodon()
    }
    
    private func pollForFinishedWrapstodon() async {
        while wrapstodon == .generating {
            do {
                try await Task.sleep(for: .seconds(wrapstodonRetryInterval))
            } catch {
                return
            }
            await checkWrapstodon()
        }
    }
}
