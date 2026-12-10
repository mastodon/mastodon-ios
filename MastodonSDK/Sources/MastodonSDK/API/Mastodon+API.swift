//
//  Mastodon+API.swift
//
//
//  Created by xiaojian sun on 2021/1/25.
//

import Foundation
import enum NIOHTTP1.HTTPResponseStatus

extension Mastodon.API {
        
    static let timeoutInterval: TimeInterval = 60
    
    static let httpHeaderDateFormatter: ISO8601DateFormatter = {
        var formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter
    }()
    static let fractionalSecondsPreciseISO8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter
    }()
    static let fullDatePreciseISO8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        formatter.formatOptions = [.withFullDate, .withDashSeparatorInDate]
        return formatter
    }()
    
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = JSONDecoder.DateDecodingStrategy.custom { decoder throws -> Date in
            let container = try decoder.singleValueContainer()
            
            var logInfo = ""
            do {
                let string = try container.decode(String.self)
                logInfo += string
                
                if let date = fractionalSecondsPreciseISO8601Formatter.date(from: string) {
                    return date
                }
                if let date = fullDatePreciseISO8601Formatter.date(from: string) {
                    return date
                }
                if let timestamp = TimeInterval(string) {
                    return Date(timeIntervalSince1970: timestamp)
                }
            } catch {
                // do nothing
            }
            
            var numberValue = ""
            do {
                let number = try container.decode(Double.self)
                logInfo += "\(number)"
                
                return Date(timeIntervalSince1970: number)
            } catch {
                // do nothing
            }
            
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "[Decoder] Invalid date: \(logInfo)")
        }
        
        return decoder
    }()
    
    static func oauthEndpointURL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/oauth/")!
    }
    static func endpointURL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/api/v1/")!
    }
    static func endpointV2URL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/api/v2/")!
    }
    static func endpointV1BetaURL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/api/v1_alpha/")!
    }
    
    static let joinMastodonEndpointURL = URL(string: "https://api.joinmastodon.org/")!
    
    public static func resendEmailURL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/auth/confirmation/new")!
    }

    public static func profileSettingsURL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/auth/edit")!
    }

    public static func webURL(domain: String) -> URL {
        return URL(string: "\(URL.httpScheme(domain: domain))://" + domain + "/")!
    }
}

extension Mastodon.API {
    public enum V2 { }
    public enum Account { }
    public enum App { }
    public enum Bookmarks { }
    public enum FeaturedTags { }
    public enum AsyncRefresh { }
    public enum CustomEmojis { }
    public enum Favorites { }
    public enum Instance { }
    public enum Marker { }
    public enum Media { }
    public enum OAuth { }
    public enum Onboarding { }
    public enum Polls { }
    public enum Reblog { }
    public enum Statuses { }
    public enum Tags {}
    public enum Timeline { }
    public enum Trends { }
    public enum Suggestions { }
    public enum Notifications { }
    public enum Collections { }
    public enum Subscriptions { }
    public enum Reports { }
    public enum DomainBlock { }
    public enum Lists { }
    public enum Preferences { }
    public enum AnnualReports { }
}

extension Mastodon.API.V2 {
    public enum Search { }
    public enum Suggestions { }
    public enum Media { }
    public enum Instance { }
}

extension Mastodon.API {
    
    static func get(fromPrecompiledUrl requestUrl: URL, authorization: OAuth.Authorization? = nil) -> URLRequest {
        var request = URLRequest(
            url: requestUrl,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: Mastodon.API.timeoutInterval
        )
        request.httpMethod = RequestMethod.GET.rawValue
        if let authorization = authorization {
            guard authorization.isForUrl(requestUrl) else {
                assertionFailure("attempting to authenticate to \(String(describing: requestUrl.host())) with a token meant for \(String(describing: authorization.domain))")
                return request
            }
            request.setValue(
                "Bearer \(authorization.accessToken)",
                forHTTPHeaderField: Mastodon.API.OAuth.authorizationField
            )
        }
        return request
    }
    
