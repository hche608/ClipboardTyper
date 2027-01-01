import Cocoa
import Testing
@testable import ClipboardTyper

@Test func automationStatusMapping() {
    #expect(PermissionManager.mapAutomationStatus(noErr) == .granted)
    #expect(PermissionManager.mapAutomationStatus(OSStatus(errAEEventNotPermitted)) == .denied)
    #expect(PermissionManager.mapAutomationStatus(-1744) == .notDetermined)
    #expect(PermissionManager.mapAutomationStatus(OSStatus(procNotFound)) == .notDetermined)
}

@Test func automationStateKeepsConfirmedGrantWhenSystemEventsStops() {
    var statuses: [OSStatus] = [noErr, OSStatus(procNotFound)]
    let manager = PermissionManager(
        checkAX: { _ in true },
        checkAE: { _ in statuses.removeFirst() },
        fetchNotificationStatus: { $0(.notDetermined) },
        requestNotificationAuth: { $0(false) },
        openURL: { _ in true }
    )

    #expect(manager.automationState() == .granted)
    #expect(manager.automationState() == .granted)
}

@Test func explicitAutomationDenialOverridesConfirmedGrant() {
    var status: OSStatus = noErr
    let manager = PermissionManager(
        checkAX: { _ in true },
        checkAE: { _ in status },
        fetchNotificationStatus: { $0(.notDetermined) },
        requestNotificationAuth: { $0(false) },
        openURL: { _ in true }
    )

    #expect(manager.automationState() == .granted)
    status = OSStatus(errAEEventNotPermitted)
    #expect(manager.automationState() == .denied)
}

@Test func requiredPermissionsIgnoreOptionalNotifications() {
    let onlyAX = PermissionSnapshot(accessibility: .granted, automation: .notDetermined, notifications: .granted)
    #expect(!onlyAX.requiredGranted)

    let onlyAE = PermissionSnapshot(accessibility: .denied, automation: .granted, notifications: .granted)
    #expect(!onlyAE.requiredGranted)

    let readyWithSkippedNotif = PermissionSnapshot(accessibility: .granted, automation: .granted, notifications: .skipped)
    #expect(readyWithSkippedNotif.requiredGranted)

    let readyWithDeniedNotif = PermissionSnapshot(accessibility: .granted, automation: .granted, notifications: .denied)
    #expect(readyWithDeniedNotif.requiredGranted)
}

@Test func permissionManagerRefreshAndOpenSettings() async {
    var openedURLs: [URL] = []
    let manager = PermissionManager(
        checkAX: { _ in false },
        checkAE: { _ in OSStatus(errAEEventNotPermitted) },
        fetchNotificationStatus: { $0(.notDetermined) },
        requestNotificationAuth: { $0(true) },
        openURL: { url in
            openedURLs.append(url)
            return true
        }
    )

    let skippedSnapshot = await withCheckedContinuation { cont in
        manager.refreshSnapshot(skipNotifications: true) { cont.resume(returning: $0) }
    }
    #expect(skippedSnapshot.accessibility == .denied)
    #expect(skippedSnapshot.automation == .denied)
    #expect(skippedSnapshot.notifications == .skipped)
    #expect(!skippedSnapshot.requiredGranted)

    #expect(!manager.requestAccessibility())
    #expect(openedURLs.count == 1)
    #expect(openedURLs[0].absoluteString.contains("Privacy_Accessibility"))
}

@Test func requestAutomationOpensSettingsOnDenial() async {
    var openedURLs: [URL] = []
    let deniedManager = PermissionManager(
        checkAX: { _ in true },
        checkAE: { _ in OSStatus(procNotFound) },
        probeAE: { OSStatus(errAEEventNotPermitted) },
        fetchNotificationStatus: { $0(.granted) },
        requestNotificationAuth: { $0(true) },
        openURL: { url in
            openedURLs.append(url)
            return true
        }
    )
    let state = await withCheckedContinuation { cont in
        deniedManager.requestAutomation { cont.resume(returning: $0) }
    }
    #expect(state == .denied)
    #expect(openedURLs.count == 1)
    #expect(openedURLs[0].absoluteString.contains("Privacy_Automation"))
}

@Test func typingEngineReportsFinishResult() {
    var finished: TypingResult?
    let engine = TypingEngine(
        send: { _, _ in },
        wait: { _ in },
        notify: { _ in },
        onFinish: { finished = $0 }
    )
    engine.perform(config: .defaultConfig, text: "a中b")
    #expect(finished == TypingResult(sent: 2, skipped: 1, remaining: 0, stop: nil))

    var stopped: TypingResult?
    let failing = TypingEngine(
        send: { _, _ in throw TypingStop.failed },
        wait: { _ in },
        notify: { _ in },
        onFinish: { stopped = $0 }
    )
    failing.perform(config: .defaultConfig, text: "abc")
    #expect(stopped == TypingResult(sent: 0, skipped: 0, remaining: 3, stop: .failed))
}

@MainActor
@Test func permissionsWindowClosesCleanly() async {
    _ = NSApplication.shared
    let manager = PermissionManager(
        checkAX: { _ in true },
        checkAE: { _ in noErr },
        fetchNotificationStatus: { $0(.granted) },
        requestNotificationAuth: { $0(true) },
        openURL: { _ in true }
    )
    let window = PermissionsWindow(
        startStep: .welcome,
        config: .defaultConfig,
        hotkeyDisplay: AppConfig.defaultConfig.displayString,
        permissionManager: manager
    )
    await withCheckedContinuation { cont in
        window.onClose = { cont.resume() }
        window.close()
    }
    #expect(window.contentView == nil)
}

