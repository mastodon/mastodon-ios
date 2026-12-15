//
//  ComposeContentViewModel.swift
//  
//
//  Created by MainasuK on 22/9/30.
//

import UIKit
import Combine
import Meta
import MetaTextKit
import MastodonMeta
import SwiftUI
import MastodonCore
import MastodonSDK
import MastodonLocalization

public enum PublishCompletionStatus {
    case success
    case failure(Error)
    case cancelled
}

public protocol ComposeContentViewModelDelegate: AnyObject {
    func composeContentViewModel(_ viewModel: ComposeContentViewModel, handleAutoComplete info: ComposeContentViewModel.AutoCompleteInfo) -> Bool
}

@MainActor
public final class ComposeContentViewModel: NSObject, ObservableObject {
    
    @Published public private(set) var isPublishing: Bool = false
    private let publishIdempotency = PublishIdempotency()

    public enum ComposeContext {
        case composeStatus(quoting: (Mastodon.Entity.Status, ()->(AnyView))?)
        case editStatus(status: Mastodon.Entity.Status, statusSource: Mastodon.Entity.StatusSource, quoting: (()->AnyView)?)
        
        var quotedID: Mastodon.Entity.Status.ID? {
            switch self {
            case .composeStatus(let quoting):
                return quoting?.0.id
            case .editStatus:
                return nil // there is no option to change the quoted post when editing
            }
        }
        
        var quotingViewBuilder: (()->AnyView)? {
            switch self {
            case .composeStatus(let quoting):
                return quoting?.1
            case .editStatus(_, _, let quoting):
                return quoting
            }
        }
    }
    
    var disposeBag = Set<AnyCancellable>()
    
    // tableViewCell
    let composeContentTableViewCell = ComposeContentTableViewCell()
    
    // input
    @Published public internal(set) var composeContext: ComposeContext
    let destination: Destination
    weak var delegate: ComposeContentViewModelDelegate?
    public var completion: ((PublishCompletionStatus)->())?
    
    @Published var viewLayoutFrame = ViewLayoutFrame()
    
    // author (me)
    @Published public var authenticationBox: MastodonAuthenticationBox
    
    // auto-complete info
    @Published var autoCompleteRetryLayoutTimes = 0
    @Published var autoCompleteInfo: AutoCompleteInfo? = nil
    
    // emoji
    var customEmojiPickerDiffableDataSource: UICollectionViewDiffableDataSource<CustomEmojiPickerSection, CustomEmojiPickerItem>?
    
    // output
    
    // limit
    @Published public var maxTextInputLimit = 500
    
    // content
    public weak var contentMetaText: MetaText? {
        didSet {
            guard let textView = contentMetaText?.textView else { return }
            customEmojiPickerInputViewModel.configure(textInput: textView)
        }
    }
    // allow dismissing the compose view without confirmation if content == intialContent
    @Published public var initialContent = ""
    @Published public var content = ""
    @Published public var contentWeightedLength = 0
    @Published public var isContentEmpty = true
    @Published public var isContentValid = true
    @Published public var isContentEditing = false
    
    // content warning
    weak var contentWarningMetaText: MetaText? {
        didSet {
            guard let textView = contentWarningMetaText?.textView else { return }
            customEmojiPickerInputViewModel.configure(textInput: textView)
        }
    }
    @Published public var isContentWarningActive = false
    @Published public var contentWarning = ""
    @Published public var contentWarningWeightedLength = 0  // set 0 when not composing
    @Published public var isContentWarningEditing = false

    // author
    @Published var avatarURL: URL?
    @Published var name: MetaContent = PlaintextMetaContent(string: "")
    @Published var username: String = ""
    
    // attachment
    @Published public var attachmentViewModels: [AttachmentViewModel] = []
    @Published public var maxMediaAttachmentLimit = 4
    @Published public internal(set) var maxImageMediaSizeLimitInByte = 10 * 1024 * 1024     // 10 MiB
    
    // poll
    @Published public var isPollActive = false
    @Published public var pollOptions: [PollComposeItem.Option] = {
        // initial with 2 options
        var options: [PollComposeItem.Option] = []
        options.append(PollComposeItem.Option())
        options.append(PollComposeItem.Option())
        return options
    }()
    @Published public var pollExpireConfigurationOption: PollComposeItem.ExpireConfiguration.Option = .oneDay
    @Published public var pollMultipleConfigurationOption: PollComposeItem.MultipleConfiguration.Option = false

