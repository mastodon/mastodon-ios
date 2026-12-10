//
//  APIService+AnnualReports.swift
//  MastodonSDK
//

import MastodonSDK

extension APIService {
    public func annualReportState(year: Int, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.AnnualReportState {
        try await Mastodon.API.AnnualReports.getAnnualReportState(
            session: session,
            domain: authenticationBox.domain,
            year: year,
            authorization: authenticationBox.userAuthorization
        ).value.state
    }
    
    public func generateAnnualReportAndFetchRetryInterval(year: Int, authenticationBox: MastodonAuthenticationBox) async throws -> Int? {
        try await Mastodon.API.AnnualReports.generateAnnualReport(
            session: session,
            domain: authenticationBox.domain,
            year: year,
            authorization: authenticationBox.userAuthorization
        ).asyncRefreshAvaliable?.retryInterval
    }
    
    public func annualReport(year: Int, authenticationBox: MastodonAuthenticationBox) async throws -> Mastodon.Entity.AnnualReport? {
        try await Mastodon.API.AnnualReports.getAnnualReport(
            session: session,
            domain: authenticationBox.domain,
            year: year,
            authorization: authenticationBox.userAuthorization
        ).value.annualReports.first(where: { $0.year == year })
    }
}
