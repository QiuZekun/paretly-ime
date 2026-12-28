//
//  ParetlyTryTypingStub.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.
//
//  Stand-in for the app-target Rime session. Layout tests compile the try
//  field without librime; they never start a session.

import AppKit

final class ParetlyTryTyping {
  static let shared = ParetlyTryTyping()

  func begin(editor: NSTextView) {}

  func end() {}

  func handle(_ event: NSEvent, editor: NSTextView) -> Bool {
    if event.keyCode == 51 {
      let edit = ParetlyCommittedTextEdit.deleteBackward(
        in: editor.string,
        selectedRange: editor.selectedRange()
      )
      apply(edit, to: editor)
      return true
    }
    if event.keyCode == 117 {
      let edit = ParetlyCommittedTextEdit.deleteForward(
        in: editor.string,
        selectedRange: editor.selectedRange()
      )
      apply(edit, to: editor)
      return true
    }
    return false
  }

  func paste(_ text: String, in editor: NSTextView) {
    let clean = ParetlyCommittedTextEdit.sanitizeSingleLine(text)
    guard !clean.isEmpty else { return }
    let edit = ParetlyCommittedTextEdit.replace(
      in: editor.string,
      selectedRange: editor.selectedRange(),
      with: clean
    )
    apply(edit, to: editor)
  }

  func cutSelection(in editor: NSTextView) {
    let selected = editor.selectedRange()
    guard selected.length > 0 else { return }
    let edit = ParetlyCommittedTextEdit.replace(
      in: editor.string,
      selectedRange: selected,
      with: ""
    )
    apply(edit, to: editor)
  }

  func insertRaw(_ text: String) {}

  func replaceAll(_ text: String) {}

  private func apply(_ edit: ParetlyCommittedTextEdit.Result, to editor: NSTextView) {
    editor.string = edit.text
    let length = (editor.string as NSString).length
    let range = NSRange(location: min(max(0, edit.caretUTF16), length), length: 0)
    editor.setSelectedRange(range)
  }
}
