//
//  ParetlyUpdateController.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  Updates come from the public GitHub Releases API. The package is
//  unsigned. A verified download is revealed in Finder and opened in
//  Installer. Paretly does not install it.

import AppKit

struct ParetlyUpdatePreferences {
  static let automaticKey = "ParetlyAutomaticUpdateChecks"
  static let betaKey = "ParetlyIncludeBetaUpdates"
  static let lastCheckKey = "ParetlyLastUpdateCheck"
  static let skippedKey = "ParetlySkippedUpdateVersion"

  var defaults: UserDefaults

  static let shared = ParetlyUpdatePreferences(defaults: .standard)

  var automatic: Bool {
    get {
      if defaults.object(forKey: Self.automaticKey) == nil {
        return true
      }
      return defaults.bool(forKey: Self.automaticKey)
    }
    nonmutating set {
      defaults.set(newValue, forKey: Self.automaticKey)
    }
  }

  /// Off unless this copy was built as a beta, until the user chooses.
  var includeBetas: Bool {
    get {
      if defaults.object(forKey: Self.betaKey) == nil {
        let channel = Bundle.main.object(forInfoDictionaryKey: "ParetlyUpdateChannel") as? String
        return ParetlyRelease.includesBetasByDefault(channel: channel)
      }
      return defaults.bool(forKey: Self.betaKey)
    }
    nonmutating set {
      defaults.set(newValue, forKey: Self.betaKey)
    }
  }

  var lastCheck: Date? {
    get { defaults.object(forKey: Self.lastCheckKey) as? Date }
    nonmutating set { defaults.set(newValue, forKey: Self.lastCheckKey) }
  }

  var skippedVersion: String? {
    get { defaults.string(forKey: Self.skippedKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.skippedKey) }
  }
}

private final class ParetlyUpdateProgressPanel: NSPanel {
  var onCancel: (() -> Void)?
  weak var cancelButton: NSButton?

  @objc func handleCancelButton(_ sender: Any?) {
    onCancel?()
  }

  override func cancelOperation(_ sender: Any?) {
    onCancel?()
  }
}

final class ParetlyUpdatePresenter: NSObject, URLSessionDownloadDelegate {
  static let shared = ParetlyUpdatePresenter()

