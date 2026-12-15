// Copyright © 2026 Mastodon gGmbH. All rights reserved.

import SwiftUI
import MastodonAsset
import MastodonCore
import MastodonLocalization
import MastodonUI

struct CollectionShareSheet: View {
    @Environment(MastodonNavigationRouter.self) private var navigator
    @Environment(CollectionViewModel.self) private var viewModel
    var isNewCollection = false
    @State private var contentHeight: CGFloat = 320 // to set the correct detents
    
    var body: some View {
        VStack(alignment: .leading, spacing: doublePadding) {
            Text(isNewCollection ? L10nLookup.Scene.Collections.shareNewCollection : L10nLookup.Scene.Collections.shareCollection)
                .font(.title3)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            
            CollectionRowView(contentWidth: 0, includeMenu: false, subtitle: .authorAndCount)
            
            CollectionCopyLinkLozenge(link: viewModel.collection.url)
            
            HStack(spacing: standardPadding) {
                Button(L10nLookup.Common.Controls.Share.postOnMastodon) {
                    postOnMastodon()
                }
                if let url = URL(string: viewModel.collection.url) {
                    ShareLink(item: url) {
                        Text(L10nLookup.Common.Controls.Share.shareTo)
                    }
                }
            }
            .buttonStyle(.subtleCapsule(isLarge: true))
        }
        .padding(doublePadding)
        .padding(.top, standardPadding)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            contentHeight = newHeight
        }
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
    }
    
    private func postOnMastodon() {
        guard let authBox = navigator.authenticationBox else { return }
        let template = viewModel.isMyCollection ? L10nLookup.Scene.Collections.Share.postTextForMyCollection : L10nLookup.Scene.Collections.Share.postTextForOtherCollection
        let composeViewModel = ComposeViewModel(
            authenticationBox: authBox,
            composeContext: .composeStatus(quoting: nil),
            destination: .topLevel,
            initialContent: template + "\n\n" + viewModel.collection.url
        )
        navigator.dismissCurrentModal()
        navigator.presentSheet(.modalCompose(composeViewModel, nil), afterDeconflictionDelay: true)
    }
    
    private struct CollectionCopyLinkLozenge: View {
        let link: String
        @State private var didCopy = false
        
        var body: some View {
            Button {
                UIPasteboard.general.string = link
                didCopy = true
                
                AccessibilityNotification.Announcement(L10nLookup.Common.Controls.Share.linkCopied).post()
            } label: {
                HStack(spacing: standardPadding) {
                    Text(link)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(.horizontal, doublePadding)
                .padding(.vertical, standardPadding + tinySpacing)
                .background(Asset.Colors.FigmaToken.bgSecondary.swiftUIColor, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10nLookup.MastodonMenuAction.copyLink)
            .accessibilityValue(link)
            .task(id: didCopy) {
                guard didCopy else { return }
                try? await Task.sleep(for: .seconds(2))
                didCopy = false
            }
        }
    }

}
