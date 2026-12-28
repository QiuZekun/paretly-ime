//
//  ParetlyInputSourceTests.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.

import XCTest

final class ParetlyInputSourceTests: XCTestCase {
  func testModeIDsMatchInfoPlistAndStayOffTheSquirrelIDs() throws {
    let plist = try propertyList("resources/Info.plist")
    XCTAssertEqual(plist["TISInputSourceID"] as? String, ParetlyInputSource.bundleIdentifier)
    XCTAssertEqual(plist["InputMethodConnectionName"] as? String, ParetlyInputSource.connectionName)
    XCTAssertEqual(plist["InputMethodServerControllerClass"] as? String, ParetlyInputSource.serverControllerClass)
    XCTAssertEqual(plist["InputMethodServerDelegateClass"] as? String, ParetlyInputSource.serverControllerClass)
    XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "$(PRODUCT_BUNDLE_IDENTIFIER)")
    XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "$(MARKETING_VERSION)")
    XCTAssertEqual(plist["CFBundleVersion"] as? String, "$(CURRENT_PROJECT_VERSION)")
    XCTAssertEqual(
      plist["NSHumanReadableCopyright"] as? String,
      "Copyright © 2026 Paretly contributors. Licensed under GPL-3.0."
    )
    XCTAssertEqual(plist["ParetlyCommit"] as? String, "$(PARETLY_COMMIT)")
    XCTAssertFalse((plist["NSHumanReadableCopyright"] as? String ?? "").isEmpty)
    XCTAssertEqual(plist["tsInputMethodIconFileKey"] as? String, ParetlyInputSource.menuIconFile)
    XCTAssertEqual(plist["LSBackgroundOnly"] as? Bool, false)
    XCTAssertEqual(plist["LSUIElement"] as? Bool, true)
    XCTAssertFalse(serialized(plist).contains("im.rime.inputmethod.Squirrel"))
    try assertNoSquirrelIdentifier(plist["InputMethodConnectionName"] as? String, label: "InputMethodConnectionName")
    try assertNoSquirrelIdentifier(plist["InputMethodServerControllerClass"] as? String, label: "InputMethodServerControllerClass")
    try assertNoSquirrelIdentifier(plist["InputMethodServerDelegateClass"] as? String, label: "InputMethodServerDelegateClass")
    try assertNoSquirrelIdentifier(plist["TISInputSourceID"] as? String, label: "TISInputSourceID")
    try assertNoSquirrelIdentifier(plist["tsInputMethodIconFileKey"] as? String, label: "tsInputMethodIconFileKey")

    let component = try XCTUnwrap(plist["ComponentInputModeDict"] as? [String: Any])
    let modes = try XCTUnwrap(component["tsInputModeListKey"] as? [String: Any])
    XCTAssertEqual(Set(modes.keys), Set(ParetlyInputSource.modes))
    let ordered = try XCTUnwrap(component["tsVisibleInputModeOrderedArrayKey"] as? [String])
    XCTAssertEqual(ordered, ParetlyInputSource.modes)

    let hans = try XCTUnwrap(modes[ParetlyInputSource.modeHans] as? [String: Any])
    let hant = try XCTUnwrap(modes[ParetlyInputSource.modeHant] as? [String: Any])
    assertMode(hans, id: ParetlyInputSource.modeHans, language: "zh-Hans", isDefault: true)
    assertMode(hant, id: ParetlyInputSource.modeHant, language: "zh-Hant", isDefault: false)
  }

  func testProjectBundleIdentifierMatchesTheInputSource() throws {
    let project = try text("Squirrel.xcodeproj/project.pbxproj")
    let bundleLines = project
      .split(separator: "\n")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { $0.hasPrefix("PRODUCT_BUNDLE_IDENTIFIER = ") }
    XCTAssertTrue(bundleLines.contains("PRODUCT_BUNDLE_IDENTIFIER = \(ParetlyInputSource.bundleIdentifier);"))
    XCTAssertFalse(project.contains("im.rime.inputmethod.Squirrel"))
  }

  func testInstallerRegistersEveryModeForTheConsoleUser() throws {
    let postinstall = try text("scripts/postinstall")
    let preinstall = try text("scripts/preinstall")
    let installer = try text("sources/InputSource.swift")

    XCTAssertFalse(postinstall.contains("killall"), "postinstall must not kill Paretly after registration")
    XCTAssertTrue(postinstall.contains("launchctl asuser"))
    XCTAssertTrue(postinstall.contains("/Library/Input Methods/Paretly.app"))
    XCTAssertTrue(postinstall.contains("--register-input-source"))
    XCTAssertTrue(postinstall.contains("--enable-input-source"))
    XCTAssertTrue(postinstall.contains("--select-input-source"))
    for mode in ParetlyInputSource.modes {
      XCTAssertTrue(postinstall.contains(mode), mode)
    }
    let register = try XCTUnwrap(postinstall.range(of: "--register-input-source"))
    let enable = try XCTUnwrap(postinstall.range(of: "--enable-input-source"))
    let select = try XCTUnwrap(postinstall.range(of: "--select-input-source"))
    XCTAssertLessThan(register.lowerBound, enable.lowerBound)
    XCTAssertLessThan(enable.lowerBound, select.lowerBound)
    // -f on the input method bundle, in the console user's GUI session, before
    // TIS registration. The launcher registration uses "${dest}", not app_root.
    let refresh = try XCTUnwrap(postinstall.range(of: "run_as_console_user \"${reg}\" -f \"${app_root}\""))
    XCTAssertLessThan(refresh.lowerBound, register.lowerBound)

    let quit = try XCTUnwrap(preinstall.range(of: "--quit"))
    let force = try XCTUnwrap(preinstall.range(of: "killall -KILL"))
    XCTAssertLessThan(quit.lowerBound, force.lowerBound)
    XCTAssertTrue(preinstall.contains("launchctl asuser"))

    XCTAssertTrue(installer.contains("ParetlyInputSource.modeHans"))
    XCTAssertTrue(installer.contains("ParetlyInputSource.modeHant"))
    XCTAssertTrue(installer.contains("ParetlyInputSource.bundleIdentifier"))
    XCTAssertTrue(installer.contains("geteuid()"))
    XCTAssertTrue(installer.contains("TISRegisterInputSource"))
    XCTAssertTrue(installer.contains("TISEnableInputSource"))
    XCTAssertFalse(installer.contains("im.rime.inputmethod.Squirrel"))
    XCTAssertFalse(postinstall.localizedCaseInsensitiveContains("squirrel"))
    XCTAssertFalse(preinstall.localizedCaseInsensitiveContains("squirrel"))
    XCTAssertFalse(postinstall.contains("Squirrel.app"))
    XCTAssertFalse(postinstall.contains("im.rime"))
  }

  func testUpgradeEnablesAStaleSourceWithoutRegisteringAgain() throws {
    let hans = ParetlyInputSource.modeHans
    let missing = ParetlyInputModeState(id: hans, registered: false, enabled: false, selectable: false)
    XCTAssertEqual(ParetlyInputInstall.action(modes: [missing]), .registerAndEnable)

    let disabled = ParetlyInputModeState(id: hans, registered: true, enabled: false, selectable: false)
    XCTAssertEqual(ParetlyInputInstall.action(modes: [disabled]), .enableWithoutRegister)

    // Enabled but missing from the input menu: the running process still
    // types, and enabling again must not register a second source.
    let stale = ParetlyInputModeState(id: hans, registered: true, enabled: true, selectable: false)
    XCTAssertEqual(ParetlyInputInstall.action(modes: [stale]), .enableWithoutRegister)

    let ready = ParetlyInputModeState(id: hans, registered: true, enabled: true, selectable: true)
    XCTAssertEqual(ParetlyInputInstall.action(modes: [ready]), .leaveAlone)

    let mixed = [
      ready,
      ParetlyInputModeState(id: ParetlyInputSource.modeHant, registered: true, enabled: true, selectable: false)
    ]
    XCTAssertEqual(ParetlyInputInstall.action(modes: mixed), .enableWithoutRegister)

    // User intentionally turned off Traditional (Hant) and kept Simplified (Hans) selectable.
    let hantOff = ParetlyInputModeState(
      id: ParetlyInputSource.modeHant,
      registered: true,
      enabled: false,
      selectable: false
    )
    let hantOffSelectCapable = ParetlyInputModeState(
      id: ParetlyInputSource.modeHant,
      registered: true,
      enabled: false,
      selectable: true
    )
    XCTAssertEqual(ParetlyInputInstall.action(modes: [ready, hantOff]), .leaveAlone)
    XCTAssertEqual(ParetlyInputInstall.action(modes: [ready, hantOffSelectCapable]), .leaveAlone)

    // User intentionally turned off Simplified (Hans) and kept Traditional (Hant) selectable.
    let hantReady = ParetlyInputModeState(
      id: ParetlyInputSource.modeHant,
      registered: true,
      enabled: true,
      selectable: true
    )
    XCTAssertEqual(ParetlyInputInstall.action(modes: [disabled, hantReady]), .leaveAlone)

    // Both registered modes disabled -> must enable without re-registering.
    XCTAssertEqual(ParetlyInputInstall.action(modes: [disabled, hantOff]), .enableWithoutRegister)

    // Repairing a stale Hans mode when Hant was turned off only re-enables Hans,
    // even when postinstall passes both Hans and Hant on the command line.
    XCTAssertEqual(ParetlyInputInstall.action(modes: [stale, hantOff]), .enableWithoutRegister)
    XCTAssertEqual(
      ParetlyInputInstall.modesToEnable(
        requested: ParetlyInputSource.modes,
        alreadyEnabled: [hans]
      ),
      [hans]
    )
    XCTAssertEqual(
      ParetlyInputInstall.modesToEnable(
        requested: ParetlyInputSource.modes,
        alreadyEnabled: []
      ),
      ParetlyInputSource.modes
    )
    XCTAssertEqual(
      ParetlyInputInstall.modesToEnable(
        requested: [],
        alreadyEnabled: []
      ),
      ParetlyInputSource.modes
    )

    let installer = try text("sources/InputSource.swift")
    XCTAssertTrue(installer.contains("ParetlyInputInstall.action"))
    XCTAssertTrue(installer.contains("ParetlyInputInstall.modesToEnable"))
    XCTAssertTrue(installer.contains("ParetlyInputSource.modes.map"))
    XCTAssertFalse(installer.contains("ParetlyInputSource.modes + [ParetlyInputSource.bundleIdentifier]"))
    XCTAssertTrue(installer.contains("kTISPropertyInputSourceIsSelectCapable"))
    XCTAssertTrue(installer.contains("not registering again"))
    XCTAssertTrue(installer.contains("not enabling again"))
    XCTAssertTrue(installer.contains("parentEnabled: isParentEnabled()"))
  }

  func testParentDisabledAndExplicitSingleModeEnablement() throws {
    let hans = ParetlyInputSource.modeHans
    let hant = ParetlyInputSource.modeHant
    let missingHans = ParetlyInputModeState(id: hans, registered: false, enabled: false, selectable: false)
    let readyHans = ParetlyInputModeState(id: hans, registered: true, enabled: true, selectable: true)
    let hantOff = ParetlyInputModeState(id: hant, registered: true, enabled: false, selectable: false)
    let readyHant = ParetlyInputModeState(id: hant, registered: true, enabled: true, selectable: true)

    // Unregistered install must still register first even when parentEnabled is false.
    XCTAssertEqual(
      ParetlyInputInstall.action(modes: [missingHans], parentEnabled: false),
      .registerAndEnable
    )

    // Parent disabled while Hans is registered, enabled, and selectable must repair without re-registering.
    XCTAssertEqual(
      ParetlyInputInstall.action(modes: [readyHans, hantOff], parentEnabled: false),
      .enableWithoutRegister
    )
    XCTAssertEqual(
      ParetlyInputInstall.action(modes: [readyHans, readyHant], parentEnabled: false),
      .enableWithoutRegister
    )
    // Repairing parent during postinstall (which passes both modes) keeps disabled Hant off.
    XCTAssertEqual(
      ParetlyInputInstall.action(
        modes: [readyHans, hantOff],
        parentEnabled: false,
        requestedModes: ParetlyInputSource.modes
      ),
      .enableWithoutRegister
    )
    XCTAssertEqual(
      ParetlyInputInstall.modesToEnable(
        requested: ParetlyInputSource.modes,
        alreadyEnabled: [hans]
      ),
      [hans]
    )

    // Upgrade passing both modes when Hans is healthy, Hant was turned off, and parent is enabled stays .leaveAlone.
    XCTAssertEqual(
      ParetlyInputInstall.action(
        modes: [readyHans, hantOff],
        parentEnabled: true,
        requestedModes: ParetlyInputSource.modes
      ),
      .leaveAlone
    )

    // Explicit single-mode request (e.g. select(mode: .hant) or --enable-input-source ...Hant)
    // must NOT be swallowed by .leaveAlone and must enable the requested Hant mode.
    XCTAssertEqual(
      ParetlyInputInstall.action(
        modes: [readyHans, hantOff],
        parentEnabled: true,
        requestedModes: [hant]
      ),
      .enableWithoutRegister
    )
    XCTAssertEqual(
      ParetlyInputInstall.modesToEnable(
        requested: [hant],
        alreadyEnabled: [hans]
      ),
      [hant]
    )
    // Requesting an already-healthy single mode with healthy parent leaves it alone.
    XCTAssertEqual(
      ParetlyInputInstall.action(
        modes: [readyHans, hantOff],
        parentEnabled: true,
        requestedModes: [hans]
      ),
      .leaveAlone
    )

    // Verify InputSource.swift checks only kTISPropertyInputSourceIsEnabled on parent (never IsSelectCapable).
    let installer = try text("sources/InputSource.swift")
    let parentFnStart = try XCTUnwrap(installer.range(of: "private func isParentEnabled() -> Bool"))
    let enableParentStart = try XCTUnwrap(installer.range(of: "private func enableParent() -> Bool"))
    let parentFnBody = String(installer[parentFnStart.lowerBound..<enableParentStart.lowerBound])
    XCTAssertTrue(parentFnBody.contains("ParetlyInputSource.bundleIdentifier"))
    XCTAssertTrue(parentFnBody.contains("kTISPropertyInputSourceIsEnabled"))
    XCTAssertFalse(parentFnBody.contains("kTISPropertyInputSourceIsSelectCapable"))

    // Verify InfoPlist.xcstrings copyright is updated to Paretly 2026 in all 3 languages.
    let infoStringsData = try Data(contentsOf: repoFile("resources/InfoPlist.xcstrings"))
    let infoCatalog = try XCTUnwrap(JSONSerialization.jsonObject(with: infoStringsData) as? [String: Any])
    let strings = try XCTUnwrap(infoCatalog["strings"] as? [String: Any])
    let copyrightEntry = try XCTUnwrap(strings["NSHumanReadableCopyright"] as? [String: Any])
    let localizations = try XCTUnwrap(copyrightEntry["localizations"] as? [String: Any])
    for lang in ["en", "zh-Hans", "zh-Hant"] {
      let langObj = try XCTUnwrap(localizations[lang] as? [String: Any], lang)
      let unit = try XCTUnwrap(langObj["stringUnit"] as? [String: Any], lang)
      let value = try XCTUnwrap(unit["value"] as? String, lang)
      XCTAssertTrue(value.contains("2026"), "\(lang): \(value)")
      XCTAssertTrue(value.contains("Paretly"), "\(lang): \(value)")
      XCTAssertFalse(value.contains("RIME Developers"), "\(lang): \(value)")
      XCTAssertFalse(value.contains("式恕堂"), "\(lang): \(value)")
    }

    // Verify README.md aligns with CHANGELOG.md on preserving disabled modes during upgrade.
    let readme = try text("README.md")
    XCTAssertTrue(readme.contains("不会强行重新启用已关闭的模式"))
    XCTAssertTrue(readme.contains("preserves your existing mode toggles without re-enabling a mode you turned off"))
  }

  func testSelectPreservesHantOnlyUsersWhileKeepingSingleModeEnableAndFreshInstall() throws {
    let hans = ParetlyInputSource.modeHans
    let hant = ParetlyInputSource.modeHant

    struct SimulatedTIS {
      var parentEnabled: Bool
      var modes: [ParetlyInputModeState]

      mutating func register() {
        switch ParetlyInputInstall.action(modes: modes, parentEnabled: parentEnabled) {
        case .enableWithoutRegister, .leaveAlone:
          return
        case .registerAndEnable:
          for index in modes.indices {
            modes[index].registered = true
          }
        }
      }

      mutating func enable(requested: [String] = []) {
        if ParetlyInputInstall.action(
          modes: modes,
          parentEnabled: parentEnabled,
          requestedModes: requested
        ) == .leaveAlone {
          return
        }
        let alreadyEnabled = modes.filter(\.enabled).map(\.id)
        let chosen = ParetlyInputInstall.modesToEnable(
          requested: requested,
          alreadyEnabled: alreadyEnabled
        )
        parentEnabled = true
        for id in chosen {
          if let index = modes.firstIndex(where: { $0.id == id && $0.registered }) {
            modes[index].enabled = true
            modes[index].selectable = true
          }
        }
      }

      @discardableResult
      mutating func select(target: String = ParetlyInputSource.modeHans) -> Bool {
        let targetID: String
        switch ParetlyInputInstall.selectAction(target: target, modes: modes) {
        case .keepSelected:
          return true
        case .select(let existingID):
          targetID = existingID
        case .enableAndSelect(let idToEnable):
          enable(requested: [idToEnable])
          targetID = idToEnable
        case .repairExistingAndSelect(let existingID):
          enable()
          targetID = existingID
        }
        guard let index = modes.firstIndex(where: { $0.id == targetID && $0.registered }),
              modes[index].enabled,
              modes[index].selectable else {
          return false
        }
        for idx in modes.indices {
          modes[idx].selected = (idx == index)
        }
        return true
      }
    }

    // 1. Only Hant enabled & currently selected -> full postinstall flow
    // (register + enable(Hans, Hant) + select(Hans)) must NOT re-enable Hans and must keep Hant selected.
    var hantOnlySelected = SimulatedTIS(
      parentEnabled: true,
      modes: [
        ParetlyInputModeState(id: hans, registered: true, enabled: false, selectable: false, selected: false),
        ParetlyInputModeState(id: hant, registered: true, enabled: true, selectable: true, selected: true)
      ]
    )
    XCTAssertEqual(
      ParetlyInputInstall.selectAction(target: hans, modes: hantOnlySelected.modes),
      .keepSelected(hant)
    )
    hantOnlySelected.register()
    hantOnlySelected.enable(requested: ParetlyInputSource.modes)
    XCTAssertTrue(hantOnlySelected.select(target: hans))
    XCTAssertFalse(hantOnlySelected.modes[0].enabled, "Hans must remain disabled for Hant-only user")
    XCTAssertFalse(hantOnlySelected.modes[0].selected, "Hans must not be selected")
    XCTAssertTrue(hantOnlySelected.modes[1].enabled)
    XCTAssertTrue(hantOnlySelected.modes[1].selected, "Hant must stay selected")

    // 2. Only Hant enabled, current input source is English (neither Paretly mode selected) ->
    // postinstall must NOT re-enable Hans and selects already-enabled Hant.
    var hantOnlyOnEnglish = SimulatedTIS(
      parentEnabled: true,
      modes: [
        ParetlyInputModeState(id: hans, registered: true, enabled: false, selectable: false, selected: false),
        ParetlyInputModeState(id: hant, registered: true, enabled: true, selectable: true, selected: false)
      ]
    )
    XCTAssertEqual(
      ParetlyInputInstall.selectAction(target: hans, modes: hantOnlyOnEnglish.modes),
      .select(hant)
    )
    hantOnlyOnEnglish.register()
    hantOnlyOnEnglish.enable(requested: ParetlyInputSource.modes)
    XCTAssertTrue(hantOnlyOnEnglish.select(target: hans))
    XCTAssertFalse(hantOnlyOnEnglish.modes[0].enabled, "Hans must never be re-enabled when Hant is already enabled")
    XCTAssertFalse(hantOnlyOnEnglish.modes[0].selected)
    XCTAssertTrue(hantOnlyOnEnglish.modes[1].enabled)
    XCTAssertTrue(hantOnlyOnEnglish.modes[1].selected)

    // 3. Only Hans enabled -> explicit `--enable-input-source Hant` still enables Hant cleanly.
    var hansOnly = SimulatedTIS(
      parentEnabled: true,
      modes: [
        ParetlyInputModeState(id: hans, registered: true, enabled: true, selectable: true, selected: true),
        ParetlyInputModeState(id: hant, registered: true, enabled: false, selectable: false, selected: false)
      ]
    )
    hansOnly.enable(requested: [hant])
    XCTAssertTrue(hansOnly.modes[0].enabled)
    XCTAssertTrue(hansOnly.modes[1].enabled, "Explicit single-mode --enable-input-source Hant must still enable Hant")
    XCTAssertTrue(hansOnly.modes[1].selectable)

    // 4. Fresh install empty state (unregistered, and registered-all-disabled) -> enables and selects Hans.
    var freshInstall = SimulatedTIS(
      parentEnabled: false,
      modes: [
        ParetlyInputModeState(id: hans, registered: false, enabled: false, selectable: false, selected: false),
        ParetlyInputModeState(id: hant, registered: false, enabled: false, selectable: false, selected: false)
      ]
    )
    freshInstall.register()
    freshInstall.enable(requested: ParetlyInputSource.modes)
    XCTAssertTrue(freshInstall.select(target: hans))
    XCTAssertTrue(freshInstall.parentEnabled)
    XCTAssertTrue(freshInstall.modes[0].enabled)
    XCTAssertTrue(freshInstall.modes[1].enabled)
    XCTAssertTrue(freshInstall.modes[0].selected)
    XCTAssertFalse(freshInstall.modes[1].selected)

    var allDisabled = SimulatedTIS(
      parentEnabled: false,
      modes: [
        ParetlyInputModeState(id: hans, registered: true, enabled: false, selectable: false, selected: false),
        ParetlyInputModeState(id: hant, registered: true, enabled: false, selectable: false, selected: false)
      ]
    )
    XCTAssertEqual(
      ParetlyInputInstall.selectAction(target: hans, modes: allDisabled.modes),
      .enableAndSelect(hans)
    )
    XCTAssertTrue(allDisabled.select(target: hans))
    XCTAssertTrue(allDisabled.parentEnabled)
    XCTAssertTrue(allDisabled.modes[0].enabled)
    XCTAssertTrue(allDisabled.modes[0].selected)
    XCTAssertFalse(allDisabled.modes[1].enabled)

    // Verify InputSource.swift delegates select(mode:) through ParetlyInputInstall.selectAction
    // rather than unconditionally calling enable(modes: [modeToSelect]).
    let installer = try text("sources/InputSource.swift")
    XCTAssertTrue(installer.contains("ParetlyInputInstall.selectAction"))
    XCTAssertFalse(installer.contains("if !enabledModes().contains(modeToSelect)"))
  }

  func testUpdateDownloadsThePackageInsteadOfInstallingIt() throws {
    XCTAssertEqual(ParetlyManualUpdate.handoff(), .revealAndOpen)
    let source = try text("sources/ParetlyUpdateController.swift")
    XCTAssertFalse(source.contains("administrator privileges"))
    XCTAssertFalse(source.contains("installWithAdministratorPrivileges"))
    XCTAssertFalse(source.contains("/usr/sbin/installer"))
    XCTAssertFalse(source.contains("NSAppleScript"))
    XCTAssertFalse(source.contains("DispatchSemaphore"))
    XCTAssertTrue(source.contains("activateFileViewerSelecting"))
    XCTAssertTrue(source.contains("NSWorkspace.shared.open"))
    XCTAssertTrue(source.contains("ParetlyManualUpdate.handoff()"))
    XCTAssertTrue(source.contains("ParetlyManualUpdate.writePackage"))
    XCTAssertTrue(source.contains("ParetlyManualUpdate.completionCopy"))
    XCTAssertTrue(source.contains("checkInFlight"))
    XCTAssertTrue(source.contains("verifyingDownload"))
    XCTAssertTrue(source.contains("cancelDownload"))
  }

  func testInfoPlistKeysDoNotReuseSquirrelIdentifiers() throws {
    let plist = try propertyList("resources/Info.plist")
    XCTAssertEqual(plist["InputMethodConnectionName"] as? String, "Paretly_Connection")
    XCTAssertNotEqual(plist["InputMethodConnectionName"] as? String, "Squirrel_Connection")
    XCTAssertNotEqual(plist["InputMethodConnectionName"] as? String, "Squirrel_1_Connection")
    XCTAssertEqual(plist["InputMethodServerControllerClass"] as? String, "ParetlyInputController")
    XCTAssertEqual(plist["InputMethodServerDelegateClass"] as? String, "ParetlyInputController")

    let controller = try text("sources/SquirrelInputController.swift")
    XCTAssertTrue(controller.contains("@objc(ParetlyInputController)"))
    let delegate = try text("sources/SquirrelApplicationDelegate.swift")
    XCTAssertTrue(delegate.contains("@objc(ParetlyApplicationDelegate)"))
    let panel = try text("sources/SquirrelPanel.swift")
    XCTAssertTrue(panel.contains("@objc(ParetlyCandidatePanel)"))
    let view = try text("sources/SquirrelView.swift")
    XCTAssertTrue(view.contains("@objc(ParetlyCandidateView)"))
    XCTAssertTrue(view.contains("@objc(ParetlyTextLayoutDelegate)"))

    let component = try XCTUnwrap(plist["ComponentInputModeDict"] as? [String: Any])
    let modes = try XCTUnwrap(component["tsInputModeListKey"] as? [String: Any])
    let iconKeys = [
      "tsInputModeMenuIconFileKey",
      "tsInputModePaletteIconFileKey",
      "tsInputModeAlternateMenuIconFileKey"
    ]
    for (modeID, raw) in modes {
      try assertNoSquirrelIdentifier(modeID, label: "mode id")
      let mode = try XCTUnwrap(raw as? [String: Any])
      try assertNoSquirrelIdentifier(mode["TISInputSourceID"] as? String, label: "\(modeID) TISInputSourceID")
      for key in iconKeys {
        let icon = try XCTUnwrap(mode[key] as? String, "\(modeID) \(key)")
        try assertNoSquirrelIdentifier(icon, label: "\(modeID) \(key)")
        XCTAssertNotEqual(icon, "rime.pdf")
        XCTAssertNotEqual(icon, "squirrel.tiff")
        XCTAssertTrue(FileManager.default.fileExists(atPath: repoFile("resources/\(icon)").path), icon)
      }
    }
    let methodIcon = try XCTUnwrap(plist["tsInputMethodIconFileKey"] as? String)
    XCTAssertTrue(FileManager.default.fileExists(atPath: repoFile("resources/\(methodIcon)").path))

    let main = try text("sources/Main.swift")
    XCTAssertTrue(main.contains("\"Library\", \"Rime\""))
    XCTAssertTrue(main.contains("rime.paretly"))
    XCTAssertFalse(main.contains("rime.squirrel"))
    XCTAssertFalse(main.contains("Squirrel_Connection"))
    XCTAssertFalse(main.contains("SquirrelReloadNotification"))
    XCTAssertTrue(main.contains("ParetlyReloadNotification"))
    XCTAssertTrue(delegate.contains("ParetlyReloadNotification"))
    XCTAssertTrue(delegate.contains("\"rime.paretly\""))
    XCTAssertTrue(delegate.contains("paretly.yaml"))
    XCTAssertFalse(delegate.contains("SquirrelReloadNotification"))
    XCTAssertFalse(delegate.contains("SquirrelSyncNotification"))
    XCTAssertFalse(delegate.contains("squirrel.yaml"))
  }

  func testInputMethodStartsHiddenAndPromotesOnce() throws {
    let plist = try propertyList("resources/Info.plist")
    XCTAssertEqual(plist["LSUIElement"] as? Bool, true)
    XCTAssertEqual(plist["LSBackgroundOnly"] as? Bool, false)

    let main = try text("sources/Main.swift")
    XCTAssertFalse(main.contains("setActivationPolicy("))
    let show = try XCTUnwrap(main.range(of: "case \"--show-settings\":"))
    let help = try XCTUnwrap(main.range(of: "case \"--help\":"))
    let showBody = main[show.upperBound..<help.lowerBound]
    XCTAssertFalse(showBody.contains("rime_get_api_stdbool()"))
    XCTAssertTrue(String(showBody).contains("deliverImmediately: true"))
    let handled = try XCTUnwrap(main.range(of: "if handled {"))
    XCTAssertTrue(main[handled.upperBound...].contains("rime_get_api_stdbool()"))

    let activation = try text("sources/AppKitSupport.swift")
    XCTAssertTrue(activation.contains("TransformProcessType"))
    XCTAssertTrue(activation.contains("kProcessTransformToForegroundApplication"))
    XCTAssertTrue(activation.contains("kProcessTransformToUIElementApplication"))
    XCTAssertTrue(activation.contains("ParetlyActivationChoice.forVisibleUI"))
    XCTAssertTrue(activation.contains("setActivationPolicy(choice.policy)"))
    XCTAssertTrue(activation.contains("ParetlyMainMenu.install()"))
    XCTAssertTrue(activation.contains("guard foreground != showDock else { return }"))

    let window = try text("sources/ParetlySettingsWindow.swift")
    XCTAssertFalse(window.contains("setActivationPolicy("))
    XCTAssertFalse(window.contains("orderFrontRegardless"))
    XCTAssertFalse(window.contains("TransformProcessType"))
    let promote = try XCTUnwrap(window.range(of: "ParetlyWindowActivation.promote()"))
    let install = try XCTUnwrap(window.range(of: "installWindow()"))
    XCTAssertLessThan(promote.lowerBound, install.lowerBound)

    for path in [
      "sources/ParetlyUpdateController.swift",
      "sources/SquirrelApplicationDelegate.swift",
      "sources/ParetlySettingsView.swift",
      "sources/ParetlySettingsWindow.swift",
      "sources/ParetlyAboutWindow.swift"
    ] {
      let source = try text(path)
      XCTAssertFalse(source.contains("setActivationPolicy("), path)
    }
  }

  func testLauncherMessagesTheRunningInputMethodAndDoesNotShowATile() throws {
    let source = try text("launcher/main.swift")
    let posted = try XCTUnwrap(source.range(of: "deliverImmediately: true"))
    let done = try XCTUnwrap(source.range(of: "exit(EXIT_SUCCESS)"))
    XCTAssertLessThan(posted.lowerBound, done.lowerBound)
    XCTAssertTrue(source.contains("ParetlyShowSettingsNotification"))
    XCTAssertTrue(source.contains("activate(from:"))
    XCTAssertTrue(source.contains("activateIgnoringOtherApps"))
    XCTAssertFalse(source.contains("setActivationPolicy(.accessory)"))
    XCTAssertFalse(source.contains("NSWorkspace"))
    XCTAssertFalse(source.contains("/usr/bin/open"))
    XCTAssertFalse(source.contains("process.executableURL = executable"))
    XCTAssertFalse(source.contains("app.run("))
    XCTAssertFalse(source.contains("NSApp.run("))
    // A missing install can still present an alert.
    XCTAssertTrue(source.contains("setActivationPolicy(.regular)"))

    let builder = try text("tools/build-launcher.sh")
    let key = try XCTUnwrap(builder.range(of: "<key>LSUIElement</key>"))
    XCTAssertTrue(builder[key.upperBound...].contains("<true/>"))
    XCTAssertTrue(builder.contains("Launcher must set LSUIElement"))
    XCTAssertFalse(builder.contains("Launcher must not set LSUIElement"))
  }

  private func assertNoSquirrelIdentifier(_ value: String?, label: String) throws {
    let text = try XCTUnwrap(value, label)
    XCTAssertNil(
      text.range(of: "squirrel", options: .caseInsensitive),
      "\(label) still uses a Squirrel identifier: \(text)"
    )
    XCTAssertFalse(text.contains("im.rime"), label)
  }

  private func assertMode(_ mode: [String: Any], id: String, language: String, isDefault: Bool) {
    XCTAssertEqual(mode["TISInputSourceID"] as? String, id)
    XCTAssertEqual(mode["TISIntendedLanguage"] as? String, language)
    XCTAssertEqual(mode["tsInputModeIsVisibleKey"] as? Bool, true)
    XCTAssertEqual(mode["tsInputModePrimaryInScriptKey"] as? Bool, true)
    XCTAssertEqual(mode["tsInputModeDefaultStateKey"] as? Bool, isDefault)
    XCTAssertEqual(mode["tsInputModeMenuIconFileKey"] as? String, ParetlyInputSource.menuIconFile)
    XCTAssertEqual(mode["tsInputModeAlternateMenuIconFileKey"] as? String, ParetlyInputSource.menuIconFile)
    XCTAssertEqual(mode["tsInputModePaletteIconFileKey"] as? String, ParetlyInputSource.menuIconFile)
  }

  private func propertyList(_ relativePath: String) throws -> [String: Any] {
    let data = try Data(contentsOf: repoFile(relativePath))
    let root = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    return try XCTUnwrap(root as? [String: Any])
  }

  private func text(_ relativePath: String) throws -> String {
    try String(contentsOf: repoFile(relativePath), encoding: .utf8)
  }

  private func serialized(_ plist: [String: Any]) -> String {
    guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
          let text = String(data: data, encoding: .utf8) else {
      return ""
    }
    return text
  }

  private func repoFile(_ relativePath: String) -> URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent(relativePath)
  }
}
