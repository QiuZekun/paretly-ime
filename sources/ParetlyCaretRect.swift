//
//  ParetlyCaretRect.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  Electron and Chromium (Typora) often answer
//  `attributes(forCharacterIndex:lineHeightRectangle:)` with a zero rect, a
//  NaN, or a rect in window coordinates that never intersects the window.
//  The candidate panel then sits at the corner of the primary screen or
//  off it entirely. A usable caret is kept. Anything else uses the last
//  caret from the same window, then the pointer or the frontmost window.

import AppKit

struct ParetlyClientWindow: Equatable {
  let windowID: Int?
  let ownerPID: pid_t?
  let frame: NSRect
}

struct ParetlyCaretCache: Equatable {
  var rect: NSRect
  let windowID: Int?
  let ownerPID: pid_t?
  let windowFrame: NSRect?
}

private extension ParetlyCaretCache {
  init(rect: NSRect, window: ParetlyClientWindow?) {
    self.init(rect: rect, windowID: window?.windowID, ownerPID: window?.ownerPID, windowFrame: window?.frame)
  }

  // Overlapping windows can both contain the caret. Allow 1pt of rounding
  // per component relative to the window at the last real caret update.
  func matches(_ window: ParetlyClientWindow) -> Bool {
    guard windowID == window.windowID, ownerPID == window.ownerPID,
          let previous = windowFrame else { return false }
    let frame = window.frame
    return abs(previous.origin.x - frame.origin.x) <= 1
      && abs(previous.origin.y - frame.origin.y) <= 1
      && abs(previous.width - frame.width) <= 1
      && abs(previous.height - frame.height) <= 1
  }
}

struct ParetlyCaretResolution: Equatable {
  var rect: NSRect
  var lastValid: NSRect?
}

enum ParetlyCaretRect {
  struct EnvironmentForTesting {
    var screens: [NSRect]
    var mouse: NSPoint
    var clientWindows: [ParetlyClientWindow]
  }

  private static var environmentForTesting: EnvironmentForTesting?

  private static func unidentifiedWindows(_ frames: [NSRect]) -> [ParetlyClientWindow] {
    frames.map { ParetlyClientWindow(windowID: nil, ownerPID: nil, frame: $0) }
  }

  static func withEnvironmentForTesting<T>(
    screens: [NSRect],
    mouse: NSPoint,
    clientWindows: [NSRect],
    _ body: () throws -> T
  ) rethrows -> T {
    try withEnvironmentForTesting(
      screens: screens, mouse: mouse, clientWindows: unidentifiedWindows(clientWindows), body
    )
  }

  // Keep untyped empty window lists on the original NSRect overload.
  @_disfavoredOverload
  static func withEnvironmentForTesting<T>(
    screens: [NSRect],
    mouse: NSPoint,
    clientWindows: [ParetlyClientWindow],
    _ body: () throws -> T
  ) rethrows -> T {
    let previous = environmentForTesting
    environmentForTesting = EnvironmentForTesting(
      screens: screens,
      mouse: mouse,
      clientWindows: clientWindows
    )
    defer { environmentForTesting = previous }
    return try body()
  }

  /// A caret the panel can sit under. Zero, NaN, huge garbage, and a rect
  /// that misses every screen (or every known client window) is not one.
  static func isUsable(_ rect: NSRect, screens: [NSRect], clientWindows: [NSRect]) -> Bool {
    guard rect.origin.x.isFinite, rect.origin.y.isFinite,
          rect.size.width.isFinite, rect.size.height.isFinite else {
      return false
    }
    guard rect.height >= 1, rect.height <= 400, rect.width >= 0, rect.width <= 4000 else {
      return false
    }
    let onScreen = screens.contains { screen in
      let piece = screen.intersection(rect)
      return !piece.isNull && piece.height >= 1
    }
    guard onScreen else { return false }
    let windows = clientWindows.filter(isClientWindow)
    if windows.isEmpty {
      return true
    }
    guard let caretDisplay = caretScreen(for: rect, in: screens) else {
      return false
    }
    return windows.contains { window in
      guard window.insetBy(dx: -64, dy: -80).intersects(rect) else {
        return false
      }
      let piece = caretDisplay.intersection(window)
      return !piece.isNull && piece.width > 0 && piece.height > 0
    }
  }

