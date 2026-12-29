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

  func testEmptyCandidateFormatZeroHighlightRadiusAndZeroCornerMaskDoNotCrash() {
    let panel = track(SquirrelPanel(position: NSRect(x: 120, y: 120, width: 40, height: 20)))
    let emptyFormatRounded = EdgeCaseBubbleConfig(
      candidateFormat: "",
      cornerRadius: 12,
      hilitedCornerRadius: 0,
      extraExpansion: 4,
      translucency: true,
      showPaging: false
    )
    panel.load(config: emptyFormatRounded, forDarkMode: false)
    panel.load(config: emptyFormatRounded, forDarkMode: true)
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你", "好"],
      comments: ["", ""],
      labels: ["1", "2"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    XCTAssertTrue(panel.isVisible)
    XCTAssertTrue(panel.frame.origin.x.isFinite)
    XCTAssertTrue(panel.frame.origin.y.isFinite)

    let effectView = panel.contentView?.subviews.compactMap { $0 as? NSVisualEffectView }.first
    XCTAssertNotNil(effectView?.layer?.mask)

    // Also test empty preedit + empty candidate format + cornerRadius == 0 clearing back.layer?.mask.
    let squareConfig = EdgeCaseBubbleConfig(
      candidateFormat: "",
      cornerRadius: 0,
      hilitedCornerRadius: 0,
      extraExpansion: 4,
      translucency: true,
      showPaging: false
    )
    panel.load(config: squareConfig, forDarkMode: false)
    panel.load(config: squareConfig, forDarkMode: true)
    panel.update(
      preedit: "",
      selRange: .empty,
      caretPos: 0,
      candidates: ["你"],
      comments: [""],
      labels: ["1"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    XCTAssertNil(panel.contentView?.layer?.mask)
    XCTAssertNil(effectView?.layer?.mask)
  }

  func testPagingClickRegionsAreClearedWhenArrowsHide() throws {
    let panel = track(SquirrelPanel(position: NSRect(x: 160, y: 160, width: 40, height: 20)))
    let pagingConfig = EdgeCaseBubbleConfig(
      candidateFormat: "[label]. [candidate]",
      cornerRadius: 8,
      hilitedCornerRadius: 4,
      extraExpansion: 0,
      translucency: false,
      showPaging: true
    )
    panel.load(config: pagingConfig, forDarkMode: false)
    panel.load(config: pagingConfig, forDarkMode: true)
    let spy = PanelInputSpy()
    panel.inputController = spy

    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你", "拟", "泥"],
      comments: ["", "", ""],
      labels: ["1", "2", "3"],
      highlighted: 0,
      page: 1,
      lastPage: false,
      update: true
    )

    let bubble = try XCTUnwrap(panel.contentView.flatMap(findBubble))
    var upHit: NSPoint?
    var downHit: NSPoint?
    let maxScanX = Int(ceil(bubble.currentTheme.pagingOffset)) + 4
    let maxScanY = Int(ceil(bubble.bounds.height))
    for x in stride(from: 1, to: max(2, maxScanX), by: 2) {
      for y in stride(from: 1, to: max(2, maxScanY), by: 2) {
        let point = NSPoint(x: CGFloat(x), y: CGFloat(y))
        if let pagingUp = bubble.click(at: point).2 {
          if pagingUp && upHit == nil { upHit = point }
          if !pagingUp && downHit == nil { downHit = point }
        }
      }
    }
    let foundUp = try XCTUnwrap(upHit, "expected an active page-up hit region")
    let foundDown = try XCTUnwrap(downHit, "expected an active page-down hit region")
    XCTAssertEqual(bubble.click(at: foundUp).2, true)
    XCTAssertEqual(bubble.click(at: foundDown).2, false)

    // Update to a single page where arrows disappear: stale hit paths must be cleared.
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你", "拟", "泥"],
      comments: ["", "", ""],
      labels: ["1", "2", "3"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    XCTAssertNil(bubble.click(at: foundUp).2)
    XCTAssertNil(bubble.click(at: foundDown).2)

    // Turning show_paging off even on a multi-page menu must also clear hit paths and ignore clicks.
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你", "拟", "泥"],
      comments: ["", "", ""],
      labels: ["1", "2", "3"],
      highlighted: 0,
      page: 1,
      lastPage: false,
      update: true
    )
    XCTAssertEqual(bubble.click(at: foundDown).2, false)

    let noPagingConfig = EdgeCaseBubbleConfig(
      candidateFormat: "[label]. [candidate]",
      cornerRadius: 8,
      hilitedCornerRadius: 4,
      extraExpansion: 0,
      translucency: false,
      showPaging: false
    )
    panel.load(config: noPagingConfig, forDarkMode: false)
    panel.load(config: noPagingConfig, forDarkMode: true)
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你", "拟", "泥"],
      comments: ["", "", ""],
      labels: ["1", "2", "3"],
      highlighted: 0,
      page: 1,
      lastPage: false,
      update: true
    )
    XCTAssertNil(bubble.click(at: foundUp).2)
    XCTAssertNil(bubble.click(at: foundDown).2)
    for point in [foundUp, foundDown] {
      let windowPoint = bubble.convert(point, to: nil)
      if let down = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: windowPoint,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: panel.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 1
      ), let up = NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: windowPoint,
        modifierFlags: [],
        timestamp: 0.01,
        windowNumber: panel.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 0
      ) {
        panel.sendEvent(down)
        panel.sendEvent(up)
      }
    }
    XCTAssertTrue(spy.pageCalls.isEmpty)
  }

  func testPreeditUTF8SelectionClampsOutOfRangeAndInvertedOffsets() {
    let text = "你好😀abc"
    // Negative and inverted offsets never construct a negative-length NSRange.
    let inverted = ParetlyPreeditSelection.resolve(
      in: text,
      selStartUTF8: 10,
      selEndUTF8: 3,
      caretUTF8: -5
    )
    XCTAssertGreaterThanOrEqual(inverted.selRange.length, 0)
    XCTAssertEqual(inverted.selRange, NSRange(location: 4, length: 0))
    XCTAssertEqual(inverted.caretPos, 0)

    // Offsets past text.utf8.count clamp to end of UTF-16 string.
    let huge = ParetlyPreeditSelection.resolve(
      in: text,
      selStartUTF8: -99,
      selEndUTF8: 999,
      caretUTF8: 999
    )
    XCTAssertEqual(huge.selRange, NSRange(location: 0, length: text.utf16.count))
    XCTAssertEqual(huge.caretPos, text.utf16.count)

    // Mid-scalar UTF-8 byte offsets snap safely without negative lengths.
    let midScalar = ParetlyPreeditSelection.resolve(
      in: text,
      selStartUTF8: 8,
      selEndUTF8: 7,
      caretUTF8: 5
    )
    XCTAssertGreaterThanOrEqual(midScalar.selRange.length, 0)
    XCTAssertEqual(midScalar.selRange, NSRange(location: 2, length: 0))
    XCTAssertEqual(midScalar.caretPos, 1)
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

  func testTryFieldSelectionCutPasteBackspaceAndLunarBootstrap() throws {
    let box = ParetlyTryFieldBox(frame: NSRect(x: 0, y: 0, width: ParetlyTryField.preferredWidth, height: ParetlyTryField.preferredHeight))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 220, height: 60),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    defer { window.orderOut(nil) }
    window.contentView?.addSubview(box)
    _ = window.makeFirstResponder(box.textView)

    let editor = box.textView
    editor.string = "你好世界"
    editor.setSelectedRange(NSRange(location: 1, length: 2))

    // Cut with selection (1, 2) removes only "好世" (does not wipe whole field).
    editor.cut(nil)
    XCTAssertEqual(editor.string, "你界")
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0))
    XCTAssertEqual(NSPasteboard.general.string(forType: .string), "好世")

    // Cut with empty selection is a no-op (must not wipe whole field).
    editor.cut(nil)
    XCTAssertEqual(editor.string, "你界")
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0))

    // Paste inserts at the current caret/selection rather than appending to the end.
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString("好世\n", forType: .string)
    editor.paste(nil)
    XCTAssertEqual(editor.string, "你好世界")
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 3, length: 0))

    // Selection backspace deletes the selected range; mid-string backspace deletes before caret (including surrogate emoji).
    editor.string = "你😀好世界"
    editor.setSelectedRange(NSRange(location: 3, length: 2)) // "好世"
    if let backspace = NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [],
      timestamp: 0,
      windowNumber: window.windowNumber,
      context: nil,
      characters: "\u{7f}",
      charactersIgnoringModifiers: "\u{7f}",
      isARepeat: false,
      keyCode: 51
    ) {
      editor.keyDown(with: backspace)
    }
    XCTAssertEqual(editor.string, "你😀界")
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 3, length: 0))

    // Backspace right after 2-UTF16-unit emoji deletes the whole emoji cleanly without corrupting "界".
    if let backspace = NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [],
      timestamp: 0.01,
      windowNumber: window.windowNumber,
      context: nil,
      characters: "\u{7f}",
      charactersIgnoringModifiers: "\u{7f}",
      isARepeat: false,
      keyCode: 51
    ) {
      editor.keyDown(with: backspace)
    }
    XCTAssertEqual(editor.string, "你界")
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0))

    // Lunar DB bootstrap copies SharedSupport/lua/lunar.db once and never overwrites an existing user file.
    let fm = FileManager.default
    let tempRoot = fm.temporaryDirectory.appendingPathComponent("paretly-lunar-\(UUID().uuidString)", isDirectory: true)
    let sharedSupport = tempRoot.appendingPathComponent("SharedSupport", isDirectory: true)
    let userDir = tempRoot.appendingPathComponent("UserRime", isDirectory: true)
    defer { try? fm.removeItem(at: tempRoot) }

    // Missing bundled lunar.db -> returns false cleanly.
    XCTAssertFalse(
      ParetlyRimePaths.installBundledLunarDatabaseIfNeeded(
        sharedSupportDirectory: sharedSupport,
        userDirectory: userDir
      )
    )

    try fm.createDirectory(at: sharedSupport.appendingPathComponent("lua", isDirectory: true), withIntermediateDirectories: true)
    let bundledLunar = sharedSupport.appendingPathComponent("lua/lunar.db")
    try Data("bundled-lunar-v1".utf8).write(to: bundledLunar, options: .atomic)

    XCTAssertTrue(
      ParetlyRimePaths.installBundledLunarDatabaseIfNeeded(
        sharedSupportDirectory: sharedSupport,
        userDirectory: userDir
      )
    )
    let userLunar = userDir.appendingPathComponent("lua/lunar.db")
    XCTAssertEqual(try String(contentsOf: userLunar, encoding: .utf8), "bundled-lunar-v1")

    // User customized lunar.db -> never overwritten.
    try Data("user-custom-lunar".utf8).write(to: userLunar, options: .atomic)
    XCTAssertFalse(
      ParetlyRimePaths.installBundledLunarDatabaseIfNeeded(
        sharedSupportDirectory: sharedSupport,
        userDirectory: userDir
      )
    )
    XCTAssertEqual(try String(contentsOf: userLunar, encoding: .utf8), "user-custom-lunar")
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

