//
//  ParetlySettingsWindow.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.

import AppKit
import SwiftUI

enum ThemeSlot: Hashable {
  case light
  case dark
}

enum ThemeStatusKind: Equatable {
  case neutral
  case ok
  case warn
  case err
}

final class ParetlySettingsModel: ObservableObject {
  @Published var schemes: [ThemeScheme] = []
  @Published var colorScheme = ThemeSettings.fallback.colorScheme {
    didSet { recordExplicitEdit(.colorScheme) }
  }
  @Published var colorSchemeDark = ThemeSettings.fallback.colorSchemeDark {
    didSet { recordExplicitEdit(.colorSchemeDark) }
  }
  @Published var candidateListLayout = ThemeSettings.fallback.candidateListLayout {
    didSet { recordExplicitEdit(.candidateListLayout) }
  }
  @Published var fontPoint = ThemeSettings.fallback.fontPoint {
    didSet { recordExplicitEdit(.fontPoint) }
  }
  @Published var labelFontPoint = ThemeSettings.fallback.labelFontPoint {
    didSet { recordExplicitEdit(.labelFontPoint) }
  }
  @Published var cornerRadius = ThemeSettings.fallback.cornerRadius {
    didSet { recordExplicitEdit(.cornerRadius) }
  }
  @Published var activeSlot: ThemeSlot = .light
  @Published var previewDark = false
  @Published var statusText = ""
  @Published var statusKind: ThemeStatusKind = .neutral
  @Published var banner: String?
  @Published var applying = false
  @Published var automaticUpdateChecks = ParetlyUpdatePreferences.shared.automatic {
    didSet {
      ParetlyUpdatePreferences.shared.automatic = automaticUpdateChecks
    }
  }
  @Published var includeBetaUpdates = ParetlyUpdatePreferences.shared.includeBetas {
    didSet {
      ParetlyUpdatePreferences.shared.includeBetas = includeBetaUpdates
    }
  }

  var userDirectoryProvider: () -> URL = { ParetlyRimePaths.defaultUserDirectory }
  var bundledConfigURLProvider: () -> URL? = {
    guard let support = Bundle.main.sharedSupportPath else { return nil }
    return URL(fileURLWithPath: support, isDirectory: true)
      .appendingPathComponent(ParetlyThemeDocument.configFileName)
  }
  var deployHandler: () -> Bool = { ParetlySettingsBridge.deploy() }

  private var baseline = ThemeSettings.fallback
  private var loaded = ThemeSettings.fallback
  private var explicitStyleKeys: Set<ThemeSettingKey> = []
  private var suppressExplicitTracking = false
  private var applyInFlight = false

  init(
    userDirectoryProvider: (() -> URL)? = nil,
    bundledConfigURLProvider: (() -> URL?)? = nil,
    deployHandler: (() -> Bool)? = nil
  ) {
    if let userDirectoryProvider {
      self.userDirectoryProvider = userDirectoryProvider
    }
    if let bundledConfigURLProvider {
      self.bundledConfigURLProvider = bundledConfigURLProvider
    }
    if let deployHandler {
      self.deployHandler = deployHandler
    }
  }

  private func recordExplicitEdit(_ key: ThemeSettingKey) {
    guard !suppressExplicitTracking else { return }
    explicitStyleKeys.insert(key)
  }

  func reload() {
    guard let bundledURL = bundledConfigURLProvider(),
          let bundled = try? String(contentsOf: bundledURL, encoding: .utf8) else {
      showReadFailure()
      return
    }
    let userDir = userDirectoryProvider()
    let userURL = userDir.appendingPathComponent(ParetlyThemeDocument.configFileName)
    let userText = readIfPresent(userURL)
    if FileManager.default.fileExists(atPath: userURL.path), userText == nil {
      banner = NSLocalizedString("Could not read the user theme file.", comment: "Settings")
    }
    let customURL = userDir.appendingPathComponent(ParetlyThemeDocument.customFileName)
    let result = ParetlyThemeDocument.load(
      bundledYAML: bundled,
      userYAML: userText,
      customYAML: readIfPresent(customURL)
    )
    schemes = result.schemes
    baseline = clamped(result.baseline)
    loaded = clamped(result.effective)
    suppressExplicitTracking = true
    colorScheme = loaded.colorScheme
    colorSchemeDark = loaded.colorSchemeDark
    candidateListLayout = loaded.candidateListLayout
    fontPoint = loaded.fontPoint
    labelFontPoint = loaded.labelFontPoint
    cornerRadius = loaded.cornerRadius
    suppressExplicitTracking = false
    explicitStyleKeys.removeAll()
    if result.schemes.isEmpty {
      banner = NSLocalizedString("No color schemes found in paretly.yaml.", comment: "Settings")
    } else if banner == nil || userText != nil || !FileManager.default.fileExists(atPath: userURL.path) {
      banner = nil
    }
    statusText = ""
    statusKind = .neutral
  }

