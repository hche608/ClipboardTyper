import Cocoa

// MARK: - Debug Window

// Real-time keyboard event monitor + memory tracker.
// Why this exists: to diagnose which key events are being generated/captured,
// and to verify memory is properly released after window close.
// The window is floating (always on top) so it stays visible while testing in other apps.

struct DebugSession {
    let start: ContinuousClock.Instant

    func remaining(at now: ContinuousClock.Instant) -> Int {
        let elapsed = start.duration(to: now).components.seconds
        return max(0, 300 - Int(elapsed))
    }
}

final class DebugWindow: ManagedWindow {
    typealias Observe = (@escaping (NSEvent, String) -> Void) -> () -> Void
    private let now: () -> ContinuousClock.Instant
    private var session: DebugSession
    private let observe: Observe
    private var removeMonitors: (() -> Void)?
    private var timer: Timer?
    private var closed = false
    private(set) var textView: NSTextView!
    private var memoryLabel: NSTextField!
    private let memoryMonitor = MemoryMonitor()

    private var toggleButton: NSButton!
    private var clearButton: NSButton!
    private var copyButton: NSButton!
    private(set) var isMonitoring = false

    private static let maxLogLines = 1000
    private var lineCount = 0
    private lazy var timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    init(now: @escaping () -> ContinuousClock.Instant = { .now },
         observe: @escaping Observe = DebugWindow.observeKeys) {
        self.now = now
        session = DebugSession(start: now())
        self.observe = observe
        super.init(
            size: NSSize(width: 620, height: 420),
            title: L10n.debugMonitoring,
            styleMask: [.titled, .closable, .resizable, .miniaturizable]
        )

        buildContent()
        startMonitoring()
        startCountdown()
        memoryMonitor.start { [weak self] formatted in
            self?.memoryLabel.stringValue = L10n.memory + formatted
        }
    }

