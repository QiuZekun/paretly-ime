//
//  InputSource.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Foundation
import InputMethodKit

final class SquirrelInstaller {
  enum InputMode: CaseIterable, RawRepresentable {
    static let primary = Self.hans
    case hans
    case hant

    var rawValue: String {
      switch self {
      case .hans: return ParetlyInputSource.modeHans
      case .hant: return ParetlyInputSource.modeHant
      }
    }

    init?(rawValue: String) {
      switch rawValue {
      case ParetlyInputSource.modeHans: self = .hans
      case ParetlyInputSource.modeHant: self = .hant
      default: return nil
      }
    }
  }

  private lazy var inputSources: [String: TISInputSource] = Self.loadInputSources()

  @discardableResult
  func register() -> Bool {
    guard assertConsoleUser(action: "register") else { return false }
    switch ParetlyInputInstall.action(modes: modeStates(), parentEnabled: isParentEnabled()) {
    case .enableWithoutRegister, .leaveAlone:
      print("Input source already registered; not registering again.")
      return true
    case .registerAndEnable:
      break
    }
    let url = SquirrelApp.registrationBundleURL
    guard FileManager.default.fileExists(atPath: url.path) else {
      print("Input method bundle is missing at \(url.path)")
      return false
    }
    let status = TISRegisterInputSource(url as CFURL)
    print("Register \(status == noErr ? "succeeds" : "fails (\(status))") for \(url.path)")
    if status == noErr {
      inputSources = Self.loadInputSources()
    }
    return status == noErr
  }

  /// Enables requested modes, or repairs already-enabled modes when a bundle
  /// replacement leaves them enabled in TIS but missing from the input menu.
  /// When the user already enabled a subset (for example Hans only, with Hant
  /// turned off), only `already` is re-enabled during an all-modes upgrade so
  /// a disabled mode is not turned back on, while an explicit single-mode
  /// request still enables that requested mode.
  @discardableResult
  func enable(modes: [InputMode] = []) -> Bool {
    guard assertConsoleUser(action: "enable") else { return false }
    let requestedIDs = modes.map(\.rawValue)
    if ParetlyInputInstall.action(
      modes: modeStates(),
      parentEnabled: isParentEnabled(),
      requestedModes: requestedIDs
    ) == .leaveAlone {
      print("Input source already selectable; not enabling again.")
      return true
    }
    let already = enabledModes()
    let chosenIDs = ParetlyInputInstall.modesToEnable(
      requested: requestedIDs,
      alreadyEnabled: already.map(\.rawValue)
    )
    let modesToEnable = chosenIDs.compactMap(InputMode.init(rawValue:))
    _ = enableParent()
    var enabledAll = true
    for mode in modesToEnable {
      if !enableSource(id: mode.rawValue) {
        enabledAll = false
      }
    }
    inputSources = Self.loadInputSources()
    return enabledAll && !modesToEnable.isEmpty
  }

  @discardableResult
  func select(mode: InputMode? = nil) -> Bool {
    guard assertConsoleUser(action: "select") else { return false }
    let modeToSelect = mode ?? .primary
    let targetID: String
    switch ParetlyInputInstall.selectAction(target: modeToSelect.rawValue, modes: modeStates()) {
    case .keepSelected(let currentID):
      print("Already selected \(currentID)")
      return true
    case .select(let existingID):
      targetID = existingID
    case .enableAndSelect(let idToEnable):
      if let modeToEnable = InputMode(rawValue: idToEnable) {
        _ = enable(modes: [modeToEnable])
      }
      targetID = idToEnable
    case .repairExistingAndSelect(let existingID):
      _ = enable()
      targetID = existingID
    }
    return selectSource(id: targetID)
  }

