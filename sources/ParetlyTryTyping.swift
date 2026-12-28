//
//  ParetlyTryTyping.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  Rime session for the settings try-typing field. Kept separate from the
//  field view so layout tests can build the field without librime.

import AppKit

final class ParetlyTryTyping: SquirrelPanelInput {
  static let shared = ParetlyTryTyping()

  private var editor: NSTextView?
  private var committed = ""
  private var currentPreedit = ""
  private var active = false
  private var session: RimeSessionId = 0
  private var schemaId = ""
  private var inlinePreedit = true

  private var rimeAPI: RimeApi_stdbool {
    NSApp.squirrelAppDelegate.rimeAPI
  }

  func begin(editor: NSTextView) {
    // A settings refresh can replace the text view without a matching
    // resign/become pair. Treat a different view as a new editing session
    // so the candidate panel is allowed to show again.
    if !active || self.editor !== editor {
      committed = editor.string
      currentPreedit = ""
      active = true
    }
    self.editor = editor
  }

  func end() {
    guard active else { return }
    active = false
    currentPreedit = ""
    editor?.string = committed
    hidePanelIfOurs()
    destroySession()
    editor = nil
  }

  /// Drop the librime session destroyed by redeploy, clear any uncommitted
  /// preedit from the field, and hide the stale candidate bubble if this field
  /// owns it. Safe to call more than once. Does not touch the panel while
  /// another client (an external app) owns it.
  func noteDeployed() {
    let cleared = ParetlyTryTypingDeployState(
      hasSession: session != 0,
      schemaId: schemaId,
      inlinePreedit: inlinePreedit,
      active: active
    ).cleared()
    // Do not destroy_session: finalize has already freed it, and a second
    // destroy on a dead id is not safe. The next key creates a new one.
    session = 0
    schemaId = cleared.schemaId
    inlinePreedit = cleared.inlinePreedit
    active = cleared.active
    currentPreedit = ""
    showField(preedit: "", caretInPreedit: 0, inline: false)
    hidePanelIfOurs()
  }

  /// True when the field consumed the key.
  func handle(_ event: NSEvent, editor: NSTextView) -> Bool {
    // Apply & Deploy resigns the field (active becomes false) and the same
    // text view can keep receiving keys without another becomeFirstResponder.
    // showPanel refuses to run unless active, which is the missing bubble.
    begin(editor: editor)
    let hadPreedit = hasUncommittedPreedit()
    if !hadPreedit {
      committed = editor.string
    }
    let priorSelection = editor.selectedRange()
    guard ensureSession() else { return false }
    syncPanelOptions()
    let consumed = process(event)
    if consumed || hadPreedit {
      refresh()
    }
    if consumed {
      return true
    }
    if event.modifierFlags.contains(.control) {
      return true
    }
    if event.keyCode == 53 {
      DispatchQueue.main.async { [weak editor] in
        editor?.window?.makeFirstResponder(nil)
      }
      return true
    }
    if event.keyCode == 36 || event.keyCode == 76 {
      return true
    }
    return insertUnhandled(event, selectedRange: priorSelection)
  }

  func paste(_ text: String, in editor: NSTextView) {
    begin(editor: editor)
    let clean = ParetlyCommittedTextEdit.sanitizeSingleLine(text)
    guard !clean.isEmpty else { return }
    if hasUncommittedPreedit() {
      if session != 0 {
        _ = rimeAPI.process_key(session, Int32(XK_Escape), 0)
        refresh()
      }
      committed += clean
      showField(preedit: "", caretInPreedit: 0, inline: false)
      hidePanelIfOurs()
      return
    }
    committed = editor.string
    let edit = ParetlyCommittedTextEdit.replace(
      in: committed,
      selectedRange: editor.selectedRange(),
      with: clean
    )
    committed = edit.text
    showField(preedit: "", caretInPreedit: 0, inline: false, committedCaretUTF16: edit.caretUTF16)
    hidePanelIfOurs()
  }