  func scheme(id schemeID: String) -> ThemeScheme? {
    schemes.first { $0.id == schemeID }
  }

  func schemeTitle(_ schemeID: String) -> String {
    if let scheme = scheme(id: schemeID) {
      return scheme.name.isEmpty ? scheme.id : scheme.name
    }
    if schemeID.isEmpty {
      return "—"
    }
    let missing = NSLocalizedString("Not in the theme file", comment: "Settings")
    return "\(schemeID) \(missing)"
  }

  func paletteForPreview() -> ThemePalette {
    palette(for: previewDark ? .dark : .light)
  }

  /// Swatch for the scheme stored in one appearance slot.
  func palette(for slot: ThemeSlot) -> ThemePalette {
    let dark = slot == .dark
    let schemeID = dark ? colorSchemeDark : colorScheme
    if let scheme = scheme(id: schemeID) {
      return scheme.palette(previewDark: dark)
    }
    return dark ? .nativeDark : .nativeLight
  }

  func activate(_ slot: ThemeSlot) {
    activeSlot = slot
    previewDark = slot == .dark
  }

  func setPreview(dark: Bool) {
    activate(dark ? .dark : .light)
  }

  /// Stores the scheme used when the system appearance is light.
  /// The Appearance control is what changes the preview and the card target.
  func chooseLight(_ schemeID: String) {
    colorScheme = schemeID
  }

  /// Stores the scheme used when the system appearance is dark.
  func chooseDark(_ schemeID: String) {
    colorSchemeDark = schemeID
  }

  func assign(_ schemeID: String) {
    if activeSlot == .dark {
      colorSchemeDark = schemeID
    } else {
      colorScheme = schemeID
    }
  }

  /// Writes paretly.custom.yaml when this window has changes, then deploys.
  /// With no changes, only deploys, so hand-edited Rime files are picked up.
  /// A validation error blocks the write and does not deploy.
  func applyAndDeploy() {
    if applyInFlight { return }
    let edited = editedSettings()
    let activeSchemes = [scheme(id: edited.colorScheme), scheme(id: edited.colorSchemeDark)].compactMap { $0 }
    let edits = ParetlyThemeDocument.changedPatchEdits(
      baseline: baseline,
      loaded: loaded,
      edited: edited,
      activeSchemes: activeSchemes,
      explicitKeys: explicitStyleKeys
    )
    var known = Set(schemes.map(\.id))
    known.insert(loaded.colorScheme)
    known.insert(loaded.colorSchemeDark)
    let problem = edits.isEmpty ? nil : ParetlyThemeDocument.validate(edited, knownSchemeIDs: known)
    switch ParetlyApplyDeploy.plan(validationProblem: problem, hasEdits: !edits.isEmpty) {
    case .rejected(let key):
      statusText = NSLocalizedString(key, comment: "Settings")
      statusKind = .err
    case .deployOnly:
      beginApply()
      defer { endApply() }
      if deployHandler() {
        statusText = NSLocalizedString("Redeployed.", comment: "Settings")
        statusKind = .ok
      } else {
        statusText = NSLocalizedString("deploy_failure", comment: "")
        statusKind = .err
      }
    case .saveThenDeploy:
      beginApply()
      defer { endApply() }
      statusText = NSLocalizedString("Writing…", comment: "Settings")
      statusKind = .neutral
      do {
        let wrote = try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: userDirectoryProvider())
        if wrote {
          loaded = edited
          explicitStyleKeys.removeAll()
          if deployHandler() {
            statusText = NSLocalizedString("Saved and redeployed.", comment: "Settings")
            statusKind = .ok
          } else {
            statusText = NSLocalizedString("deploy_failure", comment: "")
            statusKind = .err
          }
        } else {
          if deployHandler() {
            explicitStyleKeys.removeAll()
            statusText = NSLocalizedString("Redeployed.", comment: "Settings")
            statusKind = .ok
          } else {
            statusText = NSLocalizedString("deploy_failure", comment: "")
            statusKind = .err
          }
        }
      } catch {
        statusText = NSLocalizedString("Could not write paretly.custom.yaml.", comment: "Settings")
        statusKind = .err
      }
    }
  }

  func noteDeployFailure() {
    if statusKind == .ok || applying {
      statusText = NSLocalizedString("deploy_failure", comment: "")
      statusKind = .err
    }
  }

  private func beginApply() {
    applyInFlight = true
    applying = true
  }

  private func endApply() {
    applying = false
    applyInFlight = false
  }

  private func editedSettings() -> ThemeSettings {
    ThemeSettings(
      colorScheme: colorScheme,
      colorSchemeDark: colorSchemeDark,
      candidateListLayout: candidateListLayout,
      fontPoint: fontPoint,
      labelFontPoint: labelFontPoint,
      cornerRadius: cornerRadius
    )
  }

  private func clamped(_ settings: ThemeSettings) -> ThemeSettings {
    var copy = settings
    copy.fontPoint = min(28, max(12, copy.fontPoint))
    copy.labelFontPoint = min(24, max(10, copy.labelFontPoint))
    copy.cornerRadius = min(20, max(0, copy.cornerRadius))
    if copy.candidateListLayout != "linear" && copy.candidateListLayout != "stacked" {
      copy.candidateListLayout = "stacked"
    }
    return copy
  }

  private func readIfPresent(_ url: URL) -> String? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try? String(contentsOf: url, encoding: .utf8)
  }

  private func showReadFailure() {
    schemes = []
    banner = NSLocalizedString("Could not read the bundled theme file.", comment: "Settings")
  }
}

