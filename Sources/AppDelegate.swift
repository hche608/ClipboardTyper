import Cocoa
import Carbon
import OSLog
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var popoverController: MenuPopoverViewController?
    private let menuMemory = MemoryMonitor()
    private let permissionManager = PermissionManager()
    private var latestSnapshot = PermissionSnapshot(accessibility: .denied, automation: .notDetermined, notifications: .notDetermined)
    private var lastRunText = L10n.popoverLastRunEmpty
    private var latestMemory = ""
    private var statusResetWorkItem: DispatchWorkItem?
    private var debugWindow: DebugWindow?
    private var activeWindow: ManagedWindow?
    private var config = AppConfig.defaultConfig
    private var binding: EventHotKeyRef?
    private var handlerInstalled = false
    private var engine: TypingEngine?
    private var typingRunID = 0
    private var target: pid_t?
    private let onboardingCompletedKey = "onboardingCompleted"

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { config = try loadConfig() } catch { showError(L10n.loadFailed) }
        buildStatusItem()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive), name: NSApplication.didBecomeActiveNotification, object: nil
        )
        // Must happen before the launch permission snapshot so a fresh build sees
        // cleared TCC state and the existing flow can show the permissions wizard.
        StalePermissionCleanup().runIfBuildChanged()
        checkPermissionOnLaunch()
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        setStatusIcon("keyboard")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover(_:))

        let controller = MenuPopoverViewController(
            state: currentPopoverState(),
            actions: .init(
                stopTyping: { [weak self] in self?.stopTyping() },
                fixPermissions: { [weak self] in self?.openPermissionsWizard() },
                changeHotKey: { [weak self] in self?.changeHotKey() },
                showSpeedSettings: { [weak self] in self?.showSpeedSettings() },
                openPermissions: { [weak self] in self?.openPermissionsWizard() },
                openInputTest: { [weak self] in self?.openInputTest() },
                selectPreset: { [weak self] preset in self?.applyPreset(preset) },
                toggleLogin: { [weak self] enable in self?.toggleLogin(enable) },
                showDebug: { [weak self] in self?.showDebugWindow() },
                quit: { [weak self] in self?.quit() }
            )
        )
        popoverController = controller
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    private func isAutomationReady(_ state: PermissionState) -> Bool {
        state.isGranted || (UserDefaults.standard.bool(forKey: onboardingCompletedKey) && state != .denied)
    }

    private func currentPopoverState() -> PopoverState {
        let axReady = AXIsProcessTrusted()
        let ready = axReady && isAutomationReady(latestSnapshot.automation)
        let hk = axReady ? config.displayString : "\(config.displayString) (\(L10n.badgeNeeded))"
        return PopoverState(
            ready: ready,
            typing: engine?.isRunning == true,
            hotkey: hk,
            lastRun: lastRunText,
            memory: latestMemory,
            launchAtLogin: SMAppService.mainApp.status == .enabled,
            config: config
        )
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let button = statusItem.button else { return }
        refreshPermissionState(announce: false)
        popoverController?.update(currentPopoverState())
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    func popoverWillShow(_ notification: Notification) {
        menuMemory.start { [weak self] value in
            self?.latestMemory = value
            self?.popoverController?.updateMemory(value)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        menuMemory.stop()
    }

    private func closePopover() {
        if popover.isShown { popover.performClose(nil) }
    }

    private func applyPreset(_ preset: SpeedSettingsWindow.Preset) {
        var candidate = config
        preset.apply(to: &candidate)
        do {
            try saveConfig(candidate)
            config = candidate
            if let speedWin = activeWindow as? SpeedSettingsWindow {
                activeWindow = nil
                speedWin.close()
            }
        } catch {
            showError(L10n.saveFailed)
        }
        popoverController?.update(currentPopoverState())
    }

    private func toggleLogin(_ enable: Bool) {
        do {
            let status = try setLaunchAtLogin(
                enable,
                status: { SMAppService.mainApp.status },
                register: { try SMAppService.mainApp.register() },
                unregister: { try SMAppService.mainApp.unregister() }
            )
            if enable && status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                notify(L10n.launchAtLoginRequiresApproval)
            } else {
                notify(enable ? L10n.launchAtLoginEnabled : L10n.launchAtLoginDisabled)
            }
        } catch {
            Logger.app.error("Launch at Login failed: \(error.localizedDescription)")
            showError(L10n.launchAtLoginFailed)
        }
        popoverController?.update(currentPopoverState())
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func notify(_ message: String) { sendNotification(title: L10n.appName, body: message) }

    private func showError(_ message: String) {
        Logger.app.error("\(message)")
        let alert = NSAlert()
        alert.messageText = L10n.appName
        alert.informativeText = message
        alert.runModal()
    }
}

// MARK: - Input
extension AppDelegate {
    @objc private func activated(_ event: Notification) {
        let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.processIdentifier != target { engine?.cancel(.focus) }
    }

    @objc private func stopTyping() { engine?.cancel() }

    fileprivate func trigger() {
        guard binding != nil, !(activeWindow is HotKeyRecorderWindow), !(activeWindow is PermissionsWindow) else { return }
        guard engine?.isRunning != true else { return notify(L10n.alreadyTyping) }
        guard AXIsProcessTrusted() else { return notify(L10n.permissionTitle) }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return notify(L10n.stopped(.focus, 0, 0, 0))
        }
        target = pid
        let text = NSPasteboard.general.string(forType: .string)
        typingRunID += 1
        let runID = typingRunID
        let task = TypingEngine(modifiersHeld: {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            return !flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand]).isEmpty
        }, targetIsCurrent: {
            DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
        }, onFinish: { [weak self] result in
            DispatchQueue.main.async { self?.handleTypingFinished(result, runID: runID) }
        })
        engine = task
        setStatusIcon("ellipsis.circle")
        task.perform(config: config, text: text, queue: .global(qos: .userInitiated))
        popoverController?.update(currentPopoverState())
    }

    private func handleTypingFinished(_ result: TypingResult, runID: Int) {
        guard runID == typingRunID else { return }
        if result.sent > 0 || result.skipped > 0 || result.stop != nil {
            lastRunText = L10n.lastRunSummary(result.sent, result.skipped, result.stop != nil)
        }
        guard engine?.isRunning != true else { return }
        let symbol: String
        if result.stop != nil {
            symbol = "xmark.circle"
        } else if result.skipped > 0 {
            symbol = "exclamationmark.triangle"
        } else if result.sent > 0 {
            symbol = "checkmark.circle"
        } else {
            updateStatusMenuUI()
            return
        }
        setStatusIcon(symbol, revertAfter: 2.5)
        updateStatusMenuUI()
    }
}

