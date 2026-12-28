//
//  ParetlyInterface.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  Names and order for the single settings window, the input-method menu,
//  the input-source ids, the About credits, and update-alert buttons. The app
//  localizes these keys. Tests lock the order and the Human Interface
//  Guidelines wording.

import Foundation

/// Bundle id and input-mode ids shared by Info.plist, the installer, and
/// `SquirrelInstaller`. A mismatch here is what drops Paretly out of the
/// menu-bar input menu.
enum ParetlyInputSource {
  static let bundleIdentifier = "com.qiuzekun.inputmethod.Paretly"
  static let connectionName = "Paretly_Connection"
  /// IMK resolves this with NSClassFromString. It matches `@objc(ParetlyInputController)`
  /// and must not be `SquirrelInputController` or `Paretly.SquirrelInputController`.
  static let serverControllerClass = "ParetlyInputController"
  static let installedAppPath = "/Library/Input Methods/Paretly.app"
  static let modeHans = "com.qiuzekun.inputmethod.Paretly.Hans"
  static let modeHant = "com.qiuzekun.inputmethod.Paretly.Hant"
  /// Menu order. Matches `tsVisibleInputModeOrderedArrayKey`.
  static let modes = [modeHans, modeHant]
  static let menuIconFile = "paretly.tiff"
}

/// One input-mode row as Text Input Sources reports it.
struct ParetlyInputModeState: Equatable {
  var id: String
  var registered: Bool
  var enabled: Bool
  var selectable: Bool
  var selected: Bool = false
}

/// How `InputSource.select(mode:)` handles a selection request without
/// re-enabling a mode the user intentionally turned off.
enum ParetlyInputSelectAction: Equatable {
  /// The target (or another already-enabled Paretly mode) is already active.
  case keepSelected(String)
  /// Select an already-enabled mode without enabling any disabled mode.
  case select(String)
  /// No Paretly mode is enabled at all (`already.isEmpty`): enable and select target.
  case enableAndSelect(String)
  /// Another Paretly mode is enabled in TIS (not target) but stale (`!selectable`):
  /// repair already-enabled modes only (never enabling target) and select it.
  case repairExistingAndSelect(String)
}

/// What an install may do to the input source.
///
/// Registering this unsigned bundle on every upgrade gives it a new cdhash,
/// so macOS adds a second Paretly row and asks to enable it. Skipping both
/// calls leaves the old row enabled but not selectable, so the menu bar
/// input menu omits Paretly while the running process still types.
/// Register only when nothing is registered. Enable without registering
/// when a row exists but is off or not selectable. Leave a selectable
/// source alone.
enum ParetlyInputInstallAction: Equatable {
  case registerAndEnable
  case enableWithoutRegister
  case leaveAlone
}

enum ParetlyInputInstall {
  static func action(
    modes: [ParetlyInputModeState],
    parentEnabled: Bool = true,
    requestedModes: [String] = []
  ) -> ParetlyInputInstallAction {
    let present = modes.filter(\.registered)
    if present.isEmpty {
      return .registerAndEnable
    }
    if !parentEnabled {
      return .enableWithoutRegister
    }
    let knownIDs = Set(modes.map(\.id)).union(ParetlyInputSource.modes)
    let requestedSet = Set(requestedModes)
    if !requestedSet.isEmpty && requestedSet.isStrictSubset(of: knownIDs) {
      let needsRequestedEnable = requestedSet.contains { requestedID in
        guard let state = present.first(where: { $0.id == requestedID }) else {
          return true
        }
        return !(state.enabled && state.selectable)
      }
      if needsRequestedEnable {
        return .enableWithoutRegister
      }
    }
    let hasBrokenEnabled = present.contains { $0.enabled && !$0.selectable }
    let hasSelectableEnabled = present.contains { $0.enabled && $0.selectable }
    if hasSelectableEnabled && !hasBrokenEnabled {
      return .leaveAlone
    }
    return .enableWithoutRegister
  }

  /// Modes to enable during installation or repair. If the user already has a
  /// subset of modes enabled (for example Hans only, with Hant turned off),
  /// only `alreadyEnabled` is re-enabled during an all-modes upgrade so
  /// disabled modes stay off, unless the caller explicitly requested a specific
  /// subset of modes (such as `--enable-input-source ...Hant`, or `select` when
  /// no Paretly mode is enabled yet).
  static func modesToEnable(
    requested: [String],
    alreadyEnabled: [String],
    allModes: [String] = ParetlyInputSource.modes
  ) -> [String] {
    let requestedSet = Set(requested)
    if !requestedSet.isEmpty && requestedSet.isStrictSubset(of: Set(allModes)) {
      return requested
    }
    if !alreadyEnabled.isEmpty {
      return alreadyEnabled
    }
    if !requested.isEmpty {
      return requested
    }
    return allModes
  }