final class ParetlyAuxiliaryWindow: NSWindow {
  override func addChildWindow(_ childWin: NSWindow, ordered place: NSWindow.OrderingMode) {
    // Parenting the candidate panel to this titled window otherwise gives
    // the child a rectangular frame and an opaque backing.
    childWin.isOpaque = false
    childWin.backgroundColor = .clear
    super.addChildWindow(childWin, ordered: place)
    childWin.isOpaque = false
    childWin.backgroundColor = .clear
  }

  override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
    // The try field is the NSTextView itself (ParetlyTryField.identifier), not
    // a field editor attached to an NSTextField. Returning that view keeps
    // AppKit from inserting a second editor that would commit raw letters.
    if let view = object as? NSView, view.identifier == ParetlyTryField.identifier {
      return nil
    }
    return super.fieldEditor(createFlag, for: object)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.shift, .control, .option, .command])
    if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
      performClose(nil)
      return true
    }
    // Escape while trying a phrase stays in the field (cancel composition or
    // end editing). The settings shortcuts must not close the window first.
    if flags.isEmpty, event.keyCode == 53, paretlyTryFieldIsEditing,
       let view = firstResponder as? NSTextView {
      view.keyDown(with: event)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func cancelOperation(_ sender: Any?) {
    if paretlyTryFieldIsEditing {
      makeFirstResponder(nil)
      return
    }
    performClose(nil)
  }
}

final class ParetlySettingsController: NSWindowController, NSWindowDelegate {
  static let shared = ParetlySettingsController()
  private let model = ParetlySettingsModel()

  func present() {
    // Foreground before the window exists, so AppKit does not also register
    // an agent tile for a window created while this process is still an agent.
    ParetlyWindowActivation.promote()
    if window == nil {
      installWindow()
    }
    if window?.isVisible != true {
      model.reload()
      let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      model.setPreview(dark: dark)
    }
    ParetlyWindowActivation.show(window)
  }

  func noteDeployFailure() {
    model.noteDeployFailure()
  }

  func windowWillClose(_ notification: Notification) {
    ParetlyTryTyping.shared.end()
    // The try-field parents the candidate panel to this window. Closing
    // Settings has to drop that parent even when the field is no longer the
    // first responder; a child of an ordered-out window never appears in
    // Typora or any other client.
    ParetlySettingsBridge.detachCandidatePanelFromSettings()
    let closing = notification.object as? NSWindow
    ParetlyWindowActivation.noteClosed(closing)
    DispatchQueue.main.async {
      ParetlyWindowActivation.sync(ignoring: closing)
    }
  }

  private func installWindow() {
    let host = NSHostingController(rootView: ParetlySettingsView(model: model))
    // The form is taller than the window. Leave the size alone so the page scrolls.
    host.sizingOptions = []
    let size = NSSize(
      width: ParetlySettingsWindowMetrics.contentWidth,
      height: ParetlySettingsWindowMetrics.contentHeight
    )
    let window = ParetlyAuxiliaryWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable],
      backing: .buffered,
      defer: false
    )
    window.title = NSLocalizedString(ParetlySettingsWindowCopy.titleKey, comment: "Window title")
    window.titleVisibility = .visible
    window.titlebarAppearsTransparent = false
    window.titlebarSeparatorStyle = .automatic
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .fullScreenNone]
    window.contentMinSize = size
    window.contentMaxSize = size
    window.delegate = self
    window.contentViewController = host
    self.window = window
    let restored = window.setFrameAutosaveName(ParetlyInputMenu.settingsFrameAutosaveName)
    if restored {
      let origin = window.frame.origin
      window.setContentSize(size)
      window.setFrameOrigin(origin)
    } else {
      window.setContentSize(size)
      window.center()
    }
    window.standardWindowButton(.zoomButton)?.isEnabled = false
  }
}