    @Published public var maxPollOptionLimit = 4
    
    // emoji
    @Published var isEmojiActive = false
    let customEmojiViewModel: EmojiService.CustomEmojiViewModel?
    let customEmojiPickerInputViewModel = CustomEmojiPickerInputViewModel()
    @Published var isLoadingCustomEmoji = false
    
    // visibility
    public var interactionSettingsModel: PostInteractionSettingsViewModel
    public var previousInteractionSettings: (visibility: Mastodon.Entity.Status.Visibility, quotability: Mastodon.Entity.Source.QuotePolicy)?

    // language
    @Published public var language: String
    @Published public private(set) var recentLanguages: [String]

    // UI & UX
    @Published var contentCellFrame: CGRect = .zero
    @Published var contentTextViewFrame: CGRect = .zero
    
    @Published var characterCount: Int = 0
    
    @Published public private(set) var isPublishBarButtonItemEnabled = true
    @Published var isAttachmentButtonEnabled = false
    @Published var isPollButtonEnabled = false
    
    @Published public private(set) var dismissWithoutConfirmation = true
    public let requestConfirmToDismiss: Bool
    
    // size limit
    public var sizeLimit: AttachmentViewModel.SizeLimit {
        AttachmentViewModel.SizeLimit(
            image: maxImageMediaSizeLimitInByte,
            video: nil
        )
    }

    public init(
        authenticationBox: MastodonAuthenticationBox,
        composeContext: ComposeContext,
        destination: Destination,
        initialContent: String,
        requestConfirmToDismiss: Bool,
        completion: ((PublishCompletionStatus)->())?
    ) {
        self.authenticationBox = authenticationBox
        self.destination = destination
        self.composeContext = composeContext
        self.requestConfirmToDismiss = requestConfirmToDismiss
        self.completion = completion
        
        self.customEmojiViewModel = EmojiService.shared.dequeueCustomEmojiViewModel(
            for: authenticationBox.domain
        )
        
        self.recentLanguages = []
      
        defer {
            if !UserDefaults.standard.didMigratePushNotifications {
                let recentLanguages = SettingService.shared._currentSetting.value?.recentLanguages ?? []
                self.recentLanguages = recentLanguages
            } else {
                Task {
                    let recentLanguages = await BodegaPersistence.RecentLanguages.recentLanguages(for: authenticationBox)
                    self.recentLanguages = recentLanguages ?? []
                }
            }
        }
        self.language = UserDefaults.shared.defaultPostLanguage
        
        let _initialInteractionSettings: PostInteractionSettingsViewModel.InitialSettings
        let _contentIncludesQuote: Bool
        switch composeContext {
        case .composeStatus(let quoteInfo):
            _contentIncludesQuote = quoteInfo != nil
            switch destination {
            case .reply(let record):
                _initialInteractionSettings = .fresh(replyingToVisibility: record.entity.visibility)
            default:
                _initialInteractionSettings = .fresh(replyingToVisibility: nil)
            }
        case .editStatus(let status, _, _):
            let _quotability = status.specifiedQuotePolicyOrNobody
            _initialInteractionSettings = .editing(visibility: status.visibility ?? .public, quotability: _quotability)
            _contentIncludesQuote = status.quote != nil
        }
        self.interactionSettingsModel = PostInteractionSettingsViewModel(account: authenticationBox.cachedAccount, initialSettings: _initialInteractionSettings, contentIncludesQuote: _contentIncludesQuote)
        
        super.init()
        // end init
        
        // setup initial value
        let initialContentWithSpace = initialContent.isEmpty ? "" : initialContent + " "
        switch destination {
        case .reply(let record):
            let status = record.entity
            let author = authenticationBox.cachedAccount
            
            var mentionAccts: [String] = []
            if author?.id != status.account.id {
                mentionAccts.append("@" + status.account.acct)
            }
            let mentions = status.mentions.filter { author?.id != $0.id }
            for mention in mentions {
                let acct = "@" + mention.acct
                guard !mentionAccts.contains(acct) else { continue }
                mentionAccts.append(acct)
            }
            for acct in mentionAccts {
                UITextChecker.learnWord(acct)
            }
            if let spoilerText = status.spoilerText, !spoilerText.isEmpty {
                self.isContentWarningActive = true
                self.contentWarning = spoilerText
            }
            
            let initialComposeContent = mentionAccts.joined(separator: " ")
            let preInsertedContent = initialComposeContent.isEmpty ? "" : initialComposeContent + " "
            self.initialContent = preInsertedContent + initialContentWithSpace
            self.content = preInsertedContent + initialContentWithSpace
        case .topLevel:
            self.initialContent = initialContentWithSpace
            self.content = initialContentWithSpace
        }

        // set limit
        let authentication = authenticationBox.authentication
        let configuration = authentication.instanceConfiguration
        
        if let configuration {
            updateLimits(configuration: configuration)
        }
        
        switch composeContext {
        case .composeStatus:
            break
        case let .editStatus(status, _, _):
            self.attachmentViewModels = status.mastodonAttachments.compactMap {
                guard let assetURL = $0.assetURL, let url = URL(string: assetURL) else { return nil }

                let attachmentViewModel = AttachmentViewModel(
                    authenticationBox: authenticationBox,
                    input: .mastodonAssetUrl(url: url, attachmentId: $0.id),
                    sizeLimit: sizeLimit,
                    delegate: self,
                    caption: $0.altDescription,
                    focus: $0.focus.flatMap { mastodonFocusPoint in
                        mastodonFocusPoint == .zero ? nil : Mastodon.Entity.Attachment.Meta.Focus(x: mastodonFocusPoint.x, y: mastodonFocusPoint.y)
                    }
                ) // .zero means center
                return attachmentViewModel
            }
        }
        
        if case let ComposeContext.editStatus(status, _, _) = composeContext {
            if status.sensitive == true {
                isContentWarningActive = true
                contentWarning = status.spoilerText ?? ""
            }
            Task { @MainActor in
                if let poll = await getPoll(forStatus: status,
                    in: authenticationBox.domain,
                    authorization: authenticationBox.userAuthorization
                ) {
                    isPollActive = !poll.expired
                    pollMultipleConfigurationOption = poll.multiple
                    if let pollExpiresAt = poll.expiresAt {
                        pollExpireConfigurationOption = .init(closestDateToExpiry: pollExpiresAt)
                    }
                    pollOptions = poll.options.map {
                        let option = PollComposeItem.Option()
                        option.text = $0.title
                        return option
                    }
                }
            }
        }
        
        bind()
    }
    