  /// Resolves the display that owns `rect` using the same priority order as
  /// `SquirrelPanel.screenFrame(for:in:)`:
  /// 1. Prefer a screen that strictly contains `rect.origin`.
  /// 2. Otherwise pick the screen with the largest positive intersection area.
  /// 3. Fall back to a 2pt border match when touching an outer screen edge.
  static func caretScreen(for rect: NSRect, in screens: [NSRect]) -> NSRect? {
    guard rect.origin.x.isFinite, rect.origin.y.isFinite else {
      return nil
    }
    if let exact = screens.first(where: { $0.contains(rect.origin) }) {
      return exact
    }
    let probe = normalized(rect)
    var bestScreen: NSRect?
    var bestArea: CGFloat = 0
    for screen in screens {
      let piece = screen.intersection(probe)
      guard !piece.isNull else { continue }
      let area = piece.width * piece.height
      if area > bestArea {
        bestArea = area
        bestScreen = screen
      }
    }
    if let bestScreen {
      return bestScreen
    }
    let nearMatches = screens.filter { $0.insetBy(dx: -2, dy: -2).contains(rect.origin) }
    if let axisMatch = nearMatches.first(where: {
      ($0.minX <= rect.origin.x && rect.origin.x < $0.maxX)
        || ($0.minY <= rect.origin.y && rect.origin.y < $0.maxY)
    }) {
      return axisMatch
    }
    return nearMatches.first
  }

  static func normalized(_ rect: NSRect) -> NSRect {
    var copy = rect
    if !copy.size.width.isFinite || copy.size.width < 1 {
      copy.size.width = 1
    }
    if !copy.size.height.isFinite || copy.size.height < 1 {
      copy.size.height = 18
    }
    return copy
  }

  static func resolve(
    client: NSRect,
    screens: [NSRect],
    lastValid: NSRect?,
    mouse: NSPoint,
    clientWindows: [NSRect]
  ) -> ParetlyCaretResolution {
    // A bare rect carries no window history. Legacy callers supply a caret
    // for the current window. The panel keeps the full cache across calls.
    let windows = environmentForTesting?.clientWindows ?? unidentifiedWindows(clientWindows)
    let cache = lastValid.map { ParetlyCaretCache(rect: $0, window: frontClientWindow(in: windows)) }
    let result = resolve(client: client, screens: screens, lastValid: cache, mouse: mouse, clientWindows: windows)
    return ParetlyCaretResolution(rect: result.rect, lastValid: result.lastValid?.rect)
  }

  // Preserve type inference for legacy calls with lastValid: nil and clientWindows: [].
  @_disfavoredOverload
  static func resolve(
    client: NSRect,
    screens: [NSRect],
    lastValid: ParetlyCaretCache?,
    mouse: NSPoint,
    clientWindows: [ParetlyClientWindow]
  ) -> (rect: NSRect, lastValid: ParetlyCaretCache?) {
    let screens = environmentForTesting?.screens ?? screens
    let mouse = environmentForTesting?.mouse ?? mouse
    let clientWindows = environmentForTesting?.clientWindows ?? clientWindows
    let frontWindow = frontClientWindow(in: clientWindows)
    let activeFrames = frontWindow.map { [$0.frame] } ?? []
    if isUsable(client, screens: screens, clientWindows: activeFrames) {
      let caret = normalized(client)
      return (caret, ParetlyCaretCache(rect: caret, window: frontWindow))
    }
    if var lastValid, canReuseLastValid(lastValid, screens: screens, mouse: mouse, frontWindow: frontWindow) {
      lastValid.rect = normalized(lastValid.rect)
      return (lastValid.rect, lastValid)
    }
    return (fallback(screens: screens, mouse: mouse, frontWindow: frontWindow?.frame), nil)
  }