  var urlSessionConfigurationProvider: () -> URLSessionConfiguration = { .ephemeral }
  var downloadsDirectoryProvider: () throws -> URL = {
    try FileManager.default.url(
      for: .downloadsDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
  }
  var alertPresenter: ((NSAlert) -> NSApplication.ModalResponse)?
  var handoffExecutor: ((URL) -> Bool)?

  private let verificationQueue = DispatchQueue(
    label: "com.qiuzekun.inputmethod.Paretly.update-verify",
    qos: .userInitiated
  )
  private let stateLock = NSLock()
  private var activeDownloadID: UUID?
  private var activeCommitGuard: ParetlyDownloadCommitGuard?

  private var checkInFlight = false
  private var manualCheckRequested = false
  private var presentingAlert = false
  private var session: URLSession?
  private var downloadTask: URLSessionDownloadTask?
  private var checksumSession: URLSession?
  private var checksumTask: URLSessionDataTask?
  private var verifyingDownload = false
  private var expectedAsset: ParetlyReleaseAsset?
  private var checksumAsset: ParetlyReleaseAsset?
  private var expectedVersion: String?
  private var finishedDownload = false
  private var progressPanel: ParetlyUpdateProgressPanel?
  private var progressIndicator: NSProgressIndicator?
  private var progressLabel: NSTextField?

  /// True while the download panel or an update modal alert is on screen.
  var hasVisibleUI: Bool {
    progressPanel != nil || presentingAlert
  }

  var isVerifyingDownload: Bool {
    verifyingDownload
  }

  var activeProgressPanel: NSPanel? {
    progressPanel
  }

  var activeProgressCancelButton: NSButton? {
    progressPanel?.cancelButton
  }

  func startDownloadForTesting(_ release: ParetlyRelease) {
    download(release)
  }

  func checkAutomaticallyIfDue() {
    guard !checkInFlight, !presentingAlert, session == nil, !verifyingDownload else {
      return
    }
    let preferences = ParetlyUpdatePreferences.shared
    guard ParetlyReleaseCatalog.automaticCheckIsDue(
      automatic: preferences.automatic,
      lastCheck: preferences.lastCheck,
      now: Date()
    ) else {
      return
    }
    fetchReleases(manual: false)
  }

  func checkManually() {
    if session != nil || verifyingDownload {
      if let panel = progressPanel {
        ParetlyWindowActivation.show(panel)
      } else {
        activateForAlert()
      }
      return
    }
    if presentingAlert {
      activateForAlert()
      return
    }
    activateForAlert()
    if checkInFlight {
      manualCheckRequested = true
      return
    }
    fetchReleases(manual: true)
  }

  func cancelDownload() {
    clearDownloadToken()
    resetDownloadState()
    closeProgress()
    restoreIfIdle()
  }

  private func cancelDownload(matching token: UUID) {
    guard isCurrentDownload(token) else { return }
    cancelDownload()
  }

  private func beginDownloadToken() -> (id: UUID, commitGuard: ParetlyDownloadCommitGuard) {
    let id = UUID()
    let commitGuard = ParetlyDownloadCommitGuard()
    stateLock.lock()
    let previousGuard = activeCommitGuard
    activeDownloadID = id
    activeCommitGuard = commitGuard
    stateLock.unlock()
    previousGuard?.cancel()
    return (id, commitGuard)
  }

  private func clearDownloadToken() {
    stateLock.lock()
    activeDownloadID = nil
    let guardToCancel = activeCommitGuard
    activeCommitGuard = nil
    stateLock.unlock()
    guardToCancel?.cancel()
  }

  private func currentDownloadSession() -> (id: UUID, commitGuard: ParetlyDownloadCommitGuard)? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let id = activeDownloadID, let commitGuard = activeCommitGuard else {
      return nil
    }
    return (id, commitGuard)
  }

  private func currentDownloadToken() -> UUID? {
    currentDownloadSession()?.id
  }

  private func isCurrentDownload(_ id: UUID) -> Bool {
    currentDownloadToken() == id
  }

  private func resetDownloadState() {
    clearDownloadToken()
    finishedDownload = false
    verifyingDownload = false
    expectedAsset = nil
    checksumAsset = nil
    expectedVersion = nil
    downloadTask?.cancel()
    downloadTask = nil
    checksumTask?.cancel()
    checksumTask = nil
    checksumSession?.invalidateAndCancel()
    checksumSession = nil
    session?.invalidateAndCancel()
    session = nil
  }

  private func currentVersion() -> ParetlyVersion? {
    let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    let bundle = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    let channel = Bundle.main.object(forInfoDictionaryKey: "ParetlyUpdateChannel") as? String
    guard let short else {
      return nil
    }
    return ParetlyVersion.installed(shortVersion: short, bundleVersion: bundle ?? "", channel: channel)
  }