    private func getPoll(forStatus status: Mastodon.Entity.Status, in domain: String, authorization: Mastodon.API.OAuth.Authorization) async -> Mastodon.Entity.Poll? {
        guard let pollId = status.poll?.id else { return nil }
        let poll = try? await Mastodon.API.Polls.poll(session: .shared, domain: domain, pollID: pollId, authorization: authorization).singleOutput().value
        return poll
    }
    
    func updateLimits(configuration: MastodonAuthentication.InstanceConfiguration) {
        guard let limits = configuration.instanceConfigLimitingProperties else { return }
        
        // set character limit
        if let maxCharacters = limits.statuses?.maxCharacters {
            maxTextInputLimit = maxCharacters
        }
        // set media limit
        if let maxMediaAttachments = limits.statuses?.maxMediaAttachments {
            maxMediaAttachmentLimit = maxMediaAttachments
        }
        // set poll option limit
        if let maxOptions = limits.polls?.maxOptions {
            maxPollOptionLimit = maxOptions
        }
        // set photo attachment limit
        if let imageSizeLimit = limits.mediaAttachments?.imageSizeLimit {
            maxImageMediaSizeLimitInByte = imageSizeLimit
        }
        // TODO: more limit
    }
    
    func interactionSettingsButtonText(_ interactionSettings: (visibility: Mastodon.Entity.Status.Visibility, quotability: Mastodon.Entity.Source.QuotePolicy)) -> String {
        switch interactionSettings {
        case (.public, .anyone):
            L10n.Scene.Compose.VisibilityAndQuotability.publicAnyone
        case (.public, .followers):
            L10n.Scene.Compose.VisibilityAndQuotability.publicFollowers
        case (.public, .nobody):
            L10n.Scene.Compose.VisibilityAndQuotability.publicOnlyMe
        case (.unlisted, .anyone):
            L10n.Scene.Compose.VisibilityAndQuotability.unlistedAnyone
        case (.unlisted, .followers):
            L10n.Scene.Compose.VisibilityAndQuotability.unlistedFollowers
        case (.unlisted, .nobody):
            L10n.Scene.Compose.VisibilityAndQuotability.unlistedOnlyMe
        case (.private, .nobody):
            L10n.Scene.Compose.VisibilityAndQuotability.privateOnlyMe
        case (.direct, .nobody):
            L10n.Scene.Compose.VisibilityAndQuotability.directOnlyMe
        default:
            ""
        }
    }
}


