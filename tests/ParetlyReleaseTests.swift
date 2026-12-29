//
//  ParetlyReleaseTests.swift
//  Paretly
//
//  Copyright (C) 2026 Paretly contributors
//
//  This file is part of Paretly, a GPL-3.0 fork of Squirrel (鼠须管).
//  See LICENSE.txt.

import AppKit
import Darwin
import XCTest

final class ParetlyReleaseTests: XCTestCase {
  func testParsesBundleAndTagVersions() {
    XCTAssertEqual(ParetlyVersion.parse("0.1.0")?.components, [0, 1, 0])
    XCTAssertEqual(ParetlyVersion.parse("v1.2.3")?.display, "1.2.3")
    XCTAssertEqual(ParetlyVersion.parse("  v2.0  ")?.components, [2, 0])
    XCTAssertNil(ParetlyVersion.parse("v1.2.3-rc1"))
    XCTAssertNil(ParetlyVersion.parse("0.1.0-beta"))
    XCTAssertNil(ParetlyVersion.parse("0.1.0-beta.01"))
    XCTAssertEqual(ParetlyVersion.parse("0.1.0-beta.12")?.display, "0.1.0-beta.12")
    XCTAssertEqual(ParetlyVersion.parse("v0.1.0-beta.12")?.betaBuild, 12)
    XCTAssertNil(ParetlyVersion.parse("1"))
    XCTAssertNil(ParetlyVersion.parse("01.2"))
    XCTAssertNil(ParetlyVersion.parse(""))
  }

  func testComparesNumericComponents() {
    let older = ParetlyVersion.parse("0.1.0")!
    let same = ParetlyVersion.parse("v0.1.0")!
    let patch = ParetlyVersion.parse("0.1.1")!
    let minor = ParetlyVersion.parse("0.2")!
    let ten = ParetlyVersion.parse("1.10.0")!
    let nine = ParetlyVersion.parse("1.9.0")!
    XCTAssertFalse(older < same)
    XCTAssertFalse(same < older)
    XCTAssertTrue(older < patch)
    XCTAssertTrue(older < minor)
    XCTAssertTrue(nine < ten)
    XCTAssertEqual(ParetlyVersion.parse("1.2"), ParetlyVersion.parse("1.2.0"))
    let beta1 = ParetlyVersion.parse("0.1.0-beta.1")!
    let beta2 = ParetlyVersion.parse("0.1.0-beta.2")!
    let stable = ParetlyVersion.parse("0.1.0")!
    let next = ParetlyVersion.parse("0.2.0")!
    XCTAssertTrue(beta1 < beta2)
    XCTAssertTrue(stable < beta2)
    XCTAssertTrue(beta2 < next)
    XCTAssertFalse(next < beta2)
  }

  func testInstalledBuildNumberOrdersBetaAgainstStable() {
    let stableBuild = ParetlyVersion.installed(shortVersion: "0.1.0", bundleVersion: "10", channel: "stable")!
    let olderBeta = ParetlyVersion.parse("0.1.0-beta.4")!
    let newerBeta = ParetlyVersion.parse("0.1.0-beta.11")!
    let sameBeta = ParetlyVersion.installed(shortVersion: "0.1.0", bundleVersion: "11", channel: "beta")!
    XCTAssertEqual(stableBuild.display, "0.1.0")
    XCTAssertEqual(sameBeta.display, "0.1.0-beta.11")
    XCTAssertTrue(olderBeta < stableBuild)
    XCTAssertTrue(stableBuild < newerBeta)
    XCTAssertEqual(sameBeta, newerBeta)
    XCTAssertFalse(ParetlyRelease.includesBetasByDefault(channel: "stable"))
    XCTAssertFalse(ParetlyRelease.includesBetasByDefault(channel: nil))
    XCTAssertTrue(ParetlyRelease.includesBetasByDefault(channel: "beta"))
    XCTAssertNil(ParetlyVersion.installed(shortVersion: "nope", bundleVersion: "1", channel: "stable"))
  }

