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
//  caret that was on the screen where the user is typing, then the pointer
//  or the frontmost window on that screen.

import AppKit

struct ParetlyCaretResolution: Equatable {
  var rect: NSRect
  var lastValid: NSRect?
}

enum ParetlyCaretRect {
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
    let windows = clientWindows.filter { $0.width > 40 && $0.height > 40 }
    if windows.isEmpty {
      return true
    }
    return windows.contains { window in
      window.insetBy(dx: -64, dy: -80).intersects(rect)
    }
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
    if isUsable(client, screens: screens, clientWindows: clientWindows) {
      let caret = normalized(client)
      return ParetlyCaretResolution(rect: caret, lastValid: caret)
    }
    if let lastValid, isUsable(lastValid, screens: screens, clientWindows: []) {
      let typing = typingScreen(screens: screens, mouse: mouse, clientWindows: clientWindows)
      if typing == nil || typing?.intersects(lastValid) == true {
        return ParetlyCaretResolution(rect: normalized(lastValid), lastValid: normalized(lastValid))
      }
    }
    let anchor = fallback(screens: screens, mouse: mouse, clientWindows: clientWindows)
    return ParetlyCaretResolution(rect: anchor, lastValid: lastValid.flatMap { previous in
      isUsable(previous, screens: screens, clientWindows: []) ? normalized(previous) : nil
    })
  }

  /// Largest normal window of the frontmost app that is not this process.
  /// Window-server bounds are top-left origin; the returned rect is AppKit.
  static func frontmostForeignWindowFrame(excludingPID pid: pid_t = ProcessInfo.processInfo.processIdentifier) -> NSRect? {
    guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
      return nil
    }
    let primaryMaxY = NSScreen.screens.map(\.frame.maxY).max() ?? 0
    var frontOwner: pid_t?
    var best: NSRect?
    var bestArea: CGFloat = 0
    for window in info {
      let owner = pidValue(window[kCGWindowOwnerPID as String])
      if owner == 0 || owner == pid { continue }
      let layer = intValue(window[kCGWindowLayer as String])
      if layer != 0 { continue }
      guard let raw = window[kCGWindowBounds as String] as? [String: Any],
            let bounds = cgRect(raw) else {
        continue
      }
      let frame = appKitRect(bounds, primaryMaxY: primaryMaxY)
      let area = frame.width * frame.height
      if area < 80 * 80 { continue }
      if frontOwner == nil {
        frontOwner = owner
      }
      guard let front = frontOwner, front == owner else { continue }
      if area > bestArea {
        bestArea = area
        best = frame
      }
    }
    return best
  }

  static func typingScreen(screens: [NSRect], mouse: NSPoint, clientWindows: [NSRect]) -> NSRect? {
    let windows = clientWindows.filter { $0.width > 40 && $0.height > 40 }
    if let window = windows.max(by: { $0.width * $0.height < $1.width * $1.height }),
       let screen = screens.first(where: { $0.intersects(window) }) {
      return screen
    }
    if let screen = screens.first(where: { $0.contains(mouse) }) {
      return screen
    }
    return nil
  }

  private static func fallback(screens: [NSRect], mouse: NSPoint, clientWindows: [NSRect]) -> NSRect {
    guard let screen = typingScreen(screens: screens, mouse: mouse, clientWindows: clientWindows) ?? screens.first else {
      return NSRect(x: 200, y: 200, width: 1, height: 18)
    }
    let windows = clientWindows.filter { screen.intersects($0) && $0.width > 40 && $0.height > 40 }
    if let window = windows.max(by: { $0.width * $0.height < $1.width * $1.height }) {
      let visible = screen.intersection(window)
      if screen.contains(mouse), visible.insetBy(dx: -30, dy: -30).contains(mouse) {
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

  private static func appKitRect(_ bounds: CGRect, primaryMaxY: CGFloat) -> NSRect {
    NSRect(
      x: bounds.origin.x,
      y: primaryMaxY - bounds.origin.y - bounds.height,
      width: bounds.width,
      height: bounds.height
    )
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