  func cutSelection(in editor: NSTextView) {
    begin(editor: editor)
    if hasUncommittedPreedit() {
      if session != 0 {
        _ = rimeAPI.process_key(session, Int32(XK_Escape), 0)
      }
      showField(preedit: "", caretInPreedit: 0, inline: false)
      hidePanelIfOurs()
      return
    }
    committed = editor.string
    let selected = editor.selectedRange()
    guard selected.length > 0 else { return }
    let edit = ParetlyCommittedTextEdit.replace(in: committed, selectedRange: selected, with: "")
    committed = edit.text
    showField(preedit: "", caretInPreedit: 0, inline: false, committedCaretUTF16: edit.caretUTF16)
    hidePanelIfOurs()
  }

  func insertRaw(_ text: String) {
    if let editor {
      paste(text, in: editor)
      return
    }
    let clean = ParetlyCommittedTextEdit.sanitizeSingleLine(text)
    guard !clean.isEmpty else { return }
    if session != 0 {
      _ = rimeAPI.process_key(session, Int32(XK_Escape), 0)
      refresh()
    }
    committed += clean
    showField(preedit: "", caretInPreedit: 0, inline: false)
    hidePanelIfOurs()
  }

  func replaceAll(_ text: String) {
    if session != 0 {
      _ = rimeAPI.process_key(session, Int32(XK_Escape), 0)
    }
    committed = ParetlyCommittedTextEdit.sanitizeSingleLine(text)
    showField(preedit: "", caretInPreedit: 0, inline: false)
    hidePanelIfOurs()
  }

  func selectCandidate(_ index: Int) -> Bool {
    guard session != 0 else { return false }
    let success = rimeAPI.select_candidate_on_current_page(session, index)
    if success {
      refresh()
    }
    return success
  }

  func page(up: Bool) -> Bool {
    guard session != 0 else { return false }
    let handled = rimeAPI.change_page(session, up)
    if handled {
      refresh()
    }
    return handled
  }

  func moveCaret(forward: Bool) -> Bool {
    guard session != 0, let input = rimeAPI.get_input(session) else { return false }
    let current = rimeAPI.get_caret_pos(session)
    if forward {
      if current <= 0 {
        return false
      }
      rimeAPI.set_caret_pos(session, current - 1)
    } else {
      let inputStr = String(cString: input)
      if current >= inputStr.utf8.count {
        return false
      }
      rimeAPI.set_caret_pos(session, current + 1)
    }
    refresh()
    return true
  }

  private func ensureSession() -> Bool {
    if session != 0, rimeAPI.find_session(session) {
      return true
    }
    session = rimeAPI.create_session()
    schemaId = ""
    guard session != 0 else { return false }
    let bundleID = Bundle.main.bundleIdentifier ?? ParetlyInputSource.bundleIdentifier
    if let appOptions = NSApp.squirrelAppDelegate.config?.getAppOptions(bundleID) {
      for (key, value) in appOptions {
        rimeAPI.set_option(session, key, value)
      }
    }
    return true
  }

  private func destroySession() {
    if session != 0 {
      _ = rimeAPI.destroy_session(session)
      session = 0
    }
    schemaId = ""
  }

  private func syncPanelOptions() {
    guard session != 0, let panel = NSApp.squirrelAppDelegate.panel else { return }
    if panel.linear != rimeAPI.get_option(session, "_linear") {
      rimeAPI.set_option(session, "_linear", panel.linear)
    }
    if panel.vertical != rimeAPI.get_option(session, "_vertical") {
      rimeAPI.set_option(session, "_vertical", panel.vertical)
    }
  }

  private func process(_ event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags
    var keyChars = event.charactersIgnoringModifiers
    let capital = modifiers.isSubset(of: [.shift, .capsLock])
    if let code = keyChars?.first,
       (capital && !code.isLetter) || (!capital && !code.isASCII) {
      keyChars = event.characters
    }
    guard let char = keyChars?.first else { return false }
    let keycode = SquirrelKeycode.osxKeycodeToRime(
      keycode: event.keyCode,
      keychar: char,
      shift: modifiers.contains(.shift),
      caps: modifiers.contains(.capsLock)
    )
    guard keycode != 0, keycode != UInt32(XK_VoidSymbol) else { return false }
    let rimeModifiers = SquirrelKeycode.osxModifiersToRime(modifiers: modifiers)
    return rimeAPI.process_key(session, Int32(keycode), Int32(rimeModifiers))
  }

