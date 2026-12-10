// Copyright © 2023 Mastodon gGmbH. All rights reserved.

import Foundation
import MastodonSDK

public enum ApiFeature {
    case followTags
    case groupNotifications
    case quotePostSettings
    case quotePosts
    case localTimeline
    case profileSettings
    case featuredAccounts
    case collections
    case homeTimelineFilters
    case annualReports
}

public struct MastodonAuthentication: Codable, Hashable, UserIdentifier {
    
    public static let fallbackCharactersReservedPerURL = 23
    public static let fallbackMaxAccountsPerCollection = 25
    public static let fallbackMaxCollectionNameLength = 40
    public static let fallbackMaxCollectionDescriptionLength = 100

    public enum InstanceConfiguration: Codable, Hashable {
        case fromEndpointV1(Mastodon.Entity.Instance)   // an instance returned by querying the v1 endpoint, available from all servers
        case fromEndpointV2(Mastodon.Entity.V2.Instance, TranslationLanguages)  // an instance returned by querying the v2 endpoint, available from server versions 4.0+
        
        enum CodingKeys: String, CodingKey {
            // this mapping is necessary to be able to read cached information from versions before the enum cases were renamed
            case fromEndpointV1 = "v1"
            case fromEndpointV2 = "v2"
        }
        
        public func canTranslateFrom(_ sourceLocale: String, to targetLanguage: String) -> Bool {
            switch self {
            case .fromEndpointV1:
                return false
            case let .fromEndpointV2(instance, translationLanguages):
                guard instance.configuration?.translation?.enabled == true else { return false }
                return translationLanguages[sourceLocale]?.contains(targetLanguage) == true
            }
        }
        
        public var instanceConfigLimitingProperties: InstanceConfigLimitingPropertyContaining? {
            switch self {
            case let .fromEndpointV1(instance):
                return instance.configuration
            case let .fromEndpointV2(instance, _):
                return instance.configuration
            }
        }
        
        public var serverVersion: String? {  // incremented every time the server code changes
            let version: String?
            switch self {
            case let .fromEndpointV1(instance):
                version = instance.version
            case let .fromEndpointV2(instance, _):
                version = instance.version
            }
            return version
        }
        public var apiVersion: Int? {   // incremented when a new feature is introduced, to aid in distinguishing which features are available
            let version: Int?
            switch self {
            case .fromEndpointV1:
                version = nil
            case .fromEndpointV2(let instance, _):
                version = instance.apiVersions?["mastodon"]
            }
            return version
        }
        
        @MainActor
        public func isAvailable(_ feature: ApiFeature) -> Bool {
            switch feature {
            case .profileSettings, .annualReports:
                guard let apiVersion else { return false }
                return apiVersion >= 8
            case .featuredAccounts:
                guard let apiVersion else { return false }
                return apiVersion >= 6
            case .collections:
                guard let apiVersion else { return false }
                return apiVersion >= 10
            case .homeTimelineFilters:
                guard let apiVersion else { return false }
                return apiVersion >= 12
            case .followTags:
                return serverVersion?.majorServerVersion(greaterThanOrEquals: 4) ?? false // following Tags is supported beginning with Mastodon v4.0.0
            case .groupNotifications:
                guard let apiVersion else { return false }
                return apiVersion >= 2
            case .quotePostSettings:
                guard let apiVersion else { return false }
                return apiVersion >= 6
            case .quotePosts:
                guard let apiVersion else { return false }
                return apiVersion >= 7
            case .localTimeline:
                switch self {
                case .fromEndpointV1:
                    return true
                case .fromEndpointV2(let config, _):
                    let allowedRegardlessOfRole: Bool? = {
                        if let localPostsAllowed = config.configuration?.timelinesAccess?.liveFeeds?.localPosts {
                            return localPostsAllowed == .anyone || localPostsAllowed == .loggedInUsers
                        } else if let remotePostsAllowed = config.configuration?.timelinesAccess?.liveFeeds?.remotePosts {
                            return remotePostsAllowed == .anyone || remotePostsAllowed == .anyone
                        } else {
                            return nil
                        }
                    }()
                    if let allowedRegardlessOfRole {
                        return allowedRegardlessOfRole ? true : (AuthenticationServiceProvider.shared.currentActiveUser.value?.cachedAccount?.role?.rolePermissions().contains(.viewLiveAndTopicFeeds) ?? false)
                    } else {
                        return true
                    }
                }
            }
        }
        
        public var charactersReservedPerURL: Int {
            switch self {
            case let .fromEndpointV1(instance):
                return instance.configuration?.statuses?.charactersReservedPerURL ?? fallbackCharactersReservedPerURL
            case let .fromEndpointV2(instance, _):
                return instance.configuration?.statuses?.charactersReservedPerURL ?? fallbackCharactersReservedPerURL
            }
        }
        
        public var collectionLimits: Mastodon.Entity.V2.Instance.Configuration.CollectionsLimits? {
            switch self {
            case .fromEndpointV1:
                return nil
            case .fromEndpointV2(let instance, _):
                return instance.configuration?.collections
            }
        }
    }
    
    public typealias ID = UUID
    
    public let identifier: ID
    public let domain: String
    public let username: String

    public let appAccessToken: String
    public let userAccessToken: String
    public let clientID: String
    public let clientSecret: String
    