  private func fetchReleases(manual: Bool) {
    checkInFlight = true
    if manual {
      manualCheckRequested = true
    }
    var request = URLRequest(url: ParetlyRelease.releasesURL)
    request.setValue("Paretly", forHTTPHeaderField: "User-Agent")
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.timeoutInterval = 30
    let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
      let status = (response as? HTTPURLResponse)?.statusCode
      DispatchQueue.main.async {
        self?.handleList(data: data, status: status, error: error, manual: manual)
      }
    }
    task.resume()
  }

  private func handleList(data: Data?, status: Int?, error: Error?, manual: Bool) {
    let isManual = manual || manualCheckRequested
    checkInFlight = false
    manualCheckRequested = false
    if session != nil || verifyingDownload || presentingAlert {
      restoreIfIdle()
      return
    }
    let includeBetas = ParetlyUpdatePreferences.shared.includeBetas
    let fetch = ParetlyReleaseCatalog.interpret(
      statusCode: status,
      data: data,
      transportError: error?.localizedDescription,
      includeBetas: includeBetas
    )
    let outcome = ParetlyReleaseCatalog.outcome(
      fetch: fetch,
      current: currentVersion(),
      skipped: ParetlyUpdatePreferences.shared.skippedVersion.flatMap(ParetlyVersion.parse),
      manual: isManual,
      includeBetas: includeBetas
    )
    switch outcome {
    case .failed(let failure):
      if isManual {
        inform(
          title: NSLocalizedString("Could not check for updates.", comment: "Update"),
          detail: failureDetail(failure)
        )
      } else {
        restoreIfIdle()
      }
    case .missingVersion:
      if isManual {
        inform(
          title: NSLocalizedString("Could not check for updates.", comment: "Update"),
          detail: NSLocalizedString("This copy of Paretly has no version number.", comment: "Update")
        )
      } else {
        restoreIfIdle()
      }
    case .nothingPublished(let version):
      ParetlyUpdatePreferences.shared.lastCheck = Date()
      if isManual {
        inform(
          title: NSLocalizedString("You're up to date", comment: "Update"),
          detail: String(
            format: NSLocalizedString("No newer version has been published yet (current version %@).", comment: "Update"),
            version
          ),
          informational: true
        )
      } else {
        restoreIfIdle()
      }
    case .upToDate(let version):
      ParetlyUpdatePreferences.shared.lastCheck = Date()
      if isManual {
        inform(
          title: NSLocalizedString("Paretly is up to date.", comment: "Update"),
          detail: String(format: NSLocalizedString("You have version %@.", comment: "Update"), version),
          informational: true
        )
      } else {
        restoreIfIdle()
      }
    case .offer(let release):
      ParetlyUpdatePreferences.shared.lastCheck = Date()
      guard let current = currentVersion() else {
        restoreIfIdle()
        return
      }
      offer(release, current: current)
    }
  }

  private func failureDetail(_ failure: ParetlyReleaseFailure) -> String {
    switch failure {
    case .transport(let reason):
      if reason.isEmpty {
        return NSLocalizedString("Paretly could not reach GitHub. Check the network and try again.", comment: "Update")
      }
      return reason
    case .http(let status, let message):
      if message.isEmpty {
        return String(format: NSLocalizedString("GitHub returned HTTP %d.", comment: "Update"), status)
      }
      return String(format: NSLocalizedString("GitHub returned HTTP %d. %@", comment: "Update"), status, message)
    case .unreadable:
      return NSLocalizedString("GitHub returned a response Paretly could not read.", comment: "Update")
    }
  }

  private func verificationFailure(for error: ParetlyDownloadVerificationError) -> UpdateFailure {
    let title = NSLocalizedString("The download could not be verified.", comment: "Update")
    switch error {
    case .invalidExpectedSize, .sizeMismatch:
      return UpdateFailure(
        title: title,
        detail: NSLocalizedString("The package size does not match the GitHub release.", comment: "Update")
      )
    case .missingChecksumAsset:
      return UpdateFailure(
        title: title,
        detail: NSLocalizedString("This release has no SHA-256 checksum file.", comment: "Update")
      )
    case .checksumDownloadFailed:
      return UpdateFailure(
        title: title,
        detail: NSLocalizedString("Paretly could not download the release checksum.", comment: "Update")
      )
    case .checksumMismatch:
      return UpdateFailure(
        title: title,
        detail: NSLocalizedString("The package does not match the published SHA-256 checksum.", comment: "Update")
      )
    }
  }

  private func offer(_ release: ParetlyRelease, current: ParetlyVersion) {
    let alert = NSAlert()
    alert.messageText = String(
      format: NSLocalizedString("Paretly %@ is available", comment: "Update"),
      release.version.display
    )
    let gatekeeper = NSLocalizedString(
      "Update Now downloads Paretly-unsigned.pkg into Downloads, shows it in Finder, and opens it in Installer. You install it yourself. If macOS blocks it, right-click the package and choose Open, or open System Settings > Privacy & Security and choose Open Anyway.",
      comment: "Update"
    )
    let youHave = String(format: NSLocalizedString("You have version %@.", comment: "Update"), current.display)
    alert.informativeText = youHave + "\n\n" + gatekeeper
    if !release.notes.isEmpty {
      alert.accessoryView = notesView(release.notes)
    }
    for title in ParetlyAlertCopy.offerButtonTitleKeys() {
      alert.addButton(withTitle: NSLocalizedString(title, comment: "Update"))
    }
    switch present(alert) {
    case .alertFirstButtonReturn:
      download(release)
    case .alertThirdButtonReturn:
      ParetlyUpdatePreferences.shared.skippedVersion = release.version.display
    default:
      break
    }
    restoreIfIdle()
  }

  private func notesView(_ notes: String) -> NSView {
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
    let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
    text.string = notes
    text.isEditable = false
    text.isSelectable = true
    text.drawsBackground = false
    text.font = NSFont.systemFont(ofSize: 12)
    text.textContainerInset = NSSize(width: 0, height: 4)
    scroll.documentView = text
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    return scroll
  }

  private func download(_ release: ParetlyRelease) {
    if session != nil || verifyingDownload {
      if let panel = progressPanel {
        ParetlyWindowActivation.show(panel)
      }
      restoreIfIdle()
      return
    }
    if let metadataError = ParetlyDownloadVerification.validateMetadata(
      installer: release.installer,
      checksum: release.checksum
    ) {
      let failure = verificationFailure(for: metadataError)
      inform(title: failure.title, detail: failure.detail)
      return
    }
    let downloadSession = beginDownloadToken()
    expectedAsset = release.installer
    checksumAsset = release.checksum
    expectedVersion = release.version.display
    finishedDownload = false
    verifyingDownload = false
    showProgress(
      title: String(
        format: NSLocalizedString("Downloading Paretly %@…", comment: "Update"),
        release.version.display
      ),
      token: downloadSession.id
    )
    let configuration = urlSessionConfigurationProvider()
    configuration.timeoutIntervalForRequest = 60
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    self.session = session
    var request = URLRequest(url: release.installer.downloadURL)
    request.setValue("Paretly", forHTTPHeaderField: "User-Agent")
    let task = session.downloadTask(with: request)
    self.downloadTask = task
    task.resume()
  }

  private func showProgress(title: String, token: UUID) {
    closeProgress()
    ParetlyWindowActivation.promote()
    let panel = ParetlyUpdateProgressPanel(
      contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    panel.title = NSLocalizedString("Paretly", comment: "Menu title")
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.onCancel = { [weak self] in
      self?.cancelDownload(matching: token)
    }
    let label = NSTextField(labelWithString: title)
    label.frame = NSRect(x: 20, y: 82, width: 340, height: 20)
    label.lineBreakMode = .byTruncatingTail
    let indicator = NSProgressIndicator(frame: NSRect(x: 20, y: 56, width: 340, height: 16))
    indicator.isIndeterminate = true
    indicator.startAnimation(nil)
    let cancelButton = NSButton(
      title: NSLocalizedString("Cancel", comment: "Update"),
      target: panel,
      action: #selector(ParetlyUpdateProgressPanel.handleCancelButton(_:))
    )
    cancelButton.bezelStyle = .rounded
    cancelButton.keyEquivalent = "\u{1b}"
    cancelButton.sizeToFit()
    let buttonWidth = max(84, cancelButton.frame.width + 12)
    let buttonHeight = max(28, cancelButton.frame.height)
    cancelButton.frame = NSRect(x: 360 - buttonWidth, y: 14, width: buttonWidth, height: buttonHeight)
    panel.cancelButton = cancelButton
    panel.contentView?.addSubview(label)
    panel.contentView?.addSubview(indicator)
    panel.contentView?.addSubview(cancelButton)
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    ParetlyWindowActivation.activateIgnoringOtherApps()
    progressPanel = panel
    progressIndicator = indicator
    progressLabel = label
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
    guard session === self.session else {
      return
    }
    let expected = expectedAsset?.byteCount ?? 0
    let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : Int64(expected)
    guard total > 0, let indicator = progressIndicator else {
      return
    }
    indicator.isIndeterminate = false
    indicator.doubleValue = Double(totalBytesWritten) / Double(total) * 100
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
    guard session === self.session else {
      return
    }
    guard let downloadSession = currentDownloadSession() else {
      resetDownloadState()
      closeProgress()
      restoreIfIdle()
      return
    }
    let token = downloadSession.id
    let commitGuard = downloadSession.commitGuard

    finishedDownload = true
    let asset = expectedAsset
    let checksum = checksumAsset
    let version = expectedVersion

    self.downloadTask = nil
    session.finishTasksAndInvalidate()
    self.session = nil

    guard ParetlyDownloadVerification.isHTTP2xx(downloadTask.response) else {
      let status = (downloadTask.response as? HTTPURLResponse)?.statusCode
      resetDownloadState()
      closeProgress()
      let detail: String
      if let status {
        detail = String(format: NSLocalizedString("GitHub returned HTTP %d.", comment: "Update"), status)
      } else {
        detail = NSLocalizedString("Paretly could not reach GitHub. Check the network and try again.", comment: "Update")
      }
      inform(
        title: NSLocalizedString("Could not check for updates.", comment: "Update"),
        detail: detail
      )
      return
    }

    guard let asset else {
      resetDownloadState()
      closeProgress()
      let failure = verificationFailure(for: .invalidExpectedSize)
      inform(title: failure.title, detail: failure.detail)
      return
    }

    let stagedURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("paretly-staged-\(UUID().uuidString).pkg")
    do {
      try FileManager.default.copyItem(at: location, to: stagedURL)
    } catch {
      try? FileManager.default.removeItem(at: stagedURL)
      resetDownloadState()
      closeProgress()
      inform(
        title: NSLocalizedString("The download could not be verified.", comment: "Update"),
        detail: error.localizedDescription
      )
      return
    }

    verifyingDownload = true
    progressIndicator?.isIndeterminate = true
    progressIndicator?.startAnimation(nil)

    beginBackgroundVerification(
      token: token,
      commitGuard: commitGuard,
      stagedURL: stagedURL,
      asset: asset,
      checksum: checksum,
      version: version
    )
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard session === self.session else {
      return
    }
    if finishedDownload {
      return
    }
    resetDownloadState()
    closeProgress()
    if let urlError = error as? URLError, urlError.code == .cancelled {
      restoreIfIdle()
      return
    }
    let nsError = error as NSError?
    if nsError?.domain == NSURLErrorDomain && nsError?.code == NSURLErrorCancelled {
      restoreIfIdle()
      return
    }
    guard let error else {
      restoreIfIdle()
      return
    }
    inform(
      title: NSLocalizedString("Could not check for updates.", comment: "Update"),
      detail: error.localizedDescription
    )
  }

  private static func isCancelledError(_ error: Error?) -> Bool {
    if (error as? URLError)?.code == .cancelled {
      return true
    }
    let nsError = error as NSError?
    return nsError?.domain == NSURLErrorDomain && nsError?.code == NSURLErrorCancelled
  }

  private func beginBackgroundVerification(
    token: UUID,
    commitGuard: ParetlyDownloadCommitGuard,
    stagedURL: URL,
    asset: ParetlyReleaseAsset,
    checksum: ParetlyReleaseAsset?,
    version: String?
  ) {
    verificationQueue.async { [weak self] in
      defer {
        try? FileManager.default.removeItem(at: stagedURL)
      }
      guard let self, self.isCurrentDownload(token), !commitGuard.isCancelled else {
        return
      }
      do {
        if let metadataError = ParetlyDownloadVerification.validateMetadata(installer: asset, checksum: checksum) {
          throw metadataError
        }
        let data = try Data(contentsOf: stagedURL)
        guard self.isCurrentDownload(token), !commitGuard.isCancelled else {
          return
        }
        guard data.count == asset.byteCount else {
          throw ParetlyDownloadVerificationError.sizeMismatch(expected: asset.byteCount, actual: data.count)
        }
        guard let checksum else {
          throw ParetlyDownloadVerificationError.missingChecksumAsset
        }
        self.fetchAndVerifyChecksum(
          token: token,
          commitGuard: commitGuard,
          packageData: data,
          installer: asset,
          checksum: checksum,
          version: version
        )
      } catch {
        self.finishVerificationWithError(error, token: token)
      }
    }
  }

  private func fetchAndVerifyChecksum(
    token: UUID,
    commitGuard: ParetlyDownloadCommitGuard,
    packageData: Data,
    installer: ParetlyReleaseAsset,
    checksum: ParetlyReleaseAsset,
    version: String?
  ) {
    var request = URLRequest(url: checksum.downloadURL)
    request.setValue("Paretly", forHTTPHeaderField: "User-Agent")
    request.timeoutInterval = 30

    let configuration = urlSessionConfigurationProvider()
    configuration.timeoutIntervalForRequest = 30
    configuration.timeoutIntervalForResource = 30
    let checksumSession = URLSession(configuration: configuration)

    let task = checksumSession.dataTask(with: request) { [weak self] downloaded, response, error in
      checksumSession.finishTasksAndInvalidate()
      guard let self else { return }
      guard self.isCurrentDownload(token), !commitGuard.isCancelled else {
        return
      }
      if Self.isCancelledError(error) {
        // The .sha256 request was cancelled without `cancelDownload()` having
        // cleared `token`: exit verifyingDownload, close progress, alert, and sync.
        self.finishVerificationWithError(
          ParetlyDownloadVerificationError.checksumDownloadFailed,
          token: token
        )
        return
      }
      let statusCode = (response as? HTTPURLResponse)?.statusCode
      self.verificationQueue.async { [weak self] in
        guard let self, self.isCurrentDownload(token), !commitGuard.isCancelled else {
          return
        }
        do {
          try ParetlyDownloadVerification.verify(
            packageData: packageData,
            installer: installer,
            checksum: checksum,
            checksumStatusCode: statusCode,
            checksumData: downloaded,
            checksumFailed: error != nil
          )
          guard self.isCurrentDownload(token), !commitGuard.isCancelled else {
            return
          }
          let destination = try self.installDownload(
            packageData,
            version: version,
            commitGuard: commitGuard
          )
          self.clearQuarantine(destination)
          DispatchQueue.main.async { [weak self] in
            self?.completeVerifiedDownload(destination: destination, token: token)
          }
        } catch {
          self.finishVerificationWithError(error, token: token)
        }
      }
    }

    DispatchQueue.main.async { [weak self] in
      guard let self else {
        checksumSession.invalidateAndCancel()
        return
      }
      guard self.isCurrentDownload(token), !commitGuard.isCancelled else {
        checksumSession.invalidateAndCancel()
        self.restoreIfIdle()
        return
      }
      self.checksumSession = checksumSession
      self.checksumTask = task
      task.resume()
    }
  }

  private func completeVerifiedDownload(destination: URL, token: UUID) {
    guard isCurrentDownload(token) else {
      restoreIfIdle()
      return
    }
    resetDownloadState()
    closeProgress()
    let opened: Bool
    switch ParetlyManualUpdate.handoff() {
    case .revealAndOpen:
      if let handoffExecutor {
        opened = handoffExecutor(destination)
      } else {
        NSWorkspace.shared.activateFileViewerSelecting([destination])
        opened = NSWorkspace.shared.open(destination)
      }
    }
    let copy = ParetlyManualUpdate.completionCopy(openedInstaller: opened)
    inform(
      title: NSLocalizedString(copy.titleKey, comment: "Update"),
      detail: NSLocalizedString(copy.detailKey, comment: "Update"),
      informational: copy.informational
    )
  }

  private func finishVerificationWithError(_ error: Error, token: UUID) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      guard self.isCurrentDownload(token) else {
        self.restoreIfIdle()
        return
      }
      if (error as? ParetlyManualUpdateError) == .cancelled {
        self.resetDownloadState()
        self.closeProgress()
        self.restoreIfIdle()
        return
      }
      self.resetDownloadState()
      self.closeProgress()
      if let verificationError = error as? ParetlyDownloadVerificationError {
        let failure = self.verificationFailure(for: verificationError)
        self.inform(title: failure.title, detail: failure.detail)
      } else if let failure = error as? UpdateFailure {
        self.inform(title: failure.title, detail: failure.detail)
      } else {
        self.inform(
          title: NSLocalizedString("The download could not be verified.", comment: "Update"),
          detail: error.localizedDescription
        )
      }
    }
  }

  private func installDownload(
    _ data: Data,
    version: String?,
    commitGuard: ParetlyDownloadCommitGuard
  ) throws -> URL {
    let downloads = try downloadsDirectoryProvider()
    return try ParetlyManualUpdate.writePackage(
      data: data,
      in: downloads,
      version: version,
      commitGuard: commitGuard
    )
  }

  /// The file is one this process just wrote into the user's Downloads
  /// folder, so clearing the quarantine flag does not need an administrator.
  private func clearQuarantine(_ package: URL) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
    task.arguments = ["-d", "com.apple.quarantine", package.path]
    try? task.run()
    task.waitUntilExit()
  }

  private func closeProgress() {
    if let panel = progressPanel {
      ParetlyWindowActivation.noteClosed(panel)
      panel.onCancel = nil
      panel.cancelButton?.target = nil
      panel.cancelButton?.action = nil
      panel.orderOut(nil)
      panel.close()
    }
    progressPanel = nil
    progressIndicator = nil
    progressLabel = nil
  }

  private func inform(title: String, detail: String, informational: Bool = false) {
    let alert = NSAlert()
    alert.alertStyle = informational ? .informational : .warning
    alert.messageText = title
    alert.informativeText = detail
    alert.addButton(withTitle: NSLocalizedString(ParetlyAlertCopy.okButton, comment: "Update"))
    _ = present(alert)
    restoreIfIdle()
  }

  @discardableResult
  private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
    presentingAlert = true
    defer { presentingAlert = false }
    alert.messageText = ParetlyAlertCopy.displayTitle(alert.messageText)
    if let icon = ParetlyAppIcon.image {
      alert.icon = icon
    }
    if alert.buttons.count >= 2 {
      alert.buttons[1].keyEquivalent = "\u{1b}"
    }
    if let alertPresenter {
      return alertPresenter(alert)
    }
    activateForAlert()
    alert.window.level = .floating
    alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    return alert.runModal()
  }

  private func activateForAlert() {
    ParetlyWindowActivation.promote()
    ParetlyWindowActivation.activateIgnoringOtherApps()
  }

  private func restoreIfIdle() {
    ParetlyWindowActivation.sync()
  }
}

private struct UpdateFailure: Error {
  var title: String
  var detail: String
}