private final class PanelInputSpy: SquirrelPanelInput {
  var selectedIndices: [Int] = []
  var pageCalls: [Bool] = []
  var caretMoves: [Bool] = []

  func selectCandidate(_ index: Int) -> Bool {
    selectedIndices.append(index)
    return true
  }

  func page(up: Bool) -> Bool {
    pageCalls.append(up)
    return true
  }

  func moveCaret(forward: Bool) -> Bool {
    caretMoves.append(forward)
    return true
  }
}

private struct EdgeCaseBubbleConfig: SquirrelThemeConfig {
  var candidateFormat: String
  var cornerRadius: CGFloat
  var hilitedCornerRadius: CGFloat
  var extraExpansion: CGFloat
  var translucency: Bool
  var showPaging: Bool

  func getBool(_ option: String) -> Bool? {
    switch option {
    case "style/translucency":
      return translucency
    case "style/show_paging":
      return showPaging
    default:
      return nil
    }
  }

  func getDouble(_ option: String) -> CGFloat? {
    switch option {
    case "style/corner_radius":
      return cornerRadius
    case "style/hilited_corner_radius":
      return hilitedCornerRadius
    case "style/surrounding_extra_expansion":
      return extraExpansion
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
    case "style/candidate_format":
      return candidateFormat
    default:
      return nil
    }
  }

  func getColor(_ option: String, inSpace colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor? {
    if option.hasSuffix("/back_color") {
      return NSColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 0.9)
    }
    if option.hasSuffix("/candidate_back_color") {
      return NSColor(srgbRed: 0.2, green: 0.22, blue: 0.25, alpha: 1)
    }
    if option.hasSuffix("/hilited_candidate_back_color") {
      return NSColor(srgbRed: 0.0, green: 0.48, blue: 1.0, alpha: 1)
    }
    if option.hasSuffix("text_color") {
      return .white
    }
    return nil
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
  private let primaryWindow = NSRect(x: 0, y: 80, width: 800, height: 720)
  private let spanningWindow = NSRect(x: 520, y: 80, width: 1720, height: 720)
  private let primaryCaret = NSRect(x: 640, y: 360, width: 1, height: 18)
  private let secondaryMouse = NSPoint(x: 1250, y: 370)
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

  func testStackedDualDisplaysUsePrimaryHeightInsteadOfMaxY() {
    let primaryBottom = NSRect(x: 0, y: 0, width: 1920, height: 1080)
    let secondaryAbove = NSRect(x: 0, y: 1080, width: 1440, height: 900)
    let screens = [primaryBottom, secondaryAbove]

    XCTAssertEqual(ParetlyCaretRect.primaryDisplayHeight(screens: screens), 1080, accuracy: 0.1)
    XCTAssertEqual(
      ParetlyCaretRect.primaryDisplayHeight(screens: [secondaryAbove, primaryBottom]),
      1080,
      accuracy: 0.1
    )

    // A window on the primary display (CG origin 100, 200, size 800x600) must stay on primaryBottom.
    let primaryCG = CGRect(x: 100, y: 200, width: 800, height: 600)
    let primaryAppKit = ParetlyCaretRect.appKitRect(primaryCG, primaryHeight: 1080)
    XCTAssertEqual(primaryAppKit, NSRect(x: 100, y: 280, width: 800, height: 600))
    XCTAssertTrue(primaryBottom.contains(primaryAppKit))
    XCTAssertFalse(secondaryAbove.intersects(primaryAppKit))

    // A window on the upper display has negative CG Y (-700) and converts into secondaryAbove.
    let upperCG = CGRect(x: 120, y: -700, width: 800, height: 500)
    let upperAppKit = ParetlyCaretRect.appKitRect(upperCG, screens: screens)
    XCTAssertEqual(upperAppKit, NSRect(x: 120, y: 1280, width: 800, height: 500))
    XCTAssertTrue(secondaryAbove.contains(upperAppKit))

    // foreignWindowFrames prefers frontmostPID and returns all normal layer-0 windows of that app.
    let windowInfo: [[String: Any]] = [
      [
        kCGWindowOwnerPID as String: 101,
        kCGWindowLayer as String: 0,
        kCGWindowBounds as String: ["X": 80.0, "Y": -650.0, "Width": 500.0, "Height": 400.0]
      ],
      [
        kCGWindowOwnerPID as String: 202,
        kCGWindowLayer as String: 0,
        kCGWindowBounds as String: ["X": 120.0, "Y": -700.0, "Width": 800.0, "Height": 500.0]
      ],
      [
        kCGWindowOwnerPID as String: 202,
        kCGWindowLayer as String: 0,
        kCGWindowBounds as String: ["X": 100.0, "Y": 200.0, "Width": 800.0, "Height": 600.0]
      ],
      [
        kCGWindowOwnerPID as String: 202,
        kCGWindowLayer as String: 3,
        kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": 300.0, "Height": 300.0]
      ]
    ]
    let collected = ParetlyCaretRect.foreignWindowFrames(
      from: windowInfo,
      screens: screens,
      frontmostPID: 202,
      excludingPID: 999
    )
    XCTAssertEqual(collected, [upperAppKit, primaryAppKit])
  }

  func testSwitchingWindowsOnTheSameScreenDoesNotReuseStaleLastValidCaret() {
    let screens = [primary, secondary]
    let leftWindow = NSRect(x: 840, y: 100, width: 520, height: 680)
    let rightWindow = NSRect(x: 1560, y: 100, width: 600, height: 680)

    let first = ParetlyCaretRect.resolve(
      client: NSRect(x: 960, y: 420, width: 1, height: 18),
      screens: screens,
      lastValid: nil,
      mouse: NSPoint(x: 960, y: 420),
      clientWindows: [leftWindow]
    )
    XCTAssertEqual(first.lastValid?.origin.x ?? -1, 960, accuracy: 0.1)

    // Switch to another window on the same display that returns a zero caret.
    let switchedWithPointer = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: first.lastValid,
      mouse: NSPoint(x: 1750, y: 360),
      clientWindows: [rightWindow]
    )
    XCTAssertEqual(switchedWithPointer.rect.origin.x, 1750, accuracy: 0.1)
    XCTAssertEqual(switchedWithPointer.rect.origin.y, 360, accuracy: 0.1)
    XCTAssertNil(switchedWithPointer.lastValid)

    // Even if the mouse pointer stayed over the old window, Cmd-Tabbing to rightWindow must not reuse leftWindow's caret.
    let switchedViaKeyboard = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: first.lastValid,
      mouse: NSPoint(x: 960, y: 420),
      clientWindows: [rightWindow]
    )
    XCTAssertTrue(rightWindow.contains(switchedViaKeyboard.rect.origin), "\(switchedViaKeyboard.rect)")
    XCTAssertNotEqual(switchedViaKeyboard.rect.origin.x, 960, accuracy: 0.1)
    XCTAssertNil(switchedViaKeyboard.lastValid)

