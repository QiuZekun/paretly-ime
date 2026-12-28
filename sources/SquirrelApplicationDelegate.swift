//
//  SquirrelApplicationDelegate.swift
//  Squirrel
//
//  Created by Leo Liu on 5/6/24.
//

import UserNotifications
import Sparkle
import AppKit

/// Runtime name is `ParetlyApplicationDelegate`. `SquirrelApplicationDelegate`
/// is the name Squirrel registers with the Objective-C runtime.
@objc(ParetlyApplicationDelegate)
final class SquirrelApplicationDelegate: NSObject, NSApplicationDelegate, SPUStandardUserDriverDelegate, UNUserNotificationCenterDelegate {
  static let rimeWikiURL = URL(string: "https://github.com/rime/home/wiki")!
  static let updateNotificationIdentifier = "ParetlyUpdateNotification"
  static let notificationIdentifier = "ParetlyNotification"

  let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  var config: SquirrelConfig?
  var panel: SquirrelPanel?
  var enableNotifications = false
  private let deployStateLock = NSLock()
  private var lastDeployFailed = false
  private var workspaceObservers: [NSObjectProtocol] = []
  private var distributedObservers: [NSObjectProtocol] = []
  // Sparkle stays linked for the existing project, but it is not started.
  // Updates use the GitHub Releases API in ParetlyUpdatePresenter. An unsigned
  // app cannot use Sparkle's EdDSA installer path.
  let updateController = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
  var supportsGentleScheduledUpdateReminders: Bool {
    true
  }

  override init() {
    super.init()
    installSettingsBridge()
  }

  private func installSettingsBridge() {
    ParetlySettingsBridge.deploy = { [weak self] in
      self?.deploy() ?? false
    }
    ParetlySettingsBridge.detachCandidatePanelFromSettings = { [weak self] in
      self?.panel?.detachFromSettings()
    }
  }

  fileprivate func recordDeployFailure(_ failed: Bool) {
    deployStateLock.lock()
    if failed {
      lastDeployFailed = true
    } else {
      lastDeployFailed = false
    }
    deployStateLock.unlock()
  }

  private func didLastDeployFail() -> Bool {
    deployStateLock.lock()
    defer { deployStateLock.unlock() }
    return lastDeployFailed
  }