  /// Decides how `InputSource.select(mode:)` handles `target` (for example,
  /// `postinstall`'s `--select-input-source ...Hans`).
  /// - When `target` is already enabled, keep it if already selected and
  ///   selectable, otherwise select `target`.
  /// - When `target` is disabled, if another Paretly mode is already enabled
  ///   and selectable (e.g. a Hant-only user), never enable `target`: keep the
  ///   currently selected Paretly mode if any, otherwise select that enabled mode.
  /// - Only when no Paretly mode is enabled (`already.isEmpty`) does selection
  ///   enable `target` and select it.
  static func selectAction(
    target: String,
    modes: [ParetlyInputModeState]
  ) -> ParetlyInputSelectAction {
    if let targetState = modes.first(where: { $0.id == target && $0.registered }),
       targetState.enabled {
      if targetState.selectable && targetState.selected {
        return .keepSelected(target)
      }
      return .select(target)
    }
    let enabledPresent = modes.filter { $0.registered && $0.enabled }
    let selectableEnabled = enabledPresent.filter(\.selectable)
    if !selectableEnabled.isEmpty {
      if let active = selectableEnabled.first(where: \.selected) {
        return .keepSelected(active.id)
      }
      return .select(selectableEnabled[0].id)
    }
    if let staleExisting = enabledPresent.first {
      return .repairExistingAndSelect(staleExisting.id)
    }
    return .enableAndSelect(target)
  }
}

/// Top-to-bottom sections of the single settings window.
/// `ParetlySettingsView` iterates `allCases`, so this order is the layout.
enum ParetlySettingsSection: String, CaseIterable, Equatable {
  case appearance
  case schemes
  case schemesGrid
  case layout
  case update

  var titleKey: String {
    switch self {
    case .appearance: return "Appearance"
    case .schemes: return "Color Schemes"
    case .schemesGrid: return "All Schemes"
    case .layout: return "Candidate Window"
    case .update: return "Software Update"
    }
  }

  /// SF Symbols available on macOS 13.
  var symbolName: String {
    switch self {
    case .appearance: return "circle.lefthalf.filled"
    case .schemes: return "paintbrush"
    case .schemesGrid: return "square.grid.2x2"
    case .layout: return "slider.horizontal.3"
    case .update: return "arrow.triangle.2.circlepath"
    }
  }
}

/// Whether the input method shows a Dock icon.
///
/// Info.plist sets `LSUIElement`, so the process is an agent and the Dock has
/// no tile while Settings is closed. `TransformProcessType` changes that
/// process into a foreground app for a visible Settings window, About window,
/// or update panel, which is one tile. The menu bar uses
/// `ParetlyActivationChoice`: `.regular` while that UI is visible, and
/// `.accessory` when it closes so the Dock tile does not stay.
enum ParetlyDockIcon: Equatable {
  case hidden
  case shown

  static func visibility(settingsVisible: Bool, aboutVisible: Bool, updateUIVisible: Bool) -> ParetlyDockIcon {
    if settingsVisible || aboutVisible || updateUIVisible {
      return .shown
    }
    return .hidden
  }
}

enum ParetlySettingsWindowCopy {
  static let titleKey = "Paretly Settings"
}

/// Fixed content size of the settings window. It does not resize or zoom.
/// Width stays in the 760–820 pt range so the scheme cards and the candidate
/// preview can sit side by side.
enum ParetlySettingsWindowMetrics {
  static let contentWidth: CGFloat = 800
  static let contentHeight: CGFloat = 760
}

enum ParetlyMenuAction: String, Equatable {
  case openSettings
  case checkForUpdates
  case deploy
  case syncUserData
  case openLogFolder
  case openWiki
  case openAbout
}

struct ParetlyMenuItemSpec: Equatable {
  var titleKey: String
  var action: ParetlyMenuAction
  var keyEquivalent: String = ""
  var usesControlOption: Bool = false
  /// Windows, folders, and web pages use an ellipsis. About follows the app menu and does not.
  var usesEllipsis: Bool = false
}

enum ParetlyMenuEntry: Equatable {
  case item(ParetlyMenuItemSpec)
  case separator
}

enum ParetlyInputMenu {
  static let settingsFrameAutosaveName = "ParetlySettings"

