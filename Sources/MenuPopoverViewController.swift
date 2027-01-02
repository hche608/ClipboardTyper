import Cocoa

struct PopoverState {
    var ready: Bool
    var typing: Bool
    var hotkey: String
    var lastRun: String
    var memory: String
    var launchAtLogin: Bool
    var config: AppConfig
}

final class MenuPopoverViewController: NSViewController {
    struct Actions {
        let stopTyping: () -> Void
        let fixPermissions: () -> Void
        let changeHotKey: () -> Void
        let showSpeedSettings: () -> Void
        let openPermissions: () -> Void
        let openInputTest: () -> Void
        let selectPreset: (SpeedSettingsWindow.Preset) -> Void
        let toggleLogin: (Bool) -> Void
        let showDebug: () -> Void
        let quit: () -> Void
    }

    private var state: PopoverState
    private let actions: Actions

    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let fixBanner = NSBox()
    private let hotkeyBadge = NSTextField(labelWithString: "")
    private let lastRunValue = NSTextField(labelWithString: "")
    private let stopButton = NSButton(title: L10n.stopTyping, target: nil, action: nil)
    private let presetControl = NSSegmentedControl()
    private let loginCheckbox = NSButton(checkboxWithTitle: L10n.launchAtLogin, target: nil, action: nil)
    private let memoryLabel = NSTextField(labelWithString: "")