@MainActor
@Test func permissionsWindowStepsHaveNoOverlappingViews() {
    _ = NSApplication.shared
    let manager = PermissionManager(
        checkAX: { _ in false },
        checkAE: { _ in OSStatus(errAEEventNotPermitted) },
        fetchNotificationStatus: { $0(.notDetermined) },
        requestNotificationAuth: { $0(true) },
        openURL: { _ in true }
    )
    let window = PermissionsWindow(
        startStep: .welcome,
        config: .defaultConfig,
        hotkeyDisplay: AppConfig.defaultConfig.displayString,
        permissionManager: manager
    )
    defer { window.close() }

    for step in PermissionsWindow.WizardStep.allCases {
        window.selectStep(step)
        let stack = window.contentDocument.subviews.first as? NSStackView
        #expect(stack != nil)
        let views = stack?.arrangedSubviews ?? []
        #expect(!views.isEmpty)
        for view in views {
            #expect(view.frame.height > 10)
            #expect(view.frame.width > 100)
        }
        for i in 0..<(views.count - 1) {
            #expect(!views[i].frame.intersects(views[i + 1].frame))
        }
    }
}

@MainActor
@Test func menuPopoverViewLoadsAndLaysOutCleanly() {
    _ = NSApplication.shared
    let state = PopoverState(
        ready: true,
        typing: false,
        hotkey: AppConfig.defaultConfig.displayString,
        lastRun: L10n.popoverLastRunEmpty,
        memory: "30.0 MB",
        launchAtLogin: false,
        config: .defaultConfig
    )
    let vc = MenuPopoverViewController(
        state: state,
        actions: .init(
            stopTyping: {}, fixPermissions: {}, changeHotKey: {}, showSpeedSettings: {},
            openPermissions: {}, openInputTest: {}, selectPreset: { _ in },
            toggleLogin: { _ in }, showDebug: {}, quit: {}
        )
    )
    vc.view.layoutSubtreeIfNeeded()
    #expect(vc.view.frame.width == 300)
    #expect(vc.view.frame.height > 180)
    let stack = vc.view.subviews.first as? NSStackView
    let visible = (stack?.arrangedSubviews ?? []).filter { !$0.isHidden }
    #expect(visible.count >= 5)
    for i in 0..<(visible.count - 1) {
        #expect(!visible[i].frame.intersects(visible[i + 1].frame))
    }
}

@Test func typingEngineClearsRunningBeforeOnFinishAndHandlesEmptyText() {
    var wasRunningInCallback: Bool?
    var emptyResult: TypingResult?
    let engine = TypingEngine(
        send: { _, _ in },
        wait: { _ in },
        notify: { _ in },
        onFinish: { result in
            emptyResult = result
        }
    )
    engine.perform(config: .defaultConfig, text: "")
    #expect(emptyResult == TypingResult(sent: 0, skipped: 0, remaining: 0, stop: nil))
    #expect(!engine.isRunning)

    var holder: TypingEngine?
    let second = TypingEngine(
        send: { _, _ in },
        wait: { _ in },
        notify: { _ in },
        onFinish: { _ in wasRunningInCallback = holder?.isRunning }
    )
    holder = second
    second.perform(config: .defaultConfig, text: "ab")
    #expect(wasRunningInCallback == false)
}

@MainActor
@Test func presetApplyAndMatch() {
    var cfg = AppConfig.defaultConfig
    SpeedSettingsWindow.presets[0].apply(to: &cfg)
    #expect(SpeedSettingsWindow.matchingPresetIndex(for: cfg) == 0)
    SpeedSettingsWindow.presets[2].apply(to: &cfg)
    #expect(SpeedSettingsWindow.matchingPresetIndex(for: cfg) == 2)
}

@MainActor
@Test func permissionsWindowBlocksCompleteStepWithoutRequiredPermissions() {
    _ = NSApplication.shared
    let manager = PermissionManager(
        checkAX: { _ in false },
        checkAE: { _ in OSStatus(errAEEventNotPermitted) },
        fetchNotificationStatus: { $0(.notDetermined) },
        requestNotificationAuth: { $0(true) },
        openURL: { _ in true }
    )
    let window = PermissionsWindow(
        startStep: .welcome,
        config: .defaultConfig,
        hotkeyDisplay: AppConfig.defaultConfig.displayString,
        permissionManager: manager
    )
    defer { window.close() }
    window.selectStep(.complete)
    let stack = window.contentDocument.subviews.first as? NSStackView
    let firstTitle = (stack?.arrangedSubviews.first as? NSTextField)?.stringValue ?? ""
    #expect(firstTitle == L10n.welcomeTitle)

    window.selectStep(.inputTest)
    window.footerExtraPressed()
    let stackAfterSkip = window.contentDocument.subviews.first as? NSStackView
    let titleAfterSkip = (stackAfterSkip?.arrangedSubviews.first as? NSTextField)?.stringValue ?? ""
    #expect(titleAfterSkip == L10n.inputTestTitle)
}
