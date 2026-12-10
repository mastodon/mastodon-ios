//
//  Mastodon+API+AnnualReports.swift
//  MastodonSDK
//

import Foundation

extension Mastodon.API.AnnualReports {
    internal static func annualReportsEndpointUrl(domain: String, year: Int) -> URL {
        return Mastodon.API.endpointURL(domain: domain)
            .appendingPathComponent("annual_reports")
            .appendingPathComponent(String(year))
    }
    
    public static func getAnnualReportState(
        session: URLSession,
        domain: String,
        year: Int,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws -> Mastodon.Response.Content<Mastodon.Entity.WrappedAnnualReportState> {
        let url = annualReportsEndpointUrl(domain: domain, year: year).appendingPathComponent("state")
        let request = Mastodon.API.get(url: url, authorization: authorization)
        RateLimitViewModel.shared.didMakeRequest("annual report state for \(year)")
        let (data, response) = try await session.data(for: request)
        let value = try Mastodon.API.decode(type: Mastodon.Entity.WrappedAnnualReportState.self, from: data, response: response)
        return Mastodon.Response.Content(value: value, response: response)
    }
    
    public static func generateAnnualReport(
        session: URLSession,
        domain: String,
        year: Int,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws -> Mastodon.Response.Content<Mastodon.Entity.Empty> {
        let url = annualReportsEndpointUrl(domain: domain, year: year).appendingPathComponent("generate")
        let request = Mastodon.API.post(url: url, query: nil, authorization: authorization)
        RateLimitViewModel.shared.didMakeRequest("generate annual report for \(year)")
        let (data, response) = try await session.data(for: request)
        try Mastodon.API.decodeEmpty(from: data, response: response)
        return Mastodon.Response.Content(value: Mastodon.Entity.Empty(), response: response)
    }
    
    public static func getAnnualReport(
        session: URLSession,
        domain: String,
        year: Int,
        authorization: Mastodon.API.OAuth.Authorization
    ) async throws -> Mastodon.Response.Content<Mastodon.Entity.WrappedAnnualReports> {
        let request = Mastodon.API.get(url: annualReportsEndpointUrl(domain: domain, year: year), authorization: authorization)
        RateLimitViewModel.shared.didMakeRequest("annual report for \(year)")
        let (data, response) = try await session.data(for: request)
        let value = try Mastodon.API.decode(type: Mastodon.Entity.WrappedAnnualReports.self, from: data, response: response)
        return Mastodon.Response.Content(value: value, response: response)
    }
}
