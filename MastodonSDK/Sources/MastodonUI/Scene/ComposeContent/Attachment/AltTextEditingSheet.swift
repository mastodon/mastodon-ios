// 
//  AltTextEditingSheet.swift
//  MastodonSDK
//

import UIKit
import SwiftUI
import MastodonLocalization
import MastodonSDK

struct AltTextEditingSheet: View {
    let image: UIImage
    let prompt: String
    @Binding var caption: String
    @Binding var focalPoint: Mastodon.Entity.Attachment.Meta.Focus?
    let allowsFocalPoint: Bool
    
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isCaptionFocused: Bool
    @GestureState private var isDraggingFocalPoint = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .overlay(focalPointOverlay)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                    .accessibilityHidden(true)
                if allowsFocalPoint {
                    focalPointButtonAndHint
                }
                TextField(prompt, text: $caption, axis: .vertical)
                    .lineLimit(2, reservesSpace: true)
                    .focused($isCaptionFocused)
                    .padding()
            }
            .navigationTitle(L10nLookup.Scene.Composer.Attachment.addAltText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.Controls.Actions.done) {
                        dismiss()
                    }
                }
            }
            .onAppear() {
                isCaptionFocused = true
            }
        }
    }
    
    @ViewBuilder private var focalPointOverlay: some View {
        if allowsFocalPoint, let point = focalPoint {
            GeometryReader { geo in
                FocalPointRing(isDragging: isDraggingFocalPoint)
                    .position(point.viewPoint(in: geo.size))
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isDraggingFocalPoint) { _, isDragging, _ in
                            isDragging = true
                            }
                            .onChanged { drag in
                                focalPoint = Mastodon.Entity.Attachment.Meta.Focus(viewPoint: drag.location, in: geo.size)
                            }
                    )
            }
        }
    }
    
    @ViewBuilder private var focalPointButtonAndHint: some View {
        HStack(spacing: 12) {
            Text(L10nLookup.Scene.Composer.Attachment.focalPointHint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .opacity(focalPoint == nil ? 0 : 1)
            let hasFocalPoint = focalPoint != nil
            
            Button(hasFocalPoint ?  L10nLookup.Scene.Composer.Attachment.resetFocalPoint : L10nLookup.Scene.Composer.Attachment.setFocalPoint) {
                focalPoint = (focalPoint == nil) ? .center : nil // a non-nil focalPoint shows the draggable focus ring
            }
            .buttonStyle(.subtleCapsule(isLarge: false))
            .fixedSize()
            .accessibilityLabel(hasFocalPoint ? L10nLookup.Scene.Composer.Attachment.resetFocalPointA11yLabel : L10nLookup.Scene.Composer.Attachment.setFocalPoint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
    }
}

private struct FocalPointRing: View {
    let isDragging: Bool
    
    var body: some View {
        ZStack {
            Circle()
                .stroke(.white, lineWidth: 2)
                .frame(width: 22, height: 22)
            ForEach(0..<4) { quarter in
            Capsule()
                    .fill(.white)
                    .frame(width: 2, height: 6)
                    .offset(y: -16)
                    .rotationEffect(.degrees(Double(quarter) * 90))
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.6), radius: 2)
        .scaleEffect(isDragging ? 1.3 : 1)
        .animation(.spring(duration: 0.2), value: isDragging)
    }
}