extension ComposeContentViewModel {
    public func beginPublish() {
        isPublishing = true
    }
    
    public func donePublishing(_ outcome: PublishCompletionStatus) {
        completion?(outcome)
        isPublishing = false
    }
    
    private func bind() {
        // bind instance configuration updates
        AuthenticationServiceProvider.shared.instanceConfigurationUpdates
            .receive(on: DispatchQueue.main)
            .sink { [weak self] updatedDomain in
                guard let self, let updatedAuthentication = AuthenticationServiceProvider.shared.currentActiveUser.value, updatedAuthentication.domain == updatedDomain else { return }
                authenticationBox = updatedAuthentication
            }
            .store(in: &disposeBag)
        
        // bind author
        $authenticationBox
            .receive(on: DispatchQueue.main)
            .sink { [weak self] authenticationBox in
                guard let self, let account = authenticationBox.cachedAccount else { return }

                if let config = authenticationBox.authentication.instanceConfiguration {
                    updateLimits(configuration: config)
                }
                
                self.avatarURL = account.avatarImageURL()

                do {
                    let content = MastodonContent(content: account.displayNameWithFallback, emojis: account.emojis.asDictionary)
                    let metaContent = try MastodonMetaContent.convert(document: content)
                    self.name = metaContent
                } catch {
                    self.name = PlaintextMetaContent(string: account.displayNameWithFallback)
                }

                self.username = account.acctWithDomain
            }
            .store(in: &disposeBag)
        
        // bind text
        $content
            .receive(on: DispatchQueue.main)
            .map { [weak self] input in
                guard let self, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
                    return input.count
                }
                let matches = detector.matches(in: input, options: [], range: NSRange(location: 0, length: input.count))
                let lengthWithoutLinks = input.count - matches.map({ match in
                    guard let range = Range(match.range, in: input) else {
                        return 0
                    }
                    let url = input[range]
                    return url.count
                }).reduce(0, +)
                let charactersReservedPerURL = authenticationBox
                    .authentication
                    .instanceConfiguration?
                    .charactersReservedPerURL ?? MastodonAuthentication.fallbackCharactersReservedPerURL
                return lengthWithoutLinks + (matches.count * charactersReservedPerURL)
            }
            .receive(on: DispatchQueue.main)
            .assign(to: &$contentWeightedLength)
        
        Publishers.CombineLatest(
            $contentWarning,
            $isContentWarningActive
        )
        .map { $1 ? $0.count : 0 }
        .assign(to: &$contentWarningWeightedLength)
        
        Publishers.CombineLatest3(
            $contentWeightedLength,
            $contentWarningWeightedLength,
            $maxTextInputLimit
        )
        .map { $0 + $1 <= $2 }
        .assign(to: &$isContentValid)
        