  private func selectSource(id: String) -> Bool {
    guard let inputSource = inputSources[id] else {
      print("Input source not found: \(id)")
      return false
    }
    let enabled = getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled) ?? false
    let selectable = getBool(for: inputSource, key: kTISPropertyInputSourceIsSelectCapable) ?? false
    let selected = getBool(for: inputSource, key: kTISPropertyInputSourceIsSelected) ?? false
    if !enabled {
      print("Cannot select \(id): not enabled")
      return false
    }
    if !selectable {
      print("Cannot select \(id): not selectable")
      return false
    }
    if selected {
      print("Already selected \(id)")
      return true
    }
    let error = TISSelectInputSource(inputSource)
    print("Selection \(error == noErr ? "succeeds" : "fails (\(error))") for input source: \(id)")
    return error == noErr
  }

  @discardableResult
  func disable(modes: [InputMode] = []) -> Bool {
    guard assertConsoleUser(action: "disable") else { return false }
    let modesToDisable = modes.isEmpty ? InputMode.allCases : modes
    var sawOne = false
    for mode in modesToDisable {
      guard let inputSource = inputSources[mode.rawValue] else {
        print("Input source not found: \(mode.rawValue)")
        continue
      }
      sawOne = true
      if getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled) == true {
        let error = TISDisableInputSource(inputSource)
        print("Disable \(error == noErr ? "succeeds" : "fails (\(error))") for input source: \(mode.rawValue)")
      }
    }
    return sawOne || modesToDisable.isEmpty
  }

  func enabledModes() -> [InputMode] {
    InputMode.allCases.filter { mode in
      guard let inputSource = inputSources[mode.rawValue] else { return false }
      return getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled) == true
    }
  }

  private func modeStates() -> [ParetlyInputModeState] {
    ParetlyInputSource.modes.map { id in
      guard let source = inputSources[id] else {
        return ParetlyInputModeState(id: id, registered: false, enabled: false, selectable: false, selected: false)
      }
      return ParetlyInputModeState(
        id: id,
        registered: true,
        enabled: getBool(for: source, key: kTISPropertyInputSourceIsEnabled) ?? false,
        selectable: getBool(for: source, key: kTISPropertyInputSourceIsSelectCapable) ?? false,
        selected: getBool(for: source, key: kTISPropertyInputSourceIsSelected) ?? false
      )
    }
  }

  private func isParentEnabled() -> Bool {
    guard let parent = inputSources[ParetlyInputSource.bundleIdentifier] else {
      return false
    }
    return getBool(for: parent, key: kTISPropertyInputSourceIsEnabled) ?? false
  }

  private func enableParent() -> Bool {
    enableSource(id: ParetlyInputSource.bundleIdentifier)
  }

  private func enableSource(id: String) -> Bool {
    guard let inputSource = inputSources[id] else {
      print("Input source not found: \(id). Run --register-input-source as the logged-in user first.")
      return false
    }
    // Call even when the enabled bit is already set. After a forced quit the
    // bit can stay true while the menu bar will not offer the source.
    let error = TISEnableInputSource(inputSource)
    print("Enable \(error == noErr ? "succeeds" : "fails (\(error))") for input source: \(id)")
    return error == noErr
  }

  private func assertConsoleUser(action: String) -> Bool {
    if geteuid() == 0 {
      print("Refusing to \(action) the input source as root. TIS updates the current user, and root is not the logged-in console user. Run this command in that user's GUI session, without sudo.")
      return false
    }
    return true
  }

  private func getBool(for inputSource: TISInputSource, key: CFString!) -> Bool? {
    let enabledRef = TISGetInputSourceProperty(inputSource, key)
    guard let enabled = unsafeBitCast(enabledRef, to: CFBoolean?.self) else { return nil }
    return CFBooleanGetValue(enabled)
  }

  private static func loadInputSources() -> [String: TISInputSource] {
    var inputSources = [String: TISInputSource]()
    let sourceList = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    for inputSource in sourceList {
      let sourceIDRef = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID)
      guard let sourceID = unsafeBitCast(sourceIDRef, to: CFString?.self) as String? else { continue }
      inputSources[sourceID] = inputSource
    }
    return inputSources
  }
}