  private func refresh() {
    guard session != 0 else { return }
    consumeCommit()
    noteSchema()
    var ctx = RimeContext_stdbool.rimeStructInit()
    guard rimeAPI.get_context(session, &ctx) else {
      showField(preedit: "", caretInPreedit: 0, inline: inlinePreedit)
      hidePanelIfOurs()
      return
    }
    defer { _ = rimeAPI.free_context(&ctx) }
    let preedit = ctx.composition.preedit.map { String(cString: $0) } ?? ""
    let selection = ParetlyPreeditSelection.resolve(
      in: preedit,
      selStartUTF8: Int(ctx.composition.sel_start),
      selEndUTF8: Int(ctx.composition.sel_end),
      caretUTF8: Int(ctx.composition.cursor_pos)
    )
    let selRange = selection.selRange
    let caretPos = selection.caretPos
    let menu = readMenu(ctx)
    showField(preedit: preedit, caretInPreedit: caretPos, inline: inlinePreedit)
    showPanel(preedit: inlinePreedit ? "" : preedit, selRange: selRange, caret: caretPos, menu: menu)
  }

  private func consumeCommit() {
    var commitText = RimeCommit.rimeStructInit()
    guard rimeAPI.get_commit(session, &commitText) else { return }
    defer { _ = rimeAPI.free_commit(&commitText) }
    if let text = commitText.text {
      committed += String(cString: text)
    }
  }

  private func noteSchema() {
    var status = RimeStatus_stdbool.rimeStructInit()
    guard rimeAPI.get_status(session, &status) else { return }
    defer { _ = rimeAPI.free_status(&status) }
    guard let schema = status.schema_id else { return }
    let name = String(cString: schema)
    guard schemaId != name else { return }
    schemaId = name
    NSApp.squirrelAppDelegate.loadSettings(for: name)
    guard let panel = NSApp.squirrelAppDelegate.panel else { return }
    inlinePreedit = (panel.inlinePreedit && !rimeAPI.get_option(session, "no_inline")) || rimeAPI.get_option(session, "inline")
    rimeAPI.set_option(session, "soft_cursor", !inlinePreedit)
  }

  private struct MenuSnapshot {
    var candidates: [String] = []
    var comments: [String] = []
    var labels: [String] = []
    var highlighted = 0
    var page = 0
    var lastPage = true
  }

  private func readMenu(_ ctx: RimeContext_stdbool) -> MenuSnapshot {
    let count = Int(ctx.menu.num_candidates)
    var candidates = [String]()
    var comments = [String]()
    if count > 0 {
      for index in 0..<count {
        let candidate = ctx.menu.candidates[index]
        candidates.append(candidate.text.map { String(cString: $0) } ?? "")
        comments.append(candidate.comment.map { String(cString: $0) } ?? "")
      }
    }
    var labels = [String]()
    // swiftlint:disable identifier_name
    if let select_keys = ctx.menu.select_keys {
      labels = String(cString: select_keys).map { String($0) }
    } else if let select_labels = ctx.select_labels {
      let pageSize = Int(ctx.menu.page_size)
      for index in 0..<pageSize {
        labels.append(select_labels[index].map { String(cString: $0) } ?? "")
      }
    }
    // swiftlint:enable identifier_name
    var menu = MenuSnapshot()
    menu.candidates = candidates
    menu.comments = comments
    menu.labels = labels
    menu.highlighted = Int(ctx.menu.highlighted_candidate_index)
    menu.page = Int(ctx.menu.page_no)
    menu.lastPage = ctx.menu.is_last_page
    return menu
  }

  private func hasUncommittedPreedit() -> Bool {
    if !currentPreedit.isEmpty {
      return true
    }
    if session != 0, let input = rimeAPI.get_input(session), input.pointee != 0 {
      return true
    }
    return false
  }