        // bind attachment
        $attachmentViewModels
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                Task {
                    try await self.uploadMediaInQueue()
                }
            }
            .store(in: &disposeBag)
        
        // bind emoji inputView
        $isEmojiActive.assign(to: &customEmojiPickerInputViewModel.$isCustomEmojiComposing)
        
        // bind toolbar
        Publishers.CombineLatest3(
            $isPollActive,
            $attachmentViewModels,
            $maxMediaAttachmentLimit
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] isPollActive, attachmentViewModels, maxMediaAttachmentLimit in
            guard let self = self else { return }
            let shouldMediaDisable = isPollActive || attachmentViewModels.count >= maxMediaAttachmentLimit
            let shouldPollDisable = attachmentViewModels.count > 0
            
            self.isAttachmentButtonEnabled = !shouldMediaDisable && self.composeContext.quotedID == nil
            self.isPollButtonEnabled = !shouldPollDisable && self.composeContext.quotedID == nil
        }
        .store(in: &disposeBag)
        
        // bind status content character count
        Publishers.CombineLatest3(
            $contentWeightedLength,
            $contentWarningWeightedLength,
            $isContentWarningActive
        )
        .map { contentWeightedLength, contentWarningWeightedLength, isContentWarningActive -> Int in
            var count = contentWeightedLength
            if isContentWarningActive {
                count += contentWarningWeightedLength
            }
            return count
        }
        .assign(to: &$characterCount)
        
        // bind compose bar button item UI state
        let isComposeContentEmpty = $content
            .map { $0.isEmpty }
        let isComposeContentValid = Publishers.CombineLatest(
            $characterCount,
            $maxTextInputLimit
        )
        .map { characterCount, maxTextInputLimit in
            characterCount <= maxTextInputLimit
        }

        let isMediaEmpty = $attachmentViewModels
            .map { $0.isEmpty }
        let isMediaUploadAllSuccess = $attachmentViewModels
            .map { attachmentViewModels in
                return Publishers.MergeMany(attachmentViewModels.map { $0.$uploadState })
                    .delay(for: 0.3, scheduler: DispatchQueue.main)     // convert to outputs with delay. Due to @Published emit before changes
                    .map { _ in attachmentViewModels.map { $0.uploadState } }
            }
            .switchToLatest()
            .map { outputs in
                guard outputs.allSatisfy({ $0 == .finish }) else { return false }
                return true
            }
            .prepend(true)
        
        let isPollOptionsAllValid = $pollOptions
            .map { options in
                return Publishers.MergeMany(options.map { $0.$text })
                    .delay(for: 0.3, scheduler: DispatchQueue.main)     // convert to outputs with delay. Due to @Published emit before changes
                    .map { _ in options.map { $0.text } }
            }
            .switchToLatest()
            .map { outputs in
                return outputs.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
            .prepend(true)
        
        let isPublishBarButtonItemEnabledPrecondition1 = Publishers.CombineLatest4(
            isComposeContentEmpty,
            isComposeContentValid,
            isMediaEmpty,
            isMediaUploadAllSuccess
        )
        .map { isComposeContentEmpty, isComposeContentValid, isMediaEmpty, isMediaUploadAllSuccess -> Bool in
            if isMediaEmpty {
                return isComposeContentValid && !isComposeContentEmpty
            } else {
                return isComposeContentValid && isMediaUploadAllSuccess
            }
        }
        .eraseToAnyPublisher()

        let isPublishBarButtonItemEnabledPrecondition2 = Publishers.CombineLatest(
            $isPollActive,
            isPollOptionsAllValid
        )
        .map { isPollActive, isPollOptionsAllValid -> Bool in
            if isPollActive {
                return isPollOptionsAllValid
            } else {
                return true
            }
        }
        .eraseToAnyPublisher()

        Publishers.CombineLatest(
            isPublishBarButtonItemEnabledPrecondition1,
            isPublishBarButtonItemEnabledPrecondition2
        )
        .map { $0 && $1 }
        .assign(to: &$isPublishBarButtonItemEnabled)
        
        // bind modal dismiss state
        Publishers.CombineLatest4(
            $contentWarning,
            $content,
            $isPollActive,
            $attachmentViewModels
        )
        .receive(on: DispatchQueue.main)
        .map { contentWarning, content, hasPoll, attachments in
            if !self.requestConfirmToDismiss { return true }
            
            let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
            let initialContent = self.initialContent.trimmingCharacters(in: .whitespacesAndNewlines)
            let canDiscardContent = trimmedContent.isEmpty || trimmedContent == initialContent

            let canDiscardPoll = !hasPoll

            let canDiscardAttachments = attachments.isEmpty

            return canDiscardContent && canDiscardPoll && canDiscardAttachments
        }
        .assign(to: &$dismissWithoutConfirmation)
    }
}

extension ComposeContentViewModel {
    public enum Destination {
        case topLevel
        case reply(parent: MastodonStatus)
    }
}

extension ComposeContentViewModel {
    public struct AutoCompleteInfo {
        // model
        let inputText: Substring
        // range
        let symbolRange: Range<String.Index>
        let symbolString: Substring
        let toCursorRange: Range<String.Index>
        let toCursorString: Substring
        let toHighlightEndRange: Range<String.Index>
        let toHighlightEndString: Substring
        // geometry
        var textBoundingRect: CGRect = .zero
        var symbolBoundingRect: CGRect = .zero
    }
}

extension ComposeContentViewModel {
    func createNewPollOptionIfCould() {
        guard pollOptions.count < maxPollOptionLimit else { return }
        let option = PollComposeItem.Option()
        option.shouldBecomeFirstResponder = true
        pollOptions.append(option)
    }
}

