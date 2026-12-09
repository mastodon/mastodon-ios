//
//  APIService+Account.swift
//  Mastodon
//
//  Created by MainasuK Cirno on 2021/2/2.
//

import Foundation
import Combine
import MastodonCommon
import MastodonSDK

extension APIService {
    public func accountInfo(_ authenticationBox: MastodonAuthenticationBox
    ) async throws -> Mastodon.Entity.Account {
        let account = try await Mastodon.API.Account.verifyCredentials(session: session, domain: authenticationBox.domain, allowNonfunctional: false, authorization: authenticationBox.userAuthorization)
        
        PersistenceManager.shared.cacheAccount(account, forUserID: authenticationBox.authentication.userIdentifier())
        NotificationCenter.default.post(name: .userFetched, object: nil)
        
        Task { await
            AuthenticationServiceProvider.shared.fetchPreferences(for: authenticationBox)
        }
        return account
    }
    
    public func accountInfo(domain: String, userID: String, authorization: Mastodon.API.OAuth.Authorization) async throws -> Mastodon.Entity.Account {
        let account = try await Mastodon.API.Account.accountInfo(
            session: session,
            domain: domain,
            userID: userID,
            authorization: authorization
        ).singleOutput().value
        return account
    }
    
    public func accountsInfo(userIDs: [String], authenticationBox: MastodonAuthenticationBox) async throws -> [Mastodon.Entity.Account.ID : Mastodon.Entity.Account] {
        let dedupedIds = Array(Set(userIDs))
        let chunkSize = 40
        var accountsDict = [String : Mastodon.Entity.Account]()
        for start in stride(from: 0, to: dedupedIds.count, by: chunkSize) { // asking for too many at once can cause an API error
            let end = min(start + chunkSize, dedupedIds.count)
            let chunk = Array(dedupedIds[start..<end])
            
            let accounts = try await Mastodon.API.Account.accountsInfo(
                session: session,
                domain: authenticationBox.domain,
                userIDs: chunk,
                authorization: authenticationBox.userAuthorization
            ).singleOutput().value
            
            for account in accounts {
                accountsDict[account.id] = account
            }
        }
        return accountsDict
    }
}

extension APIService {
    
    private func saveAndActivateVerifiedUser(account: Mastodon.Entity.Account,
                                             domain: String,
                                             clientID: String,
                                             clientSecret: String,
                                             authorization: Mastodon.API.OAuth.Authorization) async -> MastodonAuthenticationBox {
        let authentication = MastodonAuthentication.createFrom(domain: domain,
                                                               userID: account.id,
                                                               username: account.username,
                                                               appAccessToken: authorization.accessToken,  // TODO: swap app token
                                                               userAccessToken: authorization.accessToken,
                                                               clientID: clientID,
                                                               clientSecret: clientSecret,
                                                               accountCreatedAt: account.createdAt)
        PersistenceManager.shared.cacheAccount(account, forUserID: authentication.userIdentifier())
        let authBox = MastodonAuthenticationBox(authentication: authentication)
        let instance = await InstanceService.shared.updateInstance(authBox: authBox)
        let authenticationWithInstance = authentication.copy(instanceConfiguration: instance)
        let authBoxWithInstance = MastodonAuthenticationBox(authentication: authenticationWithInstance)
        AuthenticationServiceProvider.shared.activateAuthentication(authBoxWithInstance)
        return authBoxWithInstance
    }
    