  static let entries: [ParetlyMenuEntry] = [
    .item(ParetlyMenuItemSpec(titleKey: "Settings…", action: .openSettings, usesEllipsis: true)),
    .item(ParetlyMenuItemSpec(titleKey: "Check for Updates…", action: .checkForUpdates, usesEllipsis: true)),
    .separator,
    .item(ParetlyMenuItemSpec(
      titleKey: "Deploy",
      action: .deploy,
      keyEquivalent: "`",
      usesControlOption: true
    )),
    .item(ParetlyMenuItemSpec(titleKey: "Sync User Data", action: .syncUserData)),
    .separator,
    .item(ParetlyMenuItemSpec(titleKey: "Logs…", action: .openLogFolder, usesEllipsis: true)),
    .item(ParetlyMenuItemSpec(titleKey: "Rime Wiki…", action: .openWiki, usesEllipsis: true)),
    .separator,
    .item(ParetlyMenuItemSpec(titleKey: "About Paretly", action: .openAbout))
  ]

  static var itemSpecs: [ParetlyMenuItemSpec] {
    entries.compactMap { entry in
      if case .item(let spec) = entry { return spec }
      return nil
    }
  }
}

enum ParetlyAbout {
  struct Credit: Equatable {
    var name: String
    var url: URL
  }

  static let licenseName = "GPL-3.0"
  static let squirrelURL = paretlyURL("https://github.com/rime/squirrel")
  static let librimeURL = paretlyURL("https://github.com/rime/librime")
  static let rimeIceURL = paretlyURL("https://github.com/iDvel/rime-ice")
  static let repositoryURL = paretlyURL("https://github.com/QiuZekun/paretly-ime")
  static let releasesURL = paretlyURL("https://github.com/QiuZekun/paretly-ime/releases")

  static let credits: [Credit] = [
    Credit(name: "Squirrel", url: squirrelURL),
    Credit(name: "librime", url: librimeURL),
    Credit(name: "Rime ICE", url: rimeIceURL),
    Credit(name: "Paretly", url: repositoryURL)
  ]

  static func marketingVersion(in bundle: Bundle = .main) -> String? {
    bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  }

  static func versionLabel(marketingVersion: String?) -> String {
    let trimmed = marketingVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if trimmed.isEmpty || trimmed.contains("$(") {
      return NSLocalizedString("Version unavailable", comment: "About")
    }
    return String(format: NSLocalizedString("Version %@", comment: "About"), trimmed)
  }

  static let summary = "Ready-to-use Chinese input method for macOS, built on Rime"
  static let squirrelVersion = "1.1.2"
  static let librimeVersion = "1.16.0"
  static let rimeIceVersion = "2026.06.30"
  static let copyright = "Copyright © 2026 Paretly contributors"
  static let license = "Licensed under GPL-3.0."

  /// Lines shown in the About window. Unexpanded build settings count as empty.
  static func current(in bundle: Bundle = .main) -> ParetlyAboutIdentity {
    let name = (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? "Paretly"
    return identity(
      name: name,
      shortVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
      build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
      commit: bundle.object(forInfoDictionaryKey: "ParetlyCommit") as? String
    )
  }

  static func identity(name: String, shortVersion: String?, build: String?, commit: String?) -> ParetlyAboutIdentity {
    ParetlyAboutIdentity(
      name: name.trimmingCharacters(in: .whitespacesAndNewlines),
      shortVersion: resolved(shortVersion),
      build: resolved(build),
      commit: resolved(commit),
      summary: summary,
      squirrel: "Squirrel 鼠须管 \(squirrelVersion)",
      librime: "librime \(librimeVersion)",
      dictionary: "rime-ice 雾凇拼音 \(rimeIceVersion)",
      squirrelURL: squirrelURL,
      librimeURL: librimeURL,
      dictionaryURL: rimeIceURL,
      license: license,
      copyright: copyright,
      repositoryURL: repositoryURL,
      releasesURL: releasesURL
    )
  }

  private static func resolved(_ value: String?) -> String {
    let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if trimmed.isEmpty || trimmed.contains("$(") {
      return ""
    }
    return trimmed
  }
}

struct ParetlyAboutIdentity: Equatable {
  var name: String
  var shortVersion: String
  var build: String
  var commit: String
  var summary: String
  var squirrel: String
  var librime: String
  var dictionary: String
  var squirrelURL: URL = ParetlyAbout.squirrelURL
  var librimeURL: URL = ParetlyAbout.librimeURL
  var dictionaryURL: URL = ParetlyAbout.rimeIceURL
  var license: String
  var copyright: String
  var repositoryURL: URL
  var releasesURL: URL

  var versionLine: String {
    var parts = [String]()
    if !shortVersion.isEmpty { parts.append(shortVersion) }
    if !build.isEmpty { parts.append("build \(build)") }
    if !commit.isEmpty { parts.append(commit) }
    return parts.joined(separator: " · ")
  }