    // Same app with two windows on the same display: clicking into rightWindow (frontmost) drops leftWindow's stale caret.
    let sameAppSecondWindow = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: first.lastValid,
      mouse: NSPoint(x: 1750, y: 360),
      clientWindows: [rightWindow, leftWindow]
    )
    XCTAssertEqual(sameAppSecondWindow.rect.origin.x, 1750, accuracy: 0.1)
    XCTAssertNil(sameAppSecondWindow.lastValid)

    // Same process keyboard window switch (e.g. Cmd-`): rightWindow is now frontmost
    // (`clientWindows.first`), while the mouse pointer is STILL hovering inside the
    // unfocused background `leftWindow`. Neither `leftWindow`'s lastValid caret nor
    // `leftWindow`'s mouse position may be reused!
    let sameProcessKeyboardSwitch = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: first.lastValid,
      mouse: NSPoint(x: 960, y: 420),
      clientWindows: [rightWindow, leftWindow]
    )
    XCTAssertTrue(rightWindow.contains(sameProcessKeyboardSwitch.rect.origin), "\(sameProcessKeyboardSwitch.rect)")
    XCTAssertFalse(leftWindow.contains(sameProcessKeyboardSwitch.rect.origin), "\(sameProcessKeyboardSwitch.rect)")
    XCTAssertNotEqual(sameProcessKeyboardSwitch.rect.origin.x, 960, accuracy: 0.1)
    XCTAssertNil(sameProcessKeyboardSwitch.lastValid)
  }

  func testWindowPoking10PointsIntoPrimaryBelongsToSecondaryByMaxOverlapArea() {
    let screens = [primary, secondary]
    // 1090x720 sits on secondary (x: 800..1890), while only 10x720 pokes into primary (x: 790..800).
    let mostlySecondaryWindow = NSRect(x: 790, y: 80, width: 1100, height: 720)

    XCTAssertEqual(
      ParetlyCaretRect.bestScreen(for: mostlySecondaryWindow, in: screens),
      secondary
    )
    XCTAssertEqual(
      ParetlyCaretRect.typingScreen(
        screens: screens,
        mouse: NSPoint(x: 100, y: 100),
        clientWindows: [mostlySecondaryWindow]
      ),
      secondary
    )

    let resolved = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: nil,
      mouse: NSPoint(x: 100, y: 100),
      clientWindows: [mostlySecondaryWindow]
    )
    XCTAssertTrue(secondary.contains(resolved.rect.origin), "Expected secondary screen, got \(resolved.rect)")
    XCTAssertFalse(primary.contains(resolved.rect.origin), "Must not jump back to primary screen: \(resolved.rect)")
  }

  func testTiledAdjacentWindowsNeverBleedLastValidCaretOrMouseAcrossZeroGapBorder() {
    let screens = [primary, secondary]
    let leftWindow = NSRect(x: 800, y: 100, width: 720, height: 680)   // x: 800..<1520
    let rightWindow = NSRect(x: 1520, y: 100, width: 720, height: 680) // x: 1520..<2240

    // Real client carets reported near a window border retain edge tolerance.
    let nearBorderClientCaret = NSRect(x: 1510, y: 420, width: 1, height: 18)
    XCTAssertTrue(ParetlyCaretRect.isUsable(nearBorderClientCaret, screens: screens, clientWindows: [rightWindow]))

    // 1. Typing near the right edge of leftWindow caches (1480, 420).
    let typedInLeft = ParetlyCaretRect.resolve(
      client: NSRect(x: 1480, y: 420, width: 1, height: 18),
      screens: screens,
      lastValid: nil,
      mouse: NSPoint(x: 1500, y: 410),
      clientWindows: [leftWindow, rightWindow]
    )
    XCTAssertEqual(typedInLeft.lastValid?.origin.x ?? -1, 1480, accuracy: 0.1)
    XCTAssertEqual(typedInLeft.lastValid?.origin.y ?? -1, 420, accuracy: 0.1)

    // 2. Focus switches to tiled rightWindow (0pt gap at x = 1520) which reports a zero caret,
    // while mouse is still inside leftWindow at (1500, 410) (20pt left of border):
    // Neither stale lastValid (1480, 420) nor stale mouse (1500, 410) may bleed into rightWindow!
    let switchedWithMouseInLeft = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: typedInLeft.lastValid,
      mouse: NSPoint(x: 1500, y: 410),
      clientWindows: [rightWindow, leftWindow]
    )
    XCTAssertNil(switchedWithMouseInLeft.lastValid)
    XCTAssertTrue(
      rightWindow.contains(switchedWithMouseInLeft.rect.origin),
      "Fallback anchor must sit strictly inside rightWindow: \(switchedWithMouseInLeft.rect)"
    )
    XCTAssertFalse(leftWindow.contains(switchedWithMouseInLeft.rect.origin))
    XCTAssertNotEqual(switchedWithMouseInLeft.rect.origin.x, 1480, accuracy: 0.1)
    XCTAssertNotEqual(switchedWithMouseInLeft.rect.origin.x, 1500, accuracy: 0.1)

    // Even a lastValid 1pt or subpixel inside leftWindow (x = 1519 or 1519.6) must not be reused in rightWindow.
    for nearSeamX: CGFloat in [1519, 1519.6] {
      let edgeBleedCheck = ParetlyCaretRect.resolve(
        client: .zero,
        screens: screens,
        lastValid: NSRect(x: nearSeamX, y: 420, width: 1, height: 18),
        mouse: NSPoint(x: nearSeamX, y: 410),
        clientWindows: [rightWindow, leftWindow]
      )
      XCTAssertNil(edgeBleedCheck.lastValid, "nearSeamX=\(nearSeamX)")
      XCTAssertTrue(rightWindow.contains(edgeBleedCheck.rect.origin), "nearSeamX=\(nearSeamX)")
    }

    // 3. Once the pointer moves into rightWindow at (1650, 410), fallback adopts (1650, 410).
    let switchedWithMouseInRight = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: typedInLeft.lastValid,
      mouse: NSPoint(x: 1650, y: 410),
      clientWindows: [rightWindow, leftWindow]
    )
    XCTAssertNil(switchedWithMouseInRight.lastValid)
    XCTAssertEqual(switchedWithMouseInRight.rect.origin.x, 1650, accuracy: 0.1)
    XCTAssertEqual(switchedWithMouseInRight.rect.origin.y, 410, accuracy: 0.1)
  }

  func testDualDisplayBoundaryPositionsStayStrictlyOnSecondaryScreen() {
    let screens = [primary, secondary] // primary: 0..<800, secondary: 800..<2240

    // Pure screen selection across the x = 800 display seam.
    XCTAssertEqual(
      SquirrelPanel.screenFrame(for: NSRect(x: 799, y: 420, width: 1, height: 18), in: screens),
      primary
    )
    for boundaryX: CGFloat in [800, 801, 802] {
      let caret = NSRect(x: boundaryX, y: 420, width: 1, height: 18)
      XCTAssertEqual(
        SquirrelPanel.screenFrame(for: caret, in: screens),
        secondary,
        "Caret at x=\(boundaryX) must select secondary screen"
      )
    }
    // Outer edge where origin is 1pt past secondary.maxX (2240) still falls back via 2pt tolerance.
    XCTAssertEqual(
      SquirrelPanel.screenFrame(for: NSRect(x: 2241, y: 420, width: 1, height: 18), in: screens),
      secondary
    )
    // Straddling bottom of secondary (origin.y = -4, height = 18) matches secondary via overlap area.
    XCTAssertEqual(
      SquirrelPanel.screenFrame(for: NSRect(x: 800, y: -4, width: 1, height: 18), in: screens),
      secondary
    )

    // Real SquirrelPanel rendering at x = 800, 801, 802 must place panel.frame strictly inside secondary
    // and never clamp back onto primary (e.g. x = 744).
    let panel = SquirrelPanel(position: NSRect(x: 800, y: 420, width: 1, height: 18))
    defer { panel.orderOut(nil) }
    panel.screenFramesForTesting = screens
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)

    for boundaryX: CGFloat in [800, 801, 802] {
      panel.position = NSRect(x: boundaryX, y: 420, width: 1, height: 18)
      panel.update(
        preedit: "ni",
        selRange: NSRange(location: 0, length: 2),
        caretPos: 2,
        candidates: ["你", "好"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertGreaterThanOrEqual(
        panel.frame.minX,
        secondary.minX,
        "Panel at x=\(boundaryX) jumped onto primary screen: \(panel.frame)"
      )
      XCTAssertLessThanOrEqual(panel.frame.maxX, secondary.maxX)
      XCTAssertTrue(
        secondary.contains(panel.frame),
        "Panel frame \(panel.frame) at x=\(boundaryX) must lie strictly inside secondary \(secondary)"
      )
      XCTAssertFalse(
        primary.intersects(panel.frame),
        "Panel frame \(panel.frame) at x=\(boundaryX) must not intersect primary \(primary)"
      )
    }
  }

  func testCrossDisplayToleranceNeverBleedsOntoPrimaryScreenAtSeam() {
    let screens = [primary, secondary] // primary: 0..<800, secondary: 800..<2240
    let frontWindow = NSRect(x: 800, y: 80, width: 1100, height: 720)
    let previousCaret = NSRect(x: 1100, y: 420, width: 1, height: 18)
    let mouse = NSPoint(x: 1150, y: 310)

    let panel = SquirrelPanel(position: previousCaret)
    defer { panel.orderOut(nil) }
    panel.screenFramesForTesting = screens
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)

    for badX: CGFloat in [735, 736, 760, 799] {
      let badCaret = NSRect(x: badX, y: 240, width: 1, height: 18)
      XCTAssertFalse(
        ParetlyCaretRect.isUsable(badCaret, screens: screens, clientWindows: [frontWindow]),
        "Caret at x=\(badX) on primary screen must be rejected when frontWindow sits entirely on secondary"
      )

      let reused = ParetlyCaretRect.resolve(
        client: badCaret,
        screens: screens,
        lastValid: previousCaret,
        mouse: mouse,
        clientWindows: [frontWindow]
      )
      XCTAssertEqual(reused.rect, previousCaret, "x=\(badX) must fall back to previousCaret on secondary")
      XCTAssertEqual(reused.lastValid, previousCaret, "x=\(badX) must not overwrite valid cached caret")

      panel.position = reused.rect
      panel.update(
        preedit: "ni",
        selRange: NSRange(location: 0, length: 2),
        caretPos: 2,
        candidates: ["你", "好"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertTrue(
        secondary.contains(panel.frame),
        "Panel frame \(panel.frame) for x=\(badX) (cached caret fallback) must lie strictly inside secondary"
      )
      XCTAssertFalse(primary.intersects(panel.frame))

      let pointerFallback = ParetlyCaretRect.resolve(
        client: badCaret,
        screens: screens,
        lastValid: nil,
        mouse: mouse,
        clientWindows: [frontWindow]
      )
      XCTAssertEqual(pointerFallback.rect.origin.x, mouse.x, accuracy: 0.1, "x=\(badX) mouse fallback")
      XCTAssertEqual(pointerFallback.rect.origin.y, mouse.y, accuracy: 0.1, "x=\(badX) mouse fallback")
      XCTAssertNil(pointerFallback.lastValid)

      panel.position = pointerFallback.rect
      panel.update(
        preedit: "ni",
        selRange: NSRange(location: 0, length: 2),
        caretPos: 2,
        candidates: ["你", "好"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertTrue(
        secondary.contains(panel.frame),
        "Panel frame \(panel.frame) for x=\(badX) (mouse fallback) must lie strictly inside secondary"
      )
      XCTAssertFalse(primary.intersects(panel.frame))
    }

    // x = 800 sits on secondary and must be accepted normally.
    let acceptedCaret = NSRect(x: 800, y: 240, width: 1, height: 18)
    XCTAssertTrue(ParetlyCaretRect.isUsable(acceptedCaret, screens: screens, clientWindows: [frontWindow]))
    let accepted = ParetlyCaretRect.resolve(
      client: acceptedCaret,
      screens: screens,
      lastValid: previousCaret,
      mouse: mouse,
      clientWindows: [frontWindow]
    )
    XCTAssertEqual(accepted.rect, acceptedCaret)
    XCTAssertEqual(accepted.lastValid, acceptedCaret)

    panel.position = accepted.rect
    panel.update(
      preedit: "ni",
      selRange: NSRange(location: 0, length: 2),
      caretPos: 2,
      candidates: ["你", "好"],
      comments: ["", ""],
      labels: ["1", "2"],
      highlighted: 0,
      page: 0,
      lastPage: true,
      update: true
    )
    XCTAssertTrue(secondary.contains(panel.frame))
    XCTAssertFalse(primary.intersects(panel.frame))

    // Same-screen window edge tolerance (-64, -80) remains intact when the caret stays on secondary.
    let sameScreenCaret = NSRect(x: 860, y: 240, width: 1, height: 18)
    XCTAssertTrue(ParetlyCaretRect.isUsable(sameScreenCaret, screens: screens, clientWindows: [typora]))
  }

  func testStackedDisplayCrossBoundaryCaretBelowUpperScreenIsRejected() {
    let primaryBottom = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let secondaryAbove = NSRect(x: 0, y: 900, width: 1440, height: 900)
    let screens = [primaryBottom, secondaryAbove]
    let upperWindow = NSRect(x: 120, y: 900, width: 1000, height: 760)
    let previousCaret = NSRect(x: 420, y: 1260, width: 1, height: 18)
    let mouse = NSPoint(x: 480, y: 1200)

    let panel = SquirrelPanel(position: previousCaret)
    defer { panel.orderOut(nil) }
    panel.screenFramesForTesting = screens
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)

    // y = 850 is 50pt below secondaryAbove.minY (within the 80pt vertical window inset), plus y = 820 and 899.
    for badY: CGFloat in [820, 850, 899] {
      let misplaced = NSRect(x: 420, y: badY, width: 1, height: 18)
      XCTAssertFalse(
        ParetlyCaretRect.isUsable(misplaced, screens: screens, clientWindows: [upperWindow]),
        "Caret at y=\(badY) on primaryBottom must be rejected when upperWindow is strictly on secondaryAbove"
      )

      let resolved = ParetlyCaretRect.resolve(
        client: misplaced,
        screens: screens,
        lastValid: previousCaret,
        mouse: mouse,
        clientWindows: [upperWindow]
      )
      XCTAssertEqual(resolved.rect, previousCaret, "y=\(badY)")
      XCTAssertEqual(resolved.lastValid, previousCaret, "y=\(badY)")

      panel.position = resolved.rect
      panel.update(
        preedit: "ni",
        selRange: NSRange(location: 0, length: 2),
        caretPos: 2,
        candidates: ["你", "好"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertTrue(
        secondaryAbove.contains(panel.frame),
        "Panel frame \(panel.frame) for y=\(badY) must remain strictly on secondaryAbove"
      )
      XCTAssertFalse(primaryBottom.intersects(panel.frame))
    }

    let upperEdgeCaret = NSRect(x: 420, y: 900, width: 1, height: 18)
    XCTAssertTrue(ParetlyCaretRect.isUsable(upperEdgeCaret, screens: screens, clientWindows: [upperWindow]))
  }

  func testWindowGenuinelySpanningTwoDisplaysAcceptsCaretsOnBothScreens() {
    let tertiary = NSRect(x: 2240, y: 0, width: 1440, height: 900)
    let horizontalScreens = [primary, secondary, tertiary]
    // Spans primary (520..<800) and secondary (800..<2240), touching tertiary at x = 2240 with 0 area.
    let horizontalSpan = NSRect(x: 520, y: 80, width: 1720, height: 720)

    for validX: CGFloat in [480, 640, 799, 800, 1400] {
      let caret = NSRect(x: validX, y: 360, width: 1, height: 18)
      XCTAssertTrue(
        ParetlyCaretRect.isUsable(caret, screens: horizontalScreens, clientWindows: [horizontalSpan]),
        "Caret at x=\(validX) on an occupied screen of a cross-display window must remain usable"
      )
      let resolved = ParetlyCaretRect.resolve(
        client: caret,
        screens: horizontalScreens,
        lastValid: nil,
        mouse: NSPoint(x: 900, y: 360),
        clientWindows: [horizontalSpan]
      )
      XCTAssertEqual(resolved.rect, caret)
      XCTAssertEqual(resolved.lastValid, caret)
    }

    // Tertiary has zero-area overlap with horizontalSpan, so tolerance must still not cross onto tertiary.
    let tertiaryBleed = NSRect(x: 2260, y: 360, width: 1, height: 18)
    XCTAssertFalse(
      ParetlyCaretRect.isUsable(tertiaryBleed, screens: horizontalScreens, clientWindows: [horizontalSpan])
    )

    // Vertically spanning window across stacked displays accepts carets on both displays.
    let primaryBottom = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let secondaryAbove = NSRect(x: 0, y: 900, width: 1440, height: 900)
    let stackedScreens = [primaryBottom, secondaryAbove]
    let verticalSpan = NSRect(x: 160, y: 720, width: 960, height: 560)

    for validY: CGFloat in [800, 899, 900, 1120] {
      let caret = NSRect(x: 420, y: validY, width: 1, height: 18)
      XCTAssertTrue(
        ParetlyCaretRect.isUsable(caret, screens: stackedScreens, clientWindows: [verticalSpan]),
        "Caret at y=\(validY) on an occupied screen of a vertically spanning window must remain usable"
      )
    }
  }

  func testHorizontalSpanningWindowKeepsCaretAndPanelOnSmallerOverlapScreen() {
    let screens = [primary, secondary] // primary: 0..<800, secondary: 800..<2240
    // Spans primary (280x720) and secondary (1440x720); secondary has larger overlap area.
    let frontWindow = NSRect(x: 520, y: 80, width: 1720, height: 720)
    let firstCaret = NSRect(x: 640, y: 360, width: 1, height: 18)
    let mouse = NSPoint(x: 650, y: 370)
    let badSecondKeyCarets: [NSRect] = [
      .zero,
      NSRect(x: CGFloat.nan, y: 360, width: 1, height: 18),
      NSRect(x: 640, y: CGFloat.nan, width: 1, height: 18),
      NSRect(x: 5000, y: 5000, width: 1, height: 18),
      NSRect(x: 40, y: 360, width: 1, height: 18)
    ]

    XCTAssertEqual(ParetlyCaretRect.bestScreen(for: frontWindow, in: screens), secondary)

    // 1. Direct ParetlyCaretRect.resolve consecutive two-key typing on primary's smaller overlap area.
    let key1 = ParetlyCaretRect.resolve(
      client: firstCaret,
      screens: screens,
      lastValid: nil,
      mouse: mouse,
      clientWindows: [frontWindow]
    )
    XCTAssertEqual(key1.rect, firstCaret)
    XCTAssertEqual(key1.lastValid, firstCaret)

    for badCaret in badSecondKeyCarets {
      let key2 = ParetlyCaretRect.resolve(
        client: badCaret,
        screens: screens,
        lastValid: key1.lastValid,
        mouse: mouse,
        clientWindows: [frontWindow]
      )
      XCTAssertEqual(key2.rect, firstCaret, "Bad second-key caret \(badCaret) must reuse primary caret")
      XCTAssertEqual(key2.lastValid, firstCaret, "Bad second-key caret \(badCaret) must retain lastValid")
      XCTAssertTrue(primary.contains(key2.rect.origin))
      XCTAssertFalse(secondary.contains(key2.rect.origin))
    }

    // Direct resolve without cached lastValid when mouse is at (650, 370) inside frontWindow on primary.
    let uncached = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: nil,
      mouse: mouse,
      clientWindows: [frontWindow]
    )
    XCTAssertEqual(uncached.rect, NSRect(x: 650, y: 370, width: 1, height: 18))
    XCTAssertNil(uncached.lastValid)
    XCTAssertTrue(primary.contains(uncached.rect.origin))
    XCTAssertFalse(secondary.contains(uncached.rect.origin))

    // 2. Real SquirrelPanel offscreen adoptClientRect consecutive two-key rendering.
    let panel = SquirrelPanel(position: .zero)
    defer { panel.orderOut(nil) }
    panel.screenFramesForTesting = screens
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)

    ParetlyCaretRect.withEnvironmentForTesting(
      screens: screens,
      mouse: mouse,
      clientWindows: [frontWindow]
    ) {
      panel.adoptClientRect(firstCaret)
      panel.update(
        preedit: "n",
        selRange: NSRange(location: 0, length: 1),
        caretPos: 1,
        candidates: ["你", "呢"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertEqual(panel.position, firstCaret)
      XCTAssertTrue(
        primary.contains(panel.frame),
        "Key 1 panel frame \(panel.frame) must stay strictly on primary \(primary)"
      )
      XCTAssertFalse(secondary.intersects(panel.frame))

      for badCaret in badSecondKeyCarets {
        panel.adoptClientRect(badCaret)
        panel.update(
          preedit: "ni",
          selRange: NSRange(location: 0, length: 2),
          caretPos: 2,
          candidates: ["你", "好"],
          comments: ["", ""],
          labels: ["1", "2"],
          highlighted: 0,
          page: 0,
          lastPage: true,
          update: true
        )
        XCTAssertEqual(panel.position, firstCaret, "adoptClientRect(\(badCaret)) must keep (640, 360)")
        XCTAssertTrue(
          primary.contains(panel.frame),
          "Key 2 panel frame \(panel.frame) for \(badCaret) must stay strictly on primary \(primary)"
        )
        XCTAssertFalse(
          secondary.intersects(panel.frame),
          "Key 2 panel frame \(panel.frame) for \(badCaret) must never jump onto secondary \(secondary)"
        )
      }
    }

    // Fresh SquirrelPanel (no cached lastValidCaret) receiving .zero with mouse at (650, 370).
    let uncachedPanel = SquirrelPanel(position: .zero)
    defer { uncachedPanel.orderOut(nil) }
    uncachedPanel.screenFramesForTesting = screens
    uncachedPanel.load(config: config, forDarkMode: false)
    uncachedPanel.load(config: config, forDarkMode: true)

    ParetlyCaretRect.withEnvironmentForTesting(
      screens: screens,
      mouse: mouse,
      clientWindows: [frontWindow]
    ) {
      uncachedPanel.adoptClientRect(.zero)
      uncachedPanel.update(
        preedit: "ni",
        selRange: NSRange(location: 0, length: 2),
        caretPos: 2,
        candidates: ["你", "好"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertEqual(uncachedPanel.position, NSRect(x: 650, y: 370, width: 1, height: 18))
      XCTAssertTrue(
        primary.contains(uncachedPanel.frame),
        "Uncached mouse fallback panel frame \(uncachedPanel.frame) must stay strictly on primary \(primary)"
      )
      XCTAssertFalse(secondary.intersects(uncachedPanel.frame))
    }
  }

  func testVerticalSpanningWindowKeepsCaretAndPanelOnSmallerLowerScreen() {
    let lowerScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let upperScreen = NSRect(x: 0, y: 900, width: 1440, height: 900)
    let screens = [lowerScreen, upperScreen]
    // Spans lowerScreen (y: 680..<900 -> 1000x220) and upperScreen (y: 900..<1500 -> 1000x600).
    let frontWindow = NSRect(x: 160, y: 680, width: 1000, height: 820)
    let firstCaret = NSRect(x: 420, y: 780, width: 1, height: 18)
    let mouse = NSPoint(x: 440, y: 790)
    let badSecondKeyCarets: [NSRect] = [
      .zero,
      NSRect(x: 420, y: CGFloat.nan, width: 1, height: 18),
      NSRect(x: CGFloat.nan, y: CGFloat.nan, width: 1, height: 18),
      NSRect(x: 420, y: -600, width: 1, height: 18),
      NSRect(x: 420, y: 200, width: 1, height: 18)
    ]

    XCTAssertEqual(ParetlyCaretRect.bestScreen(for: frontWindow, in: screens), upperScreen)

    // 1. Direct ParetlyCaretRect.resolve consecutive two-key typing on lowerScreen's smaller overlap area.
    let key1 = ParetlyCaretRect.resolve(
      client: firstCaret,
      screens: screens,
      lastValid: nil,
      mouse: mouse,
      clientWindows: [frontWindow]
    )
    XCTAssertEqual(key1.rect, firstCaret)
    XCTAssertEqual(key1.lastValid, firstCaret)

    for badCaret in badSecondKeyCarets {
      let key2 = ParetlyCaretRect.resolve(
        client: badCaret,
        screens: screens,
        lastValid: key1.lastValid,
        mouse: mouse,
        clientWindows: [frontWindow]
      )
      XCTAssertEqual(key2.rect, firstCaret, "Bad second-key caret \(badCaret) must reuse lowerScreen caret")
      XCTAssertEqual(key2.lastValid, firstCaret)
      XCTAssertTrue(lowerScreen.contains(key2.rect.origin))
      XCTAssertFalse(upperScreen.contains(key2.rect.origin))
    }

    let uncached = ParetlyCaretRect.resolve(
      client: .zero,
      screens: screens,
      lastValid: nil,
      mouse: mouse,
      clientWindows: [frontWindow]
    )
    XCTAssertEqual(uncached.rect, NSRect(x: 440, y: 790, width: 1, height: 18))
    XCTAssertNil(uncached.lastValid)
    XCTAssertTrue(lowerScreen.contains(uncached.rect.origin))
    XCTAssertFalse(upperScreen.contains(uncached.rect.origin))

    // 2. Real SquirrelPanel offscreen adoptClientRect consecutive two-key rendering.
    let panel = SquirrelPanel(position: .zero)
    defer { panel.orderOut(nil) }
    panel.screenFramesForTesting = screens
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)

    ParetlyCaretRect.withEnvironmentForTesting(
      screens: screens,
      mouse: mouse,
      clientWindows: [frontWindow]
    ) {
      panel.adoptClientRect(firstCaret)
      panel.update(
        preedit: "n",
        selRange: NSRange(location: 0, length: 1),
        caretPos: 1,
        candidates: ["你", "呢"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertEqual(panel.position, firstCaret)
      XCTAssertTrue(
        lowerScreen.contains(panel.frame),
        "Key 1 panel frame \(panel.frame) must stay strictly on lowerScreen \(lowerScreen)"
      )
      XCTAssertFalse(upperScreen.intersects(panel.frame))

      for badCaret in badSecondKeyCarets {
        panel.adoptClientRect(badCaret)
        panel.update(
          preedit: "ni",
          selRange: NSRange(location: 0, length: 2),
          caretPos: 2,
          candidates: ["你", "好"],
          comments: ["", ""],
          labels: ["1", "2"],
          highlighted: 0,
          page: 0,
          lastPage: true,
          update: true
        )
        XCTAssertEqual(panel.position, firstCaret, "adoptClientRect(\(badCaret)) must keep lowerScreen caret")
        XCTAssertTrue(
          lowerScreen.contains(panel.frame),
          "Key 2 panel frame \(panel.frame) for \(badCaret) must stay strictly on lowerScreen \(lowerScreen)"
        )
        XCTAssertFalse(
          upperScreen.intersects(panel.frame),
          "Key 2 panel frame \(panel.frame) for \(badCaret) must never jump onto upperScreen \(upperScreen)"
        )
      }
    }

    // Fresh SquirrelPanel without cache when mouse is inside frontWindow on lowerScreen.
    let uncachedPanel = SquirrelPanel(position: .zero)
    defer { uncachedPanel.orderOut(nil) }
    uncachedPanel.screenFramesForTesting = screens
    uncachedPanel.load(config: config, forDarkMode: false)
    uncachedPanel.load(config: config, forDarkMode: true)

    ParetlyCaretRect.withEnvironmentForTesting(
      screens: screens,
      mouse: mouse,
      clientWindows: [frontWindow]
    ) {
      uncachedPanel.adoptClientRect(.zero)
      uncachedPanel.update(
        preedit: "ni",
        selRange: NSRange(location: 0, length: 2),
        caretPos: 2,
        candidates: ["你", "好"],
        comments: ["", ""],
        labels: ["1", "2"],
        highlighted: 0,
        page: 0,
        lastPage: true,
        update: true
      )
      XCTAssertEqual(uncachedPanel.position, NSRect(x: 440, y: 790, width: 1, height: 18))
      XCTAssertTrue(
        lowerScreen.contains(uncachedPanel.frame),
        "Uncached mouse fallback panel frame \(uncachedPanel.frame) must stay strictly on lowerScreen \(lowerScreen)"
      )
      XCTAssertFalse(upperScreen.intersects(uncachedPanel.frame))
    }
  }

  func testHorizontalOverlappingWindowSwitchDropsHiddenPanelCaret() {
    assertOverlappingWindowSwitch(
      from: primaryWindow, to: spanningWindow, on: primary, and: secondary,
      caret: primaryCaret, mouse: secondaryMouse
    )
  }

  func testVerticalOverlappingWindowSwitchDropsHiddenPanelCaret() {
    assertOverlappingWindowSwitch(
      from: NSRect(x: 160, y: 80, width: 1000, height: 800),
      to: NSRect(x: 160, y: 680, width: 1000, height: 820),
      on: NSRect(x: 0, y: 0, width: 1440, height: 900),
      and: NSRect(x: 0, y: 900, width: 1440, height: 900),
      caret: NSRect(x: 420, y: 780, width: 1, height: 18),
      mouse: NSPoint(x: 440, y: 1200)
    )
  }

  func testDifferentWindowIDInvalidatesHiddenPanelCaretEvenWithIdenticalFrames() {
    assertOverlappingWindowSwitch(
      from: spanningWindow, to: spanningWindow, on: primary, and: secondary,
      caret: primaryCaret, mouse: secondaryMouse
    )
  }

  private func assertOverlappingWindowSwitch(
    from oldFrame: NSRect, to newFrame: NSRect, on firstScreen: NSRect, and secondScreen: NSRect,
    caret: NSRect, mouse: NSPoint
  ) {
    XCTAssertTrue(oldFrame.contains(caret) && newFrame.contains(caret))
    let screens = [firstScreen, secondScreen]
    let panel = makeCaretPanel(screens: screens)
    defer { panel.orderOut(nil) }
    let old = ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: oldFrame)
    let invalidCarets: [NSRect] = [
      .zero,
      NSRect(x: CGFloat.nan, y: caret.minY, width: 1, height: 18),
      NSRect(x: 5000, y: 5000, width: 1, height: 18)
    ]
    for pid: pid_t in [101, 202] {
      let front = ParetlyClientWindow(windowID: 11, ownerPID: pid, frame: newFrame)
      let windows = pid == old.ownerPID ? [front, old] : [front]
      for invalid in invalidCarets {
        let scenario = "ownerPID=\(pid), client=\(invalid)"
        ParetlyCaretRect.withEnvironmentForTesting(screens: screens, mouse: caret.origin, clientWindows: [old]) {
          showCandidates(panel, at: caret)
          XCTAssertEqual(panel.position, caret, scenario)
          XCTAssertTrue(firstScreen.contains(panel.frame), scenario)
          panel.hide()
        }
        ParetlyCaretRect.withEnvironmentForTesting(screens: screens, mouse: mouse, clientWindows: windows) {
          showCandidates(panel, at: invalid)
          XCTAssertEqual(panel.position, NSRect(origin: mouse, size: NSSize(width: 1, height: 18)), scenario)
          XCTAssertTrue(secondScreen.contains(panel.frame), "\(scenario), frame=\(panel.frame)")
          XCTAssertFalse(firstScreen.intersects(panel.frame), scenario)
          panel.hide()
        }
      }
    }
  }

  func testFrameOnlySwitchDropsCaretAndSwitchingBackDoesNotRestoreIt() {
    let screens = [primary, secondary]
    let panel = makeCaretPanel(screens: screens)
    defer { panel.orderOut(nil) }
    let mouse = NSPoint(x: 700, y: 400)
    ParetlyCaretRect.withEnvironmentForTesting(screens: screens, mouse: mouse, clientWindows: [primaryWindow]) {
      showCandidates(panel, at: primaryCaret)
      XCTAssertEqual(panel.position, primaryCaret)
      panel.hide()
      ParetlyCaretRect.withEnvironmentForTesting(
        screens: screens, mouse: secondaryMouse, clientWindows: [spanningWindow, primaryWindow]
      ) {
        showCandidates(panel, at: .zero)
        XCTAssertEqual(panel.position.origin, secondaryMouse)
        XCTAssertTrue(secondary.contains(panel.frame))
        panel.hide()
      }
      panel.adoptClientRect(.zero)
      XCTAssertEqual(panel.position.origin, mouse)
    }
  }

  func testLegacyResolverNormalizesCachedCaretAndChecksScreenWithoutWindows() {
    let screens = [primary, secondary]
    let mouse = primaryCaret.origin
    ParetlyCaretRect.withEnvironmentForTesting(screens: screens, mouse: mouse, clientWindows: []) {
      let first = ParetlyCaretRect.resolve(
        client: primaryCaret, screens: screens, lastValid: nil, mouse: mouse, clientWindows: []
      )
      XCTAssertEqual(first.lastValid, primaryCaret)
    }

    var narrow = primaryCaret
    narrow.size.width = 0.5
    let reused = ParetlyCaretRect.resolve(
      client: .zero, screens: screens, lastValid: narrow, mouse: mouse, clientWindows: []
    )
    XCTAssertEqual(reused.rect, primaryCaret)
    XCTAssertEqual(reused.lastValid, primaryCaret)
    let switched = ParetlyCaretRect.resolve(
      client: .zero, screens: screens, lastValid: reused.lastValid, mouse: secondaryMouse, clientWindows: []
    )
    XCTAssertEqual(switched.rect.origin, secondaryMouse)
    XCTAssertNil(switched.lastValid)
  }

  func testSameWindowKeepsSmallerOverlapCaretAfterHideUntilClearCaretCache() {
    let screens = [primary, secondary]
    let panel = makeCaretPanel(screens: screens)
    defer { panel.orderOut(nil) }
    let window = ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: spanningWindow)
    ParetlyCaretRect.withEnvironmentForTesting(screens: screens, mouse: secondaryMouse, clientWindows: [window]) {
      showCandidates(panel, at: primaryCaret)
      panel.hide()
      showCandidates(panel, at: .zero)
      XCTAssertEqual(panel.position, primaryCaret)
      XCTAssertTrue(primary.contains(panel.frame))
      XCTAssertFalse(secondary.intersects(panel.frame))

      panel.hide()
      panel.clearCaretCache()
      showCandidates(panel, at: .zero)
      XCTAssertEqual(panel.position.origin, secondaryMouse)
      XCTAssertTrue(secondary.contains(panel.frame))
      XCTAssertFalse(primary.intersects(panel.frame))
    }
  }

  func testCaretCacheRequiresMatchingWindowIDOwnerAndFrameWithinOnePoint() {
    let screens = [primary, secondary]
    let frame = spanningWindow
    let window = ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: frame)
    let first = ParetlyCaretRect.resolve(
      client: primaryCaret, screens: screens, lastValid: nil, mouse: secondaryMouse, clientWindows: [window]
    )
    XCTAssertEqual(first.lastValid, ParetlyCaretCache(
      rect: primaryCaret, windowID: 10, ownerPID: 101, windowFrame: frame
    ))
    let shifted = ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: frame.offsetBy(dx: 1, dy: -1))
    let reused = ParetlyCaretRect.resolve(
      client: .zero, screens: screens, lastValid: first.lastValid, mouse: secondaryMouse, clientWindows: [shifted]
    )
    XCTAssertEqual(reused.rect, primaryCaret)
    XCTAssertEqual(reused.lastValid, first.lastValid)

    for changed in [
      ParetlyClientWindow(windowID: 11, ownerPID: 101, frame: frame),
      ParetlyClientWindow(windowID: nil, ownerPID: 101, frame: frame),
      ParetlyClientWindow(windowID: 10, ownerPID: 202, frame: frame),
      ParetlyClientWindow(windowID: 10, ownerPID: nil, frame: frame),
      ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: frame.offsetBy(dx: 0, dy: 1.5)),
      ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: NSRect(x: 520, y: 80, width: 1718, height: 720))
    ] {
      // Check both losing and gaining identity information.
      for (before, after) in [(window, changed), (changed, window)] {
        let cached = ParetlyCaretRect.resolve(
          client: primaryCaret, screens: screens, lastValid: nil, mouse: secondaryMouse, clientWindows: [before]
        )
        XCTAssertEqual(cached.lastValid?.rect, primaryCaret, "\(before)")
        let switched = ParetlyCaretRect.resolve(
          client: .zero, screens: screens, lastValid: cached.lastValid, mouse: secondaryMouse, clientWindows: [after]
        )
        XCTAssertEqual(switched.rect.origin, secondaryMouse, "\(before) -> \(after)")
        XCTAssertNil(switched.lastValid, "\(before) -> \(after)")
      }
    }
  }

  func testForeignWindowsRetainWindowNumberAndOwnerAlongsideFrame() {
    let bounds = ["X": 0.0, "Y": 100.0, "Width": 800.0, "Height": 720.0]
    let info: [String: Any] = [
      kCGWindowOwnerPID as String: 101,
      kCGWindowLayer as String: 0,
      kCGWindowBounds as String: bounds
    ]
    var front = info
    front[kCGWindowNumber as String] = NSNumber(value: 10)
    let windows = ParetlyCaretRect.foreignWindows(
      from: [front, info], screens: [primary, secondary], frontmostPID: 101, excludingPID: 999
    )
    XCTAssertEqual(windows, [
      ParetlyClientWindow(windowID: 10, ownerPID: 101, frame: primaryWindow),
      ParetlyClientWindow(windowID: nil, ownerPID: 101, frame: primaryWindow)
    ])
  }

  private func makeCaretPanel(screens: [NSRect]) -> SquirrelPanel {
    let panel = SquirrelPanel(position: .zero)
    panel.screenFramesForTesting = screens
    let config = RoundedBubbleConfig()
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)
    return panel
  }

  private func showCandidates(_ panel: SquirrelPanel, at client: NSRect) {
    panel.adoptClientRect(client)
    panel.update(
      preedit: "ni", selRange: NSRange(location: 0, length: 2), caretPos: 2,
      candidates: ["你", "好"], comments: ["", ""], labels: ["1", "2"],
      highlighted: 0, page: 0, lastPage: true, update: true
    )
  }

  func testSpanningWindowWithoutCacheFallsBackToLargestOverlapScreenWhenMouseIsOutsideWindow() {
    let config = RoundedBubbleConfig()

    // Horizontal spanning window: mouse outside window (even on primary) falls back to secondary (largest overlap).
    let horizontalScreens = [primary, secondary]
    let horizontalWindow = NSRect(x: 520, y: 80, width: 1720, height: 720)
    for outsideMouse in [
      NSPoint(x: 200, y: 370),
      NSPoint(x: 1200, y: 40),
      NSPoint(x: -100, y: -100)
    ] {
      let resolved = ParetlyCaretRect.resolve(
        client: .zero,
        screens: horizontalScreens,
        lastValid: nil,
        mouse: outsideMouse,
        clientWindows: [horizontalWindow]
      )
      XCTAssertNil(resolved.lastValid)
      XCTAssertTrue(
        secondary.contains(resolved.rect.origin),
        "Outside mouse \(outsideMouse) must fall back to largest-overlap secondary screen, got \(resolved.rect)"
      )
      XCTAssertTrue(horizontalWindow.contains(resolved.rect.origin))
      XCTAssertFalse(primary.contains(resolved.rect.origin))

      let panel = SquirrelPanel(position: .zero)
      defer { panel.orderOut(nil) }
      panel.screenFramesForTesting = horizontalScreens
      panel.load(config: config, forDarkMode: false)
      panel.load(config: config, forDarkMode: true)
      ParetlyCaretRect.withEnvironmentForTesting(
        screens: horizontalScreens,
        mouse: outsideMouse,
        clientWindows: [horizontalWindow]
      ) {
        panel.adoptClientRect(.zero)
        panel.update(
          preedit: "ni",
          selRange: NSRange(location: 0, length: 2),
          caretPos: 2,
          candidates: ["你", "好"],
          comments: ["", ""],
          labels: ["1", "2"],
          highlighted: 0,
          page: 0,
          lastPage: true,
          update: true
        )
        XCTAssertTrue(secondary.contains(panel.frame), "Outside mouse \(outsideMouse): \(panel.frame)")
        XCTAssertFalse(primary.intersects(panel.frame))
      }
    }

    // Vertical spanning window: mouse outside window (even on lowerScreen) falls back to upperScreen (largest overlap).
    let lowerScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let upperScreen = NSRect(x: 0, y: 900, width: 1440, height: 900)
    let verticalScreens = [lowerScreen, upperScreen]
    let verticalWindow = NSRect(x: 160, y: 680, width: 1000, height: 820)
    for outsideMouse in [
      NSPoint(x: 440, y: 300),
      NSPoint(x: 80, y: 1200)
    ] {
      let resolved = ParetlyCaretRect.resolve(
        client: .zero,
        screens: verticalScreens,
        lastValid: nil,
        mouse: outsideMouse,
        clientWindows: [verticalWindow]
      )
      XCTAssertNil(resolved.lastValid)
      XCTAssertTrue(
        upperScreen.contains(resolved.rect.origin),
        "Outside mouse \(outsideMouse) must fall back to largest-overlap upperScreen, got \(resolved.rect)"
      )
      XCTAssertTrue(verticalWindow.contains(resolved.rect.origin))
      XCTAssertFalse(lowerScreen.contains(resolved.rect.origin))

      let panel = SquirrelPanel(position: .zero)
      defer { panel.orderOut(nil) }
      panel.screenFramesForTesting = verticalScreens
      panel.load(config: config, forDarkMode: false)
      panel.load(config: config, forDarkMode: true)
      ParetlyCaretRect.withEnvironmentForTesting(
        screens: verticalScreens,
        mouse: outsideMouse,
        clientWindows: [verticalWindow]
      ) {
        panel.adoptClientRect(.zero)
        panel.update(
          preedit: "ni",
          selRange: NSRange(location: 0, length: 2),
          caretPos: 2,
          candidates: ["你", "好"],
          comments: ["", ""],
          labels: ["1", "2"],
          highlighted: 0,
          page: 0,
          lastPage: true,
          update: true
        )
        XCTAssertTrue(upperScreen.contains(panel.frame), "Outside mouse \(outsideMouse): \(panel.frame)")
        XCTAssertFalse(lowerScreen.intersects(panel.frame))
      }
    }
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

final class ParetlyUpdateProgressActivationTests: XCTestCase {
  override func tearDown() {
    StalledDownloadURLProtocol.setStall(false)
    super.tearDown()
  }

  func testClosingProgressPanelInvalidatesDelayedActivationAndDisarmsCancelButton() throws {
    StalledDownloadURLProtocol.setStall(true)

    let presenter = ParetlyUpdatePresenter()
    presenter.urlSessionConfigurationProvider = {
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [StalledDownloadURLProtocol.self]
      return config
    }

    let release1 = ParetlyRelease(
      tag: "v0.1.0",
      version: ParetlyVersion.parse("0.1.0")!,
      notes: "",
      installer: ParetlyReleaseAsset(
        name: ParetlyRelease.packageName,
        byteCount: 128,
        downloadURL: URL(string: "https://paretly-stall.invalid/1.pkg")!
      ),
      checksum: ParetlyReleaseAsset(
        name: ParetlyRelease.checksumName,
        byteCount: 84,
        downloadURL: URL(string: "https://paretly-stall.invalid/1.pkg.sha256")!
      )
    )

    presenter.startDownloadForTesting(release1)
    let oldPanel = try XCTUnwrap(presenter.activeProgressPanel)
    let oldCancelButton = try XCTUnwrap(presenter.activeProgressCancelButton)
    XCTAssertTrue(oldPanel.isVisible)
    XCTAssertNotNil(oldCancelButton.target)
    XCTAssertNotNil(oldCancelButton.action)

    // Schedule delayed 0.2s bring-to-front activation (as checkManually() does),
    // then immediately cancel/close the progress panel before 0.2s elapses.
    ParetlyWindowActivation.show(oldPanel)
    presenter.cancelDownload()

    XCTAssertFalse(oldPanel.isVisible)
    XCTAssertNil(presenter.activeProgressPanel)
    XCTAssertNil(oldCancelButton.target, "Old Cancel button target must be cleared on closeProgress()")
    XCTAssertNil(oldCancelButton.action, "Old Cancel button action must be cleared on closeProgress()")

    // Wait past ParetlyWindowActivation.show's 0.2s asyncAfter callback: oldPanel must stay closed!
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    XCTAssertFalse(oldPanel.isVisible, "Closed progress panel must never be brought back to front by delayed activation")

    // Start a second download and ensure the closed panel / button can never cancel the new download.
    let release2 = ParetlyRelease(
      tag: "v0.2.0",
      version: ParetlyVersion.parse("0.2.0")!,
      notes: "",
      installer: ParetlyReleaseAsset(
        name: ParetlyRelease.packageName,
        byteCount: 256,
        downloadURL: URL(string: "https://paretly-stall.invalid/2.pkg")!
      ),
      checksum: ParetlyReleaseAsset(
        name: ParetlyRelease.checksumName,
        byteCount: 84,
        downloadURL: URL(string: "https://paretly-stall.invalid/2.pkg.sha256")!
      )
    )
    presenter.startDownloadForTesting(release2)
    let newPanel = try XCTUnwrap(presenter.activeProgressPanel)
    XCTAssertFalse(newPanel === oldPanel)
    XCTAssertTrue(newPanel.isVisible)

    oldPanel.cancelOperation(nil)
    oldCancelButton.performClick(nil)
    XCTAssertIdentical(presenter.activeProgressPanel, newPanel, "Stale progress panel must never cancel a new download")
    XCTAssertTrue(newPanel.isVisible)

    presenter.cancelDownload()
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    XCTAssertFalse(newPanel.isVisible)
  }
}

private final class StalledDownloadURLProtocol: URLProtocol {
  private static let lock = NSLock()
  private static var stall = false

  static func setStall(_ value: Bool) {
    lock.lock()
    stall = value
    lock.unlock()
  }

  private static func shouldStall() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return stall
  }

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    if !Self.shouldStall() {
      client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
  }

  override func stopLoading() {}
}