    init(state: PopoverState, actions: Actions) {
        self.state = state
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 10))
        root.translatesAutoresizingMaskIntoConstraints = false
        view = root
        GlassSurface.install(in: root)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 300),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])

        buildHeader(in: stack)
        buildFixBanner(in: stack)
        buildStatusCard(in: stack)
        buildPresetSection(in: stack)
        buildActionList(in: stack)
        buildFooter(in: stack)
        applyState()
    }

    func update(_ newState: PopoverState) {
        state = newState
        if isViewLoaded { applyState() }
    }

    func updateMemory(_ value: String) {
        state.memory = value
        if isViewLoaded { memoryLabel.stringValue = value }
    }

    // MARK: - Sections

    private func buildHeader(in stack: NSStackView) {
        let title = NSTextField(labelWithString: L10n.appName)
        title.font = .boldSystemFont(ofSize: 14)

        let version = NSTextField(labelWithString: "v2")
        version.font = .systemFont(ofSize: 11)
        version.textColor = .tertiaryLabelColor

        let left = NSStackView(views: [title, version])
        left.orientation = .horizontal
        left.alignment = .firstBaseline
        left.spacing = 5

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        statusLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor

        let pillContent = NSStackView(views: [statusDot, statusLabel])
        pillContent.orientation = .horizontal
        pillContent.alignment = .centerY
        pillContent.spacing = 5

        let pill = NSBox()
        pill.boxType = .custom
        pill.cornerRadius = 12
        pill.borderWidth = 0
        pill.fillColor = NSColor.labelColor.withAlphaComponent(0.06)
        pill.contentViewMargins = .zero
        pill.translatesAutoresizingMaskIntoConstraints = false
        pin(pillContent, inside: pill, margins: NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 8))

        let row = NSStackView(views: [left, NSView(), pill])
        row.orientation = .horizontal
        row.alignment = .centerY
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func buildFixBanner(in stack: NSStackView) {
        fixBanner.boxType = .custom
        fixBanner.cornerRadius = 8
        fixBanner.borderWidth = 1
        fixBanner.borderColor = NSColor.systemOrange.withAlphaComponent(0.45)
        fixBanner.fillColor = NSColor.systemOrange.withAlphaComponent(0.08)
        fixBanner.contentViewMargins = .zero
        fixBanner.translatesAutoresizingMaskIntoConstraints = false

        let msg = NSTextField(labelWithString: L10n.statusMissingPermission)
        msg.font = .systemFont(ofSize: 11.5, weight: .medium)
        let fixBtn = NSButton(title: L10n.fixPermissionsMenuTitle, target: self, action: #selector(fixPressed))
        fixBtn.bezelStyle = .rounded
        fixBtn.controlSize = .small

        let row = NSStackView(views: [msg, NSView(), fixBtn])
        row.orientation = .horizontal
        row.alignment = .centerY
        pin(row, inside: fixBanner, margins: NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 8))

        stack.addArrangedSubview(fixBanner)
        fixBanner.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func buildStatusCard(in stack: NSStackView) {
        let hkTitle = NSTextField(labelWithString: L10n.popoverHotkeyLabel)
        hkTitle.font = .systemFont(ofSize: 12)
        hkTitle.textColor = .secondaryLabelColor
        hotkeyBadge.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        let hkRow = NSStackView(views: [hkTitle, NSView(), hotkeyBadge])
        hkRow.orientation = .horizontal

        let lrTitle = NSTextField(labelWithString: L10n.popoverLastRunLabel)
        lrTitle.font = .systemFont(ofSize: 12)
        lrTitle.textColor = .secondaryLabelColor
        lastRunValue.font = .systemFont(ofSize: 12)
        lastRunValue.lineBreakMode = .byTruncatingTail
        let lrRow = NSStackView(views: [lrTitle, NSView(), lastRunValue])
        lrRow.orientation = .horizontal

        stopButton.bezelStyle = .rounded
        stopButton.controlSize = .small
        stopButton.target = self
        stopButton.action = #selector(stopPressed)

        let cardStack = NSStackView(views: [hkRow, lrRow, stopButton])
        cardStack.orientation = .vertical
        cardStack.alignment = .leading
        cardStack.spacing = 6

        let card = makeCard(content: cardStack)
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        hkRow.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
        lrRow.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
    }

    private func buildPresetSection(in stack: NSStackView) {
        let label = NSTextField(labelWithString: L10n.popoverSpeedPresetLabel)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor

        SpeedSettingsWindow.configurePresetControl(presetControl, target: self, action: #selector(presetChanged(_:)))

        stack.addArrangedSubview(label)
        stack.addArrangedSubview(presetControl)
        presetControl.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func buildActionList(in stack: NSStackView) {
        let actionsStack = NSStackView()
        actionsStack.orientation = .vertical
        actionsStack.alignment = .leading
        actionsStack.spacing = 2

        let items: [(String, String, Selector)] = [
            (L10n.changeHotKey, "keyboard", #selector(changeHotKeyPressed)),
            (L10n.speedSettings, "slider.horizontal.3", #selector(speedSettingsPressed)),
            (L10n.permissionsMenuTitle, "checkmark.shield", #selector(permissionsPressed)),
            (L10n.inputTestMenuTitle, "text.cursor", #selector(inputTestPressed))
        ]
        for (title, symbol, selector) in items {
            let btn = NSButton(title: "  " + title, target: self, action: selector)
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            btn.imagePosition = .imageLeading
            btn.isBordered = false
            btn.alignment = .left
            btn.font = .systemFont(ofSize: 12.5)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 24).isActive = true
            actionsStack.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalTo: actionsStack.widthAnchor).isActive = true
        }

        let card = makeCard(content: actionsStack, margins: NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8))
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func buildFooter(in stack: NSStackView) {
        loginCheckbox.controlSize = .small
        loginCheckbox.font = .systemFont(ofSize: 11.5)
        loginCheckbox.target = self
        loginCheckbox.action = #selector(loginToggled)

        memoryLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        memoryLabel.textColor = .tertiaryLabelColor

        let debugBtn = NSButton(title: L10n.popoverDebugShort, target: self, action: #selector(debugPressed))
        debugBtn.bezelStyle = .recessed
        debugBtn.controlSize = .small
        debugBtn.font = .systemFont(ofSize: 11)

        let quitBtn = NSButton(title: L10n.quit, target: self, action: #selector(quitPressed))
        quitBtn.bezelStyle = .recessed
        quitBtn.controlSize = .small
        quitBtn.font = .systemFont(ofSize: 11)

        let row = NSStackView(views: [loginCheckbox, NSView(), memoryLabel, debugBtn, quitBtn])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    // MARK: - Helpers

    private func makeCard(
        content: NSView,
        margins: NSEdgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
    ) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 12
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6)
        box.contentViewMargins = .zero
        box.translatesAutoresizingMaskIntoConstraints = false
        pin(content, inside: box, margins: margins)
        return box
    }

    private func pin(_ child: NSView, inside box: NSBox, margins: NSEdgeInsets) {
        child.translatesAutoresizingMaskIntoConstraints = false
        guard let container = box.contentView else { return }
        container.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: container.topAnchor, constant: margins.top),
            child.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: margins.left),
            child.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -margins.right),
            child.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -margins.bottom)
        ])
    }

    private func applyState() {
        if state.typing {
            statusDot.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            statusLabel.stringValue = L10n.popoverStatusTyping
        } else if state.ready {
            statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            statusLabel.stringValue = L10n.popoverStatusReady
        } else {
            statusDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
            statusLabel.stringValue = L10n.popoverStatusSetupNeeded
        }

        fixBanner.isHidden = state.ready
        hotkeyBadge.stringValue = state.hotkey
        lastRunValue.stringValue = state.lastRun
        stopButton.isHidden = !state.typing
        loginCheckbox.state = state.launchAtLogin ? .on : .off
        memoryLabel.stringValue = state.memory

        presetControl.selectedSegment = SpeedSettingsWindow.matchingPresetIndex(for: state.config) ?? -1
    }

    // MARK: - Actions

    @objc private func stopPressed() { actions.stopTyping() }
    @objc private func fixPressed() { actions.fixPermissions() }
    @objc private func changeHotKeyPressed() { actions.changeHotKey() }
    @objc private func speedSettingsPressed() { actions.showSpeedSettings() }
    @objc private func permissionsPressed() { actions.openPermissions() }
    @objc private func inputTestPressed() { actions.openInputTest() }
    @objc private func debugPressed() { actions.showDebug() }
    @objc private func quitPressed() { actions.quit() }
    @objc private func loginToggled() { actions.toggleLogin(loginCheckbox.state == .on) }

    @objc private func presetChanged(_ sender: NSSegmentedControl) {
        let idx = sender.selectedSegment
        guard SpeedSettingsWindow.presets.indices.contains(idx) else { return }
        actions.selectPreset(SpeedSettingsWindow.presets[idx])
    }
}
