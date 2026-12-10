//
//  Mastodon+Entity+AnnualReport.swift
//  MastodonSDK
//

import Foundation
import MastodonLocalization

extension Mastodon.Entity {
    /// Annual Report ("Wrapstodon")
    ///
    /// - Since: 4.3.0
    /// - Version: 4.6.0
    /// # Reference
    /// [Document](https://docs.joinmastodon.org/methods/annual_reports/)
    public struct AnnualReport: Codable, Sendable, Equatable {
        public let year: Int
        public let schemaVersion: Int
        public let shareUrl: String?
        public let data: ReportData?
        
        public struct ReportData: Codable, Sendable, Equatable {
            public let archetype: Archetype?
        }
        
        enum CodingKeys: String, CodingKey {
            case year
            case schemaVersion = "schema_version"
            case shareUrl = "share_url"
            case data
        }
        
        public enum Archetype: RawRepresentable, Codable, Sendable, Hashable {
            case lurker
            case booster
            case pollster
            case replier
            case oracle
            case _other(String)
            
            public init?(rawValue: String) {
                switch rawValue {
                case "lurker": self = .lurker
                case "booster": self = .booster
                case "pollster": self = .pollster
                case "replier": self = .replier
                case "oracle": self = .oracle
                default: self = ._other(rawValue)
                }
            }
            
            public var rawValue: String {
                switch self {
                case .lurker: "lurker"
                case .booster: "booster"
                case .pollster: "pollster"
                case .replier: "replier"
                case .oracle: "oracle"
                case ._other(let value): value
                }
            }
            
            public var localizedName: String {
                switch self {
                case .lurker: L10nLookup.Scene.Wrapstodon.Archetype.lurker
                case .booster: L10nLookup.Scene.Wrapstodon.Archetype.booster
                case .pollster: L10nLookup.Scene.Wrapstodon.Archetype.pollster
                case .replier: L10nLookup.Scene.Wrapstodon.Archetype.replier
                case .oracle: L10nLookup.Scene.Wrapstodon.Archetype.oracle
                case ._other(let value): value
                }
            }
            
            public var shareMessage: String? {
                switch self {
                case .lurker: L10nLookup.Scene.Wrapstodon.ShareMessage.lurker
                case .booster: L10nLookup.Scene.Wrapstodon.ShareMessage.booster
                case .pollster: L10nLookup.Scene.Wrapstodon.ShareMessage.pollster
                case .replier: L10nLookup.Scene.Wrapstodon.ShareMessage.replier
                case .oracle: L10nLookup.Scene.Wrapstodon.ShareMessage.oracle
                case ._other: nil
                }
            }
        }
    }
    
    public struct WrappedAnnualReports: Codable, Sendable {
        public let annualReports: [AnnualReport]
        
        enum CodingKeys: String, CodingKey {
            case annualReports = "annual_reports"
        }
    }
    
    public struct WrappedAnnualReportState: Codable, Sendable {
        public let state: AnnualReportState
    }
    
    public enum AnnualReportState: RawRepresentable, Codable, Sendable, Hashable {
        case available
        case generating
        case eligible
        case ineligible
        case _other(String)
        
        public init?(rawValue: String) {
            switch rawValue {
            case "available": self = .available
            case "generating": self = .generating
            case "eligible": self = .eligible
            case "ineligible": self = .ineligible
            default: self = ._other(rawValue)
            }
        }
        
        public var rawValue: String {
            switch self {
            case .available: "available"
            case .generating: "generating"
            case .eligible: "eligible"
            case .ineligible: "ineligible"
            case ._other(let value): value
            }
        }
    }
}