  /// CoreGraphics window bounds use the top-left of the primary display
  /// (AppKit origin `(0, 0)`) as `(0, 0)`. Never use `screens.map(\.maxY).max()`,
  /// which shifts coordinates whenever a secondary display sits above the primary.
  static func primaryDisplayHeight(screens: [NSRect]) -> CGFloat {
    if let primary = screens.first(where: { abs($0.origin.x) < 0.5 && abs($0.origin.y) < 0.5 }) {
      return primary.height
    }
    return screens.first?.height ?? 0
  }

  static func appKitRect(_ bounds: CGRect, primaryHeight: CGFloat) -> NSRect {
    NSRect(
      x: bounds.origin.x,
      y: primaryHeight - bounds.origin.y - bounds.height,
      width: bounds.width,
      height: bounds.height
    )
  }

  static func appKitRect(_ bounds: CGRect, screens: [NSRect]) -> NSRect {
    appKitRect(bounds, primaryHeight: primaryDisplayHeight(screens: screens))
  }

  /// All layer-0 normal windows of the frontmost app that is not this process
  /// (preferring `NSWorkspace.shared.frontmostApplication?.processIdentifier`),
  /// ordered front-to-back in AppKit screen coordinates.
  static func frontmostForeignWindows(
    excludingPID pid: pid_t = ProcessInfo.processInfo.processIdentifier
  ) -> [ParetlyClientWindow] {
    if let environmentForTesting {
      return environmentForTesting.clientWindows
    }
    guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
      return []
    }
    let screens = NSScreen.screens.map(\.frame)
    let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
    return foreignWindows(
      from: info,
      screens: screens,
      frontmostPID: frontPID,
      excludingPID: pid
    )
  }

  static func foreignWindowFrames(
    from info: [[String: Any]],
    screens: [NSRect],
    frontmostPID: pid_t?,
    excludingPID pid: pid_t
  ) -> [NSRect] {
    foreignWindows(from: info, screens: screens, frontmostPID: frontmostPID, excludingPID: pid).map(\.frame)
  }

  static func foreignWindows(
    from info: [[String: Any]],
    screens: [NSRect],
    frontmostPID: pid_t?,
    excludingPID pid: pid_t
  ) -> [ParetlyClientWindow] {
    let primaryHeight = primaryDisplayHeight(screens: screens)
    var byOwner: [pid_t: [ParetlyClientWindow]] = [:]
    var firstForeignOwner: pid_t?
    for window in info {
      let owner = pidValue(window[kCGWindowOwnerPID as String])
      if owner == 0 || owner == pid { continue }
      let layer = intValue(window[kCGWindowLayer as String])
      if layer != 0 { continue }
      guard let raw = window[kCGWindowBounds as String] as? [String: Any],
            let bounds = cgRect(raw) else {
        continue
      }
      let frame = appKitRect(bounds, primaryHeight: primaryHeight)
      guard isClientWindow(frame), frame.width * frame.height >= 80 * 80 else {
        continue
      }
      if firstForeignOwner == nil {
        firstForeignOwner = owner
      }
      let windowID = (window[kCGWindowNumber as String] as? NSNumber)?.intValue
      byOwner[owner, default: []].append(ParetlyClientWindow(windowID: windowID, ownerPID: owner, frame: frame))
    }
    if let frontPID = frontmostPID, frontPID != 0, frontPID != pid,
       let windows = byOwner[frontPID] {
      return windows
    }
    if let fallbackOwner = firstForeignOwner, let windows = byOwner[fallbackOwner] {
      return windows
    }
    return []
  }

  static func frontmostForeignWindowFrames(excludingPID pid: pid_t = ProcessInfo.processInfo.processIdentifier) -> [NSRect] {
    frontmostForeignWindows(excludingPID: pid).map(\.frame)
  }

  static func frontmostForeignWindowFrame(excludingPID pid: pid_t = ProcessInfo.processInfo.processIdentifier) -> NSRect? {
    frontmostForeignWindowFrames(excludingPID: pid).first
  }

  static func bestScreen(for window: NSRect, in screens: [NSRect]) -> NSRect? {
    var best: NSRect?
    var bestArea: CGFloat = 0
    for screen in screens {
      let piece = screen.intersection(window)
      guard !piece.isNull else { continue }
      let area = piece.width * piece.height
      if area > bestArea {
        bestArea = area
        best = screen
      }
    }
    return best
  }

  static func typingScreen(screens: [NSRect], mouse: NSPoint, clientWindows: [NSRect]) -> NSRect? {
    if let frontWindow = clientWindows.first(where: isClientWindow),
       let screen = bestScreen(for: frontWindow, in: screens) {
      return screen
    }
    if let screen = screens.first(where: { $0.contains(mouse) }) {
      return screen
    }
    return nil
  }

  private static func isClientWindow(_ frame: NSRect) -> Bool {
    frame.width > 40 && frame.height > 40
  }

  private static func frontClientWindow(in clientWindows: [ParetlyClientWindow]) -> ParetlyClientWindow? {
    clientWindows.first { isClientWindow($0.frame) }
  }

  private static func canReuseLastValid(
    _ lastValid: ParetlyCaretCache,
    screens: [NSRect],
    mouse: NSPoint,
    frontWindow: ParetlyClientWindow?
  ) -> Bool {
    let rect = lastValid.rect
    if let frontWindow {
      guard lastValid.matches(frontWindow) else { return false }
      let frame = frontWindow.frame
      return isUsable(rect, screens: screens, clientWindows: [frame])
        && frame.contains(rect.origin) && frame.intersects(normalized(rect))
    }
    guard isUsable(rect, screens: screens, clientWindows: []) else { return false }
    let typing = typingScreen(screens: screens, mouse: mouse, clientWindows: [])
    return typing?.intersects(rect) ?? true
  }

  private static func fallback(screens: [NSRect], mouse: NSPoint, frontWindow: NSRect?) -> NSRect {
    if let window = frontWindow,
       window.contains(mouse),
       let mouseScreen = screens.first(where: { $0.contains(mouse) }) {
      let piece = mouseScreen.intersection(window)
      if !piece.isNull, piece.width > 0, piece.height > 0 {
        return NSRect(x: mouse.x, y: mouse.y, width: 1, height: 18)
      }
    }
    let activeWindows = frontWindow.map { [$0] } ?? []
    guard let screen = typingScreen(screens: screens, mouse: mouse, clientWindows: activeWindows) ?? screens.first else {
      return NSRect(x: 200, y: 200, width: 1, height: 18)
    }
    if let window = frontWindow, screen.intersects(window) {
      let visible = screen.intersection(window)
      if screen.contains(mouse), visible.contains(mouse) {
        return NSRect(x: mouse.x, y: mouse.y, width: 1, height: 18)
      }
      let x = min(max(visible.midX, screen.minX + 8), max(screen.minX + 8, screen.maxX - 8))
      let y = min(max(visible.maxY - 48, screen.minY + 48), max(screen.minY + 48, screen.maxY - 24))
      return NSRect(x: x, y: y, width: 1, height: 18)
    }
    if screen.contains(mouse) {
      return NSRect(x: mouse.x, y: mouse.y, width: 1, height: 18)
    }
    return NSRect(x: screen.midX, y: screen.midY, width: 1, height: 18)
  }

  private static func cgRect(_ raw: [String: Any]) -> CGRect? {
    guard let x = cgFloatValue(raw["X"]),
          let y = cgFloatValue(raw["Y"]),
          let width = cgFloatValue(raw["Width"]),
          let height = cgFloatValue(raw["Height"]) else {
      return nil
    }
    return CGRect(x: x, y: y, width: width, height: height)
  }

  private static func cgFloatValue(_ value: Any?) -> CGFloat? {
    if let number = value as? CGFloat { return number }
    if let number = value as? Double { return CGFloat(number) }
    if let number = value as? NSNumber { return CGFloat(truncating: number) }
    return nil
  }

  private static func pidValue(_ value: Any?) -> pid_t {
    if let number = value as? pid_t { return number }
    if let number = value as? NSNumber { return pid_t(number.int32Value) }
    return 0
  }

  private static func intValue(_ value: Any?) -> Int {
    if let number = value as? Int { return number }
    if let number = value as? NSNumber { return number.intValue }
    return 0
  }
}
