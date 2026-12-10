//
//  ParetlyPanelAndTryFieldTests.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.

import AppKit
import SwiftUI
import XCTest

final class ParetlyCandidatePanelTests: XCTestCase {
  private var windows: [NSWindow] = []

  override func tearDown() {
    for window in windows {
      window.orderOut(nil)
    }
    windows.removeAll()
    super.tearDown()
  }

  func testPanelStaysOnScreenWhenTheAppIsInactive() {
    let panel = track(SquirrelPanel(position: NSRect(x: 80, y: 80, width: 40, height: 20)))
    assertReadyForAnotherApp(panel)

    let parent = track(NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 420, height: 280),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    ))
    panel.anchorAbove(parent)
    XCTAssertIdentical(panel.parent, parent)
    // A child window cannot use a level above its parent. AppKit clamps it
    // to the settings window's level; ordering above is what keeps it on top.
    XCTAssertEqual(panel.level, parent.level)
    XCTAssertFalse(panel.hidesOnDeactivate)
    XCTAssertFalse(panel.isFloatingPanel)
    XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
    XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    XCTAssertEqual(parent.childWindows?.filter { $0 === panel }.count, 1)

    panel.anchorAbove(parent)
    XCTAssertEqual(parent.childWindows?.filter { $0 === panel }.count, 1)
    XCTAssertFalse(panel.hidesOnDeactivate)

    panel.releaseAnchor()
    assertReadyForAnotherApp(panel)
    XCTAssertNil(panel.parent)
    XCTAssertFalse(parent.childWindows?.contains { $0 === panel } ?? false)

    panel.hide()
    assertReadyForAnotherApp(panel)
    XCTAssertFalse(panel.isVisible)

    if let screen = NSScreen.main {
      panel.position = NSRect(x: screen.frame.midX, y: screen.frame.midY, width: 1, height: 16)
    }
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你"],
      comments: [""],
      labels: ["1"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    assertShownForAnotherApp(panel)
    XCTAssertNil(panel.parent)
    XCTAssertTrue(panel.isVisible)

    panel.show(status: "Paretly")
    assertShownForAnotherApp(panel)
    panel.hide()
    assertReadyForAnotherApp(panel)
    XCTAssertFalse(panel.isVisible)
  }

  func testTryFieldPanelReturnsAfterDeployAndKeepsARoundedBacking() {
    let settings = track(NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 420, height: 280),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    ))
    let panel = track(SquirrelPanel(position: NSRect(x: 80, y: 80, width: 40, height: 20)))

    // Apply & Deploy, and the input-menu Deploy, can run more than once.
    // Each pass orders the panel out while the try-field still needs it.
    for _ in 0..<2 {
      panel.orderOut(nil)
      XCTAssertFalse(panel.isVisible)
      panel.reclaimForTryField(above: settings)
      showCandidates(panel)
      XCTAssertTrue(panel.isVisible)
      XCTAssertIdentical(panel.parent, settings)
      XCTAssertEqual(panel.level, settings.level)
      XCTAssertFalse(panel.hidesOnDeactivate)
      XCTAssertFalse(panel.isFloatingPanel)
      XCTAssertEqual(settings.childWindows?.filter { $0 === panel }.count, 1)
      assertNoRectangularPlate(panel, anchored: true)
    }

    panel.releaseAnchor()
    showCandidates(panel)
    XCTAssertNil(panel.parent)
    XCTAssertFalse(settings.childWindows?.contains { $0 === panel } ?? false)
    XCTAssertTrue(panel.isVisible)
    XCTAssertFalse(panel.hasShadow)
    XCTAssertFalse(panel.hidesOnDeactivate)
    assertNoRectangularPlate(panel, anchored: false)

    panel.hide()
    assertReadyForAnotherApp(panel)
    XCTAssertFalse(panel.isVisible)
  }

  func testRoundedBubbleCornersAreTransparent() {
    let panel = track(SquirrelPanel(position: NSRect(x: 40, y: 40, width: 20, height: 20)))
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)
    showCandidates(panel)
    assertClearCorners(panel)

    let settings = track(NSWindow(
      contentRect: NSRect(x: 80, y: 80, width: 420, height: 280),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    ))
    panel.reclaimForTryField(above: settings)
    showCandidates(panel)
    XCTAssertIdentical(panel.parent, settings)
    assertClearCorners(panel)
    panel.hide()
  }

  func testDeployClearsTheTryFieldSessionWithoutClosingTheField() {
    let editing = ParetlyTryTypingDeployState(
      hasSession: true,
      schemaId: "luna_pinyin",
      inlinePreedit: false,
      active: true
    )
    XCTAssertEqual(
      editing.cleared(),
      ParetlyTryTypingDeployState(hasSession: false, schemaId: "", inlinePreedit: true, active: true)
    )

    let idle = ParetlyTryTypingDeployState(
      hasSession: true,
      schemaId: "luna_pinyin",
      inlinePreedit: true,
      active: false
    )
    let cleared = idle.cleared()
    XCTAssertFalse(cleared.hasSession)
    XCTAssertEqual(cleared.schemaId, "")
    XCTAssertFalse(cleared.active)
  }

  /// Level while the panel is not ordered in. A normal test host can drop
  /// `CGShieldingWindowLevel` once the window is on screen; the input method
  /// process does not. Hide-on-deactivate is checked either way.
  private func assertReadyForAnotherApp(_ panel: SquirrelPanel, file: StaticString = #filePath, line: UInt = #line) {
    assertShownForAnotherApp(panel, file: file, line: line)
    XCTAssertEqual(panel.level.rawValue, Int(CGShieldingWindowLevel()), file: file, line: line)
  }

  private func showCandidates(_ panel: SquirrelPanel) {
    if let screen = NSScreen.main {
      panel.position = NSRect(x: screen.frame.midX, y: screen.frame.midY, width: 1, height: 16)
    }
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你"],
      comments: [""],
      labels: ["1"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
  }

  private func assertNoRectangularPlate(_ panel: SquirrelPanel, anchored: Bool, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(panel.isOpaque, file: file, line: line)
    XCTAssertFalse(panel.styleMask.contains(.titled), file: file, line: line)
    XCTAssertFalse(panel.styleMask.contains(.hudWindow), file: file, line: line)
    let alpha = panel.backgroundColor?.alphaComponent ?? 1
    XCTAssertEqual(alpha, 0, accuracy: 0.001, file: file, line: line)
    let content = panel.contentView
    XCTAssertTrue(content?.wantsLayer ?? false, file: file, line: line)
    XCTAssertFalse(content?.layer?.isOpaque ?? true, file: file, line: line)
    XCTAssertFalse(panel.hasShadow, "the window shadow is a rectangle around the bubble", file: file, line: line)
    XCTAssertEqual(content?.layer?.shadowOpacity ?? 1, Float(0), file: file, line: line)
    XCTAssertNil(content?.layer?.shadowPath, file: file, line: line)
    XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel), file: file, line: line)
    XCTAssertFalse(panel.styleMask.contains(.utilityWindow), file: file, line: line)
    let effects = content?.subviews.compactMap { $0 as? NSVisualEffectView } ?? []
    XCTAssertTrue(effects.isEmpty, "the HUD plate is a rectangle behind the bubble", file: file, line: line)
    _ = anchored
  }

  private func assertClearCorners(_ panel: SquirrelPanel, file: StaticString = #filePath, line: UInt = #line) {
    guard let content = panel.contentView, let bubble = findBubble(in: content) else {
      XCTFail("missing candidate bubble", file: file, line: line)
      return
    }
    content.layoutSubtreeIfNeeded()
    guard let shape = bubble.layer?.sublayers?.compactMap({ $0 as? CAShapeLayer }).first(where: { $0.path != nil && $0.fillColor != nil }),
          let path = shape.path, let fill = shape.fillColor else {
      XCTFail("bubble did not draw a filled shape", file: file, line: line)
      return
    }
    guard let image = bitmap(of: bubble.bounds, path: path, fill: fill) else {
      XCTFail("could not rasterize the bubble", file: file, line: line)
      return
    }
    assertRoundedBitmap(image, file: file, line: line)
    guard let mask = content.layer?.mask as? CAShapeLayer, let maskPath = mask.path else {
      XCTFail("content view is not clipped to the rounded shape", file: file, line: line)
      return
    }
    let bounds = content.bounds
    XCTAssertTrue(maskPath.contains(CGPoint(x: bounds.midX, y: bounds.midY)), "mask hid the bubble", file: file, line: line)
    for point in [
      CGPoint(x: 1, y: 1),
      CGPoint(x: bounds.maxX - 1, y: 1),
      CGPoint(x: 1, y: bounds.maxY - 1),
      CGPoint(x: bounds.maxX - 1, y: bounds.maxY - 1)
    ] {
      XCTAssertFalse(maskPath.contains(point), "corner \(point) is inside the square frame", file: file, line: line)
    }
  }

  private func assertRoundedBitmap(_ image: NSBitmapImageRep, file: StaticString, line: UInt) {
    let width = image.pixelsWide
    let height = image.pixelsHigh
    XCTAssertGreaterThan(width, 8, file: file, line: line)
    XCTAssertGreaterThan(height, 8, file: file, line: line)
    guard width > 8, height > 8 else { return }
    for (x, y) in [(1, 1), (width - 2, 1), (1, height - 2), (width - 2, height - 2)] {
      let alpha = image.colorAt(x: x, y: y)?.alphaComponent ?? 0
      XCTAssertEqual(alpha, 0, accuracy: 0.05, "corner \(x),\(y) is a square frame", file: file, line: line)
    }
    let center = image.colorAt(x: width / 2, y: height / 2)
    XCTAssertGreaterThan(center?.alphaComponent ?? 0, 0.5, "the rounded fill should still be visible", file: file, line: line)
  }

  private func bitmap(of bounds: CGRect, path: CGPath, fill: CGColor) -> NSBitmapImageRep? {
    guard bounds.width > 2, bounds.height > 2 else { return nil }
    let pixelsWide = max(1, Int(bounds.width.rounded(.up)))
    let pixelsHigh = max(1, Int(bounds.height.rounded(.up)))
    guard let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: pixelsWide,
      pixelsHigh: pixelsHigh,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ) else { return nil }
    rep.size = bounds.size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = graphics
    let ctx = graphics.cgContext
    ctx.clear(CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height))
    ctx.setFillColor(fill)
    ctx.addPath(path)
    ctx.fillPath()
    return rep
  }

  private func findBubble(in view: NSView) -> SquirrelView? {
    if let bubble = view as? SquirrelView {
      return bubble
    }
    for child in view.subviews {
      if let found = findBubble(in: child) {
        return found
      }
    }
    return nil
  }

  private func assertShownForAnotherApp(_ panel: SquirrelPanel, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(panel.hidesOnDeactivate, "candidates hide whenever Paretly is not the active app", file: file, line: line)
    XCTAssertFalse(panel.isFloatingPanel, file: file, line: line)
    XCTAssertNil(panel.parent, file: file, line: line)
    XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces), file: file, line: line)
    XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary), file: file, line: line)
    XCTAssertFalse(panel.collectionBehavior.contains(.moveToActiveSpace), file: file, line: line)
  }

  private func track<Window: NSWindow>(_ window: Window) -> Window {
    windows.append(window)
    return window
  }
}

