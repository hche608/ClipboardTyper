import Foundation

// MARK: - Localization
enum L10n {
    enum Lang {
        case zh, en
    }

    /// Cached at launch — language doesn't change without app restart.
    static let current: Lang = {
        let lang = Locale.preferredLanguages.first ?? "en"
        return lang.hasPrefix("zh") ? .zh : .en
    }()

    static func localized(_ zh: String, _ en: String) -> String {
        current == .zh ? zh : en
    }

    static var appName: String { "ClipboardTyper" }

    static var launched: String {
        localized("✅ 已启动，快捷键: ", "✅ Launched, hotkey: ")
    }

    static var changeHotKey: String {
        localized("修改快捷键...", "Change Hotkey...")
    }

    static var launchAtLogin: String {
        localized("开机自启", "Launch at Login")
    }

    static var quit: String {
        localized("退出", "Quit")
    }

    static var clipboardEmpty: String {
        localized("❌ 剪贴板为空", "❌ Clipboard is empty")
    }

    static func typingStarted(_ count: Int) -> String {
        localized("⌨️ 开始输入 \(count) 个字符...", "⌨️ Typing \(count) characters...")
    }

    static func typingDone(_ count: Int) -> String {
        localized("✅ 本地已提交 \(count) 个字符", "✅ Submitted \(count) characters")
    }

    static func hotkeyRegisterFailed(_ code: OSStatus) -> String {
        localized("❌ 快捷键注册失败 (code: \(code))", "❌ Hotkey registration failed (code: \(code))")
    }

    static func hotkeyUpdated(_ key: String) -> String {
        localized("✅ 快捷键已更新为: \(key)", "✅ Hotkey updated to: \(key)")
    }

    static var permissionTitle: String {
        localized("需要辅助功能权限", "Accessibility Permission")
    }

    static var openSettings: String {
        localized("打开系统设置", "Open Settings")
    }

    static var changeHotKeyTitle: String {
        localized("设置新的快捷键", "Set New Hotkey")
    }

    static var confirm: String {
        localized("确认", "OK")
    }

    static var cancel: String {
        localized("取消", "Cancel")
    }

    static var pressHotKey: String {
        localized("请按下你想要的快捷键组合", "Press your desired hotkey combination")
    }

    static var waitingForInput: String {
        localized("等待输入...", "Waiting...")
    }

    static var currentHotKey: String {
        localized("当前: ", "Current: ")
    }

    static var hotkeyRecorded: String {
        localized("已录制，确认保存或清除重录", "Recorded. Confirm to save or clear to re-record")
    }

    static var reRecord: String {
        localized("清除重录", "Clear")
    }

    static var launchAtLoginEnabled: String {
        localized("已开启开机自启", "Launch at Login enabled")
    }

    static var launchAtLoginDisabled: String {
        localized("已关闭开机自启", "Launch at Login disabled")
    }

    static var launchAtLoginRequiresApproval: String {
        localized("请在「系统设置 → 登录项」中允许 ClipboardTyper", "Allow ClipboardTyper in System Settings → Login Items")
    }

    static var launchAtLoginFailed: String {
        localized("开机自启设置失败", "Could not update Launch at Login.")
    }

    static var speedSettings: String {
        localized("速度设置...", "Speed Settings...")
    }

    static var speedSettingsTitle: String {
        localized("速度参数设置", "Speed Settings")
    }

    static var interKeyDelayLabel: String {
        localized("批次间延迟", "Inter-batch delay")
    }

    static var interChunkDelayLabel: String {
        localized("分块额外延迟", "Chunk extra delay")
    }

    static var chunkSizeLabel: String {
        localized("分块大小（字符数）", "Chunk size (chars)")
    }

    static var batchSizeLabel: String {
        localized("每批字符数", "Batch size (chars)")
    }

    static var resetDefaults: String {
        localized("恢复默认", "Reset")
    }

    static var speedUpdated: String {
        localized("✅ 速度参数已更新", "✅ Speed settings updated")
    }

