import Cocoa
import ApplicationServices
import UserNotifications
import OSLog

enum PermissionState: Equatable {
    case granted
    case denied
    case notDetermined
    case skipped

    var isGranted: Bool { self == .granted }
}

struct PermissionSnapshot: Equatable {
    var accessibility: PermissionState
    var automation: PermissionState
    var notifications: PermissionState

    var requiredGranted: Bool {
        accessibility.isGranted && automation.isGranted
    }
}

final class PermissionManager {
    typealias AccessibilityCheck = (_ prompt: Bool) -> Bool
    typealias AutomationCheck = (_ ask: Bool) -> OSStatus
    typealias NotificationStatusCheck = (@escaping (PermissionState) -> Void) -> Void
    typealias NotificationRequest = (@escaping (Bool) -> Void) -> Void
    typealias OpenURL = (URL) -> Bool

    private let checkAX: AccessibilityCheck
    private let checkAE: AutomationCheck
    private let probeAE: () -> OSStatus
    private let fetchNotificationStatus: NotificationStatusCheck
    private let requestNotificationAuth: NotificationRequest
    private let openURL: OpenURL
    private let automationStateLock = NSLock()
    private var hasConfirmedAutomationGrant = false

    init(
        checkAX: @escaping AccessibilityCheck = { prompt in
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        },
        checkAE: @escaping AutomationCheck = { ask in
            let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
            return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
        },
        probeAE: @escaping () -> OSStatus = PermissionManager.defaultAutomationProbe,
        fetchNotificationStatus: @escaping NotificationStatusCheck = { completion in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                let state: PermissionState
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral: state = .granted
                case .denied: state = .denied
                case .notDetermined: state = .notDetermined
                @unknown default: state = .notDetermined
                }
                DispatchQueue.main.async { completion(state) }
            }
        },
        requestNotificationAuth: @escaping NotificationRequest = { completion in
            NotificationManager.shared.requestAuthorization(completion: completion)
        },
        openURL: @escaping OpenURL = { NSWorkspace.shared.open($0) }
    ) {
        self.checkAX = checkAX
        self.checkAE = checkAE
        self.probeAE = probeAE
        self.fetchNotificationStatus = fetchNotificationStatus
        self.requestNotificationAuth = requestNotificationAuth
        self.openURL = openURL
    }

    static func defaultAutomationProbe() -> OSStatus {
        var error: NSDictionary?
        // `count processes` sends a real AppleEvent (unlike `get name`) and launches System Events.
        guard let script = NSAppleScript(source: "tell application \"System Events\" to count processes") else {
            return OSStatus(errAEEventNotPermitted)
        }
        script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? Int(errAEEventNotPermitted)
            Logger.app.notice("Automation probe error code: \(code)")
            return OSStatus(code)
        }
        Logger.app.notice("Automation probe succeeded")
        return noErr
    }

    func accessibilityState() -> PermissionState {
        checkAX(false) ? .granted : .denied
    }

    func automationState() -> PermissionState {
        resolvedAutomationState(checkAE(false))
    }

    private func resolvedAutomationState(_ status: OSStatus) -> PermissionState {
        switch status {
        case noErr:
            automationStateLock.lock()
            hasConfirmedAutomationGrant = true
            automationStateLock.unlock()
            return .granted
        case OSStatus(errAEEventNotPermitted):
            automationStateLock.lock()
            hasConfirmedAutomationGrant = false
            automationStateLock.unlock()
            return .denied
        case OSStatus(procNotFound):
            automationStateLock.lock()
            let wasGranted = hasConfirmedAutomationGrant
            automationStateLock.unlock()
            return wasGranted ? .granted : .notDetermined
        default:
            return Self.mapAutomationStatus(status)
        }
    }

    static func mapAutomationStatus(_ status: OSStatus) -> PermissionState {
        switch status {
        case noErr:
            return .granted
        case OSStatus(errAEEventNotPermitted):
            return .denied
        case -1744, OSStatus(procNotFound): // -1744 = errAEEventWouldRequireUserInterest
            return .notDetermined
        default:
            return .notDetermined
        }
    }

    func currentSnapshot(notifications: PermissionState = .notDetermined) -> PermissionSnapshot {
        PermissionSnapshot(
            accessibility: accessibilityState(),
            automation: automationState(),
            notifications: notifications
        )
    }

    func refreshSnapshot(skipNotifications: Bool, completion: @escaping (PermissionSnapshot) -> Void) {
        let ax = accessibilityState()
        let ae = automationState()
        if skipNotifications {
            completion(PermissionSnapshot(accessibility: ax, automation: ae, notifications: .skipped))
            return
        }
        fetchNotificationStatus { notif in
            completion(PermissionSnapshot(accessibility: ax, automation: ae, notifications: notif))
        }
    }

    @discardableResult
    func requestAccessibility() -> Bool {
        let trusted = checkAX(true)
        if !trusted {
            openAccessibilitySettings()
        }
        return trusted
    }

    func requestAutomation(completion: @escaping (PermissionState) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [probeAE] in
            // Running a harmless AppleScript launches System Events if needed,
            // avoiding procNotFound (-600) and reliably triggering the TCC prompt.
            let state = self.resolvedAutomationState(probeAE())
            DispatchQueue.main.async {
                if state != .granted {
                    self.openAutomationSettings()
                }
                completion(state)
            }
        }
    }

    func requestNotifications(completion: @escaping (PermissionState) -> Void) {
        requestNotificationAuth { granted in
            DispatchQueue.main.async {
                completion(granted ? .granted : .denied)
            }
        }
    }

    @discardableResult
    func openAccessibilitySettings() -> Bool {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return false
        }
        return openURL(url)
    }

    @discardableResult
    func openAutomationSettings() -> Bool {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") else {
            return false
        }
        return openURL(url)
    }

    @discardableResult
    func openNotificationSettings() -> Bool {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else {
            return false
        }
        return openURL(url)
    }

    func revealAppInFinder() {
        let url = Bundle.main.bundleURL
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
