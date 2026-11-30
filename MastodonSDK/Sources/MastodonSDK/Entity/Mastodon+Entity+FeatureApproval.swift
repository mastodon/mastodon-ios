//
//  Mastodon+Entity+FeatureApproval.swift
//  MastodonSDK
//
//  Created by Shannon Hughes on 10/29/26.
//

import Foundation

extension Mastodon.Entity {
    /// FeatureApproval
    ///
    /// - Since: 4.6.0
    /// # Reference
    /// [Document](https://docs.joinmastodon.org/entities/FeatureApproval/)
    public struct FeatureApproval: Codable, Sendable, Hashable {
        public let automatic: [FeatureApprovalPolicy]
        public let manual: [FeatureApprovalPolicy]
        public let currentUser: CurrentUserApproval
        
        enum CodingKeys: String, CodingKey {
            case automatic
            case manual
            case currentUser = "current_user"
        }
        
        public var currentUserCanFeature: Bool {
            switch currentUser {
            case .automatic, .manual: true
            case .denied, .unknown, .missing, ._other: false
            }
        }
        
        public var followersCanFeature: Bool {
            automatic.contains(.followers) || manual.contains(.followers)
        }
    }
}

extension Mastodon.Entity.FeatureApproval {
    public enum CurrentUserApproval: RawRepresentable, Codable, Sendable, Hashable {
        case automatic
        case manual
        case denied
        case unknown
        case missing
        case _other(String)
        
        public init?(rawValue: String) {
            switch rawValue {
            case "automatic": self = .automatic
            case "manual": self = .manual
            case "denied": self = .denied
            case "unknown": self = .unknown
            case "missing": self = .missing
            default: self = ._other(rawValue)
            }
        }
        
        public var rawValue: String {
            switch self {
            case .automatic: "automatic"
            case .manual: "manual"
            case .denied: "denied"
            case .unknown: "unknown"
            case .missing: "missing"
            case ._other(let string): string
            }
        }
    }
}

extension Mastodon.Entity.FeatureApproval {
    /// values listed in `automatic` and `manual`
    public enum FeatureApprovalPolicy: RawRepresentable, Codable, Sendable, Hashable {
        case anyone
        case followers
        case following
        case disabled
        case unsupportedPolicy
        case _other(String)
        
        public init?(rawValue: String) {
            switch rawValue {
            case "public": self = .anyone
            case "followers": self = .followers
            case "following": self = .following
            case "disabled": self = .disabled
            case "unsupported_policy": self = .unsupportedPolicy
            default: self = ._other(rawValue)
            }
        }
        
        public var rawValue: String {
            switch self {
            case .anyone: "public"
            case .followers: "followers"
            case .following: "following"
            case .disabled: "disabled"
            case .unsupportedPolicy: "unsupported_policy"
            case ._other(let rawValue): rawValue
            }
        }
    }
}
