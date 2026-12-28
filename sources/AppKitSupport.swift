//
//  AppKitSupport.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  Small AppKit helpers that used to live next to the librime bridging
//  code. The candidate-panel tests compile this file; they do not compile
//  librime.

import AppKit
import Carbon
import CoreServices
import Darwin

enum ParetlyRimePaths {
  static let defaultUserDirectory: URL = {
    if let pwuid = getpwuid(getuid()) {
      return URL(
        fileURLWithFileSystemRepresentation: pwuid.pointee.pw_dir,
        isDirectory: true,
        relativeTo: nil
      ).appending(components: "Library", "Rime")
    }
    if let library = try? FileManager.default.url(
      for: .libraryDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    ) {
      return library.appendingPathComponent("Rime", isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Rime", isDirectory: true)
  }()

  /// Copies `SharedSupport/lua/lunar.db` into `~/Library/Rime/lua/lunar.db`
  /// when the bundled file exists and the user file does not, so Rime ICE's
  /// lunar date translator (`N20261228`) works out of the box without ever
  /// overwriting an existing user file or symlink.
  @discardableResult
  static func installBundledLunarDatabaseIfNeeded(
    sharedSupportDirectory: URL,
    userDirectory: URL,
    fileManager: FileManager = .default
  ) -> Bool {
    let source = sharedSupportDirectory
      .appendingPathComponent("lua", isDirectory: true)
      .appendingPathComponent("lunar.db")
    var sourceIsDir: ObjCBool = false
    guard fileManager.fileExists(atPath: source.path, isDirectory: &sourceIsDir),
          !sourceIsDir.boolValue else {
      return false
    }
    let userLuaDir = userDirectory.appendingPathComponent("lua", isDirectory: true)
    let destination = userLuaDir.appendingPathComponent("lunar.db")
    var destStat = stat()
    if lstat(destination.path, &destStat) == 0 || fileManager.fileExists(atPath: destination.path) {
      return false
    }
    do {
      try fileManager.createDirectory(at: userLuaDir, withIntermediateDirectories: true)
      if lstat(destination.path, &destStat) == 0 || fileManager.fileExists(atPath: destination.path) {
        return false
      }
      try fileManager.copyItem(at: source, to: destination)
      return true
    } catch {
      return false
    }
  }
}

enum ParetlySettingsBridge {
  static var deploy: () -> Bool = { false }
  static var detachCandidatePanelFromSettings: () -> Void = {}
}

infix operator ?= : AssignmentPrecedence
// swiftlint:disable:next operator_whitespace
func ?=<T>(left: inout T, right: T?) {
  if let right = right {
    left = right
  }
}
// swiftlint:disable:next operator_whitespace
func ?=<T>(left: inout T?, right: T?) {
  if let right = right {
    left = right
  }
}

extension NSRange {
  static let empty = NSRange(location: NSNotFound, length: 0)
}

/// What the settings try-field must drop when librime is redeployed.
///
/// `RimeFinalize` destroys every session. The old id can still pass
/// `find_session` (the id is reused, or the session is findable but has no
/// menu). A matching `schemaId` then skips the theme read that decides
/// inline preedit, and the candidate panel never opens again. `active` stays
/// as it was so a field that is still editing shows the panel on the next
/// key without another `becomeFirstResponder`.
struct ParetlyTryTypingDeployState: Equatable {
  var hasSession: Bool
  var schemaId: String
  var inlinePreedit: Bool
  var active: Bool

  func cleared() -> Self {
    var copy = self
    copy.hasSession = false
    copy.schemaId = ""
    copy.inlinePreedit = true
    return copy
  }
}

/// Menu bar while Settings, About, or the update UI is on screen.
/// `.regular` is what puts Paretly's menus at the top left. `.accessory`
/// is the input method again: no Dock tile left behind after the window closes.
enum ParetlyActivationChoice: Equatable {
  case accessory
  case regular

  static func forVisibleUI(settings: Bool, about: Bool, update: Bool) -> Self {
    if settings || about || update {
      return .regular
    }
    return .accessory
  }

  var policy: NSApplication.ActivationPolicy {
    switch self {
    case .accessory:
      return .accessory
    case .regular:
      return .regular
    }
  }
}

/// Real process exit (installer `--quit`, logout). A menu Quit only closes
/// Settings and must not set this.
enum ParetlyTermination {
  static var allowExit = false

  static let notificationName = Notification.Name("ParetlyTerminateNotification")

  static func requestExit() {
    allowExit = true
    NSApp.terminate(nil)
  }

  /// Logout, restart, and shutdown must still quit the input method.
  static func systemIsEndingSession(_ event: NSAppleEventDescriptor?) -> Bool {
    guard let event else { return false }
    let reason = event.attributeDescriptor(forKeyword: AEKeyword(quitReason))?.enumCodeValue
    return reason == logOut || reason == reallyLogOut || reason == restart || reason == shutDown
  }

  // 'why?' 'logo' 'rlgo' 'rest' 'shut'
  private static let quitReason: OSType = 0x7768793F
  private static let logOut: OSType = 0x6C6F676F
  private static let reallyLogOut: OSType = 0x726C676F
  private static let restart: OSType = 0x72657374
  private static let shutDown: OSType = 0x73687574
}

/// Settings menu bar. Targets that need the app controllers are closures so
/// layout tests can build the menu without those types.
final class ParetlyMenuActions: NSObject {
  static let shared = ParetlyMenuActions()

  var onSettings: (() -> Void)?
  var onUpdates: (() -> Void)?
  var onCloseSettings: (() -> Void)?

  /// Settings menu bar and the input menu both land here. The target is this
  /// object, not the responder chain: an input method is an accessory app and
  /// the chain does not reach the input controller from the menu bar.
  @objc func showAbout(_ sender: Any?) {
    ParetlyAboutController.shared.present()
  }
  @objc func showSettings(_ sender: Any?) { onSettings?() }
  @objc func checkForUpdates(_ sender: Any?) { onUpdates?() }

  /// Closes Paretly's windows. Does not terminate the input method.
  @objc func closeSettings(_ sender: Any?) { onCloseSettings?() }
}

enum ParetlyMainMenu {
  static func install() {
    // `NSApp` is nil until the shared application exists. A unit test, and
    // the input method before `applicationWillFinishLaunching`, both hit
    // that. `NSApplication.shared` creates it and fills `NSApp`.
    let app = NSApplication.shared
    let menu = make()
    app.mainMenu = menu
    app.windowsMenu = menu.items.first { $0.submenu != nil && $0.title == menuTitle("Window") }?.submenu
  }

  static func make() -> NSMenu {
    _ = NSApplication.shared
    let menu = NSMenu()
    menu.addItem(topItem("Paretly", submenu: appMenu()))
    menu.addItem(topItem("Edit", submenu: editMenu()))
    menu.addItem(topItem("Window", submenu: windowMenu()))
    return menu
  }

  private static func appMenu() -> NSMenu {
    let menu = NSMenu(title: menuTitle("Paretly"))
    menu.addItem(item("About Paretly", action: #selector(ParetlyMenuActions.showAbout(_:)), key: "", modifiers: []))
    menu.addItem(.separator())
    menu.addItem(item("Settings…", action: #selector(ParetlyMenuActions.showSettings(_:)), key: ",", modifiers: [.command]))
    menu.addItem(item("Check for Updates…", action: #selector(ParetlyMenuActions.checkForUpdates(_:)), key: "", modifiers: []))
    menu.addItem(.separator())
    let app = NSApplication.shared
    menu.addItem(item("Hide Paretly", action: #selector(NSApplication.hide(_:)), key: "h", modifiers: [.command], target: app))
    menu.addItem(item("Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), key: "h", modifiers: [.command, .option], target: app))
    menu.addItem(item("Show All", action: #selector(NSApplication.unhideAllApplications(_:)), key: "", modifiers: [], target: app))
    menu.addItem(.separator())
    let close = item("Close Settings", action: #selector(ParetlyMenuActions.closeSettings(_:)), key: "q", modifiers: [.command])
    menu.addItem(close)
    return menu
  }

  private static func editMenu() -> NSMenu {
    let menu = NSMenu(title: menuTitle("Edit"))
    menu.addItem(item("Undo", action: Selector(("undo:")), key: "z", modifiers: [.command], target: nil))
    menu.addItem(item("Redo", action: Selector(("redo:")), key: "z", modifiers: [.command, .shift], target: nil))
    menu.addItem(.separator())
    menu.addItem(item("Cut", action: Selector(("cut:")), key: "x", modifiers: [.command], target: nil))
    menu.addItem(item("Copy", action: Selector(("copy:")), key: "c", modifiers: [.command], target: nil))
    menu.addItem(item("Paste", action: Selector(("paste:")), key: "v", modifiers: [.command], target: nil))
    menu.addItem(item("Select All", action: Selector(("selectAll:")), key: "a", modifiers: [.command], target: nil))
    return menu
  }

  private static func windowMenu() -> NSMenu {
    let menu = NSMenu(title: menuTitle("Window"))
    menu.addItem(item("Minimize", action: #selector(NSWindow.performMiniaturize(_:)), key: "m", modifiers: [.command], target: nil))
    menu.addItem(item("Close", action: #selector(NSWindow.performClose(_:)), key: "w", modifiers: [.command], target: nil))
    return menu
  }

  private static func topItem(_ title: String, submenu: NSMenu) -> NSMenuItem {
    let item = NSMenuItem(title: menuTitle(title), action: nil, keyEquivalent: "")
    item.submenu = submenu
    return item
  }

  private static func item(
    _ title: String,
    action: Selector,
    key: String,
    modifiers: NSEvent.ModifierFlags,
    target: AnyObject? = ParetlyMenuActions.shared
  ) -> NSMenuItem {
    let item = NSMenuItem(title: menuTitle(title), action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    item.target = target
    return item
  }

  private static func menuTitle(_ key: String) -> String {
    NSLocalizedString(key, comment: "Menu")
  }
}

/// Input-source menu. Every item has an explicit target. A nil target would
/// walk the responder chain, which does not include the input controller
/// while Paretly is an accessory app.
enum ParetlyInputMenuItems {
  static func menu(target: AnyObject, action: (ParetlyMenuAction) -> Selector) -> NSMenu {
    let menu = NSMenu(title: NSLocalizedString("Paretly", comment: "Menu title"))
    for entry in ParetlyInputMenu.entries {
      switch entry {
      case .separator:
        menu.addItem(.separator())
      case .item(let spec):
        menu.addItem(make(spec, target: target, action: action(spec.action)))
      }
    }
    return menu
  }

  static func make(_ spec: ParetlyMenuItemSpec, target: AnyObject, action: Selector) -> NSMenuItem {
    let item = NSMenuItem(
      title: NSLocalizedString(spec.titleKey, comment: "Menu item"),
      action: action,
      keyEquivalent: spec.keyEquivalent
    )
    item.target = target
    if spec.usesControlOption {
      item.keyEquivalentModifierMask = [.control, .option]
    }
    return item
  }
}

enum ParetlyAppIcon {
  static var image: NSImage? {
    let app = NSApplication.shared
    if let icon = app.applicationIconImage, icon.size.width > 1, icon.size.height > 1 {
      return icon
    }
    return NSImage(named: NSImage.applicationIconName)
  }
}

enum ParetlyWindowActivation {
  struct Occupancy {
    var settings: NSWindow?
    var about: NSWindow?
    var update: Bool
  }

  /// The app delegate fills this with the Settings window, the About window,
  /// and the update panel. Empty until then, so a test that never opens those
  /// windows does not keep a Dock tile.
  static var occupancy: () -> Occupancy = {
    Occupancy(settings: nil, about: nil, update: false)
  }

  /// True after this process has been transformed to a foreground app.
  /// The transform keeps a single Dock tile. `setActivationPolicy` is what
  /// gives that foreground app Paretly's menu bar, and `.accessory` on the
  /// way out drops the tile again.
  private static var foreground = false
  private static var showGeneration = 0
  private static let runningUnderTests = {
    let env = ProcessInfo.processInfo.environment
    return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
  }()
  /// Windows the user closed during `show`. A follow-up pass must not treat
  /// "not visible yet" the same way: the activation-policy change orders a
  /// brand-new window out, and bailing there is why About never appeared.
  private static var closedIDs: Set<ObjectIdentifier> = []

  static func show(_ window: NSWindow?) {
    guard let window else { return }
    closedIDs.remove(ObjectIdentifier(window))
    promote()
    // TransformProcessType is applied by the window server after this turn.
    // A single makeKeyAndOrderFront before that lands behind the app that
    // opened the launcher, or is ordered out by the policy change. Repeat
    // once the type has changed, and once more after the launcher has exited.
    let generation = nextShow()
    bringToFront(window, restoreMiniaturized: true)
    DispatchQueue.main.async {
      guard generation == showGeneration else { return }
      bringToFront(window, restoreMiniaturized: false)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
      guard generation == showGeneration else { return }
      bringToFront(window, restoreMiniaturized: false)
    }
  }

  static func noteClosed(_ window: NSWindow?) {
    guard let window else { return }
    closedIDs.insert(ObjectIdentifier(window))
  }

  private static func nextShow() -> Int {
    showGeneration += 1
    return showGeneration
  }

  /// One Dock tile while a window or update panel is on screen.
  /// Call this before the window is created. A window created while the
  /// process is still an agent registers a tile of its own.
  static func promote() {
    apply(.regular)
  }

  /// The closing window is still visible from `windowWillClose`, so callers
  /// pass it and it is left out of the count. Hide on the next turn so the
  /// transform does not overlap the Dock's show animation.
  static func sync(ignoring closing: NSWindow? = nil) {
    let current = occupancy()
    apply(ParetlyActivationChoice.forVisibleUI(
      settings: occupiesDock(current.settings, ignoring: closing),
      about: occupiesDock(current.about, ignoring: closing),
      update: current.update
    ))
  }

  private static func occupiesDock(_ window: NSWindow?, ignoring: NSWindow?) -> Bool {
    guard let window, window !== ignoring else { return false }
    return window.isVisible || window.isMiniaturized
  }

  private static func apply(_ choice: ParetlyActivationChoice) {
    let showDock = choice == .regular
    if showDock {
      ParetlyMainMenu.install()
    }
    guard foreground != showDock else { return }
    // xctest is already a regular app. Transforming it to an accessory on
    // window close hides every later test window. The input method process
    // is the one that has to change policy.
    if Self.runningUnderTests {
      foreground = showDock
      return
    }
    var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: UInt32(kCurrentProcess))
    let state = ProcessApplicationTransformState(
      showDock ? kProcessTransformToForegroundApplication : kProcessTransformToUIElementApplication
    )
    // Replaces the process type. A second call with the same type is skipped
    // above; repeating a policy change is what leaves the extra tile.
    // The activation policy is changed once in the same transition: `.regular`
    // while a window is open so the menu bar is Paretly's, `.accessory` when
    // the last window closes so the Dock tile does not stay.
    guard TransformProcessType(&psn, state) == 0 else { return }
    foreground = showDock
    _ = NSApp.setActivationPolicy(choice.policy)
  }

  private static func bringToFront(_ window: NSWindow, restoreMiniaturized: Bool) {
    if closedIDs.contains(ObjectIdentifier(window)) { return }
    activateIgnoringOtherApps()
    if restoreMiniaturized && window.isMiniaturized {
      window.deminiaturize(nil)
    } else if window.isMiniaturized {
      // A later pass must not undo a minimize the user just did.
      return
    }
    // A window the policy change ordered out is not miniaturized; order it
    // front again even though the first pass already ran.
    window.makeKeyAndOrderFront(nil)
    if !window.isVisible {
      window.orderFrontRegardless()
    }
  }

  /// `NSApp.activate()` on macOS 14+ does not come forward while another app
  /// is active (`activate(options:)` is not the replacement; the no-argument
  /// method only requests activation). `ignoringOtherApps` still raises the
  /// process. The launcher also calls `activate(from:)` so the request is
  /// allowed.
  static func activateIgnoringOtherApps() {
    let app = NSApplication.shared
    _ = NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    app.activate(ignoringOtherApps: true)
  }
}

extension NSPoint {
  static func += (lhs: inout Self, rhs: Self) {
    lhs.x += rhs.x
    lhs.y += rhs.y
  }
  static func - (lhs: Self, rhs: Self) -> Self {
    Self.init(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
  }
  static func -= (lhs: inout Self, rhs: Self) {
    lhs.x -= rhs.x
    lhs.y -= rhs.y
  }
  static func * (lhs: Self, rhs: CGFloat) -> Self {
    Self.init(x: lhs.x * rhs, y: lhs.y * rhs)
  }
  static func / (lhs: Self, rhs: CGFloat) -> Self {
    Self.init(x: lhs.x / rhs, y: lhs.y / rhs)
  }
  var length: CGFloat {
    sqrt(pow(self.x, 2) + pow(self.y, 2))
  }
}