private func hotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    (NSApp.delegate as? AppDelegate)?.trigger()
    return noErr
}

// MARK: - Global hotkey
private extension AppDelegate {
    func checkStatus(_ status: OSStatus) throws {
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    func unregister() throws {
        guard let binding else { return }
        try checkStatus(UnregisterEventHotKey(binding))
        self.binding = nil
    }

    func register(_ candidate: AppConfig) throws {
        guard AXIsProcessTrusted() else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(permErr)) }
        if !handlerInstalled {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            try checkStatus(InstallEventHandler(GetApplicationEventTarget(), hotKeyHandler, 1, &type, nil, nil))
            handlerInstalled = true
        }
        try unregister()
        let id = EventHotKeyID(signature: 0x4354_4B59, id: 1)
        var newBinding: EventHotKeyRef?
        try checkStatus(RegisterEventHotKey(candidate.keyCode, candidate.carbonModifiers, id,
                                           GetApplicationEventTarget(), 0, &newBinding))
        binding = newBinding
        Logger.hotkey.notice("Global hotkey registered")
    }

    func registrationError(_ error: Error) {
        updateStatusMenuUI()
        let nsError = error as NSError
        let message = nsError.domain == NSOSStatusErrorDomain
            ? L10n.hotkeyRegisterFailed(Int32(nsError.code)) : L10n.saveFailed
        showError(binding == nil ? message + "\n" + L10n.unavailable : message)
    }

    func saveHotkey(_ key: HotKeyConfig) {
        var candidate = config
        candidate.keyCode = key.keyCode
        candidate.control = key.control
        candidate.option = key.option
        candidate.command = key.command
        candidate.shift = key.shift
        do {
            if AXIsProcessTrusted() {
                try changeBinding(from: config, to: candidate, register: register, save: { try saveConfig($0) })
            } else {
                try saveConfig(candidate)
            }
            config = candidate
            updateStatusMenuUI()
            notify(L10n.hotkeyUpdated(config.displayString))
        } catch {
            registrationError(error)
        }
    }
}

// MARK: - Windows
private extension AppDelegate {
    private func prepareWindowSwitch<T: ManagedWindow>(to type: T.Type) -> T? {
        if let existing = activeWindow as? T { return existing }
        if let existing = activeWindow {
            let wasRecorder = existing is HotKeyRecorderWindow
            activeWindow = nil
            existing.close()
            if wasRecorder && binding == nil { becomeReady(announce: false) }
        }
        return nil
    }

    @objc func changeHotKey() {
        closePopover()
        if let existing = prepareWindowSwitch(to: HotKeyRecorderWindow.self) { return existing.showWindow() }
        do { try unregister() } catch { return registrationError(error) }
        let window = HotKeyRecorderWindow(currentConfig: config) { [weak self] in self?.saveHotkey($0) }
        show(window)
    }

    @objc func showSpeedSettings() {
        closePopover()
        if let existing = prepareWindowSwitch(to: SpeedSettingsWindow.self) { return existing.showWindow() }
        let window = SpeedSettingsWindow(config: config) { [weak self] speed in
            guard let self else { return false }
            var candidate = self.config
            candidate.interKeyDelay = speed.interKeyDelay
            candidate.interChunkDelay = speed.interChunkDelay
            candidate.shiftToggleDelay = speed.shiftToggleDelay
            candidate.batchSize = speed.batchSize
            candidate.chunkSize = speed.chunkSize
            do { try saveConfig(candidate) } catch {
                self.showError(L10n.saveFailed)
                return false
            }
            self.config = candidate
            self.notify(L10n.speedUpdated)
            return true
        }
        show(window)
    }

