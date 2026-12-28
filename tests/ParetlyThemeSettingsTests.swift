//
//  ParetlyThemeSettingsTests.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.

import AppKit
import XCTest

final class ParetlyThemeSettingsTests: XCTestCase {
  func testMergeBundledUserAndCustomPatch() {
    let loaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, userYAML: userFixture, customYAML: customFixture)
    XCTAssertEqual(loaded.schemes.map(\.id), ["native", "clean_white", "extra"])
    XCTAssertEqual(loaded.schemes[0].name, "系統配色")
    XCTAssertTrue(loaded.schemes[0].isNative)
    XCTAssertEqual(loaded.schemes[1].name, "简约白")
    XCTAssertEqual(loaded.schemes[1].fields["back_color"], .string("0xffffff"))
    XCTAssertEqual(loaded.schemes[1].fields["text_color"], .string("0x808080"))
    XCTAssertEqual(loaded.schemes[1].palette.back, .rgb(255, 255, 255))
    XCTAssertEqual(loaded.schemes[1].palette.text, .rgb(128, 128, 128))
    XCTAssertEqual(loaded.schemes[2].name, "Extra")
    XCTAssertEqual(loaded.schemes[2].fields["text_color"], .string("0xabcdef"))
    XCTAssertEqual(loaded.schemes[2].palette.candidateText.red, 239)
    XCTAssertEqual(loaded.schemes[2].palette.candidateText.green, 205)
    XCTAssertEqual(loaded.schemes[2].palette.candidateText.blue, 171)