    static func typingDoneWithSkipped(_ typed: Int, _ skipped: Int) -> String {
        localized("已提交 \(typed) 字符，⚠️ 跳过 \(skipped) 个不支持字符", "Submitted \(typed) chars, ⚠️ skipped \(skipped) unsupported")
    }

    static var alreadyTyping: String {
        localized("⚠️ 正在输入中，忽略重复触发", "⚠️ Already typing, ignoring trigger")
    }

    // MARK: - Speed Settings Presets & Hints

    static var presetFast: String {
        localized("⚡ 快速", "⚡ Fast")
    }

    static var presetBalanced: String {
        localized("⚖️ 平衡", "⚖️ Balanced")
    }

    static var presetSafe: String {
        localized("🛡 安全", "🛡 Safe")
    }

    static var hintInterKeyDelay: String {
        localized("丢字时增大", "Increase if chars drop")
    }

    static var hintInterChunkDelay: String {
        localized("分块间额外停顿", "Pause between chunks")
    }

    static var hintChunkSize: String {
        localized("触发停顿的字符数", "Chars before pause")
    }

    static var hintBatchSize: String {
        localized("每次调用发送字符数", "Chars per call")
    }

    static func estimateSpeed(_ cps: Int) -> String {
        localized("理论峰值 ≈ \(cps) 字符/秒", "Estimated peak ≈ \(cps) chars/sec")
    }

    // MARK: - Debug Window

    static var debugMonitoring: String {
        localized("调试: 监听中 ●", "Debug: Monitoring ●")
    }

    static var debugStopped: String {
        localized("调试: 已停止 ○", "Debug: Stopped ○")
    }

    static var debugToggleStop: String {
        localized("停止", "Stop")
    }

    static var debugToggleStart: String {
        localized("开始", "Start")
    }

    static var debugClear: String {
        localized("清空", "Clear")
    }

    static var debugCopyLog: String {
        localized("复制日志", "Copy Log")
    }

    static func stopped(_ reason: TypingStop, _ sent: Int, _ skipped: Int, _ remaining: Int) -> String {
        let title: String
        switch reason {
        case .cancelled: title = localized("已取消", "Cancelled")
        case .focus: title = localized("前台应用已变化", "Target changed")
        case .modifiers: title = localized("请松开修饰键", "Release modifier keys")
        case .failed: title = localized("发送失败，请检查自动化权限。当前批次结果未知", "Send failed. Check Automation. Last batch unknown")
        case .invalid: title = localized("无效的速度参数", "Invalid speed settings")
        }
        return title + localized("。已提交 \(sent)，跳过 \(skipped)，未确认 \(remaining)",
                                 ". Submitted \(sent), skipped \(skipped), unconfirmed \(remaining)")
    }
}

extension L10n {
    static var logCopied: String { localized("日志已复制", "Log copied") }
    static var copyFailed: String { localized("复制失败", "Copy failed") }
    static var memory: String { localized("内存：", "Memory: ") }
    static var closeIn: String { localized(" · 自动关闭 ", " · Closes in ") }
    static var monitorWarning: String {
        localized("⚠ 正在调试跨应用键盘事件，日志可能包含敏感文本", "⚠ Cross-app key monitoring. Logs may contain sensitive text.")
    }
    static var stopTyping: String { localized("停止输入", "Stop Typing") }
    static var saveFailed: String { localized("保存失败，请检查文件权限", "Could not save. Check file permissions.") }
    static var loadFailed: String {
        localized("配置读取失败，已使用默认值。保存前请检查原文件。", "Cannot load settings. Using defaults. Check the file before saving.")
    }
    static var unavailable: String { localized("快捷键不可用", "Hotkey unavailable") }

    // MARK: - Menu Status & Permissions
    static var permissionsMenuTitle: String { localized("权限与安全...", "Permissions & Security...") }
    static var inputTestMenuTitle: String { localized("输入测试...", "Input Test...") }
    static var fixPermissionsMenuTitle: String { localized("修复权限...", "Fix Permissions...") }
    static var statusMissingPermission: String { localized("🔴 需要系统权限", "🔴 Permissions Required") }
    static func lastRunSummary(_ sent: Int, _ skipped: Int, _ failed: Bool) -> String {
        if failed {
            return localized("上次输入：中止（已提交 \(sent)，跳过 \(skipped)）",
                             "Last run: Stopped (sent \(sent), skipped \(skipped))")
        }
        if skipped > 0 {
            return localized("上次输入：已提交 \(sent) · 跳过 \(skipped)",
                             "Last run: Sent \(sent) · Skipped \(skipped)")
        }
        return localized("上次输入：已提交 \(sent) 个字符",
                         "Last run: Sent \(sent) chars")
    }

