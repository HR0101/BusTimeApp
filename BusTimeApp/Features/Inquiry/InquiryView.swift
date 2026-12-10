import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
final class InquiryViewModel: ObservableObject {
  static let maxMessageLength = 2000

  let tripReport: TimetableTripReport?
  @Published var category: InquiryCategory
  @Published var message: String = ""
  @Published private(set) var isSubmitting = false
  @Published private(set) var receipt: InquiryReceipt?
  @Published private(set) var errorMessage: String?
  @Published private(set) var didCopy = false

  private let submitter: any InquirySubmitting
  private let appVersion: String?
  private let locale: String?
  private var lastSubmission: InquirySubmission?

  init(
    tripReport: TimetableTripReport?,
    submitter: any InquirySubmitting = InquiryServiceFactory.makeDefault(),
    appVersion: String? = InquiryServiceFactory.currentAppVersion(),
    locale: String? = InquiryServiceFactory.currentLocaleIdentifier()
  ) {
    self.tripReport = tripReport
    self.category = tripReport != nil ? .timetableError : .feedback
    self.submitter = submitter
    self.appVersion = appVersion
    self.locale = locale
  }

  var trimmedMessage: String {
    message.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var characterCount: Int {
    trimmedMessage.unicodeScalars.count
  }

  var isMessageEmpty: Bool {
    trimmedMessage.isEmpty
  }

  var isMessageTooLong: Bool {
    characterCount > Self.maxMessageLength
  }

  var canSubmit: Bool {
    !isSubmitting && receipt == nil && !isMessageEmpty && !isMessageTooLong
  }

  var canCopy: Bool {
    !isMessageEmpty || tripReport != nil
  }

  var copyableText: String {
    if let tripReport {
      var lines = tripReport.summaryLines
      if !trimmedMessage.isEmpty {
        lines += ["", L10n.Report.details, trimmedMessage]
      }
      return lines.joined(separator: "\n")
    }
    if trimmedMessage.isEmpty {
      return category.title
    }
    return "\(category.title)\n\n\(trimmedMessage)"
  }

  func handleDraftChanged() {
    didCopy = false
    if errorMessage != nil {
      errorMessage = nil
    }
  }

  func markCopied() {
    didCopy = true
  }

  func submit() async {
    guard canSubmit else { return }
    isSubmitting = true
    errorMessage = nil
    defer { isSubmitting = false }

    let submissionCategory = tripReport != nil ? .timetableError : category
    let submission: InquirySubmission
    if let lastSubmission,
       lastSubmission.category == submissionCategory, lastSubmission.message == trimmedMessage {
      submission = lastSubmission
    } else {
      submission = InquirySubmission(
        category: submissionCategory,
        message: trimmedMessage,
        trip: tripReport?.payload,
        appVersion: appVersion,
        locale: locale
      )
      lastSubmission = submission
    }

    do {
      let result = try await submitter.submit(submission)
      receipt = result
      SkyHaptics.success()
      AccessibilityNotification.Announcement(L10n.Inquiry.sentTitle).post()
    } catch let submissionError as InquirySubmissionError {
      let detail = submissionError.localizedDescription
      errorMessage = detail
      SkyHaptics.failure()
      AccessibilityNotification.Announcement(detail).post()
    } catch {
      let detail = InquirySubmissionError.networkError.localizedDescription
      errorMessage = detail
      SkyHaptics.failure()
      AccessibilityNotification.Announcement(detail).post()
    }
  }
}

struct InquiryView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.sky) private var sky
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
  @StateObject private var viewModel: InquiryViewModel
  @FocusState private var isEditorFocused: Bool

  init(
    tripReport: TimetableTripReport?,
    submitter: any InquirySubmitting = InquiryServiceFactory.makeDefault()
  ) {
    _viewModel = StateObject(
      wrappedValue: InquiryViewModel(tripReport: tripReport, submitter: submitter)
    )
  }

  private var navigationTitle: String {
    viewModel.tripReport != nil ? L10n.Report.title : L10n.Inquiry.title
  }

  var body: some View {
    NavigationStack {
      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
          if let receipt = viewModel.receipt {
            sentCard(receipt: receipt)
          } else {
            if let tripReport = viewModel.tripReport {
              tripCard(tripReport)
            } else {
              categoryCard
            }
            messageCard
            privacyCard
            if let errorMessage = viewModel.errorMessage {
              errorCard(errorMessage)
            }
            copyButton
          }
        }
        .frame(maxWidth: SkyMetrics.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SkyMetrics.screenPadding)
        .padding(.top, 16)
        .padding(.bottom, 32)
      }
      .id(viewModel.receipt?.id)
      .scrollDismissesKeyboard(.interactively)
      .background(SkyBackground())
      .navigationTitle(navigationTitle)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.Common.close) { dismiss() }
            .foregroundStyle(sky.accentReadable)
            .disabled(viewModel.isSubmitting)
        }
        ToolbarItemGroup(placement: .confirmationAction) {
          if viewModel.receipt == nil {
            if isEditorFocused {
              Button(action: dismissKeyboard) {
                Image(systemName: "keyboard.chevron.compact.down")
              }
              .accessibilityLabel(L10n.Inquiry.dismissKeyboard)
            }
            sendButton
          }
        }
      }
      .onChange(of: viewModel.message) {
        viewModel.handleDraftChanged()
      }
    }
    .interactiveDismissDisabled(viewModel.isSubmitting)
  }

  // MARK: - 対象の便

  private func tripCard(_ tripReport: TimetableTripReport) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      SkySectionLabel(text: L10n.Inquiry.targetTripSection)

      ForEach(tripReport.summary) { line in
        Text(line.text)
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("inquiry-trip-\(line.id)")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(isDense: true)
  }

  // MARK: - 種別

  private var categoryCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      SkySectionLabel(text: L10n.Inquiry.categorySection)

      Picker(L10n.Inquiry.categorySection, selection: $viewModel.category) {
        ForEach(InquiryCategory.allCases) { category in
          Text(category.title).tag(category)
        }
      }
      .pickerStyle(.menu)
      .tint(sky.accentReadable)
      .disabled(viewModel.isSubmitting)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(isDense: true)
  }

  // MARK: - 本文

  private var messageCard: some View {
    let editorShape = RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)

    return VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Inquiry.messageSection)

      Text(viewModel.tripReport != nil ? L10n.Report.editPrompt : L10n.Inquiry.generalPrompt)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      TextEditor(text: $viewModel.message)
        .font(.body)
        .foregroundStyle(sky.ink)
        .scrollContentBackground(.hidden)
        .focused($isEditorFocused)
        .frame(minHeight: 160)
        .padding(8)
        .skyCardFill(editorShape, isDense: true)
        .overlay(
          editorShape.stroke(
            viewModel.isMessageTooLong ? sky.warning : sky.surfaceBorder,
            lineWidth: SkyMetrics.borderWidth
          )
        )
        .disabled(viewModel.isSubmitting)
        .accessibilityLabel(L10n.Inquiry.messageLabel)
        .accessibilityIdentifier("inquiry-message-editor")

      Text(L10n.Inquiry.characterCount(viewModel.characterCount, InquiryViewModel.maxMessageLength))
        .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
        .monospacedDigit()
        .foregroundStyle(viewModel.isMessageTooLong ? sky.warning : sky.inkSecondary)
        .frame(maxWidth: .infinity, alignment: .trailing)

      if viewModel.isMessageTooLong {
        SkyNoticeRow(
          message: L10n.Inquiry.tooLong(InquiryViewModel.maxMessageLength),
          systemImage: "exclamationmark.circle.fill",
          isWarning: true
        )
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(isDense: true)
  }

  // MARK: - プライバシー・エラー・完了

  private var privacyCard: some View {
    SkyNoticeRow(message: L10n.Inquiry.privacyNotice)
      .frame(maxWidth: .infinity, alignment: .leading)
      .skyCard(isDense: true)
  }

  private func errorCard(_ message: String) -> some View {
    SkyNoticeRow(
      message: message,
      systemImage: "exclamationmark.circle.fill",
      isWarning: true
    )
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(isDense: true)
  }

  private func sentCard(receipt: InquiryReceipt) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Image(systemName: "checkmark.circle.fill")
          .font(.title2)
          .foregroundStyle(sky.positive)
        Text(L10n.Inquiry.sentTitle)
          .dynamicFont(size: 20, relativeTo: .title3, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
      }

      Text(L10n.Inquiry.sentMessage)
        .dynamicFont(size: 14, relativeTo: .subheadline, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      Text(L10n.Inquiry.receiptID(receipt.id))
        .font(.footnote.monospaced())
        .foregroundStyle(sky.ink)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("inquiry-receipt-id")

      Button {
        dismiss()
      } label: {
        Text(L10n.Common.close)
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.accentInk)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(
            RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
              .fill(sky.accent)
          )
      }
      .buttonStyle(SkyPressStyle())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  // MARK: - 操作ボタン

  private var sendButton: some View {
    Button {
      dismissKeyboard()
      Task { await viewModel.submit() }
    } label: {
      if viewModel.isSubmitting {
        ProgressView()
          .accessibilityLabel(L10n.Inquiry.sending)
      } else {
        Text(L10n.Inquiry.send)
      }
    }
    .tint(sky.accentReadable)
    .disabled(!viewModel.canSubmit)
  }

  private var copyButton: some View {
    Button(action: copyDraft) {
      Label(
        viewModel.didCopy ? L10n.Report.copied : L10n.Report.copy,
        systemImage: viewModel.didCopy ? "checkmark" : "doc.on.doc"
      )
      .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
      .foregroundStyle(sky.ink)
      .frame(maxWidth: .infinity, minHeight: SkyMetrics.minimumTapSize)
      .skyCardFill(RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous), isDense: true)
      .overlay(
        RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
          .stroke(
            sky.ink.opacity(SkyButtonOutline.opacity(showButtonShapes: showButtonShapes)),
            lineWidth: SkyMetrics.borderWidth
          )
      )
    }
    .buttonStyle(SkyPressStyle())
    .disabled(!viewModel.canCopy || viewModel.isSubmitting)
    .opacity(viewModel.canCopy && !viewModel.isSubmitting ? 1 : 0.48)
  }

  private func dismissKeyboard() {
    isEditorFocused = false
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }

  private func copyDraft() {
    UIPasteboard.general.setItems(
      [[UTType.utf8PlainText.identifier: viewModel.copyableText]],
      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(10 * 60)]
    )
    viewModel.markCopied()
    AccessibilityNotification.Announcement(L10n.Report.copied).post()
  }
}
