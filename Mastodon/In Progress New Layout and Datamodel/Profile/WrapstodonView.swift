// Copyright © 2026 Mastodon gGmbH. All rights reserved.

import SwiftUI
import WebKit
import MastodonLocalization
import MastodonSDK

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
       
        let composeViewModel = ComposeViewModel(authenticationBox: authBox, composeContext: .composeStatus(quoting: nil), destination: .topLevel, initialContent: lines.joined(separator: "\n\n"))
        navigator.presentSheet(.modalCompose(composeViewModel, nil), afterDeconflictionDelay: true)
    }
}