    // MARK: - Permissions & Onboarding Wizard (Plan B)
    static var permissionsWindowTitle: String { localized("ClipboardTyper — 设置与权限", "ClipboardTyper — Setup & Permissions") }
    static var wizardSubtitle: String { localized("设置向导", "Setup Wizard") }
    static var stepWelcome: String { localized("欢迎", "Welcome") }
    static var stepPermissions: String { localized("权限与安全", "Permissions") }
    static var stepInputTest: String { localized("输入测试", "Input Test") }
    static var stepComplete: String { localized("完成", "Complete") }

    static var sideStatusReady: String { localized("必需权限：已就绪", "Required: Ready") }
    static var sideStatusNeeded: String { localized("必需权限：待授权", "Required: Needed") }

    static var welcomeTitle: String { localized("欢迎使用 ClipboardTyper", "Welcome to ClipboardTyper") }
    static var welcomeLead: String {
        localized("在禁止粘贴的远程桌面（RDP）、安全网页或终端中，将剪贴板文本安全转换为模拟键盘输入。",
                  "Convert clipboard text into simulated keystrokes for remote desktops (RDP), secure web forms, and terminals.")
    }
    static var welcomeHighlightsTitle: String { localized("核心功能", "Core Highlights") }
    static func welcomeHighlightsDesc(_ hotkey: String) -> String {
        localized("全局快捷键 \(hotkey) 一键触发，逐字模拟真实按键，支持大小写、特殊符号和速度调节。",
                  "Press \(hotkey) to type clipboard text character by character with case, symbols, and speed control.")
    }
    static var welcomePrivacyTitle: String { localized("隐私承诺", "Privacy") }
    static var welcomePrivacyDesc: String {
        localized("纯本地运行，不联网、不上传剪贴板历史、不记录输入正文。",
                  "Runs 100% locally. Never connects to the network or stores clipboard contents.")
    }
    static var setupLater: String { localized("稍后设置", "Set Up Later") }
    static var getStarted: String { localized("开始设置", "Get Started") }
    static var backStep: String { localized("上一步", "Back") }
    static var nextStep: String { localized("下一步", "Next") }
    static var finishWizard: String { localized("完成引导", "Done") }

    static var permissionsTitle: String { localized("权限与安全", "Permissions & Security") }
    static var permissionsLead: String {
        localized("完成必需权限设置后即可使用快捷键模拟输入；返回应用、切换步骤或点击刷新时会更新权限状态。",
                  "Grant the required permissions below to enable global hotkey typing. Status refreshes when you return to the app, change steps, or click Refresh.")
    }
    static var badgeRequired: String { localized("必需", "Required") }
    static var badgeOptional: String { localized("可选", "Optional") }
    static var badgeGranted: String { localized("已允许", "Granted") }
    static var badgeNeeded: String { localized("需要授权", "Needed") }
    static var badgeDenied: String { localized("已拒绝", "Denied") }
    static var badgeNotDetermined: String { localized("待授权", "Not Set") }
    static var badgeSkipped: String { localized("已跳过", "Skipped") }

    static var permAccessibilityName: String { localized("辅助功能 (Accessibility)", "Accessibility") }
    static var permAccessibilityDesc: String {
        localized("用于注册全局快捷键、检测修饰键并模拟键盘输入。",
                  "Required to register global hotkeys and simulate keyboard input.")
    }
    static var permAutomationName: String { localized("自动化 (System Events)", "Automation (System Events)") }
    static var permAutomationDesc: String {
        localized("用于向 System Events 发送按键事件。",
                  "Required to send key events through System Events.")
    }
    static var permNotificationsName: String { localized("通知 (Notifications)", "Notifications") }
    static var permNotificationsDesc: String {
        localized("可选：输入完成或遇到异常时发送系统通知提醒；未开启时仍可在菜单栏查看状态。",
                  "Optional: Show system banners for results and errors. Menu bar status always works without it.")
    }