    func show(_ window: ManagedWindow) {
        activeWindow = window
        window.onClose = { [weak self, weak window] in
            guard let self, self.activeWindow === window else { return }
            let restore = window is HotKeyRecorderWindow && self.binding == nil
            self.activeWindow = nil
            guard restore else { return }
            self.becomeReady(announce: false)
        }
        window.showWindow()
    }

    @objc func showDebugWindow() {
        closePopover()
        if let debugWindow { return debugWindow.showWindow() }
        let window = DebugWindow()
        debugWindow = window
        window.onClose = { [weak self, weak window] in
            if self?.debugWindow === window { self?.debugWindow = nil }
        }
        window.showWindow()
    }
}

// MARK: - Permissions & Onboarding
private extension AppDelegate {
    func setStatusIcon(_ symbolName: String, revertAfter delay: TimeInterval? = nil) {
        statusResetWorkItem?.cancel()
        statusResetWorkItem = nil
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: L10n.appName)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = image == nil ? "⌨️" : ""
        guard let delay else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.statusResetWorkItem = nil
            self?.updateStatusMenuUI()
        }
        statusResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func updateStatusMenuUI() {
        let axReady = AXIsProcessTrusted()
        let ready = axReady && isAutomationReady(latestSnapshot.automation)
        popoverController?.update(currentPopoverState())
        if engine?.isRunning != true, statusResetWorkItem == nil {
            setStatusIcon(ready ? "keyboard" : "exclamationmark.triangle")
        }
    }

    @objc func appDidBecomeActive() {
        refreshPermissionState(announce: false)
    }

    func refreshPermissionState(announce: Bool) {
        permissionManager.refreshSnapshot(skipNotifications: false) { [weak self] snapshot in
            guard let self else { return }
            self.latestSnapshot = snapshot
            if snapshot.accessibility.isGranted {
                self.becomeReady(announce: announce, showErrors: false)
            }
            self.updateStatusMenuUI()
        }
    }

    func becomeReady(announce: Bool = true, showErrors: Bool = false) {
        guard binding == nil, AXIsProcessTrusted(), !(activeWindow is HotKeyRecorderWindow) else { return }
        do { try register(config) } catch {
            if showErrors { registrationError(error) } else { updateStatusMenuUI() }
            return
        }
        updateStatusMenuUI()
        if announce { notify(L10n.launched + config.displayString) }
    }

    func checkPermissionOnLaunch() {
        permissionManager.refreshSnapshot(skipNotifications: false) { [weak self] snapshot in
            guard let self else { return }
            self.latestSnapshot = snapshot
            self.updateStatusMenuUI()
            if snapshot.requiredGranted {
                UserDefaults.standard.set(true, forKey: self.onboardingCompletedKey)
                self.becomeReady(announce: true, showErrors: true)
            } else if snapshot.accessibility.isGranted && self.isAutomationReady(snapshot.automation) {
                self.becomeReady(announce: true, showErrors: true)
            } else {
                if snapshot.accessibility.isGranted {
                    self.becomeReady(announce: false)
                }
                let completed = UserDefaults.standard.bool(forKey: self.onboardingCompletedKey)
                self.presentPermissionsWindow(startStep: completed ? .permissions : .welcome)
            }
        }
    }

    @objc func openPermissionsWizard() {
        closePopover()
        let completed = UserDefaults.standard.bool(forKey: onboardingCompletedKey)
        presentPermissionsWindow(startStep: completed ? .permissions : .welcome)
    }

    @objc func openInputTest() {
        closePopover()
        presentPermissionsWindow(startStep: .inputTest)
    }

    func presentPermissionsWindow(startStep: PermissionsWindow.WizardStep) {
        if let existing = prepareWindowSwitch(to: PermissionsWindow.self) {
            existing.selectStep(startStep)
            return existing.showWindow()
        }
        let window = PermissionsWindow(
            startStep: startStep,
            config: config,
            hotkeyDisplay: config.displayString,
            permissionManager: permissionManager,
            onPermissionsChanged: { [weak self] snapshot in
                guard let self else { return }
                self.latestSnapshot = snapshot
                if snapshot.accessibility.isGranted {
                    self.becomeReady(announce: false)
                }
                self.updateStatusMenuUI()
            },
            onComplete: { [weak self] in
                guard let self else { return }
                if self.latestSnapshot.requiredGranted {
                    UserDefaults.standard.set(true, forKey: self.onboardingCompletedKey)
                }
                self.refreshPermissionState(announce: false)
            },
            onDefer: { [weak self] in
                self?.updateStatusMenuUI()
            }
        )
        show(window)
    }
}
