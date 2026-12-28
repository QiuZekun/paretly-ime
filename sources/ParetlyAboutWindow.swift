//
//  ParetlyAboutWindow.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  About is a normal window, not the AppKit about panel. There is no About
//  nib. Both the settings menu bar and the input menu call `present()`.
//
//  The panel stayed blank because the scroll view's ideal size is zero and
//  that size was applied when the hosting controller became the content.
//  `setContentSize` had already run, so nothing put a real frame back.
//  Opening About from the input menu also lost the race with
//  `setActivationPolicy`: the window was ordered out before it was visible,
//  and the later activation passes treated "not visible" as "user closed it".

import AppKit
import SwiftUI

enum ParetlyAboutMetrics {
  static let width: CGFloat = 460
  static let height: CGFloat = 540
  static var size: NSSize { NSSize(width: width, height: height) }
}

struct ParetlyAboutPanelView: View {
  var identity: ParetlyAboutIdentity = ParetlyAbout.current()

  var body: some View {
    ScrollView {
      ParetlyAboutContent(identity: identity)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .top)
    }
    // A fixed proposal. `maxHeight: .infinity` on a ScrollView reports a
    // zero ideal size to NSHostingController, and the content view collapses.
    .frame(width: ParetlyAboutMetrics.width, height: ParetlyAboutMetrics.height)
    .background(Color(nsColor: .windowBackgroundColor))
    .onExitCommand {
      NSApp.keyWindow?.performClose(nil)
    }
  }
}

struct ParetlyAboutContent: View {
  var identity: ParetlyAboutIdentity

  var body: some View {
    VStack(spacing: 14) {
      icon
      Text(identity.name)
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      if !identity.versionLine.isEmpty {
        Text(identity.versionLine)
          .font(.body)
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
          .accessibilityIdentifier("ParetlyAboutVersion")
          .accessibilityLabel(Text(identity.versionLine))
      }
      Text(NSLocalizedString(identity.summary, comment: "About"))
        .font(.body)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380)
      VStack(alignment: .leading, spacing: 6) {
        Text(NSLocalizedString("Credits", comment: "About"))
          .font(.headline)
        Link(identity.squirrel, destination: identity.squirrelURL)
        Link(identity.librime, destination: identity.librimeURL)
        Link(identity.dictionary, destination: identity.dictionaryURL)
      }
      .frame(maxWidth: 380, alignment: .leading)
      Text(NSLocalizedString(identity.license, comment: "About"))
        .font(.body)
      Text(NSLocalizedString(identity.copyright, comment: "About"))
        .font(.body)
        .foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: 4) {
        Link(identity.repositoryURL.absoluteString, destination: identity.repositoryURL)
        Link(identity.releasesURL.absoluteString, destination: identity.releasesURL)
      }
      .font(.callout)
      .frame(maxWidth: 380, alignment: .leading)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 8)
  }

  @ViewBuilder
  private var icon: some View {
    if let image = ParetlyAppIcon.image {
      Image(nsImage: image)
        .resizable()
        .frame(width: 96, height: 96)
        .accessibilityLabel(Text("Paretly"))
    } else {
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .fill(Color(nsColor: .controlBackgroundColor))
        .frame(width: 96, height: 96)
        .overlay(Text("中").font(.largeTitle))
        .accessibilityLabel(Text("Paretly"))
    }
  }
}

private final class ParetlyAboutHost: NSHostingController<ParetlyAboutPanelView> {
  private var enforcingFrame = false

  override func viewDidLayout() {
    super.viewDidLayout()
    guard !enforcingFrame else { return }
    guard view.bounds.width < 2 || view.bounds.height < 2 else { return }
    enforcingFrame = true
    view.setFrameSize(ParetlyAboutMetrics.size)
    enforcingFrame = false
  }
}

final class ParetlyAboutController: NSWindowController, NSWindowDelegate {
  static let shared = ParetlyAboutController()

  /// Set by tests so a menu action shows a known version. Cleared when used.
  static var identityForNextPresentation: ParetlyAboutIdentity?

