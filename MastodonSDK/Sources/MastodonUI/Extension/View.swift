//
//  View.swift
//  
//
//  Created by MainasuK on 2022/11/8.
//

import SwiftUI
import MastodonSDK

extension View {
    public func cropToFill(aspectRatio: CGFloat, focusing focus: Mastodon.Entity.Attachment.Meta.Focus?) -> some View {
        GeometryReader { geo in
            let fillSize = geo.size.width > geo.size.height * aspectRatio
            ? CGSize(width: geo.size.width, height: geo.size.width / aspectRatio)
            : CGSize(width: geo.size.height * aspectRatio, height: geo.size.height)
            self
                .frame(width: fillSize.width, height: fillSize.height)
                .offset((focus ?? .center).cropOffset(imageSize: fillSize, in: geo.size))
         }
        .clipped()
    }
}