extension ComposeContentViewModel {
    public enum ComposeError: LocalizedError {
        case pollHasEmptyOption
        
        public var errorDescription: String? {
            switch self {
            case .pollHasEmptyOption:
                return L10n.Scene.Compose.Poll.thePollIsInvalid
            }
        }
        
        public var failureReason: String? {
            switch self {
            case .pollHasEmptyOption:
                return L10n.Scene.Compose.Poll.thePollHasEmptyOption
            }
        }
    }
    
    public func statusPublisher() throws -> StatusPublisher {
       
        guard authenticationBox.cachedAccount != nil else {
            throw AppError.badAuthentication
        }
        
        // poll
        _ = try {
            guard isPollActive else { return }
            let isAllNonEmpty = pollOptions
                .map { $0.text }
                .allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard isAllNonEmpty else {
                throw ComposeError.pollHasEmptyOption
            }
        }()
        
        // save language to recent languages
        updateRecentLanguages(adding: language)

        return MastodonStatusPublisher(
            replyTo: {
                if case .reply(let status) = destination {
                    return status
                }
                return nil
            }(),
            isContentWarningComposing: isContentWarningActive,
            contentWarning: contentWarning,
            content: content,
            quoting: composeContext.quotedID,
            isMediaSensitive: isContentWarningActive,
            attachmentViewModels: attachmentViewModels,
            isPollComposing: isPollActive,
            pollOptions: pollOptions,
            pollExpireConfigurationOption: pollExpireConfigurationOption,
            pollMultipleConfigurationOption: pollMultipleConfigurationOption,
            visibility: interactionSettingsModel.interactionSettings.visibility,
            quotePolicy: AuthenticationServiceProvider.shared.currentActiveUser.value?.authentication.instanceConfiguration?.isAvailable(.quotePosts) == true ? interactionSettingsModel.interactionSettings.quotability : nil,
            language: language,
            idempotency: publishIdempotency
        )
    }


    // MastodonEditStatusPublisher
    public func statusEditPublisher() throws -> StatusPublisher? {
        guard case let .editStatus(status, _, _) = composeContext else { return nil }

        // author
        guard let author = authenticationBox.cachedAccount else {
            throw AppError.badAuthentication
        }

        // poll
        _ = try {
            guard isPollActive else { return }
            let isAllNonEmpty = pollOptions
                .map { $0.text }
                .allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard isAllNonEmpty else {
                throw ComposeError.pollHasEmptyOption
            }
        }()

        // save language to recent languages
        updateRecentLanguages(adding: language)

        return MastodonEditStatusPublisher(statusID: status.id,
                                           author: author,
                                           isContentWarningComposing: isContentWarningActive,
                                           contentWarning: contentWarning,
                                           content: content,
                                           isMediaSensitive: isContentWarningActive,
                                           attachmentViewModels: attachmentViewModels,
                                           isPollComposing: isPollActive,
                                           pollOptions: pollOptions,
                                           pollExpireConfigurationOption: pollExpireConfigurationOption,
                                           pollMultipleConfigurationOption: pollMultipleConfigurationOption,
                                           visibility: interactionSettingsModel.interactionSettings.visibility,
                                           quotability: authenticationBox.authentication.instanceConfiguration?.isAvailable(.quotePosts) == true ? interactionSettingsModel.interactionSettings.quotability : nil,
                                           language: language)
    }
    
    private func updateRecentLanguages(adding mostRecentLanguage: String) {
        if !UserDefaults.standard.didMigratePushNotifications {
            if let settings = SettingService.shared._currentSetting.value {
                let language = language
                settings.managedObjectContext?.performAndWait {
                    settings.recentLanguages = [language] + settings.recentLanguages.filter { $0 != language }
                }
            }
        } else {
            Task {
                let languages = await BodegaPersistence.RecentLanguages.recentLanguages(for: authenticationBox)
                try await BodegaPersistence.RecentLanguages.updateRecentLanguages([language] + (languages ?? []).filter { $0 != language }, for: authenticationBox)
            }
        }
    }

}

extension ComposeContentViewModel {
    
    public enum AttachmentPrecondition: Error, LocalizedError {
        case videoAttachWithPhoto
        case moreThanOneVideo

        public var errorDescription: String? {
            return L10n.Common.Alerts.PublishPostFailure.title
        }