  func testBetaChannelOffersNewerBuildAndNotADowngrade() throws {
    let data = """
    [
      {"tag_name":"v0.1.0","name":"v0.1.0","draft":false,"prerelease":false,"body":"stable","assets":[{"name":"Paretly-unsigned.pkg","size":1,"browser_download_url":"https://example.com/stable.pkg"}]},
      {"tag_name":"beta-4","name":"0.1.0-beta.4","draft":false,"prerelease":true,"body":"old beta","assets":[{"name":"Paretly-unsigned.pkg","size":2,"browser_download_url":"https://example.com/b4.pkg"}]},
      {"tag_name":"beta-11","name":"0.1.0-beta.11","draft":false,"prerelease":true,"body":"new beta","assets":[{"name":"Paretly-unsigned.pkg","size":3,"browser_download_url":"https://example.com/b11.pkg"},{"name":"Paretly-unsigned.pkg.sha256","size":80,"browser_download_url":"https://example.com/b11.sha256"}]},
      {"tag_name":"v0.3.0-rc1","name":"v0.3.0-rc1","draft":false,"prerelease":true,"body":"rc","assets":[{"name":"Paretly-unsigned.pkg","size":4,"browser_download_url":"https://example.com/rc.pkg"}]}
    ]
    """.data(using: .utf8)!
    let stableOnly = try ParetlyReleaseCatalog.releases(from: data)
    XCTAssertEqual(stableOnly.map(\.version.display), ["0.1.0"])
    let withBetas = try ParetlyReleaseCatalog.releases(from: data, includeBetas: true)
    XCTAssertEqual(withBetas.map(\.tag), ["v0.1.0", "beta-4", "beta-11"])
    XCTAssertEqual(ParetlyReleaseCatalog.newestStable(in: withBetas)?.tag, "beta-11")
    XCTAssertEqual(withBetas[2].checksum?.name, "Paretly-unsigned.pkg.sha256")

    let onStable = ParetlyVersion.installed(shortVersion: "0.1.0", bundleVersion: "10", channel: "stable")!
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: onStable,
        newest: ParetlyReleaseCatalog.newestStable(in: withBetas),
        skipped: nil,
        manual: true,
        includeBetas: true
      ),
      .available(withBetas[2])
    )
    let onNewerBeta = ParetlyVersion.installed(shortVersion: "0.1.0", bundleVersion: "12", channel: "beta")!
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: onNewerBeta,
        newest: ParetlyReleaseCatalog.newestStable(in: withBetas),
        skipped: nil,
        manual: true,
        includeBetas: true
      ),
      .upToDate
    )
    let onOldBeta = ParetlyVersion.parse("0.1.0-beta.4")!
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: onOldBeta,
        newest: ParetlyReleaseCatalog.newestStable(in: stableOnly),
        skipped: nil,
        manual: true,
        includeBetas: true
      ),
      .upToDate
    )
    let laterStable = sampleRelease("0.2.0")
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: onNewerBeta,
        newest: laterStable,
        skipped: nil,
        manual: false,
        includeBetas: true
      ),
      .available(laterStable)
    )
  }

  func testBetaBuildGraduatesToStableWhenBetaChannelIsTurnedOff() {
    let stable010 = sampleRelease("0.1.0")
    let stable020 = sampleRelease("0.2.0")
    let beta58 = ParetlyVersion.installed(shortVersion: "0.1.0", bundleVersion: "58", channel: "beta")!
    let beta020 = ParetlyVersion.parse("0.2.0-beta.1")!
    let installedStable = ParetlyVersion.installed(shortVersion: "0.1.0", bundleVersion: "59", channel: "stable")!

    // Turning off "Receive beta updates" on 0.1.0-beta.58 offers stable v0.1.0.
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta58,
        newest: stable010,
        skipped: nil,
        manual: false,
        includeBetas: false
      ),
      .available(stable010)
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(
        fetch: .catalog([stable010]),
        current: beta58,
        skipped: nil,
        manual: true,
        includeBetas: false
      ),
      .offer(stable010)
    )
    // Keeping beta updates ON does not downgrade 0.1.0-beta.58 to 0.1.0.
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta58,
        newest: stable010,
        skipped: nil,
        manual: true,
        includeBetas: true
      ),
      .upToDate
    )
    // Does not downgrade a higher-core beta (0.2.0-beta.1) to an older stable (0.1.0).
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta020,
        newest: stable010,
        skipped: nil,
        manual: true,
        includeBetas: false
      ),
      .upToDate
    )
    // Higher-core stable is offered regardless of includeBetas.
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta58,
        newest: stable020,
        skipped: nil,
        manual: false,
        includeBetas: false
      ),
      .available(stable020)
    )
    // Skipping a same-core beta does not suppress graduating to stable 0.1.0,
    // while skipping stable 0.1.0 itself suppresses automatic checks only.
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta58,
        newest: stable010,
        skipped: ParetlyVersion.parse("0.1.0-beta.60"),
        manual: false,
        includeBetas: false
      ),
      .available(stable010)
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta58,
        newest: stable010,
        skipped: ParetlyVersion.parse("0.1.0"),
        manual: false,
        includeBetas: false
      ),
      .upToDate
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: beta58,
        newest: stable010,
        skipped: ParetlyVersion.parse("0.1.0"),
        manual: true,
        includeBetas: false
      ),
      .available(stable010)
    )
    // Already running stable 0.1.0 stays up to date against v0.1.0.
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(
        current: installedStable,
        newest: stable010,
        skipped: nil,
        manual: true,
        includeBetas: false
      ),
      .upToDate
    )
  }

  func testParsesReleaseListAndSkipsUnstableOrIncomplete() throws {
    let data = """
    [
      {"tag_name":"v0.2.0","draft":true,"prerelease":false,"body":"draft","assets":[{"name":"Paretly-unsigned.pkg","size":10,"browser_download_url":"https://example.com/draft.pkg"}]},
      {"tag_name":"v0.3.0-rc1","draft":false,"prerelease":true,"body":"rc","assets":[{"name":"Paretly-unsigned.pkg","size":10,"browser_download_url":"https://example.com/rc.pkg"}]},
      {"tag_name":"v0.1.2","draft":false,"prerelease":false,"body":"dmg only","assets":[{"name":"Paretly-unsigned.dmg","size":9,"browser_download_url":"https://example.com/only.dmg"}]},
      {"tag_name":"v0.1.1","draft":false,"prerelease":false,"body":"notes","assets":[{"name":"Paretly-unsigned.pkg","size":42,"browser_download_url":"https://example.com/a.pkg"},{"name":"Paretly-unsigned.pkg.sha256","size":80,"browser_download_url":"https://example.com/a.sha256"}]},
      {"tag_name":"v0.1.0","draft":false,"prerelease":false,"body":null,"assets":[]},
      {"tag_name":"not-a-version","draft":false,"prerelease":false,"assets":[{"name":"Paretly-unsigned.pkg","size":1,"browser_download_url":"https://example.com/bad.pkg"}]}
    ]
    """.data(using: .utf8)!
    let releases = try ParetlyReleaseCatalog.releases(from: data)
    XCTAssertEqual(releases.map(\.version.display), ["0.1.1"])
    XCTAssertEqual(releases[0].notes, "notes")
    XCTAssertEqual(releases[0].installer.byteCount, 42)
    XCTAssertEqual(releases[0].installer.name, "Paretly-unsigned.pkg")
    XCTAssertEqual(releases[0].checksum?.name, "Paretly-unsigned.pkg.sha256")
    XCTAssertEqual(ParetlyReleaseCatalog.newestStable(in: releases)?.tag, "v0.1.1")
  }

  func testRejectsAGitHubErrorObject() {
    let data = #"{"message":"Not Found"}"#.data(using: .utf8)!
    XCTAssertThrowsError(try ParetlyReleaseCatalog.releases(from: data)) { error in
      XCTAssertEqual(error as? ParetlyReleaseError, .notAReleaseList)
    }
  }

  func testChoosesTheHighestStableRelease() throws {
    let data = """
    [
      {"tag_name":"v0.9.0","draft":false,"prerelease":false,"body":"","assets":[{"name":"Paretly-unsigned.pkg","size":1,"browser_download_url":"https://example.com/old.pkg"}]},
      {"tag_name":"v1.0.0","draft":false,"prerelease":false,"body":"newest","assets":[{"name":"Paretly-unsigned.pkg","size":2,"browser_download_url":"https://example.com/new.pkg"}]}
    ]
    """.data(using: .utf8)!
    let newest = ParetlyReleaseCatalog.newestStable(in: try ParetlyReleaseCatalog.releases(from: data))
    XCTAssertEqual(newest?.version.display, "1.0.0")
  }

  func testNoReleaseNewerReleaseAndSameVersion() {
    let current = ParetlyVersion.parse("0.1.0")!
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: .catalog([]), current: current, skipped: nil, manual: true),
      .nothingPublished(version: "0.1.0")
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: .noPublishedRelease, current: current, skipped: nil, manual: true),
      .nothingPublished(version: "0.1.0")
    )
    let same = sampleRelease("0.1.0")
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: .catalog([same]), current: current, skipped: nil, manual: true),
      .upToDate(version: "0.1.0")
    )
    let newer = sampleRelease("0.2.0")
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: .catalog([newer]), current: current, skipped: nil, manual: true),
      .offer(newer)
    )
    let older = sampleRelease("0.0.9")
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: .catalog([older]), current: current, skipped: nil, manual: true),
      .upToDate(version: "0.1.0")
    )
  }

  func testNotFoundIsNotAFailure() throws {
    let body = #"{"message":"Not Found","documentation_url":"https://docs.github.com"}"#.data(using: .utf8)!
    let current = ParetlyVersion.parse("0.1.0")!
    let statuses: [Int?] = [404, nil]
    for status in statuses {
      let fetch = ParetlyReleaseCatalog.interpret(statusCode: status, data: body, transportError: nil)
      XCTAssertEqual(fetch, .noPublishedRelease)
      XCTAssertEqual(
        ParetlyReleaseCatalog.outcome(fetch: fetch, current: current, skipped: nil, manual: true),
        .nothingPublished(version: "0.1.0")
      )
    }
    let empty = "[]".data(using: .utf8)!
    let listed = ParetlyReleaseCatalog.interpret(statusCode: 200, data: empty, transportError: nil)
    XCTAssertEqual(listed, .catalog([]))
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: listed, current: current, skipped: nil, manual: true),
      .nothingPublished(version: "0.1.0")
    )
  }

  func testDraftsAndPrereleasesCountAsNothingPublished() throws {
    let data = """
    [
      {"tag_name":"v9.0.0","draft":true,"prerelease":false,"assets":[{"name":"Paretly-unsigned.pkg","size":1,"browser_download_url":"https://example.com/d.pkg"}]},
      {"tag_name":"v8.0.0","draft":false,"prerelease":true,"assets":[{"name":"Paretly-unsigned.pkg","size":1,"browser_download_url":"https://example.com/p.pkg"}]}
    ]
    """.data(using: .utf8)!
    let fetch = ParetlyReleaseCatalog.interpret(statusCode: 200, data: data, transportError: nil)
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(
        fetch: fetch,
        current: ParetlyVersion.parse("0.1.0"),
        skipped: nil,
        manual: true
      ),
      .nothingPublished(version: "0.1.0")
    )
  }

  func testHttpAndTransportFailuresKeepTheReason() {
    let limited = #"{"message":"API rate limit exceeded"}"#.data(using: .utf8)!
    XCTAssertEqual(
      ParetlyReleaseCatalog.interpret(statusCode: 403, data: limited, transportError: nil),
      .failed(.http(status: 403, message: "API rate limit exceeded"))
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.interpret(statusCode: 500, data: Data(), transportError: nil),
      .failed(.http(status: 500, message: ""))
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.interpret(statusCode: 200, data: #"{"message":"nope"}"#.data(using: .utf8), transportError: nil),
      .failed(.unreadable)
    )
    let offline = "The Internet connection appears to be offline."
    XCTAssertEqual(
      ParetlyReleaseCatalog.interpret(statusCode: nil, data: nil, transportError: offline),
      .failed(.transport(offline))
    )
  }

  func testNon404StatusWithNotFoundBodyReportsHttpFailure() {
    let notFoundBody = #"{"message":"Not Found"}"#.data(using: .utf8)!
    let current = ParetlyVersion.parse("0.1.0")!
    let fetch503 = ParetlyReleaseCatalog.interpret(statusCode: 503, data: notFoundBody, transportError: nil)
    XCTAssertEqual(fetch503, .failed(.http(status: 503, message: "Not Found")))
    XCTAssertEqual(
      ParetlyReleaseCatalog.outcome(fetch: fetch503, current: current, skipped: nil, manual: false),
      .failed(.http(status: 503, message: "Not Found"))
    )

    let fetch500 = ParetlyReleaseCatalog.interpret(statusCode: 500, data: notFoundBody, transportError: nil)
    XCTAssertEqual(fetch500, .failed(.http(status: 500, message: "Not Found")))
  }

  func testManualCheckStillOffersASkippedVersion() {
    let current = ParetlyVersion.parse("0.1.0")!
    let release = sampleRelease("1.2.0")
    let skipped = ParetlyVersion.parse("1.2.0")!
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(current: current, newest: release, skipped: skipped, manual: false),
      .upToDate
    )
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(current: current, newest: release, skipped: skipped, manual: true),
      .available(release)
    )
    let later = sampleRelease("1.3.0")
    XCTAssertEqual(
      ParetlyReleaseCatalog.decide(current: current, newest: later, skipped: skipped, manual: false),
      .available(later)
    )
  }

  func testAutomaticCheckWaitsADay() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    XCTAssertTrue(ParetlyReleaseCatalog.automaticCheckIsDue(automatic: true, lastCheck: nil, now: now))
    XCTAssertFalse(ParetlyReleaseCatalog.automaticCheckIsDue(automatic: false, lastCheck: nil, now: now))
    XCTAssertFalse(ParetlyReleaseCatalog.automaticCheckIsDue(automatic: true, lastCheck: now.addingTimeInterval(-3600), now: now))
    XCTAssertTrue(ParetlyReleaseCatalog.automaticCheckIsDue(automatic: true, lastCheck: now.addingTimeInterval(-24 * 60 * 60), now: now))
  }

  func testChecksumFileAndDigest() {
    XCTAssertEqual(
      ParetlyChecksum.parsePublishedDigest("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  Paretly-unsigned.pkg\n"),
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )
    XCTAssertNil(ParetlyChecksum.parsePublishedDigest("too short"))
    let data = Data("abc".utf8)
    XCTAssertEqual(ParetlyChecksum.sha256Hex(of: data), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    XCTAssertTrue(ParetlyChecksum.matches(data: data, publishedDigest: ParetlyChecksum.sha256Hex(of: data).uppercased()))
    XCTAssertFalse(ParetlyChecksum.matches(data: data, publishedDigest: String(repeating: "ab", count: 32)))
  }

  func testMandatoryDownloadVerificationRejectsMissingChecksumZeroSizeAndNon2xx() throws {
    let payload = Data("paretly-pkg-payload".utf8)
    let digestLine = "\(ParetlyChecksum.sha256Hex(of: payload))  \(ParetlyRelease.packageName)\n"
    let digestData = Data(digestLine.utf8)
    let validInstaller = ParetlyReleaseAsset(
      name: ParetlyRelease.packageName,
      byteCount: payload.count,
      downloadURL: URL(string: "https://example.com/Paretly-unsigned.pkg")!
    )
    let validChecksum = ParetlyReleaseAsset(
      name: ParetlyRelease.checksumName,
      byteCount: digestData.count,
      downloadURL: URL(string: "https://example.com/Paretly-unsigned.pkg.sha256")!
    )

    XCTAssertNil(ParetlyDownloadVerification.validateMetadata(installer: validInstaller, checksum: validChecksum))
    XCTAssertNoThrow(try ParetlyDownloadVerification.verify(
      packageData: payload,
      installer: validInstaller,
      checksum: validChecksum,
      checksumStatusCode: 200,
      checksumData: digestData,
      checksumFailed: false
    ))

    // Zero or negative expected size is rejected unconditionally.
    for badSize in [0, -1] {
      var zeroInstaller = validInstaller
      zeroInstaller.byteCount = badSize
      XCTAssertEqual(
        ParetlyDownloadVerification.validateMetadata(installer: zeroInstaller, checksum: validChecksum),
        .invalidExpectedSize
      )
      XCTAssertThrowsError(try ParetlyDownloadVerification.verify(
        packageData: payload,
        installer: zeroInstaller,
        checksum: validChecksum,
        checksumStatusCode: 200,
        checksumData: digestData,
        checksumFailed: false
      )) { error in
        XCTAssertEqual(error as? ParetlyDownloadVerificationError, .invalidExpectedSize)
      }
    }

    // Missing checksum attachment is rejected even when catalog parsing kept the release.
    XCTAssertEqual(
      ParetlyDownloadVerification.validateMetadata(installer: validInstaller, checksum: nil),
      .missingChecksumAsset
    )
    XCTAssertThrowsError(try ParetlyDownloadVerification.verify(
      packageData: payload,
      installer: validInstaller,
      checksum: nil,
      checksumStatusCode: 200,
      checksumData: digestData,
      checksumFailed: false
    )) { error in
      XCTAssertEqual(error as? ParetlyDownloadVerificationError, .missingChecksumAsset)
    }

    // Package byte-count mismatch is rejected before checksum acceptance.
    XCTAssertThrowsError(try ParetlyDownloadVerification.verify(
      packageData: Data("short".utf8),
      installer: validInstaller,
      checksum: validChecksum,
      checksumStatusCode: 200,
      checksumData: digestData,
      checksumFailed: false
    )) { error in
      XCTAssertEqual(
        error as? ParetlyDownloadVerificationError,
        .sizeMismatch(expected: payload.count, actual: 5)
      )
    }

    // Non-2xx HTTP status or transport failure on .sha256 reports checksumDownloadFailed.
    for badStatus in [nil, 302, 403, 404, 500, 503] {
      XCTAssertFalse(ParetlyDownloadVerification.isHTTP2xx(badStatus))
      XCTAssertThrowsError(try ParetlyDownloadVerification.verify(
        packageData: payload,
        installer: validInstaller,
        checksum: validChecksum,
        checksumStatusCode: badStatus,
        checksumData: digestData,
        checksumFailed: false
      )) { error in
        XCTAssertEqual(error as? ParetlyDownloadVerificationError, .checksumDownloadFailed)
      }
    }
    XCTAssertThrowsError(try ParetlyDownloadVerification.verify(
      packageData: payload,
      installer: validInstaller,
      checksum: validChecksum,
      checksumStatusCode: 200,
      checksumData: digestData,
      checksumFailed: true
    )) { error in
      XCTAssertEqual(error as? ParetlyDownloadVerificationError, .checksumDownloadFailed)
    }

    // Wrong or unreadable SHA-256 content is rejected with checksumMismatch.
    let wrongDigest = Data((String(repeating: "0", count: 64) + "  Paretly-unsigned.pkg\n").utf8)
    XCTAssertThrowsError(try ParetlyDownloadVerification.verify(
      packageData: payload,
      installer: validInstaller,
      checksum: validChecksum,
      checksumStatusCode: 200,
      checksumData: wrongDigest,
      checksumFailed: false
    )) { error in
      XCTAssertEqual(error as? ParetlyDownloadVerificationError, .checksumMismatch)
    }
  }

  func testSafePackageWriteNeverDeletesDirectoriesOrSymlinksAndReplacesRegularFiles() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("paretly-write-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    // 1. Fresh write into empty directory, then atomic replacement of a regular file.
    let firstDir = root.appendingPathComponent("regular", isDirectory: true)
    try fm.createDirectory(at: firstDir, withIntermediateDirectories: true)
    let v1 = Data("pkg-v1".utf8)
    let v2 = Data("pkg-v2-updated".utf8)
    let written1 = try ParetlyManualUpdate.writePackage(data: v1, in: firstDir, version: "0.1.0")
    XCTAssertEqual(written1.lastPathComponent, ParetlyRelease.packageName)
    XCTAssertEqual(try Data(contentsOf: written1), v1)

    let written2 = try ParetlyManualUpdate.writePackage(data: v2, in: firstDir, version: "0.1.0")
    XCTAssertEqual(written2.lastPathComponent, ParetlyRelease.packageName)
    XCTAssertEqual(try Data(contentsOf: written2), v2)
    let leftovers = try fm.contentsOfDirectory(atPath: firstDir.path).filter { $0.contains(".tmp") }
    XCTAssertTrue(leftovers.isEmpty, "Temporary files must be cleaned up: \(leftovers)")

    // 2. Existing directory named Paretly-unsigned.pkg must NEVER be deleted.
    let dirCase = root.appendingPathComponent("dir-collision", isDirectory: true)
    let preciousDir = dirCase.appendingPathComponent(ParetlyRelease.packageName, isDirectory: true)
    try fm.createDirectory(at: preciousDir, withIntermediateDirectories: true)
    let nestedFile = preciousDir.appendingPathComponent("important.txt")
    try Data("keep-me".utf8).write(to: nestedFile)

    let fallback1 = try ParetlyManualUpdate.writePackage(data: v1, in: dirCase, version: "0.1.0")
    XCTAssertEqual(fallback1.lastPathComponent, "Paretly-unsigned-0.1.0.pkg")
    XCTAssertEqual(try Data(contentsOf: fallback1), v1)
    var isDirectory: ObjCBool = false
    XCTAssertTrue(fm.fileExists(atPath: preciousDir.path, isDirectory: &isDirectory) && isDirectory.boolValue)
    XCTAssertEqual(try String(contentsOf: nestedFile, encoding: .utf8), "keep-me")

    let fallback2 = try ParetlyManualUpdate.writePackage(data: v2, in: dirCase, version: "0.1.0")
    XCTAssertEqual(fallback2.lastPathComponent, "Paretly-unsigned-0.1.0-2.pkg")
    XCTAssertEqual(try Data(contentsOf: fallback2), v2)

    // 3. Existing symlink (valid or dangling) named Paretly-unsigned.pkg must NEVER be removed or followed.
    let linkCase = root.appendingPathComponent("symlink-collision", isDirectory: true)
    try fm.createDirectory(at: linkCase, withIntermediateDirectories: true)
    let canary = linkCase.appendingPathComponent("canary.txt")
    try Data("do-not-overwrite".utf8).write(to: canary)
    let symlinkURL = linkCase.appendingPathComponent(ParetlyRelease.packageName)
    try fm.createSymbolicLink(at: symlinkURL, withDestinationURL: canary)

    let linkFallback = try ParetlyManualUpdate.writePackage(data: v2, in: linkCase, version: "0.1.0")
    XCTAssertEqual(linkFallback.lastPathComponent, "Paretly-unsigned-0.1.0.pkg")
    XCTAssertEqual(try Data(contentsOf: linkFallback), v2)
    XCTAssertEqual(try String(contentsOf: canary, encoding: .utf8), "do-not-overwrite")
    let linkAttrs = try fm.attributesOfItem(atPath: symlinkURL.path)
    XCTAssertEqual(linkAttrs[.type] as? FileAttributeType, .typeSymbolicLink)

    // Dangling symlink case.
    let brokenCase = root.appendingPathComponent("broken-symlink", isDirectory: true)
    try fm.createDirectory(at: brokenCase, withIntermediateDirectories: true)
    let brokenLink = brokenCase.appendingPathComponent(ParetlyRelease.packageName)
    try fm.createSymbolicLink(atPath: brokenLink.path, withDestinationPath: "nonexistent-target")
    let brokenFallback = try ParetlyManualUpdate.writePackage(data: v1, in: brokenCase, version: nil)
    XCTAssertEqual(brokenFallback.lastPathComponent, "Paretly-unsigned-2.pkg")
    XCTAssertEqual(try fm.attributesOfItem(atPath: brokenLink.path)[.type] as? FileAttributeType, .typeSymbolicLink)

    // 4. Special file (FIFO) named Paretly-unsigned.pkg must NEVER be deleted.
    let fifoCase = root.appendingPathComponent("fifo-collision", isDirectory: true)
    try fm.createDirectory(at: fifoCase, withIntermediateDirectories: true)
    let fifoPath = fifoCase.appendingPathComponent(ParetlyRelease.packageName).path
    XCTAssertEqual(mkfifo(fifoPath, 0o600), 0)
    let fifoFallback = try ParetlyManualUpdate.writePackage(data: v1, in: fifoCase, version: "0.1.0-beta.59")
    XCTAssertEqual(fifoFallback.lastPathComponent, "Paretly-unsigned-0.1.0-beta.59.pkg")
    var fifoStat = stat()
    XCTAssertEqual(lstat(fifoPath, &fifoStat), 0)
    XCTAssertEqual(fifoStat.st_mode & S_IFMT, S_IFIFO)
  }

  func testInstallerHandoffCopyAndWorkflowChecksumUseBasename() throws {
    let opened = ParetlyManualUpdate.completionCopy(openedInstaller: true)
    XCTAssertEqual(opened.titleKey, "The installer is open.")
    XCTAssertTrue(opened.informational)

    let blocked = ParetlyManualUpdate.completionCopy(openedInstaller: false)
    XCTAssertNotEqual(blocked.titleKey, "The installer is open.")
    XCTAssertEqual(blocked.titleKey, "Could not open the installer automatically.")
    XCTAssertFalse(blocked.informational)

    let workflowURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent(".github/workflows/build.yml")
    let workflow = try String(contentsOf: workflowURL, encoding: .utf8)
    XCTAssertFalse(workflow.contains("sha256sum \"${pkg}\""))
    let generateLine = "(cd \"$(dirname \"${pkg}\")\" && sha256sum \"$(basename \"${pkg}\")\") > \"${pkg}.sha256\""
    let verifyLine = "(cd \"$(dirname \"${pkg}\")\" && sha256sum -c \"$(basename \"${pkg}.sha256\")\")"
    XCTAssertEqual(workflow.components(separatedBy: generateLine).count - 1, 2)
    XCTAssertEqual(workflow.components(separatedBy: verifyLine).count - 1, 2)
  }

  func testCancelCommitRaceNeverOverwritesExistingPackageAndCleansTempFiles() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("paretly-cancel-race-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }

    let existingURL = dir.appendingPathComponent(ParetlyRelease.packageName)
    let originalPayload = Data("precious-existing-package".utf8)
    try originalPayload.write(to: existingURL, options: .atomic)

    // 1. Deterministic race: cancel fires after temp file is written on disk, right before atomic replace.
    let guard1 = ParetlyDownloadCommitGuard()
    var sawTempDuringWrite = false
    XCTAssertThrowsError(
      try ParetlyManualUpdate.writePackage(
        data: Data("new-cancelled-payload".utf8),
        in: dir,
        version: "0.1.0",
        commitGuard: guard1,
        beforeCommit: {
          let entries = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
          sawTempDuringWrite = entries.contains { $0.contains(".tmp") }
          guard1.cancel()
        }
      )
    ) { error in
      XCTAssertEqual(error as? ParetlyManualUpdateError, .cancelled)
    }
    XCTAssertTrue(sawTempDuringWrite, "Expected temp file to exist right before commit")
    XCTAssertEqual(try Data(contentsOf: existingURL), originalPayload)
    let leftovers1 = try fm.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".tmp") }
    XCTAssertTrue(leftovers1.isEmpty, "Temp files must be cleaned up after cancellation: \(leftovers1)")

    // 2. Concurrent multi-thread race between cancel() and writePackage commit.
    for iteration in 0..<24 {
      try originalPayload.write(to: existingURL, options: .atomic)
      let raceGuard = ParetlyDownloadCommitGuard()
      let candidateData = Data("concurrent-payload-\(iteration)".utf8)
      let finished = expectation(description: "write-\(iteration)")
      var writeResult: Result<URL, Error>?

      DispatchQueue.global(qos: .userInitiated).async {
        writeResult = Result {
          try ParetlyManualUpdate.writePackage(
            data: candidateData,
            in: dir,
            version: "0.1.0",
            commitGuard: raceGuard,
            beforeCommit: {
              raceGuard.cancel()
            }
          )
        }
        finished.fulfill()
      }
      wait(for: [finished], timeout: 5.0)
      if case .failure(let err) = writeResult {
        XCTAssertEqual(err as? ParetlyManualUpdateError, .cancelled)
      } else {
        XCTFail("Expected cancelled error when cancel() ran before commit")
      }
      XCTAssertEqual(try Data(contentsOf: existingURL), originalPayload)
      let leftovers = try fm.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".tmp") }
      XCTAssertTrue(leftovers.isEmpty, "Temp files left on iteration \(iteration): \(leftovers)")
    }
  }

  func testIndependentChecksumCancellationExitsVerifyingStateAndAlerts() throws {
    let fm = FileManager.default
    let downloadsDir = fm.temporaryDirectory.appendingPathComponent("paretly-sha-cancel-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: downloadsDir) }

    let existingPkg = downloadsDir.appendingPathComponent(ParetlyRelease.packageName)
    let existingBytes = Data("untouched-existing-pkg".utf8)
    try existingBytes.write(to: existingPkg, options: .atomic)

    let pkgPayload = Data("verified-candidate-pkg-bytes".utf8)
    let pkgURL = URL(string: "https://paretly-mock.invalid/Paretly-unsigned.pkg")!
    let shaURL = URL(string: "https://paretly-mock.invalid/Paretly-unsigned.pkg.sha256")!

    MockUpdateURLProtocol.setHandler { request in
      if request.url == pkgURL {
        let response = HTTPURLResponse(url: pkgURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return .success((response, pkgPayload))
      }
      if request.url == shaURL {
        return .failure(URLError(.cancelled))
      }
      return .failure(URLError(.badURL))
    }
    defer { MockUpdateURLProtocol.setHandler(nil) }

    let presenter = ParetlyUpdatePresenter()
    presenter.downloadsDirectoryProvider = { downloadsDir }
    presenter.urlSessionConfigurationProvider = {
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [MockUpdateURLProtocol.self]
      return config
    }

    let alertPresented = expectation(description: "Checksum cancel error alert presented")
    var capturedTitle = ""
    presenter.alertPresenter = { alert in
      capturedTitle = alert.messageText
      alertPresented.fulfill()
      return .alertFirstButtonReturn
    }

    let release = ParetlyRelease(
      tag: "v0.1.0",
      version: ParetlyVersion.parse("0.1.0")!,
      notes: "",
      installer: ParetlyReleaseAsset(
        name: ParetlyRelease.packageName,
        byteCount: pkgPayload.count,
        downloadURL: pkgURL
      ),
      checksum: ParetlyReleaseAsset(
        name: ParetlyRelease.checksumName,
        byteCount: 84,
        downloadURL: shaURL
      )
    )

    presenter.startDownloadForTesting(release)
    wait(for: [alertPresented], timeout: 5.0)

    XCTAssertFalse(presenter.isVerifyingDownload, "verifyingDownload must be cleared when .sha256 cancels independently")
    XCTAssertNil(presenter.activeProgressPanel, "Progress panel must be closed")
    XCTAssertFalse(presenter.hasVisibleUI, "Update UI must report idle after alert dismissal")
    XCTAssertFalse(capturedTitle.isEmpty)
    XCTAssertEqual(try Data(contentsOf: existingPkg), existingBytes)
  }

  private func sampleRelease(_ version: String) -> ParetlyRelease {
    ParetlyRelease(
      tag: "v" + version,
      version: ParetlyVersion.parse(version)!,
      notes: "",
      installer: ParetlyReleaseAsset(name: ParetlyRelease.packageName, byteCount: 1, downloadURL: URL(string: "https://example.com/p.pkg")!),
      checksum: nil
    )
  }
}

private final class MockUpdateURLProtocol: URLProtocol {
  typealias Handler = (URLRequest) -> Result<(HTTPURLResponse, Data), Error>

  private static let lock = NSLock()
  private static var handler: Handler?

  static func setHandler(_ newHandler: Handler?) {
    lock.lock()
    handler = newHandler
    lock.unlock()
  }

  private static func currentHandler() -> Handler? {
    lock.lock()
    defer { lock.unlock() }
    return handler
  }

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    guard let handler = Self.currentHandler() else {
      client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }
    switch handler(request) {
    case .success(let (response, data)):
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
    case .failure(let error):
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}
