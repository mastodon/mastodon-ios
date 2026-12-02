// Copyright © 2023 Mastodon gGmbH. All rights reserved.

import Foundation
import Combine
import MastodonSDK
import KeychainAccess
import MastodonCommon
import os.log

@MainActor
public class AuthenticationServiceProvider: ObservableObject {
    
    private let logger = Logger(subsystem: "AuthenticationServiceProvider", category: "Authentication")

    public static let shared = AuthenticationServiceProvider()
    private static let keychain = Keychain(service: "org.joinmastodon.app.authentications", accessGroup: AppName.groupID)
    private let userDefaults: UserDefaults = .shared
    
    @Published public private(set) var invalidAuthentications: [MastodonAuthenticationBox] = []

    var disposeBag = Set<AnyCancellable>()
    
    public let currentActiveUser = CurrentValueSubject<MastodonAuthenticationBox?, Never>(nil)
    public let instanceConfigurationUpdates = PassthroughSubject<String, Never>() // publishes the domain of each instance as updates are received
  
    @Published public var mastodonAuthenticationBoxes: [MastodonAuthenticationBox] = []
    @Published public var pendingRegistrations: [MastodonAuthenticationBox] = []
    @Published public var didChangeFollowersAndFollowing: String?
    
    public let updateActiveUserAccountPublisher = PassthroughSubject<Void, Never>()
    
    
    public private(set) var activeUserPreferences = Mastodon.Entity.Preferences.default
    
    private init() {
        prepareForUse()

        // TODO: verify credentials for active authentication
        currentActiveUser
            .throttle(for: 3, scheduler: DispatchQueue.main, latest: true)
            .sink { authBox in
                guard let authBox else { return }
                Task {
                    let _ = await InstanceService.shared.updateInstance(authBox: authBox)
                }
            }
            .store(in: &disposeBag)
        
        currentActiveUser
            .removeDuplicates() { $0?.globallyUniqueUserIdentifier == $1?.globallyUniqueUserIdentifier }
            .sink { [weak self] authBox in
                self?.loadPreferences(for: authBox)
            }
            .store(in: &disposeBag)
    }
    
    public func sendDidChangeFollowersAndFollowing(for user: String) {
        didChangeFollowersAndFollowing = user
    }
    
    private func authenticationBoxes(_ authentications: [MastodonAuthentication]) -> [MastodonAuthenticationBox] {
        return authentications
            .sorted(by: { $0.activedAt > $1.activedAt })
            .compactMap { authentication -> MastodonAuthenticationBox? in
                return MastodonAuthenticationBox(authentication: authentication)
            }
    }
    
    private var authentications: [MastodonAuthentication] = [] {
        didSet {
            let boxes = authenticationBoxes(authentications.filter { !$0.registrationIsPending })
            let nowActive = boxes.first
            if nowActive?.authentication != self.currentActiveUser.value?.authentication {
                self.currentActiveUser.send(nowActive)
            }
            mastodonAuthenticationBoxes = boxes
            pendingRegistrations = authenticationBoxes(authentications.filter { $0.registrationIsPending })
            persist(authentications)
            
            let liveTokens = authentications.map { $0.userAccessToken }
            let invalidatedAuthenticationsStillLive = invalidAuthentications.filter { liveTokens.contains($0.authentication.userAccessToken) }
            if invalidatedAuthenticationsStillLive.count != invalidAuthentications.count {
                invalidAuthentications = invalidatedAuthenticationsStillLive
            }
        }
    }

    @MainActor
    @discardableResult
    func updating(instanceV1 instance: Mastodon.Entity.Instance, for domain: String) -> Self {
        defer { instanceConfigurationUpdates.send(domain) }
        authentications = authentications.map { authentication in
            guard authentication.domain == domain else { return authentication }
            return authentication.updating(instanceV1: instance)
        }
        return self
    }
    
    @MainActor
    @discardableResult
    func updating(instanceV2 instance: Mastodon.Entity.V2.Instance, for domain: String) -> Self {
        defer { instanceConfigurationUpdates.send(domain) }
        authentications = authentications.map { authentication in
            guard authentication.domain == domain else { return authentication }
            return authentication.updating(instanceV2: instance)
        }
        return self
    }
    
    @MainActor
    @discardableResult
    func updating(translationLanguages: TranslationLanguages, for domain: String) -> Self {
        defer { instanceConfigurationUpdates.send(domain) }
        authentications = authentications.map { authentication in
            guard authentication.domain == domain else { return authentication }
            return authentication.updating(translationLanguages: translationLanguages)
        }
        return self
    }
    
    @MainActor
    private func delete(authentication: MastodonAuthentication) throws {
        try Self.keychain.remove(authentication.persistenceIdentifier)
        authentications.removeAll(where: { $0.domain == authentication.domain && $0.userID == authentication.userID })
    }
    