  func present(identity: ParetlyAboutIdentity? = nil) {
    let identity = identity ?? Self.identityForNextPresentation ?? ParetlyAbout.current()
    Self.identityForNextPresentation = nil
    // Foreground before the window exists, same as Settings. A window created
    // while this process is still an agent registers a second Dock tile.
    ParetlyWindowActivation.promote()
    if window == nil {
      installWindow(identity: identity)
    } else if let host = window?.contentViewController as? ParetlyAboutHost {
      host.rootView = ParetlyAboutPanelView(identity: identity)
      applyContentFrame()
    }
    labelContent(identity)
    if let window, !window.isVisible {
      placeOnTypingScreen(window)
    }
    ParetlyWindowActivation.show(window)
    applyContentFrame()
    window?.contentView?.layoutSubtreeIfNeeded()
  }

  func windowWillClose(_ notification: Notification) {
    let closing = notification.object as? NSWindow
    ParetlyWindowActivation.noteClosed(closing)
    DispatchQueue.main.async {
      ParetlyWindowActivation.sync(ignoring: closing)
    }
  }

  private func installWindow(identity: ParetlyAboutIdentity) {
    let host = ParetlyAboutHost(rootView: ParetlyAboutPanelView(identity: identity))
    // `.standardBounds` asks the scroll view for an ideal size and gets zero.
    // Deployment target is macOS 13.0. `safeAreaRegions` is 13.3, so the
    // fixed frame and viewDidLayout keep the content size instead.
    host.sizingOptions = []
    let size = ParetlyAboutMetrics.size
    let view = host.view
    view.translatesAutoresizingMaskIntoConstraints = true
    view.autoresizingMask = [.width, .height]
    view.setFrameSize(size)

    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    window.title = NSLocalizedString("About Paretly", comment: "About")
    window.titleVisibility = .visible
    window.titlebarAppearsTransparent = false
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.contentMinSize = size
    window.contentMaxSize = size
    window.delegate = self
    // Assigning the controller can adopt a zero preferred size. Set the
    // content size again afterwards and pin the hosting view to it.
    window.contentViewController = host
    window.setContentSize(size)
    self.window = window
    placeOnTypingScreen(window)
    applyContentFrame()
  }

  private func applyContentFrame() {
    guard let window else { return }
    let size = ParetlyAboutMetrics.size
    window.contentMinSize = size
    window.contentMaxSize = size
    if abs(window.contentRect(forFrameRect: window.frame).width - size.width) > 1
        || abs(window.contentRect(forFrameRect: window.frame).height - size.height) > 1 {
      window.setContentSize(size)
    }
    guard let content = window.contentView else { return }
    content.translatesAutoresizingMaskIntoConstraints = true
    content.autoresizingMask = [.width, .height]
    if content.bounds.width < 2 || content.bounds.height < 2 {
      content.setFrameSize(size)
    }
    content.layoutSubtreeIfNeeded()
  }

  private func labelContent(_ identity: ParetlyAboutIdentity) {
    // Headless tests never see SwiftUI Text as an NSTextField. The label is
    // the name and the version line the panel draws, so both are readable.
    let version = identity.versionLine
    let label = version.isEmpty ? identity.name : "\(identity.name) \(version)"
    window?.setAccessibilityIdentifier("ParetlyAbout")
    window?.setAccessibilityLabel(label)
    window?.contentView?.setAccessibilityIdentifier("ParetlyAbout")
    window?.contentView?.setAccessibilityLabel(label)
  }

  /// Center on the screen that holds the pointer, which is the screen the
  /// user is looking at when they choose About from the input menu.
  private func placeOnTypingScreen(_ window: NSWindow) {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
      ?? NSScreen.main
      ?? NSScreen.screens.first
    guard let screen else {
      window.center()
      return
    }
    var frame = window.frame
    let visible = screen.visibleFrame
    frame.size = window.frame.size
    frame.origin = NSPoint(
      x: visible.midX - frame.width / 2,
      y: visible.midY - frame.height / 2
    )
    window.setFrame(frame, display: false)
  }
}