final class ParetlyTryFieldLayoutTests: XCTestCase {
  func testPreferredSizeIsACompactSingleLine() {
    XCTAssertEqual(ParetlyTryField.preferredHeight, 24)
    XCTAssertGreaterThanOrEqual(ParetlyTryField.preferredWidth, 172)
    XCTAssertLessThanOrEqual(ParetlyTryField.preferredWidth, 180)
  }

  func testFittingSizeRejectsATallProposal() {
    let proposed = ParetlyTryField.fittingSize(for: ProposedViewSize(width: 176, height: 360))
    XCTAssertEqual(proposed, CGSize(width: 176, height: 24))

    let unspecified = ParetlyTryField.fittingSize(for: .unspecified)
    XCTAssertEqual(unspecified, CGSize(width: ParetlyTryField.preferredWidth, height: 24))

    let unbounded = ParetlyTryField.fittingSize(for: ProposedViewSize(width: .infinity, height: .infinity))
    XCTAssertEqual(unbounded, CGSize(width: ParetlyTryField.preferredWidth, height: 24))
  }

  func testBoxKeepsASingleLineAndDoesNotClipText() throws {
    let box = ParetlyTryFieldBox(frame: .zero)
    XCTAssertEqual(box.intrinsicContentSize.height, 24)
    XCTAssertEqual(box.intrinsicContentSize.width, ParetlyTryField.preferredWidth)
    XCTAssertEqual(box.contentHuggingPriority(for: .vertical), .required)
    XCTAssertEqual(box.contentCompressionResistancePriority(for: .vertical), .required)
    XCTAssertEqual(box.textView.textContainer?.maximumNumberOfLines, 1)

    box.frame = NSRect(x: 0, y: 0, width: ParetlyTryField.preferredWidth, height: ParetlyTryField.preferredHeight)
    box.layoutSubtreeIfNeeded()

    let font = try XCTUnwrap(box.textView.font)
    let line = ceil(font.ascender - font.descender + font.leading)
    let inset = box.textView.textContainerInset
    let usable = box.textView.bounds.height - inset.height * 2
    XCTAssertGreaterThanOrEqual(usable, line)
    XCTAssertTrue(box.bounds.contains(box.textView.frame))
    XCTAssertGreaterThan(box.textView.frame.height, 0)
    XCTAssertLessThanOrEqual(box.textView.frame.maxY, box.bounds.maxY + 0.5)

    let padding = (box.textView.textContainer?.lineFragmentPadding ?? 0) + inset.width
    let contentWidth = box.textView.bounds.width - padding * 2
    for placeholder in ["Type to try it~", "打字试试看效果~", "打字試試看效果~"] {
      let width = (placeholder as NSString).size(withAttributes: [.font: font]).width
      XCTAssertLessThan(width, contentWidth, placeholder)
    }
  }