  var isComplete: Bool {
    !name.isEmpty && !shortVersion.isEmpty && !build.isEmpty && !summary.isEmpty
      && !squirrel.isEmpty && !librime.isEmpty && !dictionary.isEmpty
      && !license.isEmpty && !copyright.isEmpty
      && !versionLine.isEmpty
  }
}

enum ParetlyAlertCopy {
  static let updateButton = "Update Now"
  static let laterButton = "Later"
  static let skipButton = "Skip This Version"
  static let okButton = "OK"
  static let cancelButton = "Cancel"

  /// Primary (download and open in Installer), secondary (Escape), then the version to skip.
  static func offerButtonTitleKeys() -> [String] {
    [updateButton, laterButton, skipButton]
  }

  /// Alert titles are sentence case without ending punctuation.
  static func displayTitle(_ title: String) -> String {
    var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let endings: Set<Character> = [".", "。", "．"]
    while let last = text.last, endings.contains(last) {
      text.removeLast()
      text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return text
  }
}

/// One settings action: write paretly.custom.yaml when the window changed,
/// then deploy. No edits still deploys, so files edited outside the window
/// are reloaded. Validation failure does not write and does not deploy.
enum ParetlyApplyDeployPlan: Equatable {
  case rejected(String)
  case saveThenDeploy
  case deployOnly
}

enum ParetlyApplyDeploy {
  static let buttonTitleKey = "Apply & Deploy"
  static let helpKey = "Saves changes in this window to paretly.custom.yaml and redeploys Rime. Also picks up hand-edited Rime files."

  static func plan(validationProblem: String?, hasEdits: Bool) -> ParetlyApplyDeployPlan {
    if hasEdits, let validationProblem, !validationProblem.isEmpty {
      return .rejected(validationProblem)
    }
    if hasEdits {
      return .saveThenDeploy
    }
    return .deployOnly
  }
}

enum ParetlyInterfaceStrings {
  static let proseKeys = [
    "Settings File",
    ParetlyApplyDeploy.helpKey,
    "Current Appearance",
    "Scheme cards and the candidate preview use this appearance. A card fills this appearance's scheme.",
    "The light scheme is used when the system appearance is light. The dark scheme is used when the system appearance is dark. Dark defaults to 简约黑 (clean_black).",
    "Color Schemes",
    "Light Scheme",
    "Dark Scheme",
    "All Schemes",
    "Assign Cards To",
    "Preview",
    "Candidate preview",
    "Sample candidate window for the selected appearance.",
    "Candidate Window",
    "Layout",
    "Horizontal candidates sit on one line. Vertical candidates are stacked.",
    "Candidate size is 12 to 28 points. Label size is 10 to 24 points.",
    "Corner radius is 0 to 20 points.",
    "Software Update",
    "Receive beta updates",
    "Beta releases are offered only when this is on. A beta build turns it on until you change it.",
    "Update Now downloads the package and opens it in Installer for you to install.",
    "This release has no SHA-256 checksum file.",
    "Could not open the installer automatically.",
    "The verified package is selected in your Downloads folder. Right-click the package in Downloads and choose Open, or open System Settings > Privacy & Security and choose Open Anyway.",
    "Version %@",
    "Version unavailable",
    ParetlyAbout.summary,
    "Copyright © 2026 Paretly contributors",
    "Licensed under GPL-3.0.",
    "Paretly is a GPL-3.0 fork of Squirrel. It uses librime and ships Rime ICE.",
    "Credits",
    "Fills the selected appearance.",
    "Light: %@",
    "Dark: %@",
    "Type to try it~"
  ]

  static var requiredKeys: [String] {
    var keys = ParetlySettingsSection.allCases.map(\.titleKey)
    keys.append(ParetlySettingsWindowCopy.titleKey)
    keys.append(contentsOf: ParetlyInputMenu.itemSpecs.map(\.titleKey))
    keys.append(contentsOf: proseKeys)
    keys.append(ParetlyAlertCopy.updateButton)
    keys.append(ParetlyAlertCopy.laterButton)
    keys.append(ParetlyAlertCopy.skipButton)
    keys.append(ParetlyAlertCopy.okButton)
    keys.append(ParetlyAlertCopy.cancelButton)
    keys.append(ParetlyApplyDeploy.buttonTitleKey)
    return keys
  }
}

private func paretlyURL(_ string: String) -> URL {
  guard let url = URL(string: string) else {
    preconditionFailure("Invalid Paretly URL")
  }
  return url
}