    XCTAssertEqual(loaded.baseline.colorScheme, "native")
    XCTAssertEqual(loaded.baseline.colorSchemeDark, "clean_black")
    XCTAssertEqual(loaded.baseline.fontPoint, 18)
    XCTAssertEqual(loaded.baseline.cornerRadius, 7)
    XCTAssertEqual(loaded.baseline.labelFontPoint, 13)
    XCTAssertEqual(loaded.effective.colorScheme, "aqua")
    XCTAssertEqual(loaded.effective.colorSchemeDark, "clean_black")
    XCTAssertEqual(loaded.effective.cornerRadius, 12)
    XCTAssertEqual(loaded.effective.fontPoint, 18)
    XCTAssertEqual(loaded.effective.candidateListLayout, "stacked")
  }

  func testWritesOnlyChangedKeysAndKeepsOtherPatches() {
    let loaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, userYAML: userFixture, customYAML: customFixture)
    var edited = loaded.effective
    edited.fontPoint = 20
    let edits = ParetlyThemeDocument.changedPatchEdits(baseline: loaded.baseline, loaded: loaded.effective, edited: edited)
    XCTAssertEqual(edits, ["style/font_point": .set(.int(20))])
    let rendered = ParetlyThemeDocument.applyEdits(original: customFixture, edits: edits)
    XCTAssertEqual(rendered, """
    # keep me
    patch:
      style/color_scheme: aqua
      app_options/com.apple.Terminal/ascii_mode: false
      preset_color_schemes/extra/text_color: 0xabcdef
      # note
      style:
        corner_radius: 12
        font_point: 20

    keyboard_layout: last

    """)
  }

  func testRevertingToBaselineRemovesThoseKeysOnly() {
    let loaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, userYAML: userFixture, customYAML: customFixture)
    var edited = loaded.effective
    edited.colorScheme = loaded.baseline.colorScheme
    edited.cornerRadius = loaded.baseline.cornerRadius
    let edits = ParetlyThemeDocument.changedPatchEdits(baseline: loaded.baseline, loaded: loaded.effective, edited: edited)
    XCTAssertEqual(edits["style/color_scheme"], .remove)
    XCTAssertEqual(edits["style/corner_radius"], .remove)
    XCTAssertNil(edits["style/font_point"])
    let rendered = ParetlyThemeDocument.applyEdits(original: customFixture, edits: edits)
    XCTAssertEqual(rendered, """
    # keep me
    patch:
      app_options/com.apple.Terminal/ascii_mode: false
      preset_color_schemes/extra/text_color: 0xabcdef
      # note

    keyboard_layout: last

    """)
  }

  func testUnchangedApplyDoesNotRewriteFile() {
    let loaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, userYAML: userFixture, customYAML: customFixture)
    let edits = ParetlyThemeDocument.changedPatchEdits(baseline: loaded.baseline, loaded: loaded.effective, edited: loaded.effective)
    XCTAssertTrue(edits.isEmpty)
    XCTAssertNil(ParetlyThemeDocument.applyEdits(original: customFixture, edits: edits))
  }

  func testCommentOnUpdatedLineIsKept() {
    let original = "patch:\n  style/font_point: 16 # keep\n"
    let rendered = ParetlyThemeDocument.applyEdits(original: original, edits: ["style/font_point": .set(.int(18))])
    XCTAssertEqual(rendered, "patch:\n  style/font_point: 18 # keep\n")
  }

  func testNewFileContainsOnlySetKeys() {
    let rendered = ParetlyThemeDocument.applyEdits(original: nil, edits: [
      "style/color_scheme": .set(.string("clean_white")),
      "style/font_point": .set(.int(18))
    ])
    XCTAssertEqual(rendered, """
    # Paretly settings
    # encoding: utf-8

    patch:
      style/color_scheme: clean_white
      style/font_point: 18

    """)
  }

  func testBackupIsCreatedOnce() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("paretly-theme-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let custom = directory.appendingPathComponent(ParetlyThemeDocument.customFileName)
    let original = "patch:\n  style/font_point: 18\n  app_options/keep: true\n"
    try original.write(to: custom, atomically: true, encoding: .utf8)

    XCTAssertTrue(try ParetlyThemeDocument.writeCustomFile(edits: ["style/corner_radius": .set(.int(9))], userDirectory: directory))
    let backup = directory.appendingPathComponent(ParetlyThemeDocument.customBackupFileName)
    XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), original)

    XCTAssertTrue(try ParetlyThemeDocument.writeCustomFile(edits: ["style/corner_radius": .set(.int(11))], userDirectory: directory))
    XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), original)
    let body = try String(contentsOf: custom, encoding: .utf8)
    XCTAssertTrue(body.contains("style/corner_radius: 11"))
    XCTAssertFalse(body.contains("style/corner_radius: 9"))
    XCTAssertTrue(body.contains("style/font_point: 18"))
    XCTAssertTrue(body.contains("app_options/keep: true"))
    XCTAssertFalse(try ParetlyThemeDocument.writeCustomFile(edits: [:], userDirectory: directory))
  }

  func testCreatesCustomFileWithoutBackupWhenNoneExists() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("paretly-theme-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let edits: [String: PatchEdit] = ["style/color_scheme_dark": .set(.string("clean_black"))]
    XCTAssertTrue(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory))
    let backup = directory.appendingPathComponent(ParetlyThemeDocument.customBackupFileName)
    XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
    let body = try String(contentsOf: directory.appendingPathComponent(ParetlyThemeDocument.customFileName), encoding: .utf8)
    XCTAssertTrue(body.contains("style/color_scheme_dark: clean_black"))
    XCTAssertFalse(body.contains("style/color_scheme:"))
  }

  func testColorChannelsAndQuotedScalars() {
    let bgr = ParetlyThemeDocument.parseColor(.string("0x112233"), format: nil)
    XCTAssertEqual(bgr, .rgb(0x33, 0x22, 0x11))
    let abgr = ParetlyThemeDocument.parseColor(.string("0x80112233"), format: nil)
    XCTAssertEqual(abgr?.red, 0x33)
    XCTAssertEqual(abgr?.green, 0x22)
    XCTAssertEqual(abgr?.blue, 0x11)
    XCTAssertEqual(abgr?.alpha ?? -1, 128.0 / 255.0, accuracy: 0.0001)
    let rgba = ParetlyThemeDocument.parseColor(.string("0x010203"), format: "rgba")
    XCTAssertEqual(rgba, .rgb(1, 2, 3))
    XCTAssertNil(ParetlyThemeDocument.parseColor(.string("blue"), format: nil))

    let parsed = ParetlyThemeDocument.load(bundledYAML: """
    preset_color_schemes:
      dust:
        name: 浮尘／Dust
        candidate_format: \"%c\\u2005%@\"
    style:
      font_point: 18.0
      corner_radius: 7  # window
    """)
    XCTAssertEqual(parsed.schemes.first?.name, "浮尘")
    XCTAssertEqual(parsed.schemes.first?.fields["candidate_format"], .string("%c\u{2005}%@"))
    XCTAssertEqual(parsed.effective.fontPoint, 18)
    XCTAssertEqual(parsed.effective.cornerRadius, 7)
  }

  func testValidationRanges() {
    var settings = ThemeSettings.fallback
    XCTAssertNil(ParetlyThemeDocument.validate(settings, knownSchemeIDs: ["native", "clean_black"]))
    settings.colorScheme = "missing"
    XCTAssertEqual(ParetlyThemeDocument.validate(settings, knownSchemeIDs: ["native"]), "Unknown light color scheme.")
    settings = ThemeSettings.fallback
    settings.candidateListLayout = "horizontal"
    XCTAssertEqual(ParetlyThemeDocument.validate(settings, knownSchemeIDs: []), "Layout must be horizontal or vertical.")
    settings = ThemeSettings.fallback
    settings.fontPoint = 11
    XCTAssertEqual(ParetlyThemeDocument.validate(settings, knownSchemeIDs: []), "Candidate size must be between 12 and 28.")
    settings.fontPoint = 12
    settings.labelFontPoint = 9
    XCTAssertEqual(ParetlyThemeDocument.validate(settings, knownSchemeIDs: []), "Label size must be between 10 and 24.")
    settings.labelFontPoint = 10
    settings.cornerRadius = 21
    XCTAssertEqual(ParetlyThemeDocument.validate(settings, knownSchemeIDs: []), "Corner radius must be between 0 and 20.")
    XCTAssertNil(ParetlyThemeDocument.validate(ThemeSettings.fallback, knownSchemeIDs: []))
  }

  func testShippedCleanBlackIsDarkCounterpart() throws {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let text = try String(contentsOf: url, encoding: .utf8)
    let loaded = ParetlyThemeDocument.load(bundledYAML: text)
    XCTAssertEqual(loaded.effective.colorScheme, "native")
    XCTAssertEqual(loaded.effective.colorSchemeDark, "clean_black")
    let white = try XCTUnwrap(loaded.schemes.first { $0.id == "clean_white" })
    let black = try XCTUnwrap(loaded.schemes.first { $0.id == "clean_black" })
    XCTAssertEqual(black.name, "简约黑")
    XCTAssertEqual(black.fields["name"], .string("简约黑／Clean Black"))
    XCTAssertFalse(black.isNative)
    let shared = [
      "candidate_list_layout",
      "candidate_format",
      "corner_radius",
      "border_height",
      "border_width",
      "font_point",
      "label_font_point"
    ]
    for key in shared {
      XCTAssertEqual(black.fields[key], white.fields[key], key)
    }
    XCTAssertEqual(black.fields["candidate_list_layout"], .string("linear"))
    XCTAssertEqual(black.fields["candidate_format"], .string("%c %@"))
    XCTAssertGreaterThan(black.palette.hilitedCandidateText.blue, black.palette.hilitedCandidateText.red)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.candidateText, on: black.palette.back), 7)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.text, on: black.palette.back), 4.5)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.label, on: black.palette.back), 4.5)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.comment, on: black.palette.back), 4.5)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.hilitedCandidateText, on: black.palette.back), 4.5)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.hilitedCandidateLabel, on: black.palette.back), 4.5)
    XCTAssertGreaterThanOrEqual(contrast(black.palette.hilitedText, on: black.palette.back), 4.5)
  }

  func testFlowPatchAndUnreadableCustomFilesAreProtectedFromOverwrite() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("paretly-protect-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let customURL = directory.appendingPathComponent(ParetlyThemeDocument.customFileName)
    let backupURL = directory.appendingPathComponent(ParetlyThemeDocument.customBackupFileName)
    let edits: [String: PatchEdit] = ["style/font_point": .set(.int(20))]

    let flowSamples = [
      "patch: { style/font_point: 16, app_options/com.apple.Terminal/ascii_mode: false }\n",
      "patch:\n  { style/font_point: 16 }\n",
      "# user custom notes without patch header\nkeyboard_layout: last\n",
      "patch:\n  style: { font_point: 16 }\n"
    ]
    for sample in flowSamples {
      XCTAssertNil(ParetlyThemeDocument.applyEdits(original: sample, edits: edits))
      try sample.write(to: customURL, atomically: true, encoding: .utf8)
      XCTAssertThrowsError(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory))
      XCTAssertEqual(try String(contentsOf: customURL, encoding: .utf8), sample)
      XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    // Corrupt UTF-8 bytes must throw on read instead of being treated as a missing file.
    let invalidUTF8 = Data([0xFF, 0xFE, 0x80, 0x81])
    try invalidUTF8.write(to: customURL, options: .atomic)
    XCTAssertThrowsError(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory))
    XCTAssertEqual(try Data(contentsOf: customURL), invalidUTF8)
    XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))

    if geteuid() != 0 {
      let protectedBody = "patch:\n  style/font_point: 16\n"
      try protectedBody.write(to: customURL, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: customURL.path)
      defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: customURL.path)
      }
      XCTAssertThrowsError(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory))
      try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: customURL.path)
      XCTAssertEqual(try String(contentsOf: customURL, encoding: .utf8), protectedBody)
    }
  }

  func testNullDeletionPatchIsNeverDeletedWhileEmptyStyleContainerIsCleanedUp() {
    let original = """
    patch:
      app_options/com.apple.Terminal:
      app_options:
        com.googlecode.iterm2:
      style:
        corner_radius: 12
    """

    let added = ParetlyThemeDocument.applyEdits(
      original: original,
      edits: ["style/font_point": .set(.int(20))]
    )
    XCTAssertEqual(added, """
    patch:
      app_options/com.apple.Terminal:
      app_options:
        com.googlecode.iterm2:
      style:
        corner_radius: 12
        font_point: 20

    """)

    let removed = ParetlyThemeDocument.applyEdits(
      original: original,
      edits: ["style/corner_radius": .remove]
    )
    XCTAssertEqual(removed, """
    patch:
      app_options/com.apple.Terminal:
      app_options:
        com.googlecode.iterm2:

    """)
  }

  func testFourSpaceNestedMapPreservesChildIndentation() {
    let original = """
    patch:
        style:
            corner_radius: 12
    """
    let rendered = ParetlyThemeDocument.applyEdits(
      original: original,
      edits: ["style/font_point": .set(.int(20))]
    )
    XCTAssertEqual(rendered, """
    patch:
        style:
            corner_radius: 12
            font_point: 20

    """)
  }

  func testQuotedKeysAreRecognizedAndUpdatedWithoutDuplicates() {
    let original = """
    patch:
      "style/font_point": 16 # keep comment
      'style/corner_radius': 10
      "style":
        'label_font_point': 12
    """
    let loaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, customYAML: original)
    XCTAssertEqual(loaded.effective.fontPoint, 16)
    XCTAssertEqual(loaded.effective.cornerRadius, 10)
    XCTAssertEqual(loaded.effective.labelFontPoint, 12)

    let rendered = ParetlyThemeDocument.applyEdits(
      original: original,
      edits: [
        "style/font_point": .set(.int(20)),
        "style/corner_radius": .set(.int(14)),
        "style/label_font_point": .set(.int(15))
      ]
    )
    XCTAssertEqual(rendered, """
    patch:
      "style/font_point": 20 # keep comment
      'style/corner_radius': 14
      "style":
        'label_font_point': 15

    """)
  }

  func testHugeFloatingPointFontSizesDoNotCrashAndFallBackSafely() throws {
    let custom = """
    patch:
      style/font_point: 9223372036854775808.0
      style/label_font_point: -9223372036854777856.0
      style/corner_radius: 999999999999999999999999.0
    """
    let loaded = ParetlyThemeDocument.load(
      bundledYAML: bundledFixture,
      customYAML: custom
    )
    XCTAssertEqual(loaded.effective.fontPoint, 16)
    XCTAssertEqual(loaded.effective.labelFontPoint, 13)
    XCTAssertEqual(loaded.effective.cornerRadius, 7)
    XCTAssertTrue(ParetlyThemeDocument.patchedStyleKeys(in: custom).isEmpty)
    XCTAssertTrue(
      ParetlyThemeDocument.patchedStyleKeys(
        in: """
        patch:
          style/font_point: 0
          style/label_font_point: 201
          style/corner_radius: -1
        """
      ).isEmpty
    )

    var settings = ThemeSettings.fallback
    settings.apply(.fontPoint, value: .double(9223372036854775808.0))
    settings.apply(.labelFontPoint, value: .double(.infinity))
    settings.apply(.cornerRadius, value: .double(.nan))
    XCTAssertEqual(settings, ThemeSettings.fallback)

    let bundledURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let bundled = try String(contentsOf: bundledURL, encoding: .utf8)
    let allLoaded = ParetlyThemeDocument.load(bundledYAML: bundled)
    let cleanBlack = try XCTUnwrap(allLoaded.schemes.first { $0.id == "clean_black" })

    // Even when librime/yaml-cpp hands huge finite doubles to SquirrelTheme,
    // SquirrelTheme must reject them and never construct an NSFont of 9.22e18 pt.
    let hugeNativeConfig = ExtremeMetricsThemeConfig(
      scheme: nil,
      fontPoint: 9223372036854775808.0,
      labelFontPoint: -9223372036854777856.0,
      commentFontPoint: .infinity,
      cornerRadius: 9223372036854775808.0
    )
    let nativeTheme = SquirrelTheme()
    nativeTheme.load(config: hugeNativeConfig, dark: false, userStyleOverrides: ParetlyThemeDocument.patchedStyleKeys(in: custom))
    XCTAssertEqual(nativeTheme.font.pointSize, SquirrelTheme.defaultFontSize, accuracy: 0.01)
    XCTAssertEqual(nativeTheme.labelFont.pointSize, SquirrelTheme.defaultFontSize, accuracy: 0.01)
    XCTAssertEqual(nativeTheme.commentFont.pointSize, SquirrelTheme.defaultFontSize, accuracy: 0.01)
    XCTAssertEqual(nativeTheme.cornerRadius, 0, accuracy: 0.01)

    let hugeCleanBlackConfig = ExtremeMetricsThemeConfig(
      scheme: cleanBlack,
      fontPoint: 9223372036854775808.0,
      labelFontPoint: 9223372036854775808.0,
      commentFontPoint: 5000,
      cornerRadius: -50
    )
    let darkTheme = SquirrelTheme()
    darkTheme.load(config: hugeCleanBlackConfig, dark: true, userStyleOverrides: ParetlyThemeDocument.patchedStyleKeys(in: custom))
    XCTAssertEqual(darkTheme.font.pointSize, 16, accuracy: 0.01)
    XCTAssertEqual(darkTheme.labelFont.pointSize, 12, accuracy: 0.01)
    XCTAssertEqual(darkTheme.commentFont.pointSize, 16, accuracy: 0.01)
    XCTAssertEqual(darkTheme.cornerRadius, 6, accuracy: 0.01)
  }

  func testYamlAnchorsAndAliasesAreProtectedAndNeverMisreportSaveOrDeploy() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("paretly-anchors-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let bundledURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let customURL = directory.appendingPathComponent(ParetlyThemeDocument.customFileName)
    let backupURL = directory.appendingPathComponent(ParetlyThemeDocument.customBackupFileName)
    let edits: [String: PatchEdit] = ["style/font_point": .set(.int(20))]

    let anchorSamples = [
      """
      patch:
        style/font_point: &size 16
        style/label_font_point: *size
      """,
      """
      defaults: &defaults
        corner_radius: 10
      patch:
        style:
          <<: *defaults
          font_point: 16
      """,
      """
      patch:
        custom_list: [&item foo, *item]
        style/font_point: 16
      """
    ]

    for sample in anchorSamples {
      XCTAssertNil(ParetlyThemeDocument.applyEdits(original: sample, edits: edits))
      XCTAssertThrowsError(try ParetlyThemeDocument.applyEditsValidated(original: sample, edits: edits)) { error in
        guard case .unsupportedCustomYAML = error as? ThemeDocumentError else {
          XCTFail("Expected ThemeDocumentError.unsupportedCustomYAML, got \(error)")
          return
        }
      }
      let originalBytes = Data(sample.utf8)
      try originalBytes.write(to: customURL, options: .atomic)
      XCTAssertThrowsError(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory)) { error in
        guard case .unsupportedCustomYAML = error as? ThemeDocumentError else {
          XCTFail("Expected ThemeDocumentError.unsupportedCustomYAML, got \(error)")
          return
        }
      }
      XCTAssertEqual(try Data(contentsOf: customURL), originalBytes)
      XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))

      var deployCount = 0
      let model = ParetlySettingsModel(
        userDirectoryProvider: { directory },
        bundledConfigURLProvider: { bundledURL },
        deployHandler: {
          deployCount += 1
          return true
        }
      )
      model.reload()
      model.fontPoint = 22
      model.applyAndDeploy()
      XCTAssertEqual(deployCount, 0)
      XCTAssertEqual(model.statusKind, .err)
      XCTAssertNotEqual(model.statusText, NSLocalizedString("Saved and redeployed.", comment: "Settings"))
      XCTAssertEqual(try Data(contentsOf: customURL), originalBytes)
    }

    // Ampersands/asterisks inside comments, quoted strings, plain URLs/regexes,
    // or block scalar bodies are NOT YAML anchors/aliases and remain editable.
    let safeCustom = """
    # comment with &size and *size
    patch:
      preset_color_schemes/clean_black/candidate_format: "%c & %@ * 2"
      translator/preedit_format: xform/a*b/c/
      note_url: https://example.com/?a=1&b=2
      note_block: |
        &not_an_anchor
        *not_an_alias
      style/font_point: 16
    """
    try safeCustom.write(to: customURL, atomically: true, encoding: .utf8)
    XCTAssertTrue(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory))
    let updatedSafe = try String(contentsOf: customURL, encoding: .utf8)
    XCTAssertTrue(updatedSafe.contains("style/font_point: 20"))
    XCTAssertTrue(updatedSafe.contains("&not_an_anchor"))
    XCTAssertTrue(updatedSafe.contains("*not_an_alias"))

    // When writing succeeds (or deployOnly runs) but deploy fails, status must report error, never Saved and redeployed.
    let cleanDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("paretly-deploy-fail-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: cleanDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: cleanDirectory) }

    let failingDeployModel = ParetlySettingsModel(
      userDirectoryProvider: { cleanDirectory },
      bundledConfigURLProvider: { bundledURL },
      deployHandler: { false }
    )
    failingDeployModel.reload()
    failingDeployModel.applyAndDeploy()
    XCTAssertEqual(failingDeployModel.statusKind, .err)
    XCTAssertNotEqual(failingDeployModel.statusText, NSLocalizedString("Redeployed.", comment: "Settings"))

    failingDeployModel.fontPoint = 21
    failingDeployModel.applyAndDeploy()
    XCTAssertEqual(failingDeployModel.statusKind, .err)
    XCTAssertNotEqual(failingDeployModel.statusText, NSLocalizedString("Saved and redeployed.", comment: "Settings"))
  }

  func testMultilineBlockScalarsAreSkippedAndNeverCorrupted() throws {
    let customYAML = """
    patch:
      literal_pipe: |
        style/font_point: 17
        style/candidate_list_layout: linear
        # hash inside literal block
      strip_pipe: |-
        style/corner_radius: 19
      keep_pipe: |+
        style/label_font_point: 21

      folded_gt: >
        style/font_point: 25
      folded_strip: >-
        style/font_point: 26
      folded_keep: >+
        style/font_point: 27
      list_notes:
        - |-
          style/font_point: 24
    """
    let loaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, customYAML: customYAML)
    XCTAssertEqual(loaded.effective.fontPoint, 16)
    XCTAssertEqual(loaded.effective.labelFontPoint, 13)
    XCTAssertEqual(loaded.effective.cornerRadius, 7)
    XCTAssertEqual(loaded.effective.candidateListLayout, "stacked")
    XCTAssertTrue(ParetlyThemeDocument.patchedStyleKeys(in: customYAML).isEmpty)

    let rendered = try XCTUnwrap(
      ParetlyThemeDocument.applyEditsValidated(
        original: customYAML,
        edits: ["style/font_point": .set(.int(20))]
      )
    )
    // Every fake style/* line inside block scalar bodies must stay verbatim,
    // and the real patch entry is appended at patch level after the block scalars.
    XCTAssertTrue(rendered.contains("    style/font_point: 17\n"))
    XCTAssertTrue(rendered.contains("    style/corner_radius: 19\n"))
    XCTAssertTrue(rendered.contains("    style/label_font_point: 21\n"))
    XCTAssertTrue(rendered.contains("    style/font_point: 25\n"))
    XCTAssertTrue(rendered.contains("    style/font_point: 26\n"))
    XCTAssertTrue(rendered.contains("    style/font_point: 27\n"))
    XCTAssertTrue(rendered.contains("      style/font_point: 24\n"))
    XCTAssertTrue(rendered.hasSuffix("  style/font_point: 20\n"))

    let reloaded = ParetlyThemeDocument.load(bundledYAML: bundledFixture, customYAML: rendered)
    XCTAssertEqual(reloaded.effective.fontPoint, 20)
    XCTAssertEqual(ParetlyThemeDocument.patchedStyleKeys(in: rendered), [.fontPoint])
  }

  func testMultilineQuotedScalarsAndMultilineFlowCollectionsAreProtectedFromOverwrite() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("paretly-multiline-protect-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let bundledURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let customURL = directory.appendingPathComponent(ParetlyThemeDocument.customFileName)
    let backupURL = directory.appendingPathComponent(ParetlyThemeDocument.customBackupFileName)
    let edits: [String: PatchEdit] = ["style/font_point": .set(.int(20))]

    let multilineDoubleQuoted = """
    patch:
      style/candidate_format: "[label]. [candidate]
        style/font_point: 17"
      app_options/com.example/ascii_mode: true
    """
    let multilineDoubleQuotedEscapedEnd = #"""
    patch:
      style/candidate_format: "[label] \\\" # still inside quote
        style/font_point: 17"
      app_options/com.example/ascii_mode: true
    """#
    let multilineDoubleQuotedLineContinuation = #"""
    patch:
      style/candidate_format: "[label]. [candidate] \
        style/font_point: 17"
      app_options/com.example/ascii_mode: true
    """#
    let multilineSingleQuoted = """
    patch:
      style/candidate_format: '[label]. ''[candidate]''
        style/font_point: 17'
      app_options/com.example/ascii_mode: true
    """
    let multilineFlowMap = """
    patch:
      app_options: {
        com.example: { ascii_mode: true },
        style/font_point: 17
      }
    """
    let multilineFlowSequence = """
    patch:
      schema_list: [
        { schema: rime_ice },
        { schema: luna_pinyin }
      ]
      style/font_point: 17
    """

    for sample in [
      multilineDoubleQuoted,
      multilineDoubleQuotedEscapedEnd,
      multilineDoubleQuotedLineContinuation,
      multilineSingleQuoted,
      multilineFlowMap,
      multilineFlowSequence
    ] {
      XCTAssertNil(ParetlyThemeDocument.applyEdits(original: sample, edits: edits))
      XCTAssertThrowsError(try ParetlyThemeDocument.applyEditsValidated(original: sample, edits: edits)) { error in
        guard case .unsupportedCustomYAML = error as? ThemeDocumentError else {
          XCTFail("Expected ThemeDocumentError.unsupportedCustomYAML, got \(error)")
          return
        }
      }

      let originalBytes = Data(sample.utf8)
      try originalBytes.write(to: customURL, options: .atomic)
      XCTAssertThrowsError(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory)) { error in
        guard case .unsupportedCustomYAML = error as? ThemeDocumentError else {
          XCTFail("Expected ThemeDocumentError.unsupportedCustomYAML, got \(error)")
          return
        }
      }
      XCTAssertEqual(try Data(contentsOf: customURL), originalBytes)
      XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))

      var deployCount = 0
      let model = ParetlySettingsModel(
        userDirectoryProvider: { directory },
        bundledConfigURLProvider: { bundledURL },
        deployHandler: {
          deployCount += 1
          return true
        }
      )
      model.reload()
      model.fontPoint = 22
      model.applyAndDeploy()
      XCTAssertEqual(deployCount, 0)
      XCTAssertEqual(model.statusKind, .err)
      XCTAssertEqual(try Data(contentsOf: customURL), originalBytes)
      XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    // Single-line escaped quotes, single-line flow collections on unrelated keys,
    // comments, and block scalars containing unclosed quotes/brackets remain editable.
    let validSingleLine = """
    # comment with "unclosed and 'unclosed and { and [
    patch:
      style/candidate_format: "a \\"quoted\\" [label] \\\\"
      note_single: 'it''s [still] {one} line'
      schema_list: [{ schema: rime_ice }, { schema: "luna[1]" }]
      note_block: |
        "unclosed quote inside block scalar
        'unclosed single quote
        { unclosed flow inside block scalar
      style/font_point: 16
    """
    try validSingleLine.write(to: customURL, atomically: true, encoding: .utf8)
    XCTAssertTrue(try ParetlyThemeDocument.writeCustomFile(edits: edits, userDirectory: directory))
    let updated = try String(contentsOf: customURL, encoding: .utf8)
    XCTAssertTrue(updated.contains("style/font_point: 20"))
    XCTAssertTrue(updated.contains(#"style/candidate_format: "a \"quoted\" [label] \\""#))
    XCTAssertTrue(updated.contains("note_single: 'it''s [still] {one} line'"))
  }

  func testSettingsModelAppliesAndRestoresAcrossAll22BuiltInThemes() throws {
    let bundledURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let bundled = try String(contentsOf: bundledURL, encoding: .utf8)
    let catalog = ParetlyThemeDocument.load(bundledYAML: bundled)
    XCTAssertEqual(catalog.schemes.count, 22)

    let horizontalIDs: Set<String> = ["clean_black", "clean_white", "apathy", "dust", "mojave_dark"]
    XCTAssertTrue(horizontalIDs.isSubset(of: Set(catalog.schemes.map(\.id))))

    for scheme in catalog.schemes {
      let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("paretly-22-\(scheme.id)-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      let customURL = directory.appendingPathComponent(ParetlyThemeDocument.customFileName)

      var deployCount = 0
      let model = ParetlySettingsModel(
        userDirectoryProvider: { directory },
        bundledConfigURLProvider: { bundledURL },
        deployHandler: {
          deployCount += 1
          return true
        }
      )
      model.reload()

      // Unchanged Apply & Deploy must never create or rewrite paretly.custom.yaml.
      model.applyAndDeploy()
      XCTAssertFalse(FileManager.default.fileExists(atPath: customURL.path), scheme.id)
      XCTAssertEqual(model.statusKind, .ok, scheme.id)
      XCTAssertEqual(deployCount, 1, scheme.id)

      // 1. Select `scheme` and set stacked / 23 / 19 / 14 via the real model.
      model.chooseLight(scheme.id)
      model.chooseDark(scheme.id)
      model.candidateListLayout = "stacked"
      model.fontPoint = 23
      model.labelFontPoint = 19
      model.cornerRadius = 14
      model.applyAndDeploy()
      XCTAssertEqual(model.statusKind, .ok, scheme.id)
      XCTAssertEqual(model.statusText, NSLocalizedString("Saved and redeployed.", comment: "Settings"), scheme.id)

      let step1YAML = try String(contentsOf: customURL, encoding: .utf8)
      let step1Overrides = ParetlyThemeDocument.patchedStyleKeys(inUserDirectory: directory)
      let step1Config = MergedYAMLThemeConfig(bundledYAML: bundled, customYAML: step1YAML)
      for dark in [false, true] {
        let theme = SquirrelTheme()
        theme.load(config: step1Config, dark: dark, userStyleOverrides: step1Overrides)
        XCTAssertFalse(theme.linear, "\(scheme.id) dark=\(dark) should be vertical (stacked)")
        XCTAssertEqual(theme.font.pointSize, 23, accuracy: 0.01, "\(scheme.id) font 23")
        XCTAssertEqual(theme.labelFont.pointSize, 19, accuracy: 0.01, "\(scheme.id) label 19")
        XCTAssertEqual(theme.cornerRadius, 14, accuracy: 0.01, "\(scheme.id) corner 14")
      }

      // 2. Restore 16 / 13 / 7 (global baseline metrics) after stacked / 23 / 19 / 14.
      // Horizontal schemes define linear and custom label/corner/font metrics,
      // while vertical schemes remove style/label_font_point from paretly.custom.yaml
      // and rely on bundled data/paretly.yaml explicitly defining label_font_point: 13.
      model.fontPoint = 16
      model.labelFontPoint = 13
      model.cornerRadius = 7
      model.applyAndDeploy()
      XCTAssertEqual(model.statusKind, .ok, scheme.id)

      let step2YAML = readOptionalText(customURL)
      let step2Overrides = ParetlyThemeDocument.patchedStyleKeys(inUserDirectory: directory)
      if horizontalIDs.contains(scheme.id) {
        XCTAssertTrue(step2Overrides.contains(.candidateListLayout), "\(scheme.id) must keep stacked patch")
        XCTAssertTrue(step2Overrides.contains(.labelFontPoint), "\(scheme.id) must keep 13pt label patch")
        XCTAssertTrue(step2Overrides.contains(.cornerRadius), "\(scheme.id) must keep 7pt corner patch")
      } else {
        XCTAssertFalse(step2Overrides.contains(.labelFontPoint), "\(scheme.id) removes redundant label_font_point patch")
      }
      if scheme.id == "dust" {
        XCTAssertTrue(step2Overrides.contains(.fontPoint), "dust defines font_point 14 so 16 must stay patched")
      }
      let step2Config = MergedYAMLThemeConfig(bundledYAML: bundled, customYAML: step2YAML)
      XCTAssertEqual(step2Config.getDouble("style/label_font_point"), 13, "\(scheme.id) merged YAML must resolve label_font_point: 13")
      for dark in [false, true] {
        let theme = SquirrelTheme()
        theme.load(config: step2Config, dark: dark, userStyleOverrides: step2Overrides)
        XCTAssertFalse(theme.linear, "\(scheme.id) dark=\(dark) restored stacked must stay vertical")
        XCTAssertEqual(theme.font.pointSize, 16, accuracy: 0.01, "\(scheme.id) restored font 16")
        XCTAssertEqual(theme.labelFont.pointSize, 13, accuracy: 0.01, "\(scheme.id) restored label 13")
        XCTAssertEqual(theme.cornerRadius, 7, accuracy: 0.01, "\(scheme.id) restored corner 7")
      }
    }

    // Verify MergedYAMLThemeConfig returns nil (never ThemeSettings.fallback) when YAML omits label_font_point,
    // and shipped data/paretly.yaml explicitly defines style/label_font_point: 13.
    let missingLabelConfig = MergedYAMLThemeConfig(bundledYAML: bundledFixture, customYAML: nil)
    XCTAssertNil(missingLabelConfig.getDouble("style/label_font_point"))
    let shippedDefaultConfig = MergedYAMLThemeConfig(bundledYAML: bundled, customYAML: nil)
    XCTAssertEqual(shippedDefaultConfig.getDouble("style/label_font_point"), 13)

    // 3. Fresh directory with default light=native, dark=clean_black: explicitly setting
    // stacked / 13 / 7 on first open must write .set patches that override clean_black.
    let freshDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("paretly-fresh-clean-black-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: freshDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: freshDir) }
    let freshModel = ParetlySettingsModel(
      userDirectoryProvider: { freshDir },
      bundledConfigURLProvider: { bundledURL },
      deployHandler: { true }
    )
    freshModel.reload()
    freshModel.candidateListLayout = "stacked"
    freshModel.labelFontPoint = 13
    freshModel.cornerRadius = 7
    freshModel.applyAndDeploy()
    let freshOverrides = ParetlyThemeDocument.patchedStyleKeys(inUserDirectory: freshDir)
    XCTAssertEqual(freshOverrides, [.candidateListLayout, .labelFontPoint, .cornerRadius])
  }

  func testPatchedStyleKeysOverrideCleanBlackPresetDefaults() throws {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let bundled = try String(contentsOf: url, encoding: .utf8)

    let customYAML = """
    patch:
      style/candidate_list_layout: stacked
      "style/font_point": 22
      style:
        label_font_point: 15
        'corner_radius': 14
    """
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("paretly-overrides-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try customYAML.write(to: directory.appendingPathComponent(ParetlyThemeDocument.customFileName), atomically: true, encoding: .utf8)

    let overrides = ParetlyThemeDocument.patchedStyleKeys(inUserDirectory: directory)
    XCTAssertEqual(
      overrides,
      [.candidateListLayout, .fontPoint, .labelFontPoint, .cornerRadius]
    )
    XCTAssertEqual(ParetlyThemeDocument.patchedStyleKeys(in: customYAML), overrides)

    let config = MergedYAMLThemeConfig(bundledYAML: bundled, customYAML: customYAML)

    // Without user overrides, clean_black's preset defaults apply out of the box.
    let defaultDarkTheme = SquirrelTheme()
    defaultDarkTheme.load(config: config, dark: true)
    XCTAssertTrue(defaultDarkTheme.linear)
    XCTAssertEqual(defaultDarkTheme.font.pointSize, 16, accuracy: 0.01)
    XCTAssertEqual(defaultDarkTheme.labelFont.pointSize, 12, accuracy: 0.01)
    XCTAssertEqual(defaultDarkTheme.cornerRadius, 6, accuracy: 0.01)

    // With userStyleOverrides from paretly.custom.yaml, all 4 settings win over clean_black.
    let overriddenDarkTheme = SquirrelTheme()
    overriddenDarkTheme.load(config: config, dark: true, userStyleOverrides: overrides)
    XCTAssertFalse(overriddenDarkTheme.linear)
    XCTAssertEqual(overriddenDarkTheme.font.pointSize, 22, accuracy: 0.01)
    XCTAssertEqual(overriddenDarkTheme.labelFont.pointSize, 15, accuracy: 0.01)
    XCTAssertEqual(overriddenDarkTheme.cornerRadius, 14, accuracy: 0.01)

    let panel = SquirrelPanel(position: .zero)
    defer { panel.orderOut(nil) }
    panel.load(config: config, forDarkMode: true, userStyleOverrides: overrides)
    panel.load(config: config, forDarkMode: false, userStyleOverrides: overrides)
    XCTAssertFalse(panel.linear)
  }

  func testBundledLabelFontPointDefaultAndMissingKeyRealisticMock() throws {
    // 1. When YAML omits style/label_font_point, MergedYAMLThemeConfig returns nil
    // (never masking the missing key with ThemeSettings.fallback.labelFontPoint == 13),
    // and SquirrelTheme falls back to font_point (16).
    let withoutLabelKey = MergedYAMLThemeConfig(bundledYAML: bundledFixture, customYAML: nil)
    XCTAssertNil(withoutLabelKey.getDouble("style/label_font_point"))
    let unmaskedTheme = SquirrelTheme()
    unmaskedTheme.load(config: withoutLabelKey, dark: false)
    XCTAssertEqual(unmaskedTheme.font.pointSize, 16, accuracy: 0.01)
    XCTAssertEqual(unmaskedTheme.labelFont.pointSize, 16, accuracy: 0.01)

    // 2. Shipped data/paretly.yaml explicitly defines global style/label_font_point: 13
    // while keeping preset_color_schemes/clean_black/label_font_point: 12 untouched.
    let bundledURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("data/paretly.yaml")
    let bundled = try String(contentsOf: bundledURL, encoding: .utf8)
    let shippedConfig = MergedYAMLThemeConfig(bundledYAML: bundled, customYAML: nil)
    XCTAssertEqual(shippedConfig.getDouble("style/label_font_point"), 13)
    XCTAssertEqual(shippedConfig.getDouble("preset_color_schemes/clean_black/label_font_point"), 12)

    let defaultLight = SquirrelTheme()
    defaultLight.load(config: shippedConfig, dark: false)
    XCTAssertEqual(defaultLight.font.pointSize, 16, accuracy: 0.01)
    XCTAssertEqual(defaultLight.labelFont.pointSize, 13, accuracy: 0.01)
    XCTAssertEqual(defaultLight.cornerRadius, 7, accuracy: 0.01)
  }
}

private func readOptionalText(_ url: URL) -> String? {
  try? String(contentsOf: url, encoding: .utf8)
}

/// Realistic `SquirrelThemeConfig` backed strictly by merged `bundledYAML` +
/// `userYAML` + `customYAML` dictionaries. Missing or null-deleted YAML keys
/// return `nil` (just like librime's `SquirrelConfig`), never `ThemeSettings.fallback`.
private struct MergedYAMLThemeConfig: SquirrelThemeConfig {
  private let style: [String: YamlScalar]
  private let schemes: [String: [String: YamlScalar]]

  init(bundledYAML: String, userYAML: String? = nil, customYAML: String? = nil) {
    let merged = ParetlyThemeDocument.mergedRawConfig(
      bundledYAML: bundledYAML,
      userYAML: userYAML,
      customYAML: customYAML
    )
    self.style = merged.style
    self.schemes = merged.schemes
  }

  private func scalar(for option: String) -> YamlScalar? {
    if option.hasPrefix("style/") {
      let key = String(option.dropFirst("style/".count))
      return style[key]
    }
    if option.hasPrefix("preset_color_schemes/") {
      let parts = option.split(separator: "/").map(String.init)
      guard parts.count >= 3 else { return nil }
      let schemeID = parts[1]
      let field = parts.dropFirst(2).joined(separator: "/")
      return schemes[schemeID]?[field]
    }
    return nil
  }

  func getBool(_ option: String) -> Bool? {
    if case .bool(let value) = scalar(for: option) {
      return value
    }
    return nil
  }

  func getDouble(_ option: String) -> CGFloat? {
    switch scalar(for: option) {
    case .int(let value):
      return CGFloat(value)
    case .double(let value):
      return CGFloat(value)
    default:
      return nil
    }
  }

  func getString(_ option: String) -> String? {
    switch scalar(for: option) {
    case .string(let value):
      return value
    case .int(let value):
      return String(value)
    case .double(let value):
      return String(value)
    default:
      return nil
    }
  }

  func getColor(_ option: String, inSpace colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor? {
    nil
  }
}

private struct ExtremeMetricsThemeConfig: SquirrelThemeConfig {
  let scheme: ThemeScheme?
  let fontPoint: CGFloat
  let labelFontPoint: CGFloat
  let commentFontPoint: CGFloat
  let cornerRadius: CGFloat

  func getBool(_ option: String) -> Bool? { nil }

  func getDouble(_ option: String) -> CGFloat? {
    switch option {
    case "style/font_point":
      return fontPoint
    case "style/label_font_point":
      return labelFontPoint
    case "style/comment_font_point":
      return commentFontPoint
    case "style/corner_radius":
      return cornerRadius
    default:
      guard let scheme else { return nil }
      let prefix = "preset_color_schemes/\(scheme.id)/"
      guard option.hasPrefix(prefix) else { return nil }
      let field = String(option.dropFirst(prefix.count))
      switch scheme.fields[field] {
      case .int(let value):
        return CGFloat(value)
      case .double(let value):
        return CGFloat(value)
      default:
        return nil
      }
    }
  }

  func getString(_ option: String) -> String? {
    switch option {
    case "style/color_scheme":
      return scheme?.id ?? "native"
    case "style/color_scheme_dark":
      return scheme?.id ?? "native"
    case "style/candidate_list_layout":
      return "stacked"
    default:
      guard let scheme else { return nil }
      let prefix = "preset_color_schemes/\(scheme.id)/"
      guard option.hasPrefix(prefix) else { return nil }
      let field = String(option.dropFirst(prefix.count))
      if case .string(let value) = scheme.fields[field] {
        return value
      }
      return nil
    }
  }

  func getColor(_ option: String, inSpace colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor? {
    nil
  }
}

private let bundledFixture = """
style:
  color_scheme: native
  color_scheme_dark: clean_black
  candidate_list_layout: stacked
  font_point: 16
  corner_radius: 7

preset_color_schemes:
  native:
    name: 系統配色
  clean_white:
    name: 简约白／Clean White
    back_color: 0xeeeeee
    text_color: 0x808080
    candidate_text_color: 0x000000
"""

private let userFixture = """
style:
  font_point: 18

preset_color_schemes:
  clean_white:
    back_color: 0xffffff
  extra:
    name: Extra／Mine
    back_color: 0x112233
"""

private let customFixture = """
# keep me
patch:
  style/color_scheme: aqua
  app_options/com.apple.Terminal/ascii_mode: false
  preset_color_schemes/extra/text_color: 0xabcdef
  # note
  style:
    corner_radius: 12

keyboard_layout: last
"""

private func contrast(_ foreground: ThemeRGBA, on background: ThemeRGBA) -> Double {
  func channel(_ value: Int) -> Double {
    let unit = Double(value) / 255
    if unit <= 0.04045 { return unit / 12.92 }
    return pow((unit + 0.055) / 1.055, 2.4)
  }
  func luminance(_ color: ThemeRGBA) -> Double {
    (0.2126 * channel(color.red)) + (0.7152 * channel(color.green)) + (0.0722 * channel(color.blue))
  }
  let painted: ThemeRGBA
  if foreground.isClear || foreground.alpha <= 0 {
    painted = background
  } else if foreground.alpha >= 0.999 {
    painted = foreground
  } else {
    let alpha = foreground.alpha
    painted = ThemeRGBA(
      red: Int((Double(foreground.red) * alpha + Double(background.red) * (1 - alpha)).rounded()),
      green: Int((Double(foreground.green) * alpha + Double(background.green) * (1 - alpha)).rounded()),
      blue: Int((Double(foreground.blue) * alpha + Double(background.blue) * (1 - alpha)).rounded()),
      alpha: 1,
      isClear: false
    )
  }
  let lighter = max(luminance(painted), luminance(background))
  let darker = min(luminance(painted), luminance(background))
  return (lighter + 0.05) / (darker + 0.05)
}