        public var failureReason: String? {
            switch self {
            case .videoAttachWithPhoto:
                return L10n.Common.Alerts.PublishPostFailure.AttachmentsMessage.videoAttachWithPhoto
            case .moreThanOneVideo:
                return L10n.Common.Alerts.PublishPostFailure.AttachmentsMessage.moreThanOneVideo
            }
        }
    }

    // check exclusive limit:
    // - up to 1 video
    // - up to N photos
    public func checkAttachmentPrecondition() throws {
        let attachmentViewModels = self.attachmentViewModels
        guard !attachmentViewModels.isEmpty else { return }
        
        var photoAttachmentViewModels: [AttachmentViewModel] = []
        var videoAttachmentViewModels: [AttachmentViewModel] = []
        attachmentViewModels.forEach { attachmentViewModel in
            guard let output = attachmentViewModel.output else {
                assertionFailure()
                return
            }
            switch output {
            case .image:
                photoAttachmentViewModels.append(attachmentViewModel)
            case .video:
                videoAttachmentViewModels.append(attachmentViewModel)
            }
        }

        if !videoAttachmentViewModels.isEmpty {
            guard videoAttachmentViewModels.count == 1 else {
                throw AttachmentPrecondition.moreThanOneVideo
            }
            guard photoAttachmentViewModels.isEmpty else {
                throw AttachmentPrecondition.videoAttachWithPhoto
            }
        }
    }
    
}

// MARK: - DeleteBackwardResponseTextFieldRelayDelegate
extension ComposeContentViewModel: DeleteBackwardResponseTextFieldRelayDelegate {

    func deleteBackwardResponseTextFieldDidReturn(_ textField: DeleteBackwardResponseTextField) {
        let index = textField.tag
        if index + 1 == pollOptions.count {
            createNewPollOptionIfCould()
        } else if index < pollOptions.count {
            pollOptions[index + 1].textField?.becomeFirstResponder()
        }
    }
    
    func deleteBackwardResponseTextField(_ textField: DeleteBackwardResponseTextField, textBeforeDelete: String?) {
        guard (textBeforeDelete ?? "").isEmpty else {
            // do nothing when not empty
            return
        }
        
        let index = textField.tag
        guard index > 0 else {
            // do nothing at first row
            return
        }
        
        func optionBeforeRemoved() -> PollComposeItem.Option? {
            guard index > 0 else { return nil }
            let indexBeforeRemoved = pollOptions.index(before: index)
            let itemBeforeRemoved = pollOptions[indexBeforeRemoved]
            return itemBeforeRemoved
            
        }
        
        func optionAfterRemoved() -> PollComposeItem.Option? {
            guard index < pollOptions.count - 1 else { return nil }
            let indexAfterRemoved = pollOptions.index(after: index)
            let itemAfterRemoved = pollOptions[indexAfterRemoved]
            return itemAfterRemoved
        }
        
        // move first responder
        let _option = optionBeforeRemoved() ?? optionAfterRemoved()
        _option?.textField?.becomeFirstResponder()
        
        guard pollOptions.count > 2 else {
            // remove item when more then 2 options
            return
        }
        pollOptions.remove(at: index)
    }
    
}

// MARK: - AttachmentViewModelDelegate
extension ComposeContentViewModel: AttachmentViewModelDelegate {
    
    public func attachmentViewModel(
        _ viewModel: AttachmentViewModel,
        uploadStateValueDidChange state: AttachmentViewModel.UploadState
    ) {
        Task {
            try await uploadMediaInQueue()
        }
    }
    
    @MainActor
    func uploadMediaInQueue() async throws {
        for (_, attachmentViewModel) in attachmentViewModels.enumerated() {
            switch attachmentViewModel.uploadState {
            case .none:
                return
            case .compressing:
                return
            case .ready:
                try await attachmentViewModel.upload()
                return
            case .uploading:
                return
            case .fail:
                return
            case .finish:
                continue
            }
        }
    }
    
    public func attachmentViewModel(
        _ viewModel: AttachmentViewModel,
        actionButtonDidPressed action: AttachmentViewModel.Action
    ) {
        switch action {
        case .retry:
            Task {
                try await viewModel.upload(isRetry: true)                
            }
        case .remove:
            attachmentViewModels.removeAll(where: { $0 === viewModel })
            Task {
                try await uploadMediaInQueue()
            }
        }
    }
}