    static func get(
        url: URL,
        query: GetQuery? = nil,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .GET, query: query, authorization: authorization)
    }
    
    static func post(
        url: URL,
        query: PostQuery? = nil,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .POST, query: query, authorization: authorization)
    }

    static func patch(
        url: URL,
        query: PatchQuery?,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .PATCH, query: query, authorization: authorization)
    }
    
    static func put(
        url: URL,
        query: PutQuery? = nil,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .PUT, query: query, authorization: authorization)
    }
    
    static func delete(
        url: URL,
        query: DeleteQuery?,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .DELETE, query: query, authorization: authorization)
    }
    
    static func revokeQuoteAuthorization(
        url: URL,
        query: PostQuery?,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .POST, query: query, authorization: authorization)
    }
    
    static func putQueryRequest(
        url: URL,
        query: PutQuery?,
        authorization: OAuth.Authorization? = nil
    ) -> URLRequest {
        return buildRequest(url: url, method: .PUT, query: query, authorization: authorization)
    }

    private static func buildRequest(
        url: URL,
        method: RequestMethod,
        query: RequestQuery?,
        authorization: OAuth.Authorization?
    ) -> URLRequest {
        var components = URLComponents(string: url.absoluteString)!
        components.queryItems = query?.queryItems
        let requestURL = components.url!
        var request = URLRequest(
            url: requestURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: Mastodon.API.timeoutInterval
        )
        request.httpMethod = method.rawValue
        if let contentType = query?.contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let body = query?.body {
            request.httpBody = body
            request.setValue("\(body.count)", forHTTPHeaderField: "Content-Length")
        }
        if let authorization = authorization {
            guard authorization.isForUrl(requestURL) else {
                assertionFailure("attempting to authenticate to \(String(describing: url.host())) with a token meant for \(String(describing: authorization.domain))")
                return request
            }
            request.setValue(
                "Bearer \(authorization.accessToken)",
                forHTTPHeaderField: Mastodon.API.OAuth.authorizationField
            )
        }
        return request
    }
    
    static func decode<T>(type: T.Type, from data: Data, response: URLResponse) throws -> T where T : Decodable {
        // decode data then decode error if could
        do {
            return try Mastodon.API.decoder.decode(type, from: data)
        } catch let decodeError {
            let fullErrorDescription = "URL: \(String(describing: response.url))\nData: \(String(data: data, encoding: .utf8) ?? "-")\nError:\(decodeError)\n----\n"
            #if DEBUG
            debugPrint(fullErrorDescription)
            #endif
            
            guard let httpURLResponse = response as? HTTPURLResponse, httpURLResponse.statusCode != 200 else {
                assertionFailure()
                throw Mastodon.API.Error(httpResponseStatus: nil, mastodonError: .decodeError(message: fullErrorDescription))
            }
            
            let httpResponseStatus = HTTPResponseStatus(statusCode: httpURLResponse.statusCode)
            if let error = Mastodon.API.decodeErrorEntity(from: data) {
                throw Mastodon.API.Error(httpResponseStatus: httpResponseStatus, error: error)
            }
            
            throw Mastodon.API.Error(httpResponseStatus: httpResponseStatus, mastodonError: nil)
        }
    }
    
    static func decodeEmpty(from data: Data, response: URLResponse) throws {
        // decode error if possible
        guard let httpURLResponse = response as? HTTPURLResponse else {
            throw Mastodon.API.Error(httpResponseStatus: HTTPResponseStatus(statusCode: 400), mastodonError: nil)
        }
        
        guard httpURLResponse.statusCode != 200 && httpURLResponse.statusCode != 204 else { /*intentionally empty response*/ return }
        
        let httpResponseStatus = HTTPResponseStatus(statusCode: httpURLResponse.statusCode)
        if let error = Mastodon.API.decodeErrorEntity(from: data) {
            throw Mastodon.API.Error(httpResponseStatus: httpResponseStatus, error: error)
        }
        
        return
    }
    
    static func decodeErrorEntity(from data: Data) -> Mastodon.Entity.Error? {
        if let error = try? Mastodon.API.decoder.decode(Mastodon.Entity.Error.self, from: data) {
            return error
        }
        return try? Mastodon.API.decoder.decode(WrappedErrorEntity.self, from: data).error
    }
    
    private struct WrappedErrorEntity: Decodable {
        let error: Mastodon.Entity.Error
    }
}