    private func buildContent() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 420))
        contentView = root
        GlassSurface.install(in: root)

        let banner = NSBox()
        banner.boxType = .custom
        banner.cornerRadius = 12
        banner.borderWidth = 1
        banner.borderColor = NSColor.systemOrange.withAlphaComponent(0.45)
        banner.fillColor = NSColor.systemOrange.withAlphaComponent(0.08)
        banner.contentViewMargins = .zero
        banner.translatesAutoresizingMaskIntoConstraints = false

        let warning = NSTextField(labelWithString: L10n.monitorWarning)
        warning.font = .systemFont(ofSize: 11.5)
        warning.translatesAutoresizingMaskIntoConstraints = false
        if let container = banner.contentView {
            container.addSubview(warning)
            NSLayoutConstraint.activate([
                warning.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
                warning.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
                warning.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
                warning.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6)
            ])
        }

        let scrollView = makeLogView()
        let logCard = NSBox()
        logCard.boxType = .custom
        logCard.cornerRadius = 12
        logCard.borderWidth = 1
        logCard.borderColor = .separatorColor
        logCard.fillColor = .textBackgroundColor
        logCard.contentViewMargins = .zero
        logCard.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        if let container = logCard.contentView {
            container.addSubview(scrollView)
            NSLayoutConstraint.activate([
                scrollView.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
                scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 2),
                scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -2),
                scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2)
            ])
        }

        buildButtons()

        memoryLabel = NSTextField(labelWithString: L10n.memory + "--")
        memoryLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        memoryLabel.textColor = .secondaryLabelColor
        memoryLabel.alignment = .right

        let footer = NSStackView(views: [toggleButton, clearButton, copyButton, NSView(), memoryLabel])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(banner)
        root.addSubview(logCard)
        root.addSubview(footer)

        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            banner.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            banner.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            logCard.topAnchor.constraint(equalTo: banner.bottomAnchor, constant: 10),
            logCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            logCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            logCard.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])
    }

    private func makeLogView() -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true

        textView = NSTextView()
        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView

        return scrollView
    }

    private func buildButtons() {
        toggleButton = NSButton(title: L10n.debugToggleStop, target: self, action: #selector(toggleMonitoring))
        toggleButton.bezelStyle = .rounded
        toggleButton.imagePosition = .imageLeading

        clearButton = NSButton(title: L10n.debugClear, target: self, action: #selector(clearLog))
        clearButton.bezelStyle = .rounded
        clearButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: L10n.debugClear)
        clearButton.imagePosition = .imageLeading
        clearButton.isEnabled = false

        copyButton = NSButton(title: L10n.debugCopyLog, target: self, action: #selector(copyLog))
        copyButton.bezelStyle = .rounded
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: L10n.debugCopyLog)
        copyButton.imagePosition = .imageLeading
        copyButton.isEnabled = false
    }

    private func startCountdown() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refreshDeadline() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refreshDeadline), name: NSWorkspace.didWakeNotification, object: nil
        )
    }

    @objc func refreshDeadline() {
        guard !closed else { return }
        if !isMonitoring {
            session = DebugSession(start: now())
        }
        let remaining = session.remaining(at: now())
        guard remaining > 0 else { return close() }
        let status = isMonitoring ? L10n.debugMonitoring : L10n.debugStopped
        title = status + L10n.closeIn + String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    override func releaseResources() {
        closed = true
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopMonitoringInternal()
        isMonitoring = false
        memoryMonitor.stop()
        clearLog()
    }

    @objc func toggleMonitoring() {
        guard session.remaining(at: now()) > 0 else { return close() }
        if isMonitoring {
            stopMonitoring()
        } else {
            startMonitoring()
        }
    }

    private func startMonitoring() {
        stopMonitoringInternal()
        session = DebugSession(start: now())
        isMonitoring = true
        updateToggleButton()
        log(L10n.debugMonitoring)

        removeMonitors = observe { [weak self] event, source in
            self?.handleEvent(event, source: source)
        }
    }

    private static func observeKeys(_ handle: @escaping (NSEvent, String) -> Void) -> () -> Void {
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            handle(event, "LOCAL")
            return event
        }
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { handle($0, "GLOBAL") }
        return {
            if let local { NSEvent.removeMonitor(local) }
            if let global { NSEvent.removeMonitor(global) }
        }
    }

    private func stopMonitoring() {
        stopMonitoringInternal()
        isMonitoring = false
        session = DebugSession(start: now())
        updateToggleButton()
        log(L10n.debugStopped)
    }

    private func stopMonitoringInternal() {
        removeMonitors?()
        removeMonitors = nil
    }

    private func updateToggleButton() {
        toggleButton.title = isMonitoring ? L10n.debugToggleStop : L10n.debugToggleStart
        let symbol = isMonitoring ? "pause.fill" : "play.fill"
        toggleButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: toggleButton.title)
        refreshDeadline()
    }

    private func handleEvent(_ event: NSEvent, source: String) {
        guard isMonitoring, !closed, session.remaining(at: now()) > 0 else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let keyCode = event.keyCode
        let eventType: String
        switch event.type {
        case .keyDown: eventType = "keyDown"
        case .keyUp: eventType = "keyUp"
        case .flagsChanged: eventType = "flagsChanged"
        default: eventType = "other(\(event.type.rawValue))"
        }

        let modsStr = flagsToString(flags)
        let chars = event.type == .flagsChanged ? "-" : (event.characters ?? "nil")
        let charsIgnoring = event.type == .flagsChanged ? "-" : (event.charactersIgnoringModifiers ?? "nil")
        let translated = keyCodeToString(UInt32(keyCode))

        let line = "[\(source)] \(eventType) | keyCode: \(keyCode) | mods: \(modsStr)"
            + " | chars: \"\(chars)\" | charsIgnoring: \"\(charsIgnoring)\" | translated: \"\(translated)\""
        log(line)
    }

    private func flagsToString(_ flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        if flags.contains(.capsLock) { s += "⇪" }
        if flags.contains(.function) { s += "fn" }
        return s.isEmpty ? "(none)" : s
    }

    // MARK: - Log

    private func log(_ text: String) {
        // Both NSEvent monitors deliver on the main thread. Never queue a write past clear/close.
        guard !closed, let storage = textView.textStorage else { return }
        let timestamp = self.timestampFormatter.string(from: Date())
        let line = "[\(timestamp)] \(text)\n"
        let attributed = NSAttributedString(string: line, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.labelColor
        ])
        storage.append(attributed)
        self.lineCount += 1
        self.trimLogIfNeeded()
        textView.scrollToEndOfDocument(nil)
        self.updateActionButtons()
    }

    private func trimLogIfNeeded() {
        guard let storage = textView?.textStorage, self.lineCount > Self.maxLogLines else { return }
        // Remove the oldest 20% to avoid trimming on every single line
        let linesToRemove = Self.maxLogLines / 5
        let string = storage.string
        var removeEnd = string.startIndex
        var removed = 0
        for char in string {
            removeEnd = string.index(after: removeEnd)
            guard char == "\n" else { continue }
            removed += 1
            if removed >= linesToRemove { break }
        }
        let charRange = NSRange(string.startIndex..<removeEnd, in: string)
        storage.deleteCharacters(in: charRange)
        self.lineCount -= removed
    }

    private func updateActionButtons() {
        let hasContent = !(textView?.string.isEmpty ?? true)
        clearButton?.isEnabled = hasContent
        copyButton?.isEnabled = hasContent
    }

    @objc func clearLog() {
        textView?.string = ""
        lineCount = 0
        updateActionButtons()
    }

    @objc func copyLog() {
        guard session.remaining(at: now()) > 0 else { return close() }
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(textView.string, forType: .string)
        log(copied ? L10n.logCopied : L10n.copyFailed)
    }
}
