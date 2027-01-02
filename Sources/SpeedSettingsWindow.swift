import Cocoa

// MARK: - Speed Settings Window

final class SpeedSettingsWindow: ManagedWindow {
    var config: AppConfig
    var onSave: ((AppConfig) -> Bool)?

    var interKeyDelaySlider: NSSlider!
    var interChunkDelaySlider: NSSlider!
    var chunkSizeSlider: NSSlider!
    var batchSizeSlider: NSSlider!

    var interKeyDelayValue: NSTextField!
    var interChunkDelayValue: NSTextField!
    var chunkSizeValue: NSTextField!
    var batchSizeValue: NSTextField!
    var estimateLabel: NSTextField!
    private let presetControl = NSSegmentedControl()

    struct Preset {
        let name: String
        let interKeyDelay: UInt32
        let interChunkDelay: UInt32
        let chunkSize: Int
        let batchSize: Int
        let shiftToggleDelay: UInt32

        func apply(to config: inout AppConfig) {
            config.interKeyDelay = interKeyDelay
            config.interChunkDelay = interChunkDelay
            config.chunkSize = chunkSize
            config.batchSize = batchSize
            config.shiftToggleDelay = shiftToggleDelay
        }

        func matches(_ config: AppConfig) -> Bool {
            interKeyDelay == config.interKeyDelay &&
            interChunkDelay == config.interChunkDelay &&
            chunkSize == config.chunkSize &&
            batchSize == config.batchSize &&
            shiftToggleDelay == config.shiftToggleDelay
        }
    }

    static let presets: [Preset] = [
        Preset(name: "fast", interKeyDelay: 2000, interChunkDelay: 5000, chunkSize: 200, batchSize: 15, shiftToggleDelay: 15000),
        Preset(name: "balanced", interKeyDelay: 5000, interChunkDelay: 10000, chunkSize: 100, batchSize: 10, shiftToggleDelay: 30000),
        Preset(name: "safe", interKeyDelay: 20000, interChunkDelay: 50000, chunkSize: 50, batchSize: 5, shiftToggleDelay: 50000),
    ]

    static func configurePresetControl(_ control: NSSegmentedControl, target: AnyObject, action: Selector) {
        control.segmentCount = presets.count
        control.segmentStyle = .rounded
        control.trackingMode = .selectOne
        control.target = target
        control.action = action
        for (i, preset) in presets.enumerated() {
            control.setLabel(presetDisplayName(preset.name), forSegment: i)
        }
    }

    static func matchingPresetIndex(for config: AppConfig) -> Int? {
        presets.firstIndex { $0.matches(config) }
    }

    static func presetDisplayName(_ name: String) -> String {
        switch name {
        case "fast": return L10n.presetFast
        case "balanced": return L10n.presetBalanced
        case "safe": return L10n.presetSafe
        default: return name
        }
    }

    init(config: AppConfig, onSave: @escaping (AppConfig) -> Bool) {
        self.config = config
        self.onSave = onSave

        super.init(size: NSSize(width: 420, height: 420), title: L10n.speedSettingsTitle)
        buildLayout()
        refresh()
    }

