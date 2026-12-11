// Copyright © 2025 Mastodon gGmbH. All rights reserved.

import Foundation
import SwiftUI

struct ProportionalImageGridLayout: Layout {
    let restrictedHeight: CGFloat? // if set, images will all be set in a single row, no taller than this (but also no taller than maxMediaHeight)
    let aspects: [CGFloat]
    let spacing: CGFloat
    
    func doUseTwoRows(forSubviewCount subviewCount: Int) -> Bool {
        restrictedHeight == nil && subviewCount > 2
    }
    
    init(spacing: CGFloat, aspectRatios: [CGFloat], restrictedHeight: CGFloat?) {
        self.spacing = spacing
        self.aspects = aspectRatios.map { max($0, 0.01) } // Avoid zero or divide-by-zero
        self.restrictedHeight = restrictedHeight
    }
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = proposal.width else { return .zero }
        
        if subviews.count == 1 {
            // Height = width / aspect, up to maxMediaHeight
            guard let aspect = aspects.first else { return .zero }
            let reasonablyFittedHeight = min(width / aspect, restrictedHeight ?? .infinity, maxMediaHeight)
            let reasonablyFittedWidth = restrictedHeight == nil  && aspect >= minAspectToFit ? min(width, reasonablyFittedHeight * aspect) : width
            return CGSize(width: reasonablyFittedWidth, height: reasonablyFittedHeight)
        }
        
        if doUseTwoRows(forSubviewCount: subviews.count) {
            // Split into two rows
            let row1Count = subviews.count / 2 + subviews.count % 2
            let row2Count = subviews.count - row1Count
            
            let row1Aspects = aspects.prefix(row1Count)
            let row2Aspects = aspects.suffix(row2Count)
            
            let h1 = rowHeight(for: Array(row1Aspects), containerWidth: width)
            let h2 = rowHeight(for: Array(row2Aspects), containerWidth: width)
            
            let fullHeight = min(h1 + h2, maxMediaHeight)
            return CGSize(width: width, height: fullHeight)
        } else {
            // One row
            let height = rowHeight(for: aspects, containerWidth: width)
            return CGSize(width: width, height: min(height, restrictedHeight ?? .infinity, maxMediaHeight))
        }
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == aspects.count else { return }
        
        if doUseTwoRows(forSubviewCount: subviews.count) {
            let row1Count = subviews.count / 2 + subviews.count % 2
            let row2Count = subviews.count - row1Count
            
            let row1Subviews = subviews.prefix(row1Count)
            let row2Subviews = subviews.suffix(row2Count)
            let row1Aspects = aspects.prefix(row1Count)
            let row2Aspects = aspects.suffix(row2Count)
            
            var h1 = rowHeight(for: Array(row1Aspects), containerWidth: bounds.width)
            var h2 = rowHeight(for: Array(row2Aspects), containerWidth: bounds.width)
            if h1 + h2 > maxMediaHeight {
                let scale = maxMediaHeight / (h1 + h2)
                h1 *= scale
                h2 *= scale
            }
            
            let halfSpacing = spacing / 2.0
            
            let row1Frame = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: h1 - halfSpacing)
            let row2Frame = CGRect(x: bounds.minX, y: bounds.minY + h1 + halfSpacing, width: bounds.width, height: h2 - halfSpacing)
            
            layoutRow(in: row1Frame, subviews: Array(row1Subviews), aspects: Array(row1Aspects))
            layoutRow(in: row2Frame, subviews: Array(row2Subviews), aspects: Array(row2Aspects))
        } else {
            layoutRow(in: bounds, subviews: Array(subviews), aspects: aspects)
        }
    }
    
    private func layoutRow(in rect: CGRect, subviews: [LayoutSubview], aspects: [CGFloat]) {
        let totalAspect = aspects.reduce(0, +)
    
        var x = rect.minX
        for (index, subview) in subviews.enumerated() {
            guard index < aspects.endIndex else { break }
            let isFirstOrLast = index == subviews.startIndex || index == subviews.count - 1
            let widthReductionForSpacing = spacing / (isFirstOrLast ? 2 : 1)
            let width = rect.width * (aspects[index] / totalAspect)
            let frame = CGRect(x: x, y: rect.minY, width: width - widthReductionForSpacing, height: rect.height)
            subview.place(at: frame.origin, proposal: ProposedViewSize(width: frame.width, height: frame.height))
            x += frame.width + spacing
        }
    }
    
    private func rowHeight(for aspects: [CGFloat], containerWidth: CGFloat) -> CGFloat {
        let totalAspect = aspects.reduce(0, +)
        return containerWidth / totalAspect
    }
}