    @MainActor
    private func deleteAllAuthentications() throws {
        let allAuthentications = authentications
        try Self.keychain.removeAll()
        authentications.removeAll()
    }
    
    @MainActor
    
    public func isHandledAsUnauthorizedAccountError(_ error: Error, authBox: MastodonAuthenticationBox) -> Bool {
        guard (error as? Mastodon.API.Error)?.httpResponseStatus == .unauthorized else { return false }
        
        let thisToken = authBox.authentication.userAccessToken
        guard authentications.contains(where: { $0.userAccessToken == thisToken }) else { return true } // this invalid authentication has already been removed
        
        let alreadyHandled = invalidAuthentications.contains { $0.authentication.userAccessToken == thisToken }
        if !alreadyHandled {
            invalidAuthentications.append(authBox)
        }
        return true
    }
    
    public func completeTokenRevocation(authBox: MastodonAuthenticationBox, completion: (()->())?) {
        invalidAuthentications.removeAll { $0.authentication.userAccessToken == authBox.authentication.userAccessToken }
        Task {
            await signOutMastodonUser(authentication: authBox.authentication)
            completion?()
        }
    }
    
    @MainActor
    private func cleanUpAfterDeleting(authentication: MastodonAuthentication) async throws {
        UserDefaults.standard.removeObject(forKey: authentication.tabCustomizationDefaultsKey)
        UserDefaults.shared.removeAccountKeys(forRawAccessToken: authentication.userAccessToken)
        PersistenceManager.shared.removeAllCaches(forUser: authentication)
        try? await BodegaPersistence.removeUser(authentication)
        _ = try await APIService.shared.cancelSubscription(domain: authentication.domain, authorization: authentication.authorization)
    }
    
    public func activateExistingUser(_ userID: String, inDomain domain: String) -> Bool {
        var found = false
        authentications = authentications.map { authentication in
            guard authentication.domain == domain, authentication.userID == userID else {
                return authentication
            }
            found = true
            return authentication.updating(activatedAt: Date())
        }
        return found
    }
    
    public func activateExistingUserToken(_ accessToken: String) -> MastodonAuthenticationBox? {
        guard let match = mastodonAuthenticationBoxes.first(where: { $0.authentication.userAccessToken == accessToken }) else { return nil }
        guard activateExistingUser(match.userID, inDomain: match.domain) else { return nil }
        return match
    }
    
    public func activateAuthentication(_ authenticationBox: MastodonAuthenticationBox) {
        assert(!authenticationBox.authentication.registrationIsPending, "pending registrations should be added via addPendingRegistration; a pending registration cannot become the active account")
        
        if let pendingIndex = authentications.firstIndex(where: { $0.registrationIsPending && $0.globallyUniqueUserIdentifier == authenticationBox.globallyUniqueUserIdentifier}) {
            authentications[pendingIndex] = authenticationBox.authentication.updating(activatedAt: .now)
            NotificationService.shared.requestUpdate(.singleAccount(authenticationBox))
        } else if activateExistingUser(authenticationBox.userID, inDomain: authenticationBox.domain) {
            return
        } else {
            authentications.insert(authenticationBox.authentication, at: 0)
            _ = activateExistingUser(authenticationBox.userID, inDomain: authenticationBox.domain)
            NotificationService.shared.requestUpdate(.singleAccount(authenticationBox))
        }
    }
    
    public func addPendingRegistration(_ authBox: MastodonAuthenticationBox) {
        assert(authBox.authentication.registrationIsPending)
        guard !authentications.contains(where: { $0.globallyUniqueUserIdentifier == authBox.globallyUniqueUserIdentifier }) else { return }
        authentications.append(authBox.authentication)
    }
}

// MARK: - Public
public extension AuthenticationServiceProvider {
    func getAuthentication(matching userAccessToken: String) -> MastodonAuthentication? {
        authentications.first(where: { $0.userAccessToken == userAccessToken })
    }
    
    func signOutMastodonUser(authentication: MastodonAuthentication) async {
        try? AuthenticationServiceProvider.shared.delete(authentication: authentication)
        try? await cleanUpAfterDeleting(authentication: authentication)
    }
    
    func signOutAllUsers() async {
        let allAuthentications = authentications
        try? AuthenticationServiceProvider.shared.deleteAllAuthentications()
        for auth in allAuthentications {
            try? await cleanUpAfterDeleting(authentication: auth)
        }
    }
    
    @MainActor
    private func prepareForUse() {
        if authentications.isEmpty {
            restoreFromKeychain()
        }
        mastodonAuthenticationBoxes = authenticationBoxes(authentications.filter { !$0.registrationIsPending })
        pendingRegistrations = authenticationBoxes(authentications.filter { $0.registrationIsPending })
        currentActiveUser.send(mastodonAuthenticationBoxes.first)
    }