    public func verifyAndActivateUser(
        domain: String,
        clientID: String,
        clientSecret: String,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws -> (Mastodon.Entity.Account, MastodonAuthenticationBox) {
        let account = try await Mastodon.API.Account.verifyCredentials(
            session: session,
            domain: domain,
            allowNonfunctional: false,
            authorization: authorization
        )
        let authBox = await self.saveAndActivateVerifiedUser(account: account, domain: domain, clientID: clientID, clientSecret: clientSecret, authorization: authorization)
        Task {
            await AuthenticationServiceProvider.shared.fetchPreferences(for: authBox)
        }
        return (account, authBox)
    }
    
    public func verifyCredentials(domain: String, allowNonfunctional: Bool, authorization: Mastodon.API.OAuth.Authorization) async throws -> Mastodon.Entity.Account {
        try await Mastodon.API.Account.verifyCredentials(session: session, domain: domain, allowNonfunctional: allowNonfunctional, authorization: authorization)
    }
    
    @discardableResult public func savePendingRegistration(account: Mastodon.Entity.Account,
                                                           domain: String,
                                                           clientID: String,
                                                           clientSecret: String,
                                                           authorization: Mastodon.API.OAuth.Authorization
    ) -> MastodonAuthenticationBox {
        let authentication = MastodonAuthentication.createFrom(domain: domain,
                                                               userID: account.id,
                                                               username: account.username,
                                                               appAccessToken: authorization.accessToken, // TODO: this is never actually used, should be deleted
                                                               userAccessToken: authorization.accessToken,
                                                               clientID: clientID,
                                                               clientSecret: clientSecret,
                                                               accountCreatedAt: account.createdAt,
                                                               registrationIsPending: true)
        PersistenceManager.shared.cacheAccount(account, forUserID: authentication.userIdentifier())
        let authBox = MastodonAuthenticationBox(authentication: authentication)
        AuthenticationServiceProvider.shared.addPendingRegistration(authBox)
        return authBox
    }
    
    public func accountUpdateCredentials(
        domain: String,
        query: Mastodon.API.Account.UpdateCredentialQuery,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws -> Mastodon.Response.Content<Mastodon.Entity.Account> {
        let response = try await Mastodon.API.Account.updateCredentials(
            session: session,
            domain: domain,
            query: query,
            authorization: authorization
        ).singleOutput()
        
        PersistenceManager.shared.cacheAccount(response.value, forUserID: MastodonUserIdentifier(domain: domain, userID: response.value.id))
        NotificationCenter.default.post(name: .userFetched, object: nil)
        
        return response
    }
    
    public func accountRegister(
        domain: String,
        query: Mastodon.API.Account.RegisterQuery,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws -> Mastodon.Entity.Token {
        return try await Mastodon.API.Account.register(
            session: session,
            domain: domain,
            query: query,
            authorization: authorization
        )
    }
    
    public func resendConfirmationEmail(
        domain: String,
        email: String? = nil,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws {
        try await Mastodon.API.Account.resendConfirmationEmail(session: session, domain: domain, email: email, authorization: authorization)
    }
    
    public func accountLookup(
        domain: String,
        query: Mastodon.API.Account.AccountLookupQuery,
        authorization: Mastodon.API.OAuth.Authorization
    ) -> AnyPublisher<Mastodon.Response.Content<Mastodon.Entity.Account>, Error> {
        return Mastodon.API.Account.lookupAccount(
            session: session,
            domain: domain,
            query: query,
            authorization: authorization
        )
    }
    
}

extension APIService {
    @discardableResult
    public func getFollowedTags(
        query: Mastodon.API.Account.FollowedTagsQuery,
        authenticationBox: MastodonAuthenticationBox
    ) async throws -> Mastodon.Response.Content<[Mastodon.Entity.Tag]> {
        let domain = authenticationBox.domain
        let authorization = authenticationBox.userAuthorization
        
        let followedTags = try await Mastodon.API.Account.followedTags(
            session: session,
            domain: domain,
            query: query,
            authorization: authorization
        ).singleOutput()

        return followedTags
    }
    
    public func getLists(authenticationBox: MastodonAuthenticationBox
    ) async throws -> Mastodon.Response.Content<[Mastodon.Entity.List]> {
        let domain = authenticationBox.domain
        let authorization = authenticationBox.userAuthorization
        
        let lists = try await Mastodon.API.Lists.getLists(
            session: session,
            domain: domain,
            authorization: authorization
        ).singleOutput()
        
        return lists
    }
}

extension APIService {
    public func fetchNotMeUser(username: String, domain: String, authenticationBox: MastodonAuthenticationBox)
    async throws -> Mastodon.Entity.Account? {
        let query = Mastodon.API.Account.AccountLookupQuery(acct: "\(username)@\(domain)")
        let authorization = authenticationBox.userAuthorization

        let response = try await Mastodon.API.Account.lookupAccount(
            session: session,
            domain: authenticationBox.domain,
            query: query,
            authorization: authorization
        ).singleOutput()

        let fetchedAccount = response.value
        
        
        return fetchedAccount
    }
}

extension APIService {
    public func featureAccount(_ accountID: Mastodon.Entity.Account.ID, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.Relationship {
        let response = try await Mastodon.API.Account.featureAccount(
            session: session,
            domain: authenticationBox.domain,
            accountToFeature: accountID,
            authorization: authenticationBox.userAuthorization
        ).singleOutput()
        
        let updatedRelationship = response.value
        return updatedRelationship
    }
    
    public func stopFeaturingAccount(_ accountID: Mastodon.Entity.Account.ID, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.Relationship {
        let response = try await Mastodon.API.Account.stopFeaturingAccount(
            session: session,
            domain: authenticationBox.domain,
            accountToStopFeaturing: accountID,
            authorization: authenticationBox.userAuthorization
        ).singleOutput()
        
        let updatedRelationship = response.value
        return updatedRelationship
    }
    
    public func removeFollower(_ accountID: Mastodon.Entity.Account.ID, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.Relationship {
        let response = try await Mastodon.API.Account.removeFromFollowers(
            session: session,
            domain: authenticationBox.domain,
            accountToRemove: accountID,
            authorization: authenticationBox.userAuthorization
        ).singleOutput()
        
        let updatedRelationship = response.value
        return updatedRelationship
    }
    
    public func setPersonalNote(_ accountID: Mastodon.Entity.Account.ID, note: String, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.Relationship {
        let response = try await Mastodon.API.Account.setPersonalNote(
            session: session,
            domain: authenticationBox.domain,
            account: accountID,
            note: note,
            authorization: authenticationBox.userAuthorization
        ).singleOutput()
        
        let updatedRelationship = response.value
        return updatedRelationship
    }
}

extension APIService {
    public func updateTabDisplaySettings(showFeaturedTab: Bool, showMediaTab: Bool, showMediaReplies: Bool, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.Profile {
        let response = try await Mastodon.API.Account.updateTabDisplaySettings(
            session: session,
            domain: authenticationBox.domain,
            query: Mastodon.API.Account.UpdateTabDisplaySettingsQuery(showFeaturedTab:  showFeaturedTab, showMediaTab: showMediaTab, showMediaReplies:  showMediaReplies),
            authorization: authenticationBox.userAuthorization
        ).singleOutput()
        
        let updated = response.value
        return updated
    }
}