  func testHostingViewDoesNotStretchTheFieldVertically() throws {
    let host = NSHostingView(rootView: TryFieldHeightProbe())
    host.frame = NSRect(x: 0, y: 0, width: 800, height: 360)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    defer { window.orderOut(nil) }
    window.contentView = host
    host.autoresizingMask = [.width, .height]
    window.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    host.layoutSubtreeIfNeeded()

    let box = try XCTUnwrap(findBox(in: host))
    XCTAssertEqual(box.frame.height, 24, accuracy: 0.5)
    XCTAssertEqual(box.frame.width, ParetlyTryField.preferredWidth, accuracy: 0.5)
    let placed = box.convert(box.bounds, to: host)
    XCTAssertEqual(placed.midY, host.bounds.midY, accuracy: 2)
  }

  func testTryFieldHasNoSquareOutline() throws {
    let box = ParetlyTryFieldBox(frame: NSRect(x: 0, y: 0, width: ParetlyTryField.preferredWidth, height: ParetlyTryField.preferredHeight))
    XCTAssertFalse(box.usesSystemBezel)
    box.layoutSubtreeIfNeeded()
    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
      let image = try XCTUnwrap(render(box, appearance: appearance))
      let width = image.pixelsWide
      let height = image.pixelsHigh
      XCTAssertGreaterThan(width, 8)
      XCTAssertGreaterThan(height, 8)
      for (x, y) in [(0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1)] {
        let alpha = image.colorAt(x: x, y: y)?.alphaComponent ?? 1
        XCTAssertEqual(alpha, 0, accuracy: 0.05, "\(appearance.rawValue) corner \(x),\(y) is a square outline")
      }
      let edge = image.colorAt(x: width / 2, y: 1)
      XCTAssertGreaterThan(edge?.alphaComponent ?? 0, 0.2, "\(appearance.rawValue) rounded border")
    }
  }

  private func render(_ box: ParetlyTryFieldBox, appearance name: NSAppearance.Name) -> NSBitmapImageRep? {
    box.appearance = NSAppearance(named: name)
    let bounds = box.bounds
    guard let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: Int(bounds.width.rounded(.up)),
      pixelsHigh: Int(bounds.height.rounded(.up)),
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ) else { return nil }
    rep.size = bounds.size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = graphics
    box.appearance?.performAsCurrentDrawingAppearance {
      graphics.cgContext.clear(bounds)
      box.draw(bounds)
    }
    return rep
  }

  private func findBox(in view: NSView) -> ParetlyTryFieldBox? {
    if let box = view as? ParetlyTryFieldBox {
      return box
    }
    for child in view.subviews {
      if let found = findBox(in: child) {
        return found
      }
    }
    return nil
  }
}