  func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
    ParetlyWindowActivation.promote()
    if !state.userInitiated {
      NSApp.dockTile.badgeLabel = "1"
      let content = UNMutableNotificationContent()
      content.title = NSLocalizedString("A new update is available", comment: "Update")
      content.body = NSLocalizedString("Version [version] is now available", comment: "Update").replacingOccurrences(of: "[version]", with: update.displayVersionString)
      let request = UNNotificationRequest(identifier: Self.updateNotificationIdentifier, content: content, trigger: nil)
      UNUserNotificationCenter.current().add(request)
    }
  }

  func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
    NSApp.dockTile.badgeLabel = ""
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.updateNotificationIdentifier])
  }

  func standardUserDriverWillFinishUpdateSession() {
    ParetlyWindowActivation.sync()
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    if response.notification.request.identifier == Self.updateNotificationIdentifier && response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      updateController.updater.checkForUpdates()
    }

    completionHandler()
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    installSettingsBridge()
    panel = SquirrelPanel(position: .zero)
    addObservers()
    ParetlyWindowActivation.occupancy = {
      ParetlyWindowActivation.Occupancy(
        settings: ParetlySettingsController.shared.window,
        about: ParetlyAboutController.shared.window,
        update: ParetlyUpdatePresenter.shared.hasVisibleUI
      )
    }
    ParetlyMenuActions.shared.onSettings = { ParetlySettingsController.shared.present() }
    ParetlyMenuActions.shared.onUpdates = { ParetlyUpdatePresenter.shared.checkManually() }
    ParetlyMenuActions.shared.onCloseSettings = {
      ParetlySettingsController.shared.window?.close()
      ParetlyAboutController.shared.window?.close()
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    let workspaceCenter = NSWorkspace.shared.notificationCenter
    for token in workspaceObservers {
      workspaceCenter.removeObserver(token)
    }
    workspaceObservers.removeAll()

    let distributedCenter = DistributedNotificationCenter.default()
    for token in distributedObservers {
      distributedCenter.removeObserver(token)
    }
    distributedObservers.removeAll()

    // swiftlint:disable:next notification_center_detachment
    NotificationCenter.default.removeObserver(self)
    distributedCenter.removeObserver(self)
    panel?.hide()
  }

  @discardableResult
  func deploy() -> Bool {
    print("Start maintenance...")
    recordDeployFailure(false)
    // Drop the try-field session before finalize so a reused session id
    // cannot skip the schema reload. Called again when maintenance finishes.
    ParetlyTryTyping.shared.noteDeployed()
    self.shutdownRime()
    let configDeployed = self.startRime(fullCheck: true)
    let settingsLoaded = self.loadSettings()
    ParetlyTryTyping.shared.noteDeployed()
    return configDeployed && settingsLoaded && !didLastDeployFail()
  }

  func syncUserData() {
    print("Sync user data")
    _ = rimeAPI.sync_user_data()
  }

  func openLogFolder() {
    NSWorkspace.shared.open(SquirrelApp.logDir)
  }

  func openRimeFolder() {
    NSWorkspace.shared.open(SquirrelApp.userDir)
  }

  func openSettings() {
    ParetlySettingsController.shared.present()
  }

  func openAbout() {
    ParetlyAboutController.shared.present()
  }

  func checkForUpdates() {
    ParetlyUpdatePresenter.shared.checkManually()
  }

  func openWiki() {
    NSWorkspace.shared.open(Self.rimeWikiURL)
  }

  static func showMessage(msgText: String?) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .provisional]) { _, error in
      if let error = error {
        print("User notification authorization error: \(error.localizedDescription)")
      }
    }
    center.getNotificationSettings { settings in
      if (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional) && settings.alertSetting == .enabled {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("Paretly", comment: "")
        if let msgText = msgText {
          content.subtitle = msgText
        }
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: Self.notificationIdentifier, content: content, trigger: nil)
        center.add(request) { error in
          if let error = error {
            print("User notification request error: \(error.localizedDescription)")
          }
        }
      }
    }
  }

  func setupRime() {
    createDirIfNotExist(path: SquirrelApp.userDir)
    createDirIfNotExist(path: SquirrelApp.logDir)
    installBundledLunarData()
    // swiftlint:disable identifier_name
    let notification_handler: @convention(c) (UnsafeMutableRawPointer?, RimeSessionId, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void = notificationHandler
    let context_object = Unmanaged.passUnretained(self).toOpaque()
    // swiftlint:enable identifier_name
    rimeAPI.set_notification_handler(notification_handler, context_object)

    var squirrelTraits = RimeTraits.rimeStructInit()
    squirrelTraits.setCString(Bundle.main.sharedSupportPath!, to: \.shared_data_dir)
    squirrelTraits.setCString(SquirrelApp.userDir.path(), to: \.user_data_dir)
    squirrelTraits.setCString(SquirrelApp.logDir.path(), to: \.log_dir)
    squirrelTraits.setCString("Paretly", to: \.distribution_code_name)
    squirrelTraits.setCString("Paretly", to: \.distribution_name)
    squirrelTraits.setCString(Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as! String, to: \.distribution_version)
    squirrelTraits.setCString("rime.paretly", to: \.app_name)
    rimeAPI.setup(&squirrelTraits)
  }

  @discardableResult
  func startRime(fullCheck: Bool) -> Bool {
    print("Initializing la rime...")
    installBundledLunarData()
    rimeAPI.initialize(nil)
    // check for configuration updates
    var deployed = true
    if rimeAPI.start_maintenance(fullCheck) {
      // update squirrel config
      // print("[DEBUG] maintenance suceeds")
      deployed = rimeAPI.deploy_config_file("paretly.yaml", "config_version")
    } else {
      // print("[DEBUG] maintenance fails")
    }
    return deployed
  }

  @discardableResult
  func loadSettings() -> Bool {
    config = SquirrelConfig()
    if !config!.openBaseConfig() {
      return false
    }

    enableNotifications = config!.getString("show_notifications_when") != "never"
    if let panel = panel, let config = self.config {
      let overrides = ParetlyThemeDocument.patchedStyleKeys(inUserDirectory: SquirrelApp.userDir)
      panel.load(config: config, forDarkMode: false, userStyleOverrides: overrides)
      panel.load(config: config, forDarkMode: true, userStyleOverrides: overrides)
    }
    return true
  }

  private func installBundledLunarData() {
    guard let support = Bundle.main.sharedSupportPath else { return }
    ParetlyRimePaths.installBundledLunarDatabaseIfNeeded(
      sharedSupportDirectory: URL(fileURLWithPath: support, isDirectory: true),
      userDirectory: SquirrelApp.userDir
    )
  }

  func loadSettings(for schemaID: String) {
    if schemaID.count == 0 || schemaID.first == "." {
      return
    }
    let schema = SquirrelConfig()
    if let panel = panel, let config = self.config {
      let overrides = ParetlyThemeDocument.patchedStyleKeys(inUserDirectory: SquirrelApp.userDir)
      if schema.open(schemaID: schemaID, baseConfig: config) && schema.has(section: "style") {
        panel.load(config: schema, forDarkMode: false, userStyleOverrides: overrides)
        panel.load(config: schema, forDarkMode: true, userStyleOverrides: overrides)
      } else {
        panel.load(config: config, forDarkMode: false, userStyleOverrides: overrides)
        panel.load(config: config, forDarkMode: true, userStyleOverrides: overrides)
      }
    }
    schema.close()
  }

  // prevent freezing the system
  func problematicLaunchDetected() -> Bool {
    var detected = false
    let logFile = FileManager.default.temporaryDirectory.appendingPathComponent("paretly_launch.json", conformingTo: .json)
    // print("[DEBUG] archive: \(logFile)")
    do {
      let archive = try Data(contentsOf: logFile, options: [.uncached])
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .millisecondsSince1970
      let previousLaunch = try decoder.decode(Date.self, from: archive)
      if previousLaunch.timeIntervalSinceNow >= -2 {
        detected = true
      }
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {

    } catch {
      print("Error occurred during processing launch time archive: \(error.localizedDescription)")
      return detected
    }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .millisecondsSince1970
      let record = try encoder.encode(Date.now)
      try record.write(to: logFile)
    } catch {
      print("Error occurred during saving launch time to archive: \(error.localizedDescription)")
    }
    return detected
  }

  // add an awakeFromNib item so that we can set the action method.  Note that
  // any menuItems without an action will be disabled when displayed in the Text
  // Input Menu.
  func addObservers() {
    let center = NSWorkspace.shared.notificationCenter
    workspaceObservers.append(
      center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil) { [weak self] notification in
        self?.workspaceWillPowerOff(notification)
      }
    )

    let notifCenter = DistributedNotificationCenter.default()
    distributedObservers.append(
      notifCenter.addObserver(forName: .init("ParetlyReloadNotification"), object: nil, queue: nil) { [weak self] notification in
        self?.rimeNeedsReload(notification)
      }
    )
    distributedObservers.append(
      notifCenter.addObserver(forName: .init("ParetlySyncNotification"), object: nil, queue: nil) { [weak self] notification in
        self?.rimeNeedsSync(notification)
      }
    )
    distributedObservers.append(
      notifCenter.addObserver(forName: .init("ParetlyShowSettingsNotification"), object: nil, queue: .main) { [weak self] notification in
        self?.rimeNeedsSettings(notification)
      }
    )
    distributedObservers.append(
      notifCenter.addObserver(forName: ParetlyTermination.notificationName, object: nil, queue: .main) { _ in
        ParetlyTermination.requestExit()
      }
    )
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if ParetlyTermination.allowExit || ParetlyTermination.systemIsEndingSession(NSAppleEventManager.shared().currentAppleEvent) {
      print("Paretly is quitting.")
      rimeAPI.cleanup_all_sessions()
      return .terminateNow
    }
    // Quit from the menu or the Dock closes Settings. The input method stays running.
    ParetlyMenuActions.shared.closeSettings(nil)
    return .terminateCancel
  }

}