    static var requestAccess: String { localized("请求授权", "Request") }
    static var allowNotifications: String { localized("允许通知", "Allow") }
    static var skipAction: String { localized("跳过", "Skip") }
    static var refreshStatus: String { localized("刷新状态", "Refresh") }
    static var revealInFinder: String { localized("在 Finder 中显示应用", "Reveal in Finder") }
    static var reauthBannerText: String {
        localized("更新应用或签名变化后，若系统设置里已勾选但仍未生效，请先点「−」移除旧记录再点「+」重新添加。",
                  "If Accessibility was already enabled before an app update, remove the old entry (−) and re-add (+) the current app.")
    }

    static var inputTestTitle: String { localized("应用内输入测试", "In-App Input Test") }
    static var inputTestLead: String {
        localized("点击下方按钮，将测试文本真实模拟键入到安全输入框中（测试期间请保持英文输入法，不要按其他键）。",
                  "Click below to type the sample text into the test box using the real typing engine (keep English input active).")
    }
    static var inputTestMissingPermBanner: String {
        localized("请先完成辅助功能和自动化权限授权，再运行真实输入测试。",
                  "Grant Accessibility and Automation permissions first before running the input test.")
    }
    static var goToPermissions: String { localized("前往授权", "Go to Permissions") }
    static var targetTextLabel: String { localized("目标文本：", "Target: ") }
    static var testInputPlaceholder: String { localized("点击「开始测试输入」后将在此逐字键入...", "Click 'Run Input Test' to type here...") }
    static var runInputTest: String { localized("开始测试输入", "Run Input Test") }
    static var runningInputTest: String { localized("正在输入...", "Typing...") }
    static var clearTestField: String { localized("清空", "Clear") }
    static var skipTest: String { localized("跳过测试", "Skip Test") }
    static func testMatched(_ count: Int) -> String {
        localized("✓ 完全匹配 (\(count)/\(count) 字符)", "✓ Matched (\(count)/\(count) chars)")
    }
    static func testMismatch(_ actual: Int, _ expected: Int) -> String {
        localized("✕ 不匹配（当前 \(actual)/\(expected) 字符，请确认已切换到英文输入法）",
                  "✕ Mismatch (\(actual)/\(expected) chars; ensure English input method is active)")
    }

    static var completeTitle: String { localized("设置完成", "Setup Complete") }
    static var completeLead: String {
        localized("ClipboardTyper 已准备就绪，随时可以将剪贴板文本模拟输入到当前焦点窗口。",
                  "ClipboardTyper is ready to type clipboard text into any focused window.")
    }
    static var completeHotkeyTitle: String { localized("当前全局快捷键", "Active Global Hotkey") }
    static var completeMenuTitle: String { localized("菜单栏状态与重设", "Menu Bar & Re-checking") }
    static var completeMenuDesc: String {
        localized("点击顶部菜单栏键盘图标，可随时查看上次输入结果、修改快捷键或重新打开「权限与安全」。",
                  "Click the keyboard icon in the menu bar anytime to view the last run, change hotkey, or reopen Permissions.")
    }
    static var reopenPermissions: String { localized("返回权限与安全", "Back to Permissions") }

    // MARK: - Popover Control Center
    static var popoverStatusReady: String { localized("就绪", "Ready") }
    static var popoverStatusSetupNeeded: String { localized("待授权", "Setup Needed") }
    static var popoverStatusTyping: String { localized("输入中", "Typing") }
    static var popoverHotkeyLabel: String { localized("快捷键", "Hotkey") }
    static var popoverLastRunLabel: String { localized("上次输入", "Last Run") }
    static var popoverLastRunEmpty: String { localized("暂无记录", "None") }
    static var popoverSpeedPresetLabel: String { localized("速度预设", "Speed Preset") }
    static var popoverDebugShort: String { localized("调试", "Debug") }
}