final class ParetlyMenuBarTests: XCTestCase {
  func testSettingsMenuHasAppEditAndWindowMenus() throws {
    let menu = ParetlyMainMenu.make()
    XCTAssertEqual(menu.items.map(\.title), ["Paretly", "Edit", "Window"])

    let app = try XCTUnwrap(menu.items[0].submenu)
    let about = try XCTUnwrap(title(app, "About Paretly"))
    let aboutAction = try XCTUnwrap(about.action)
    XCTAssertEqual(aboutAction, #selector(ParetlyMenuActions.showAbout(_:)))
    XCTAssertIdentical(about.target as AnyObject?, ParetlyMenuActions.shared)
    XCTAssertTrue((about.target as AnyObject).responds(to: aboutAction))
    let settings = try XCTUnwrap(title(app, "Settings…"))
    XCTAssertEqual(settings.keyEquivalent, ",")
    XCTAssertTrue(settings.keyEquivalentModifierMask.contains(.command))
    XCTAssertEqual(settings.action, #selector(ParetlyMenuActions.showSettings(_:)))
    XCTAssertEqual(title(app, "Check for Updates…")?.action, #selector(ParetlyMenuActions.checkForUpdates(_:)))
    XCTAssertEqual(title(app, "Hide Paretly")?.action, #selector(NSApplication.hide(_:)))
    let closeSettings = try XCTUnwrap(title(app, "Close Settings"))
    XCTAssertEqual(closeSettings.keyEquivalent, "q")
    XCTAssertEqual(closeSettings.action, #selector(ParetlyMenuActions.closeSettings(_:)))
    XCTAssertNotEqual(closeSettings.action, #selector(NSApplication.terminate(_:)))

    let edit = try XCTUnwrap(menu.items[1].submenu)
    XCTAssertEqual(title(edit, "Undo")?.action, Selector(("undo:")))
    XCTAssertEqual(title(edit, "Redo")?.action, Selector(("redo:")))
    XCTAssertEqual(title(edit, "Cut")?.action, Selector(("cut:")))
    XCTAssertEqual(title(edit, "Copy")?.action, Selector(("copy:")))
    XCTAssertEqual(title(edit, "Paste")?.action, Selector(("paste:")))
    XCTAssertEqual(title(edit, "Select All")?.action, Selector(("selectAll:")))
    XCTAssertNil(title(edit, "Copy")?.target)

    let window = try XCTUnwrap(menu.items[2].submenu)
    let minimize = try XCTUnwrap(title(window, "Minimize"))
    XCTAssertEqual(minimize.keyEquivalent, "m")
    XCTAssertEqual(minimize.action, #selector(NSWindow.performMiniaturize(_:)))
    let close = try XCTUnwrap(title(window, "Close"))
    XCTAssertEqual(close.keyEquivalent, "w")
    XCTAssertEqual(close.action, #selector(NSWindow.performClose(_:)))
  }

  func testActivationPolicyIsRegularWhileUIIsOpenAndAccessoryAfterClose() {
    XCTAssertEqual(ParetlyActivationChoice.forVisibleUI(settings: true, about: false, update: false), .regular)
    XCTAssertEqual(ParetlyActivationChoice.forVisibleUI(settings: false, about: true, update: false), .regular)
    XCTAssertEqual(ParetlyActivationChoice.forVisibleUI(settings: false, about: false, update: true), .regular)
    XCTAssertEqual(
      ParetlyActivationChoice.forVisibleUI(settings: true, about: true, update: true),
      .regular
    )
    let closed = ParetlyActivationChoice.forVisibleUI(settings: false, about: false, update: false)
    XCTAssertEqual(closed, .accessory)
    XCTAssertEqual(closed.policy, .accessory)
    XCTAssertEqual(ParetlyActivationChoice.regular.policy, .regular)
  }

  private func title(_ menu: NSMenu, _ name: String) -> NSMenuItem? {
    menu.items.first { $0.title == name }
  }
}

private struct RoundedBubbleConfig: SquirrelThemeConfig {
  func getBool(_ option: String) -> Bool? {
    option == "style/translucency" ? false : nil
  }

  func getDouble(_ option: String) -> CGFloat? {
    switch option {
    case "style/corner_radius":
      return 16
    case "style/border_height", "style/border_width":
      return 6
    case "style/alpha":
      return 1
    default:
      return nil
    }
  }

  func getString(_ option: String) -> String? {
    switch option {
    case "style/color_scheme", "style/color_scheme_dark":
      return "solid"
    case "style/candidate_list_layout":
      return "stacked"
    default:
      return nil
    }
  }

  func getColor(_ option: String, inSpace colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor? {
    if option.hasSuffix("/back_color") {
      return NSColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1)
    }
    if option.hasSuffix("text_color") {
      return .white
    }
    return nil
  }
}

private struct TryFieldHeightProbe: View {
  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Color.clear.frame(width: 32, height: 32)
      ParetlyTryField()
        .frame(width: ParetlyTryField.preferredWidth)
      Text("Ready")
        .lineLimit(1)
      Button("Apply & Deploy") {}
    }
    .frame(width: 800, height: 360, alignment: .center)
  }
}

final class ParetlyCaretRectTests: XCTestCase {
  private let primary = NSRect(x: 0, y: 0, width: 800, height: 900)
  private let secondary = NSRect(x: 800, y: 0, width: 1440, height: 900)
  private var typora: NSRect { NSRect(x: 900, y: 80, width: 1100, height: 720) }

  func testZeroAndGarbageRectsFallBackOntoTheClientScreen() {
    let screens = [primary, secondary]
    XCTAssertFalse(ParetlyCaretRect.isUsable(.zero, screens: screens, clientWindows: [typora]))
    XCTAssertFalse(ParetlyCaretRect.isUsable(
      NSRect(x: CGFloat.nan, y: 10, width: 1, height: 16),
      screens: screens,
      clientWindows: []
    ))
    XCTAssertFalse(ParetlyCaretRect.isUsable(
      NSRect(x: 0, y: 0, width: 10, height: 8000),
      screens: screens,
      clientWindows: []
    ))

    // A 1pt-tall caret at the origin is on the primary screen, but it does
    // not meet Typora. Chromium sometimes returns window coordinates like this.
    let corner = NSRect(x: 0, y: 0, width: 2, height: 16)
    XCTAssertFalse(ParetlyCaretRect.isUsable(corner, screens: screens, clientWindows: [typora]))
    XCTAssertTrue(ParetlyCaretRect.isUsable(corner, screens: screens, clientWindows: []))

    let mouse = NSPoint(x: 1400, y: 500)
    let resolved = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: nil,
      mouse: mouse,
      clientWindows: [typora]
    )
    XCTAssertTrue(secondary.contains(resolved.rect.origin))
    XCTAssertGreaterThanOrEqual(resolved.rect.height, 1)
    XCTAssertEqual(resolved.rect.origin.x, mouse.x, accuracy: 0.1)
    XCTAssertEqual(resolved.rect.origin.y, mouse.y, accuracy: 0.1)
    XCTAssertNil(resolved.lastValid)

    // The pointer is on the primary display. The window being typed in is not.
    let away = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: nil,
      mouse: NSPoint(x: 100, y: 100),
      clientWindows: [typora]
    )
    XCTAssertTrue(secondary.contains(away.rect.origin), "\(away.rect)")
    XCTAssertFalse(primary.contains(away.rect.origin))
  }

  func testValidCaretIsKeptAndReusedWhenTheNextRectIsZero() {
    let caret = NSRect(x: 1100, y: 420, width: 1, height: 18)
    let screens = [primary, secondary]
    let first = ParetlyCaretRect.resolve(
      client: caret,
      screens: screens,
      lastValid: nil,
      mouse: .zero,
      clientWindows: [typora]
    )
    XCTAssertEqual(first.rect.origin.x, 1100, accuracy: 0.1)
    XCTAssertEqual(first.rect.origin.y, 420, accuracy: 0.1)
    XCTAssertEqual(first.rect.width, 1, accuracy: 0.1)
    XCTAssertEqual(first.lastValid?.origin.x ?? -1, 1100, accuracy: 0.1)

    let again = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: first.lastValid,
      mouse: NSPoint(x: 1300, y: 200),
      clientWindows: [typora]
    )
    XCTAssertEqual(again.rect.origin.x, 1100, accuracy: 0.1)
    XCTAssertEqual(again.rect.origin.y, 420, accuracy: 0.1)

    let otherScreen = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: first.lastValid,
      mouse: NSPoint(x: 200, y: 200),
      clientWindows: [NSRect(x: 40, y: 40, width: 600, height: 400)]
    )
    XCTAssertTrue(primary.contains(otherScreen.rect.origin))
    XCTAssertEqual(otherScreen.rect.origin.x, 200, accuracy: 0.1)
    XCTAssertNotEqual(otherScreen.rect.origin.x, 1100, accuracy: 0.1)
  }

  func testZeroCaretStillShowsThePanelOnAScreen() {
    let panel = SquirrelPanel(position: .zero)
    defer { panel.orderOut(nil) }
    panel.adoptClientRect(.zero)
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你"],
      comments: [""],
      labels: ["1"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    XCTAssertTrue(panel.isVisible)
    XCTAssertNil(panel.parent)
    XCTAssertFalse(panel.hidesOnDeactivate)
    XCTAssertFalse(panel.isFloatingPanel)
    XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
    XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    XCTAssertFalse(panel.collectionBehavior.contains(.moveToActiveSpace))
    XCTAssertGreaterThan(panel.frame.width, 8)
    XCTAssertGreaterThan(panel.frame.height, 8)
    XCTAssertTrue(panel.frame.origin.x.isFinite)
    XCTAssertTrue(panel.frame.origin.y.isFinite)
    if !NSScreen.screens.isEmpty {
      XCTAssertTrue(NSScreen.screens.contains { $0.frame.intersects(panel.frame) })
    }
  }

  func testClosingSettingsReleasesTheCandidateAnchor() {
    let settings = NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 420, height: 280),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    let panel = SquirrelPanel(position: NSRect(x: 80, y: 80, width: 40, height: 20))
    defer {
      panel.orderOut(nil)
      settings.orderOut(nil)
    }
    panel.anchorAbove(settings)
    XCTAssertIdentical(panel.parent, settings)
    panel.detachFromSettings()
    XCTAssertNil(panel.parent)
    XCTAssertFalse(settings.childWindows?.contains { $0 === panel } ?? false)
    XCTAssertFalse(panel.isVisible)
    XCTAssertFalse(panel.hidesOnDeactivate)
    XCTAssertFalse(panel.isFloatingPanel)
    XCTAssertEqual(panel.level.rawValue, Int(CGShieldingWindowLevel()))

    panel.adoptClientRect(NSRect(x: 240, y: 320, width: 1, height: 16))
    panel.update(
      preedit: "hao",
      selRange: NSRange(location: 0, length: 3),
      caretPos: 3,
      candidates: ["好"],
      comments: [""],
      labels: ["1"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    XCTAssertTrue(panel.isVisible)
    XCTAssertNil(panel.parent)
    panel.detachFromSettings()
    XCTAssertTrue(panel.isVisible, "an external panel is not parented to Settings")
  }
}

final class ParetlyAboutWindowTests: XCTestCase {
  private let known = ParetlyAbout.identity(
    name: "Paretly",
    shortVersion: "0.1.0-beta.53",
    build: "53",
    commit: "0a2f29a"
  )

  override func tearDown() {
    ParetlyAboutController.shared.window?.close()
    super.tearDown()
  }

  func testSettingsMenuAboutOpensARetainedWindowWithTheVersion() throws {
    let menu = ParetlyMainMenu.make()
    let app = try XCTUnwrap(menu.items[0].submenu)
    let item = try XCTUnwrap(app.items.first { $0.title == "About Paretly" })
    let action = try XCTUnwrap(item.action)
    let target = try XCTUnwrap(item.target as AnyObject?)
    XCTAssertEqual(action, #selector(ParetlyMenuActions.showAbout(_:)))
    XCTAssertIdentical(target, ParetlyMenuActions.shared)
    XCTAssertTrue(target.responds(to: action))

    ParetlyAboutController.identityForNextPresentation = known
    _ = target.perform(action, with: item)

    assertAboutIsShowing()
  }

  func testInputMenuAboutUsesTheSameActionAndStaysOpenUntilClosed() throws {
    let probe = InputMenuProbe()
    let menu = ParetlyInputMenuItems.menu(target: probe) { action in
      if action == .openAbout {
        return #selector(InputMenuProbe.openAbout)
      }
      return #selector(InputMenuProbe.unused(_:))
    }
    let item = try XCTUnwrap(menu.items.first { $0.action == #selector(InputMenuProbe.openAbout) })
    let action = try XCTUnwrap(item.action)
    let target = try XCTUnwrap(item.target as AnyObject?)
    XCTAssertIdentical(target, probe)
    XCTAssertEqual(action, #selector(InputMenuProbe.openAbout))
    XCTAssertTrue(target.responds(to: action))
    XCTAssertTrue(menu.items.filter { !$0.isSeparatorItem }.allSatisfy { $0.target != nil })

    ParetlyAboutController.identityForNextPresentation = known
    _ = target.perform(action)
    let window = assertAboutIsShowing()

    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    XCTAssertTrue(window.isVisible)

    window.close()
    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    XCTAssertFalse(window.isVisible)
    XCTAssertIdentical(ParetlyAboutController.shared.window, window)
  }

  @discardableResult
  private func assertAboutIsShowing() -> NSWindow {
    let window = ParetlyAboutController.shared.window
    XCTAssertNotNil(window)
    let shown = window!
    XCTAssertFalse(shown.isReleasedWhenClosed)
    XCTAssertIdentical(ParetlyAboutController.shared.window, shown)
    if !shown.isVisible {
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    XCTAssertTrue(shown.isVisible)
    shown.displayIfNeeded()
    shown.contentView?.layoutSubtreeIfNeeded()
    let bounds = shown.contentView?.bounds ?? .zero
    XCTAssertGreaterThan(bounds.width, 100)
    XCTAssertGreaterThan(bounds.height, 100)
    XCTAssertTrue(shown.title.contains("Paretly"), shown.title)
    let text = renderedText(shown.contentView) + "\n" + (shown.accessibilityLabel() ?? "")
    XCTAssertTrue(text.contains("0.1.0-beta.53"), text)
    XCTAssertTrue(text.contains("build 53"), text)
    XCTAssertTrue(text.contains("0a2f29a"), text)
    XCTAssertTrue(text.contains("Paretly"), text)
    return shown
  }

  private func renderedText(_ view: NSView?) -> String {
    guard let view else { return "" }
    var parts: [String] = []
    var seen = Set<ObjectIdentifier>()
    func append(_ label: String?) {
      guard let label, !label.isEmpty else { return }
      parts.append(label)
    }
    func visitView(_ view: NSView) {
      let id = ObjectIdentifier(view)
      guard seen.insert(id).inserted else { return }
      append(view.accessibilityLabel())
      if let value = view.accessibilityValue() as? String {
        append(value)
      }
      if let field = view as? NSTextField {
        append(field.stringValue)
      }
      if let textView = view as? NSTextView {
        append(textView.string)
      }
      for subview in view.subviews {
        visitView(subview)
      }
      visitChildren(view.accessibilityChildren())
    }
    func visitElement(_ element: NSAccessibilityElement) {
      let id = ObjectIdentifier(element)
      guard seen.insert(id).inserted else { return }
      append(element.accessibilityLabel())
      if let value = element.accessibilityValue() as? String {
        append(value)
      }
      visitChildren(element.accessibilityChildren())
    }
    func visitChildren(_ children: [Any]?) {
      for child in children ?? [] {
        if let subview = child as? NSView {
          visitView(subview)
        } else if let element = child as? NSAccessibilityElement {
          visitElement(element)
        }
      }
    }
    visitView(view)
    return parts.joined(separator: "\n")
  }
}

private final class InputMenuProbe: NSObject {
  @objc func openAbout() {
    ParetlyAboutController.shared.present()
  }

  @objc func unused(_ sender: Any?) {}
}
