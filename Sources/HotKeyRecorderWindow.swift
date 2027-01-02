import Cocoa

// MARK: - Hot Key Recorder Window

final class HotKeyRecorderWindow: ManagedWindow {
    var recordedConfig: HotKeyConfig?
    var onConfirm: ((HotKeyConfig) -> Void)?
    var displayLabel: NSTextField!
    var hintLabel: NSTextField!
    var confirmButton: NSButton!
    var clearButton: NSButton!
    var cancelButton: NSButton!
    var eventMonitor: Any?
    var isRecording: Bool = true

    init(currentConfig: AppConfig, onConfirm: @escaping (HotKeyConfig) -> Void) {
        self.onConfirm = onConfirm
        super.init(size: NSSize(width: 380, height: 220), title: L10n.changeHotKeyTitle)
        buildLayout(currentConfig)
        startMonitoring()
    }

    private func buildLayout(_ currentConfig: AppConfig) {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 220))
        contentView = root
        GlassSurface.install(in: root)

        hintLabel = NSTextField(labelWithString: L10n.pressHotKey)
        hintLabel.font = .systemFont(ofSize: 13, weight: .medium)
        hintLabel.alignment = .center

        let currentLabel = NSTextField(labelWithString: L10n.currentHotKey + currentConfig.displayString)
        currentLabel.font = .systemFont(ofSize: 11.5)
        currentLabel.textColor = .secondaryLabelColor
        currentLabel.alignment = .center

        displayLabel = NSTextField(labelWithString: L10n.waitingForInput)
        displayLabel.alignment = .center
        displayLabel.font = .monospacedSystemFont(ofSize: 24, weight: .medium)
        displayLabel.textColor = .secondaryLabelColor
        displayLabel.translatesAutoresizingMaskIntoConstraints = false

        let keyCard = NSBox()
        keyCard.boxType = .custom
        keyCard.cornerRadius = 12
        keyCard.borderWidth = 1
        keyCard.borderColor = .separatorColor
        keyCard.fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6)
        keyCard.contentViewMargins = .zero
        keyCard.translatesAutoresizingMaskIntoConstraints = false
        if let container = keyCard.contentView {
            container.addSubview(displayLabel)
            NSLayoutConstraint.activate([
                displayLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                displayLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                displayLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 12),
                displayLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -12),
                keyCard.heightAnchor.constraint(equalToConstant: 56)
            ])
        }

        let topStack = NSStackView(views: [hintLabel, currentLabel, keyCard])
        topStack.orientation = .vertical
        topStack.alignment = .centerX
        topStack.spacing = 8
        topStack.translatesAutoresizingMaskIntoConstraints = false
        keyCard.widthAnchor.constraint(equalTo: topStack.widthAnchor).isActive = true

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        confirmButton = NSButton(title: L10n.confirm, target: self, action: #selector(confirmPressed))
        confirmButton.bezelStyle = .rounded
        confirmButton.keyEquivalent = "\r"
        confirmButton.isEnabled = false

        clearButton = NSButton(title: L10n.reRecord, target: self, action: #selector(clearPressed))
        clearButton.bezelStyle = .rounded
        clearButton.isHidden = true

        cancelButton = NSButton(title: L10n.cancel, target: self, action: #selector(cancelPressed))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"

        let footer = NSStackView(views: [cancelButton, NSView(), clearButton, confirmButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(topStack)
        root.addSubview(divider)
        root.addSubview(footer)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            topStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            topStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),

            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])
    }

    override func releaseResources() {
        stopMonitoring()
        onConfirm = nil
    }

    // MARK: - Monitoring

    func startMonitoring() {
        isRecording = true

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.isRecording, self.isKeyWindow, event.window === self else { return event }
            self.handleRecording(event)
            return nil
        }
    }

    private func handleRecording(_ event: NSEvent) {
        if event.type == .flagsChanged {
            let flags = event.modifierFlags.intersection(HotKeyConfig.supported)
            displayLabel.stringValue = flags.isEmpty ? L10n.waitingForInput : modifiersToString(flags) + "..."
            displayLabel.textColor = .secondaryLabelColor
            return
        }
        switch HotKeyConfig.record(event.keyCode, event.modifierFlags) {
        case .cancel: cancelPressed()
        case .ignore: break
        case .key(let config): recordHotKey(config)
        }
    }

    private func recordHotKey(_ config: HotKeyConfig) {
        self.recordedConfig = config
        self.isRecording = false
        self.displayLabel.stringValue = config.displayString
        self.displayLabel.font = NSFont.monospacedSystemFont(ofSize: 28, weight: .bold)
        self.displayLabel.textColor = .labelColor
        self.confirmButton.isEnabled = true
        self.clearButton.isHidden = false
        self.hintLabel.stringValue = L10n.hotkeyRecorded
    }

    func stopMonitoring() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    func modifiersToString(_ flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    // MARK: - Actions

    @objc func confirmPressed() {
        guard let config = recordedConfig else { return }
        stopMonitoring()
        onConfirm?(config)
        close()
    }

    @objc func clearPressed() {
        recordedConfig = nil
        confirmButton.isEnabled = false
        clearButton.isHidden = true
        displayLabel.stringValue = L10n.waitingForInput
        displayLabel.font = NSFont.monospacedSystemFont(ofSize: 24, weight: .medium)
        displayLabel.textColor = .secondaryLabelColor
        hintLabel.stringValue = L10n.pressHotKey
        isRecording = true
    }

    @objc func cancelPressed() {
        close()
    }
}