private func notificationHandler(contextObject: UnsafeMutableRawPointer?, sessionId: RimeSessionId, messageTypeC: UnsafePointer<CChar>?, messageValueC: UnsafePointer<CChar>?) {
  let delegate: SquirrelApplicationDelegate = Unmanaged<SquirrelApplicationDelegate>.fromOpaque(contextObject!).takeUnretainedValue()

  let messageType = messageTypeC.map { String(cString: $0) }
  let messageValue = messageValueC.map { String(cString: $0) }
  if messageType == "deploy" {
    switch messageValue {
    case "start":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_start", comment: ""))
    case "success":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_success", comment: ""))
    case "failure":
      delegate.recordDeployFailure(true)
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_failure", comment: ""))
      DispatchQueue.main.async {
        ParetlySettingsController.shared.noteDeployFailure()
      }
    default:
      break
    }
    // The deployer thread destroys sessions when maintenance ends. A session
    // the try-field created while deploy was still running dies here, and
    // find_session can still report the old id. This callback is not main.
    DispatchQueue.main.async {
      ParetlyTryTyping.shared.noteDeployed()
    }
    return
  }
  // off
  if !delegate.enableNotifications {
    return
  }

  if messageType == "schema", let messageValue = messageValue, let schemaName = try? /^[^\/]*\/(.*)$/.firstMatch(in: messageValue)?.output.1 {
    let name = String(schemaName)
    if Thread.isMainThread {
      delegate.showStatusMessage(msgTextLong: name, msgTextShort: name)
    } else {
      DispatchQueue.main.async {
        delegate.showStatusMessage(msgTextLong: name, msgTextShort: name)
      }
    }
    return
  } else if messageType == "option" {
    let state = messageValue?.first != "!"
    let optionName: String? = if state {
      messageValue
    } else if let messageValue {
      String(messageValue.dropFirst())
    } else {
      nil
    }
    if let optionName = optionName, !optionName.isEmpty {
      let (longLabel, shortLabel): (String?, String?) = optionName.withCString { name in
        let stateLabelLong = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, false)
        let stateLabelShort = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, true)
        return (
          stateLabelLong.str.map { String(cString: $0) },
          stateLabelShort.str.map { String(cString: $0) }
        )
      }
      if Thread.isMainThread {
        delegate.showStatusMessage(msgTextLong: longLabel, msgTextShort: shortLabel)
      } else {
        DispatchQueue.main.async {
          delegate.showStatusMessage(msgTextLong: longLabel, msgTextShort: shortLabel)
        }
      }
    }
  }
}