    public let createdAt: Date
    public let updatedAt: Date
    public let activedAt: Date

    public let userID: String

    public let instanceConfiguration: InstanceConfiguration?
    public let accountCreatedAt: Date?

    private let _registrationPending: Bool?
    
    public var registrationIsPending: Bool { _registrationPending == true }
    
    public var persistenceIdentifier: String {
        "\(username)@\(domain)"
    }
    
    public var maxAccountsPerCollection: Int {
        instanceConfiguration?.collectionLimits?.maxItems ?? Self.fallbackMaxAccountsPerCollection
    }
    
    public var maxCollectionNameLength: Int {
        instanceConfiguration?.collectionLimits?.maxNameLength ?? Self.fallbackMaxCollectionNameLength
    }
    
    public var maxCollectionDescriptionLength: Int {
        instanceConfiguration?.collectionLimits?.maxDescriptionLength ?? Self.fallbackMaxCollectionDescriptionLength
    }
    
    public static func createFrom(
        domain: String,
        userID: String,
        username: String,
        appAccessToken: String,
        userAccessToken: String,
        clientID: String,
        clientSecret: String,
        accountCreatedAt: Date,
        registrationIsPending: Bool = false
    ) -> Self {
        let now = Date()
        let authentication = MastodonAuthentication(
            identifier: .init(),
            domain: domain,
            username: username,
            appAccessToken: appAccessToken,
            userAccessToken: userAccessToken,
            clientID: clientID,
            clientSecret: clientSecret,
            createdAt: now,
            updatedAt: now,
            activedAt: now,
            userID: userID,
            instanceConfiguration: nil,
            accountCreatedAt: accountCreatedAt,
            _registrationPending: registrationIsPending ? true : nil
        )
        return authentication
    }
    
    func copy(
        identifier: ID? = nil,
        domain: String? = nil,
        username: String? = nil,
        appAccessToken: String? = nil,
        userAccessToken: String? = nil,
        clientID: String? = nil,
        clientSecret: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        activedAt: Date? = nil,
        accountCreatedAt: Date? = nil,
        userID: String? = nil,
        instanceConfiguration: InstanceConfiguration? = nil
    ) -> Self {
        MastodonAuthentication(
            identifier: identifier ?? self.identifier,
            domain: domain ?? self.domain,
            username: username ?? self.username,
            appAccessToken: appAccessToken ?? self.appAccessToken,
            userAccessToken: userAccessToken ?? self.userAccessToken,
            clientID: clientID ?? self.clientID,
            clientSecret: clientSecret ?? self.clientSecret,
            createdAt: createdAt ?? self.createdAt,
            updatedAt: updatedAt ?? self.updatedAt,
            activedAt: activedAt ?? self.activedAt,
            userID: userID ?? self.userID,
            instanceConfiguration: instanceConfiguration ?? self.instanceConfiguration,
            accountCreatedAt: accountCreatedAt ?? self.accountCreatedAt,
            _registrationPending: self._registrationPending
        )
    }

    @MainActor
    public func cachedAccount() -> Mastodon.Entity.Account? {
        return PersistenceManager.shared.cachedAccount(for: self)
    }

    public func userIdentifier() -> MastodonUserIdentifier {
        MastodonUserIdentifier(domain: domain, userID: userID)
    }

    @MainActor
    func updating(instanceV1 instance: Mastodon.Entity.Instance) -> Self {
        return copy(instanceConfiguration: .fromEndpointV1(instance))
    }
    
    @MainActor
    func updating(instanceV2 instance: Mastodon.Entity.V2.Instance) -> Self {
        guard
            let instanceConfiguration,
            case let InstanceConfiguration.fromEndpointV2(_, translationLanguages) = instanceConfiguration
        else {
            return copy(instanceConfiguration: .fromEndpointV2(instance, [:]))
        }
        return copy(instanceConfiguration: .fromEndpointV2(instance, translationLanguages))
    }
    
    @MainActor
    func updating(translationLanguages: TranslationLanguages) -> Self {
        switch self.instanceConfiguration {
        case .fromEndpointV1(let instance):
            return copy(instanceConfiguration: .fromEndpointV1(instance))
        case .fromEndpointV2(let instance, _):
            return copy(instanceConfiguration: .fromEndpointV2(instance, translationLanguages))
        case .none:
            return self
        }
    }
    
    func updating(activatedAt: Date) -> Self {
        copy(activedAt: activatedAt)
    }
    
    func updating(accountCreatedAt: Date) -> Self {
        copy(accountCreatedAt: accountCreatedAt)
    }

    var authorization: Mastodon.API.OAuth.Authorization {
        .init(accessToken: userAccessToken, domain: domain)
    }
    
    public var privacyPolicyURL: URL? {
        switch instanceConfiguration {
        case .fromEndpointV1(let instance):
            if let urlString = instance.urls?.privacyPolicy, let url = URL(string: urlString) {
                return url
            }
        case .fromEndpointV2(let instance, _):
            if let urlString = instance.configuration?.urls?.privacyPolicy, let url = URL(string: urlString) {
                return url
            }
        case .none:
            break
        }
        return URL(string: "\(URL.httpScheme(domain:domain))://\(domain)/privacy_policy")
    }
}