    private func buildLayout() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 420))
        contentView = root
        GlassSurface.install(in: root)

        Self.configurePresetControl(presetControl, target: self, action: #selector(presetPressed(_:)))
        presetControl.translatesAutoresizingMaskIntoConstraints = false

        let slidersStack = NSStackView()
        slidersStack.orientation = .vertical
        slidersStack.alignment = .leading
        slidersStack.spacing = 12
        slidersStack.translatesAutoresizingMaskIntoConstraints = false

        (interKeyDelaySlider, interKeyDelayValue) = addSliderRow(
            to: slidersStack, labels: (L10n.interKeyDelayLabel, L10n.hintInterKeyDelay),
            range: 1...50, value: Double(config.interKeyDelay) / 1000
        )
        (interChunkDelaySlider, interChunkDelayValue) = addSliderRow(
            to: slidersStack, labels: (L10n.interChunkDelayLabel, L10n.hintInterChunkDelay),
            range: 1...100, value: Double(config.interChunkDelay) / 1000
        )
        (chunkSizeSlider, chunkSizeValue) = addSliderRow(
            to: slidersStack, labels: (L10n.chunkSizeLabel, L10n.hintChunkSize),
            range: 10...500, value: Double(config.chunkSize)
        )
        (batchSizeSlider, batchSizeValue) = addSliderRow(
            to: slidersStack, labels: (L10n.batchSizeLabel, L10n.hintBatchSize),
            range: 1...50, value: Double(config.batchSize)
        )

        let card = NSBox()
        card.boxType = .custom
        card.cornerRadius = 12
        card.borderWidth = 1
        card.borderColor = .separatorColor
        card.fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6)
        card.contentViewMargins = .zero
        card.translatesAutoresizingMaskIntoConstraints = false
        if let container = card.contentView {
            container.addSubview(slidersStack)
            NSLayoutConstraint.activate([
                slidersStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
                slidersStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
                slidersStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
                slidersStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12)
            ])
        }

        estimateLabel = NSTextField(labelWithString: "")
        estimateLabel.font = .systemFont(ofSize: 11.5)
        estimateLabel.textColor = .secondaryLabelColor
        estimateLabel.alignment = .center
        estimateLabel.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let resetButton = NSButton(title: L10n.resetDefaults, target: self, action: #selector(resetPressed))
        resetButton.bezelStyle = .rounded

        let saveButton = NSButton(title: L10n.confirm, target: self, action: #selector(savePressed))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"

        let footer = NSStackView(views: [resetButton, NSView(), saveButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(presetControl)
        root.addSubview(card)
        root.addSubview(estimateLabel)
        root.addSubview(divider)
        root.addSubview(footer)

        NSLayoutConstraint.activate([
            presetControl.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            presetControl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            presetControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            card.topAnchor.constraint(equalTo: presetControl.bottomAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            estimateLabel.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 10),
            estimateLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            estimateLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            divider.topAnchor.constraint(greaterThanOrEqualTo: estimateLabel.bottomAnchor, constant: 10),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            footer.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 12),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])
    }

    override func releaseResources() {
        onSave = nil
    }

    private func addSliderRow(to stack: NSStackView, labels: (String, String),
                              range: ClosedRange<Double>, value: Double) -> (NSSlider, NSTextField) {
        let (label, hint) = labels
        let titleLabel = NSTextField(labelWithString: label)
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)

        let valueLabel = NSTextField(labelWithString: "")
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        valueLabel.alignment = .right
        valueLabel.textColor = .secondaryLabelColor

        let header = NSStackView(views: [titleLabel, NSView(), valueLabel])
        header.orientation = .horizontal

        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: self, action: #selector(sliderChanged(_:)))
        slider.isContinuous = true

        let hintLabel = NSTextField(labelWithString: hint)
        hintLabel.font = .systemFont(ofSize: 10)
        hintLabel.textColor = .tertiaryLabelColor

        let rowStack = NSStackView(views: [header, slider, hintLabel])
        rowStack.orientation = .vertical
        rowStack.alignment = .leading
        rowStack.spacing = 3

        stack.addArrangedSubview(rowStack)
        rowStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        header.widthAnchor.constraint(equalTo: rowStack.widthAnchor).isActive = true
        slider.widthAnchor.constraint(equalTo: rowStack.widthAnchor).isActive = true

        return (slider, valueLabel)
    }

    // MARK: - Actions

    @objc func sliderChanged(_ sender: NSSlider) {
        switch sender {
        case interKeyDelaySlider: config.interKeyDelay = UInt32((sender.doubleValue * 1000).rounded())
        case interChunkDelaySlider: config.interChunkDelay = UInt32((sender.doubleValue * 1000).rounded())
        case chunkSizeSlider: config.chunkSize = Int(sender.doubleValue)
        case batchSizeSlider: config.batchSize = Int(sender.doubleValue)
        default: return
        }
        refresh()
    }

    @objc func presetPressed(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard Self.presets.indices.contains(index) else { return }
        Self.presets[index].apply(to: &config)
        refresh()
    }

    @objc func savePressed() {
        guard onSave?(config) == true else { return }
        close()
    }

    @objc func resetPressed() {
        config = .defaultConfig
        refresh()
    }

    // MARK: - UI Updates

    private func refresh() {
        let delay = Double(config.interKeyDelay) / 1000
        let pause = Double(config.interChunkDelay) / 1000
        interKeyDelaySlider.doubleValue = delay
        interChunkDelaySlider.doubleValue = pause
        batchSizeSlider.doubleValue = Double(config.batchSize)
        chunkSizeSlider.doubleValue = Double(config.chunkSize)
        interKeyDelayValue.stringValue = formatMs(delay)
        interChunkDelayValue.stringValue = formatMs(pause)
        chunkSizeValue.stringValue = String(config.chunkSize)
        batchSizeValue.stringValue = String(config.batchSize)
        presetControl.selectedSegment = Self.matchingPresetIndex(for: config) ?? -1
        // Estimate one full chunk with the assumed 5 ms per-script overhead.
        let size = Double(config.chunkSize)
        let batches = ceil(size / Double(config.batchSize))
        let duration = batches * (5 + delay) + pause
        let peak = Int(exactly: (size * 1000 / duration).rounded(.down))
        estimateLabel.stringValue = peak.map(L10n.estimateSpeed) ?? "—"
    }

    private func formatMs(_ ms: Double) -> String {
        if ms >= 1.0 {
            return ms == Double(Int(ms)) ? "\(Int(ms)) ms" : String(format: "%.1f ms", ms)
        }
        return String(format: "%.0f μs", ms * 1000)
    }
}