private extension SquirrelApplicationDelegate {
  func showStatusMessage(msgTextLong: String?, msgTextShort: String?) {
    if !(msgTextLong ?? "").isEmpty || !(msgTextShort ?? "").isEmpty {
      panel?.updateStatus(long: msgTextLong ?? "", short: msgTextShort ?? "")
    }
  }

  func shutdownRime() {
    config?.close()
    rimeAPI.finalize()
  }

  func workspaceWillPowerOff(_: Notification) {
    print("Finalizing before logging out.")
    self.shutdownRime()
  }

  func rimeNeedsReload(_: Notification) {
    print("Reloading rime on demand.")
    self.deploy()
  }

  func rimeNeedsSync(_: Notification) {
    print("Sync rime on demand.")
    self.syncUserData()
  }

  func rimeNeedsSettings(_: Notification) {
    print("Showing settings on demand.")
    self.openSettings()
  }

  func createDirIfNotExist(path: URL) {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: path.path()) {
      do {
        try fileManager.createDirectory(at: path, withIntermediateDirectories: true)
      } catch {
        print("Error creating user data directory: \(path.path())")
      }
    }
  }
}

extension NSApplication {
  var squirrelAppDelegate: SquirrelApplicationDelegate {
    self.delegate as! SquirrelApplicationDelegate
  }
}