  private func showField(
    preedit: String,
    caretInPreedit: Int,
    inline: Bool,
    committedCaretUTF16: Int? = nil
  ) {
    currentPreedit = preedit
    guard let editor else { return }
    let display = inline ? committed + preedit : committed
    let caret: Int
    if inline, !preedit.isEmpty {
      caret = (committed as NSString).length + min(max(0, caretInPreedit), (preedit as NSString).length)
    } else if let committedCaretUTF16 {
      caret = min(max(0, committedCaretUTF16), (display as NSString).length)
    } else {
      caret = (display as NSString).length
    }
    let font = editor.font ?? .systemFont(ofSize: NSFont.systemFontSize)
    if editor.string != display {
      editor.string = display
    }
    let total = (editor.string as NSString).length
    let base: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor.labelColor
    ]
    if total > 0 {
      editor.textStorage?.setAttributes(base, range: NSRange(location: 0, length: total))
    }
    if inline, !preedit.isEmpty {
      let start = (committed as NSString).length
      let length = (preedit as NSString).length
      if length > 0, start + length <= total {
        editor.textStorage?.addAttribute(
          .underlineStyle,
          value: NSUnderlineStyle.single.rawValue,
          range: NSRange(location: start, length: length)
        )
      }
    }
    let length = (editor.string as NSString).length
    let range = NSRange(location: min(caret, length), length: 0)
    editor.setSelectedRange(range)
    editor.scrollRangeToVisible(range)
  }

  private func showPanel(preedit: String, selRange: NSRange, caret: Int, menu: MenuSnapshot) {
    guard active, let panel = NSApp.squirrelAppDelegate.panel else { return }
    if preedit.isEmpty, menu.candidates.isEmpty {
      hidePanelIfOurs()
      return
    }
    panel.inputController = self
    panel.position = caretScreenRect()
    if let window = editor?.window {
      panel.reclaimForTryField(above: window)
    }
    panel.update(
      preedit: preedit,
      selRange: selRange,
      caretPos: caret,
      candidates: menu.candidates,
      comments: menu.comments,
      labels: menu.labels,
      highlighted: menu.highlighted,
      page: menu.page,
      lastPage: menu.lastPage,
      update: true
    )
  }

  private func hidePanelIfOurs() {
    guard let panel = NSApp.squirrelAppDelegate.panel, owns(panel) else { return }
    panel.inputController = nil
    panel.hide()
  }

  private func owns(_ panel: SquirrelPanel) -> Bool {
    panel.inputController === self
  }

  private func caretScreenRect() -> NSRect {
    guard let editor, let window = editor.window else { return .zero }
    if let container = editor.textContainer {
      editor.layoutManager?.ensureLayout(for: container)
    }
    var actual = NSRange(location: NSNotFound, length: 0)
    let rect = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: &actual)
    if rect.height >= 1, NSScreen.screens.contains(where: { $0.frame.intersects(rect) }) {
      var caret = rect
      if caret.width < 1 {
        caret.size.width = 1
      }
      return caret
    }
    let local = editor.bounds.isEmpty ? editor.superview?.bounds ?? editor.bounds : editor.bounds
    let screen = window.convertToScreen(editor.convert(local, to: nil))
    if screen.height >= 1 {
      return screen
    }
    return window.frame
  }

  private func insertUnhandled(_ event: NSEvent, selectedRange: NSRange) -> Bool {
    if event.keyCode == 51 {
      let edit = ParetlyCommittedTextEdit.deleteBackward(in: committed, selectedRange: selectedRange)
      committed = edit.text
      showField(preedit: "", caretInPreedit: 0, inline: false, committedCaretUTF16: edit.caretUTF16)
      return true
    }
    if event.keyCode == 117 {
      let edit = ParetlyCommittedTextEdit.deleteForward(in: committed, selectedRange: selectedRange)
      committed = edit.text
      showField(preedit: "", caretInPreedit: 0, inline: false, committedCaretUTF16: edit.caretUTF16)
      return true
    }
    guard let text = event.characters, !text.isEmpty else { return false }
    let printable = text.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value < 0xF700 }
    guard printable else { return false }
    let edit = ParetlyCommittedTextEdit.replace(in: committed, selectedRange: selectedRange, with: text)
    committed = edit.text
    showField(preedit: "", caretInPreedit: 0, inline: false, committedCaretUTF16: edit.caretUTF16)
    return true
  }
}