    @MainActor
    private func restoreFromKeychain() {
        var keychainAuthentications: [MastodonAuthentication] = Self.keychain.allKeys().compactMap {
            guard
                let encoded = Self.keychain[$0],
                let data = Data(base64Encoded: encoded)
            else { return nil }
            return try? JSONDecoder().decode(MastodonAuthentication.self, from: data)
        }
        .sorted(by: { $0.activedAt > $1.activedAt })
        let cachedAccounts = keychainAuthentications.compactMap {
            $0.cachedAccount()
        }
        if cachedAccounts.count == 0 {
            // Assume this is a fresh install.
            // Clear the keychain of any accounts remaining from previous installs.
            for authentication in keychainAuthentications {
                try? delete(authentication: authentication)
            }
            keychainAuthentications = []
        }
        self.authentications = keychainAuthentications
        removeUnusedTabCustomizations()
        UserDefaults.shared.prunePerAccountKeys(keepingRawAccessTokens: keychainAuthentications.map{ $0.userAccessToken })
    }
    
    private func removeUnusedTabCustomizations() {
        let validTabCustomizationKeys = self.authentications.map { $0.tabCustomizationDefaultsKey }
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys
            .filter({ isUserDefaultsTabCustomizationKey($0) }) {
            if !validTabCustomizationKeys.contains(key) {
                defaults.removeObject(forKey: key)
            }
        }
    }
    
    func updateAccountCreatedAt(_ newCreatedAt: Date, forAuthentication outdated: MastodonAuthentication) {
        authentications = authentications.map { authentication in
            guard authentication.globallyUniqueUserIdentifier == outdated.globallyUniqueUserIdentifier else {
                return authentication
            }
            return authentication.updating(accountCreatedAt: newCreatedAt)
        }
    }

    func fetchAccountsIfStale() async {
        let minTimeBetweenAutomaticAccountFetches = TimeInterval( 60 * 60 * 24) // one day
        var someUpdated = false
        for authentication in authentications where !authentication.registrationIsPending {
            let itHasBeenAwhile: Bool
            if let lastFetch = UserDefaults.shared.lastSuccessfulAccountFetch(forRawAccessToken: authentication.userAccessToken) {
                itHasBeenAwhile = lastFetch.distance(to: Date.now) > minTimeBetweenAutomaticAccountFetches
            } else {
                itHasBeenAwhile = true
            }
            
            guard itHasBeenAwhile else { continue }
            
            let authBox = MastodonAuthenticationBox(authentication: authentication)
            
            do {
                let _ = try await APIService.shared.accountInfo(authBox)
                someUpdated = true
                UserDefaults.shared.setLastSuccessfulAccountFetch(forRawAccessToken: authentication.userAccessToken)
            } catch {
                let _ = isHandledAsUnauthorizedAccountError(error, authBox: authBox)
            }
        }
       
        if someUpdated {
            NotificationCenter.default.post(name: .userFetched, object: nil)
        }
    }
    
    internal func fetchPreferences(for authBox: MastodonAuthenticationBox) async {
        guard let fetched = try? await APIService.shared.preferences(authBox: authBox) else { return }
        try? await BodegaPersistence.ServerPreferences.saveServerPreferences(fetched, for: authBox)
        if currentActiveUser.value?.globallyUniqueUserIdentifier == authBox.globallyUniqueUserIdentifier {
            activeUserPreferences = fetched
        }
    }
    
    private func loadPreferences(for authBox: MastodonAuthenticationBox?) {
        activeUserPreferences = .default  // so as not to apply preferences from a different account while fetching the real ones
        guard let authBox else { return }
        Task {
            if let saved = await BodegaPersistence.ServerPreferences.serverPreferences(for: authBox) {
                guard currentActiveUser.value?.globallyUniqueUserIdentifier == authBox.globallyUniqueUserIdentifier else { return }
                activeUserPreferences = saved
            } else {
                // apparently never fetched, so fetch immediately
                await fetchPreferences(for: authBox)
            }
        }
        
    }
}

// MARK: - Private
private typealias IterativeResponse = (ids: [String], maxID: String?)
private extension AuthenticationServiceProvider {
    func persist(_ authentications: [MastodonAuthentication]) {
        DispatchQueue.main.async {
            for authentication in authentications {
                Self.keychain[authentication.persistenceIdentifier] = try? JSONEncoder().encode(authentication).base64EncodedString()
            }
        }
    }
    
    private func fetchFollowing(
        _ maxID: String?,
        _ apiService: APIService,
        _ mastodonAuthenticationBox: MastodonAuthenticationBox
    ) async throws -> IterativeResponse {
        let response = try await apiService.following(
            userID: mastodonAuthenticationBox.userID,
            maxID: maxID,
            authenticationBox: mastodonAuthenticationBox
        )
        
        let ids: [String] = response.value.map { $0.id }
        let maxID: String? = response.link?.maxID
        
        return (ids, maxID)
    }
}
