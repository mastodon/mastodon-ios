// Copyright © 2026 Mastodon gGmbH. All rights reserved.

import SwiftUI
import WebKit
import MastodonLocalization
import MastodonSDK
import MastodonAsset
import MastodonUI

@available(iOS 26, *)
struct WrapstodonView: View {
    @Environment(MastodonNavigationRouter.self) private var navigator
    let report: Mastodon.Entity.AnnualReport
    let shareUrl: URL
    @State private var page = WebPage()
    
    var body: some View {
        WebView(page)
            .overlay {
                if page.isLoading {
                    ProgressView()
                }
            }
            .navigationTitle(L10nLookup.Scene.Wrapstodon.wrapstodonTitle)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    shareMenu
                }
            }
            .onAppear {
                guard page.url == nil else { return }
                page.load(shareUrl)
            }
    }
    
    private var shareMenu: some View {
        Menu {
            Button(L10nLookup.Common.Controls.Share.postOnMastodon) {
                postOnMastodon()
            }
            ShareLink(item: shareUrl) {
                Text(L10nLookup.Common.Controls.Share.shareTo)
            }
        } label: {
            Label(L10n.Common.Controls.Actions.share, systemImage: "square.and.arrow.up")
        }
    }
    
    private func postOnMastodon() {
        guard let authBox = navigator.authenticationBox else { return }
        
        var lines = [String]()
        if let shareMessage = report.data?.archetype?.shareMessage {
            lines.append(shareMessage)
        }
        lines.append(shareUrl.absoluteString)
        lines.append("#Wrapstodon\(report.year)")
    
        var attachments = [(input: AttachmentViewModel.Input, altText: String?)]()
        if let archetype = report.data?.archetype, let image = archetype.illustration {
            attachments.append((input: .image(image), altText: archetype.illustrationDescription))
        }
        let composeViewModel = ComposeViewModel(authenticationBox: authBox, composeContext: .composeStatus(quoting: nil), destination: .topLevel, initialContent: lines.joined(separator: "\n\n"), initialAttachments: attachments)
        navigator.presentSheet(.modalCompose(composeViewModel, nil), afterDeconflictionDelay: true)
    }
}

private extension Mastodon.Entity.AnnualReport.Archetype {
    var illustration: UIImage? {
        switch self {
        case .lurker: Asset.Scene.Wrapstodon.lurker.image
        case .booster: Asset.Scene.Wrapstodon.booster.image
        case .pollster: Asset.Scene.Wrapstodon.pollster.image
        case .replier: Asset.Scene.Wrapstodon.replier.image
        case .oracle: Asset.Scene.Wrapstodon.oracle.image
        case ._other: nil
        }
    }
    
    var illustrationDescription: String? {
        switch self {
        case .lurker: L10nLookup.Scene.Wrapstodon.Archetype.IllustrationDescription.lurker
        case .booster: L10nLookup.Scene.Wrapstodon.Archetype.IllustrationDescription.booster
        case .pollster: L10nLookup.Scene.Wrapstodon.Archetype.IllustrationDescription.pollster
        case .replier: L10nLookup.Scene.Wrapstodon.Archetype.IllustrationDescription.replier
        case .oracle: L10nLookup.Scene.Wrapstodon.Archetype.IllustrationDescription.oracle
        case ._other: nil
        }
    }
}
