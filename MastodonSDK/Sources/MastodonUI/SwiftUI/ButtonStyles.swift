// Copyright © 2026 Mastodon gGmbH. All rights reserved.

import SwiftUI
import MastodonAsset

public enum ButtonProminence {
    case prominent
    case subtle
    case neutral
}

public struct CapsuleButtonStyle: ButtonStyle {
    
    
    private let buttonProminence: ButtonProminence
    private let isLarge: Bool
    
    public init(_ prominence: ButtonProminence, isLarge: Bool) {
        self.buttonProminence = prominence
        self.isLarge = isLarge
    }
    
    public func makeBody(configuration: Configuration) -> some View {
        if isLarge {
            configuration.label
                .frame(maxWidth: .infinity)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding([.horizontal], 12)
                .padding([.vertical], 14)
                .background(backgroundColor)
                .foregroundStyle(textColor)
                .controlSize(.small)
                .fontWeight(fontWeight)
                .clipShape(Capsule())
        } else {
            configuration.label
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding([.horizontal], 12)
                .padding([.vertical], 4)
                .background(backgroundColor)
                .foregroundStyle(textColor)
                .controlSize(.small)
                .fontWeight(fontWeight)
                .clipShape(Capsule())
        }
    }
    
    private var backgroundColor: Color {
        switch buttonProminence {
        case .prominent:
            Asset.Colors.Button.userFollow.swiftUIColor
        case .subtle:
            Asset.Colors.Button.userFollowing.swiftUIColor
        case .neutral:
            .secondary.opacity(0.2)
        }
    }
    
    private var textColor: Color {
        switch buttonProminence {
        case .prominent:
                .white
        case .subtle, .neutral:
            Asset.Colors.Button.userFollowingTitle.swiftUIColor
        }
    }
    
    private var fontWeight: SwiftUICore.Font.Weight {
        switch buttonProminence {
        case .prominent, .neutral:
            isLarge ? .bold : .regular
        case .subtle:
            isLarge ? .regular : .light
        }
    }
    
}

extension ButtonStyle where Self == CapsuleButtonStyle {
    public static func prominentCapsule(isLarge: Bool) -> CapsuleButtonStyle {
        CapsuleButtonStyle(.prominent, isLarge: isLarge)
    }
    
    public static func subtleCapsule(isLarge: Bool) -> CapsuleButtonStyle {
        CapsuleButtonStyle(.subtle, isLarge: isLarge)
    }
}

public struct OverlayButtonStyle: ButtonStyle {
    private let buttonProminence: ButtonProminence
    private let isCircle: Bool
    
    public init(_ prominence: ButtonProminence, isCircle: Bool) {
        self.buttonProminence = prominence
        self.isCircle = isCircle
    }
    
    public func makeBody(configuration: Configuration) -> some View {
        glassStyle(configuration: configuration)
    }
    
    private func glassStyle(configuration: Configuration) -> some View {
        let button = configuration.label
            .font(.subheadline)
            .padding(.horizontal, isCircle ? 0 : 14)
            .frame(minWidth: 32, minHeight: 32)
            .background(Color.black.opacity(buttonProminence == .subtle ? 0.3 : 0), in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
        if #available(iOS 26.0, *) {
           return button
                .glassEffect(.clear.interactive(), in: Capsule())
        } else {
           return button
                .opacity(configuration.isPressed ? 0.5 : 1)
        }
    }
    
}

extension ButtonStyle where Self == OverlayButtonStyle {
    public static func overlay(_ prominence: ButtonProminence, isCircle: Bool = false) -> OverlayButtonStyle {
        OverlayButtonStyle(prominence, isCircle: isCircle)
    }
}
