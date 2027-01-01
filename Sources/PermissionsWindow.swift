import Cocoa

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class PermissionsWindow: ManagedWindow {
    enum WizardStep: Int, CaseIterable {
        case welcome = 0
        case permissions = 1
        case inputTest = 2
        case complete = 3
    }

    static let testTargetText = "Hello World 123!@#"

    private let permissionManager: PermissionManager
    private let config: AppConfig
    private let hotkeyDisplay: String
    private let onPermissionsChanged: ((PermissionSnapshot) -> Void)?
    private let onComplete: (() -> Void)?
    private let onDefer: (() -> Void)?

    private var step: WizardStep
    private var snapshot: PermissionSnapshot
    private var skipNotifications = false

    private var testEngine: TypingEngine?
    private var testRunID = 0
    private var isTypingTest = false
    private var testMatched: Bool?
    private var testErrorText: String?
    private var lastTestOutput = ""
    private var closed = false
    private var isRequestingAutomation = false
    private weak var activeTestField: NSTextField?

    private let stepStack = NSStackView()
    private let sideStatusLabel = NSTextField(wrappingLabelWithString: "")
    let contentScroll = NSScrollView()
    let contentDocument: NSView = FlippedView()
    private let footerLeftButton = NSButton(title: "", target: nil, action: nil)
    private let footerExtraButton = NSButton(title: "", target: nil, action: nil)
    private let footerNextButton = NSButton(title: "", target: nil, action: nil)

    init(
        startStep: WizardStep = .welcome,
        config: AppConfig,
        hotkeyDisplay: String,
        permissionManager: PermissionManager,
        onPermissionsChanged: ((PermissionSnapshot) -> Void)? = nil,
        onComplete: (() -> Void)? = nil,
        onDefer: (() -> Void)? = nil
    ) {
        self.step = startStep
        self.config = config
        self.hotkeyDisplay = hotkeyDisplay
        self.permissionManager = permissionManager
        self.onPermissionsChanged = onPermissionsChanged
        self.onComplete = onComplete
        self.onDefer = onDefer
        self.snapshot = permissionManager.currentSnapshot()

        super.init(size: NSSize(width: 740, height: 520), title: L10n.permissionsWindowTitle)
        buildChrome()
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidBecomeActive(_:)),
            name: NSApplication.didBecomeActiveNotification, object: nil
        )
        refreshPermissions()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func releaseResources() {
        NotificationCenter.default.removeObserver(self)
        closed = true
        cancelInputTest()
    }

    override func showWindow() {
        refreshPermissions()
        super.showWindow()
    }

    private func cancelInputTest() {
        testRunID += 1
        testEngine?.cancel()
        testEngine = nil
        isTypingTest = false
    }

    func refreshPermissions() {
        permissionManager.refreshSnapshot(skipNotifications: skipNotifications) { [weak self] newSnapshot in
            guard let self, !self.closed else { return }
            var effective = newSnapshot
            if self.skipNotifications { effective.notifications = .skipped }
            let previousRequired = self.snapshot.requiredGranted
            let changed = effective != self.snapshot
            self.snapshot = effective
            if changed {
                self.onPermissionsChanged?(effective)
                let keepInputField = self.isTypingTest || (self.step == .inputTest && effective.requiredGranted == previousRequired)
                if keepInputField {
                    self.renderSidebar()
                    self.updateSideStatus()
                    self.renderFooter()
                } else {
                    self.renderAll()
                }
            } else {
                self.updateSideStatus()
            }
        }
    }

    @objc private func applicationDidBecomeActive(_ notification: Notification) {
        refreshPermissions()
    }

    // MARK: - Chrome Layout

    private func buildChrome() {
        guard let root = contentView else { return }

        let sidebar = NSView()
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let mainArea = NSView()
        mainArea.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(sidebar)
        root.addSubview(divider)
        root.addSubview(mainArea)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 196),

            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            mainArea.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            mainArea.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            mainArea.topAnchor.constraint(equalTo: root.topAnchor),
            mainArea.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        buildSidebar(in: sidebar)
        buildMainArea(in: mainArea)
        renderAll()
    }

    private func buildSidebar(in sidebar: NSView) {
        let titleLabel = NSTextField(labelWithString: L10n.appName)
        titleLabel.font = .boldSystemFont(ofSize: 15)
        let subLabel = NSTextField(labelWithString: L10n.wizardSubtitle)
        subLabel.font = .systemFont(ofSize: 11)
        subLabel.textColor = .secondaryLabelColor

        let brandStack = NSStackView(views: [titleLabel, subLabel])
        brandStack.orientation = .vertical
        brandStack.alignment = .leading
        brandStack.spacing = 2
        brandStack.translatesAutoresizingMaskIntoConstraints = false

        stepStack.orientation = .vertical
        stepStack.alignment = .leading
        stepStack.spacing = 6
        stepStack.translatesAutoresizingMaskIntoConstraints = false

        sideStatusLabel.font = .systemFont(ofSize: 11)
        sideStatusLabel.textColor = .secondaryLabelColor
        sideStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        sidebar.addSubview(brandStack)
        sidebar.addSubview(stepStack)
        sidebar.addSubview(sideStatusLabel)

        NSLayoutConstraint.activate([
            brandStack.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 22),
            brandStack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 16),
            brandStack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -16),

            stepStack.topAnchor.constraint(equalTo: brandStack.bottomAnchor, constant: 20),
            stepStack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 12),
            stepStack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),

            sideStatusLabel.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 16),
            sideStatusLabel.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -16),
            sideStatusLabel.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -18)
        ])
    }

    private func buildMainArea(in mainArea: NSView) {
        contentScroll.drawsBackground = false
        contentScroll.borderType = .noBorder
        contentScroll.hasVerticalScroller = true
        contentScroll.autohidesScrollers = true
        contentScroll.translatesAutoresizingMaskIntoConstraints = false
        contentDocument.translatesAutoresizingMaskIntoConstraints = false
        contentScroll.documentView = contentDocument

        let footDivider = NSBox()
        footDivider.boxType = .separator
        footDivider.translatesAutoresizingMaskIntoConstraints = false

        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false

        footerLeftButton.bezelStyle = .rounded
        footerLeftButton.target = self
        footerLeftButton.action = #selector(footerLeftPressed)
        footerLeftButton.translatesAutoresizingMaskIntoConstraints = false

        footerExtraButton.bezelStyle = .rounded
        footerExtraButton.target = self
        footerExtraButton.action = #selector(footerExtraPressed)
        footerExtraButton.translatesAutoresizingMaskIntoConstraints = false

        footerNextButton.bezelStyle = .rounded
        footerNextButton.keyEquivalent = "\r"
        footerNextButton.target = self
        footerNextButton.action = #selector(footerNextPressed)
        footerNextButton.translatesAutoresizingMaskIntoConstraints = false

        footer.addSubview(footerLeftButton)
        footer.addSubview(footerExtraButton)
        footer.addSubview(footerNextButton)

        mainArea.addSubview(contentScroll)
        mainArea.addSubview(footDivider)
        mainArea.addSubview(footer)

        NSLayoutConstraint.activate([
            contentScroll.topAnchor.constraint(equalTo: mainArea.topAnchor),
            contentScroll.leadingAnchor.constraint(equalTo: mainArea.leadingAnchor),
            contentScroll.trailingAnchor.constraint(equalTo: mainArea.trailingAnchor),
            contentScroll.bottomAnchor.constraint(equalTo: footDivider.topAnchor),

            contentDocument.leadingAnchor.constraint(equalTo: contentScroll.contentView.leadingAnchor),
            contentDocument.trailingAnchor.constraint(equalTo: contentScroll.contentView.trailingAnchor),
            contentDocument.widthAnchor.constraint(equalTo: contentScroll.contentView.widthAnchor),

            footDivider.leadingAnchor.constraint(equalTo: mainArea.leadingAnchor),
            footDivider.trailingAnchor.constraint(equalTo: mainArea.trailingAnchor),
            footDivider.bottomAnchor.constraint(equalTo: footer.topAnchor),

            footer.leadingAnchor.constraint(equalTo: mainArea.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: mainArea.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: mainArea.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 56),

            footerLeftButton.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 24),
            footerLeftButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            footerNextButton.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -24),
            footerNextButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            footerExtraButton.trailingAnchor.constraint(equalTo: footerNextButton.leadingAnchor, constant: -10),
            footerExtraButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])
    }

    // MARK: - Rendering

    private func renderAll() {
        renderSidebar()
        updateSideStatus()
        renderStepContent()
        renderFooter()
    }

    private func updateSideStatus() {
        sideStatusLabel.stringValue = snapshot.requiredGranted ? L10n.sideStatusReady : L10n.sideStatusNeeded
        sideStatusLabel.textColor = snapshot.requiredGranted ? .systemGreen : .systemOrange
    }

    private func stepTitle(_ s: WizardStep) -> String {
        switch s {
        case .welcome: return L10n.stepWelcome
        case .permissions: return L10n.stepPermissions
        case .inputTest: return L10n.stepInputTest
        case .complete: return L10n.stepComplete
        }
    }

    private func isStepDone(_ s: WizardStep) -> Bool {
        switch s {
        case .welcome: return step.rawValue > 0
        case .permissions: return snapshot.requiredGranted
        case .inputTest: return testMatched == true
        case .complete: return step == .complete && snapshot.requiredGranted
        }
    }

    private func renderSidebar() {
        stepStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for s in WizardStep.allCases {
            let prefix = isStepDone(s) ? "✓" : "\(s.rawValue + 1)."
            let btn = NSButton(title: "\(prefix) \(stepTitle(s))", target: self, action: #selector(stepSelected(_:)))
            btn.tag = s.rawValue
            btn.bezelStyle = .recessed
            btn.isBordered = (s == step)
            btn.font = s == step ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 13)
            btn.contentTintColor = s == step ? .controlAccentColor : .labelColor
            btn.isEnabled = !(s == .complete && !snapshot.requiredGranted)
            stepStack.addArrangedSubview(btn)
        }
    }

    private func renderStepContent() {
        contentDocument.subviews.forEach { $0.removeFromSuperview() }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentDocument.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentDocument.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: contentDocument.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: contentDocument.trailingAnchor, constant: -24),
            stack.bottomAnchor.constraint(equalTo: contentDocument.bottomAnchor, constant: -22)
        ])

        switch step {
        case .welcome: populateWelcome(in: stack)
        case .permissions: populatePermissions(in: stack)
        case .inputTest: populateInputTest(in: stack)
        case .complete: populateComplete(in: stack)
        }
        contentView?.layoutSubtreeIfNeeded()
    }

    private func renderFooter() {
        footerExtraButton.isHidden = true
        footerExtraButton.isEnabled = true
        switch step {
        case .welcome:
            footerLeftButton.title = L10n.setupLater
            footerNextButton.title = L10n.getStarted
            footerNextButton.isEnabled = true
        case .permissions:
            footerLeftButton.title = L10n.backStep
            footerExtraButton.title = L10n.refreshStatus
            footerExtraButton.isHidden = false
            footerNextButton.title = L10n.nextStep
            footerNextButton.isEnabled = snapshot.requiredGranted
        case .inputTest:
            footerLeftButton.title = L10n.backStep
            footerExtraButton.title = L10n.skipTest
            footerExtraButton.isHidden = false
            footerExtraButton.isEnabled = snapshot.requiredGranted
            footerNextButton.title = L10n.nextStep
            footerNextButton.isEnabled = (testMatched == true) && snapshot.requiredGranted
        case .complete:
            footerLeftButton.title = L10n.backStep
            footerNextButton.title = L10n.finishWizard
            footerNextButton.isEnabled = true
        }
    }

    // MARK: - Step Views

    private func populateWelcome(in stack: NSStackView) {
        addHeader(L10n.welcomeTitle, lead: L10n.welcomeLead, to: stack)
        addInfoCard(title: L10n.welcomeHighlightsTitle,
                    body: L10n.welcomeHighlightsDesc(hotkeyDisplay), to: stack)
        addInfoCard(title: L10n.welcomePrivacyTitle,
                    body: L10n.welcomePrivacyDesc, to: stack)
    }

    private func populatePermissions(in stack: NSStackView) {
        addHeader(L10n.permissionsTitle, lead: L10n.permissionsLead, to: stack)

        if !snapshot.accessibility.isGranted {
            addBanner(text: L10n.reauthBannerText,
                      buttonTitle: L10n.revealInFinder,
                      action: #selector(revealAppPressed),
                      to: stack)
        }

        addPermissionCard(
            title: L10n.permAccessibilityName,
            desc: L10n.permAccessibilityDesc,
            required: true,
            state: snapshot.accessibility,
            primaryTitle: L10n.openSettings,
            primaryAction: #selector(openAccessibilityPressed),
            secondaryTitle: nil,
            secondaryAction: nil,
            to: stack
        )

        let autoTitle = snapshot.automation == .notDetermined ? L10n.requestAccess : L10n.openSettings
        addPermissionCard(
            title: L10n.permAutomationName,
            desc: L10n.permAutomationDesc,
            required: true,
            state: snapshot.automation,
            primaryTitle: autoTitle,
            primaryAction: #selector(automationActionPressed),
            secondaryTitle: nil,
            secondaryAction: nil,
            to: stack
        )

        let notifPrimary: String? = snapshot.notifications == .notDetermined
            ? L10n.allowNotifications
            : L10n.openSettings
        let notifSecondary: String? = snapshot.notifications == .notDetermined ? L10n.skipAction : nil
        addPermissionCard(
            title: L10n.permNotificationsName,
            desc: L10n.permNotificationsDesc,
            required: false,
            state: snapshot.notifications,
            primaryTitle: notifPrimary,
            primaryAction: #selector(notificationPrimaryPressed),
            secondaryTitle: notifSecondary,
            secondaryAction: #selector(skipNotificationsPressed),
            to: stack
        )
    }

    private func populateInputTest(in stack: NSStackView) {
        addHeader(L10n.inputTestTitle, lead: L10n.inputTestLead, to: stack)

        if !snapshot.requiredGranted {
            addBanner(text: L10n.inputTestMissingPermBanner,
                      buttonTitle: L10n.goToPermissions,
                      action: #selector(goToPermissionsPressed),
                      to: stack)
        }

        let targetLabel = NSTextField(labelWithString: L10n.targetTextLabel + Self.testTargetText)
        targetLabel.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        stack.addArrangedSubview(targetLabel)

        let field = NSTextField()
        field.placeholderString = L10n.testInputPlaceholder
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.stringValue = lastTestOutput
        field.translatesAutoresizingMaskIntoConstraints = false
        activeTestField = field
        stack.addArrangedSubview(field)
        field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let runBtn = NSButton(
            title: isTypingTest ? L10n.runningInputTest : L10n.runInputTest,
            target: self,
            action: #selector(runInputTestPressed)
        )
        runBtn.bezelStyle = .rounded
        runBtn.isEnabled = snapshot.requiredGranted && !isTypingTest

        let clearBtn = NSButton(title: L10n.clearTestField, target: self, action: #selector(clearTestPressed))
        clearBtn.bezelStyle = .rounded
        clearBtn.isEnabled = !isTypingTest

        let row = NSStackView(views: [runBtn, clearBtn])
        row.orientation = .horizontal
        row.spacing = 8
        stack.addArrangedSubview(row)

        if let matched = testMatched {
            let count = Self.testTargetText.count
            let msg = testErrorText ?? (matched
                ? L10n.testMatched(count)
                : L10n.testMismatch(lastTestOutput.count, count))
            let resultLabel = makeWrappingLabel(msg, font: .boldSystemFont(ofSize: 12))
            resultLabel.textColor = matched ? .systemGreen : .systemRed
            stack.addArrangedSubview(resultLabel)
            resultLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func populateComplete(in stack: NSStackView) {
        addHeader(L10n.completeTitle, lead: L10n.completeLead, to: stack)
        addInfoCard(title: L10n.completeHotkeyTitle, body: hotkeyDisplay, to: stack)
        addInfoCard(title: L10n.completeMenuTitle, body: L10n.completeMenuDesc, to: stack)

        let reopenBtn = NSButton(title: L10n.reopenPermissions, target: self, action: #selector(goToPermissionsPressed))
        reopenBtn.bezelStyle = .rounded
        stack.addArrangedSubview(reopenBtn)
    }

    // MARK: - UI Helpers

    private func makeWrappingLabel(_ text: String, font: NSFont, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        label.textColor = color
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private func makeCardBox(
        borderColor: NSColor = .separatorColor,
        fillColor: NSColor = .controlBackgroundColor,
        content: NSView,
        margins: NSEdgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12),
        in stack: NSStackView
    ) {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 8
        box.borderWidth = 1
        box.borderColor = borderColor
        box.fillColor = fillColor
        box.contentViewMargins = .zero
        box.translatesAutoresizingMaskIntoConstraints = false

        content.translatesAutoresizingMaskIntoConstraints = false
        guard let container = box.contentView else { return }
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: margins.top),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: margins.left),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -margins.right),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -margins.bottom)
        ])

        stack.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addHeader(_ title: String, lead: String, to stack: NSStackView) {
        let h1 = NSTextField(labelWithString: title)
        h1.font = .boldSystemFont(ofSize: 19)
        let desc = makeWrappingLabel(lead, font: .systemFont(ofSize: 12.5), color: .secondaryLabelColor)
        stack.addArrangedSubview(h1)
        stack.addArrangedSubview(desc)
        desc.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addInfoCard(title: String, body: String, to stack: NSStackView) {
        let t = NSTextField(labelWithString: title)
        t.font = .boldSystemFont(ofSize: 13)
        let b = makeWrappingLabel(body, font: .systemFont(ofSize: 12), color: .secondaryLabelColor)

        let inner = NSStackView(views: [t, b])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 4
        makeCardBox(content: inner, in: stack)
        b.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
    }

    private func addBanner(text: String, buttonTitle: String, action: Selector, to stack: NSStackView) {
        let label = makeWrappingLabel(text, font: .systemFont(ofSize: 11.5))

        let btn = NSButton(title: buttonTitle, target: self, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = NSStackView(views: [label, btn])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        makeCardBox(
            borderColor: NSColor.systemOrange.withAlphaComponent(0.5),
            fillColor: NSColor.systemOrange.withAlphaComponent(0.08),
            content: row,
            margins: NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10),
            in: stack
        )
    }

    private func addPermissionCard(
        title: String,
        desc: String,
        required: Bool,
        state: PermissionState,
        primaryTitle: String?,
        primaryAction: Selector,
        secondaryTitle: String?,
        secondaryAction: Selector?,
        to stack: NSStackView
    ) {
        let reqText = required ? L10n.badgeRequired : L10n.badgeOptional
        let t = NSTextField(labelWithString: "\(title)  [\(reqText)]")
        t.font = .boldSystemFont(ofSize: 12.5)

        let d = makeWrappingLabel(desc, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor)

        let leftStack = NSStackView(views: [t, d])
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 3
        leftStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        leftStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let statusLabel = NSTextField(labelWithString: badgeText(for: state, required: required))
        statusLabel.font = .boldSystemFont(ofSize: 11.5)
        statusLabel.textColor = badgeColor(for: state)
        statusLabel.alignment = .right
        statusLabel.setContentHuggingPriority(.required, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusLabel.widthAnchor.constraint(equalToConstant: 64).isActive = true

        let rightStack = NSStackView(views: [statusLabel])
        rightStack.orientation = .horizontal
        rightStack.alignment = .centerY
        rightStack.spacing = 8
        rightStack.setContentHuggingPriority(.required, for: .horizontal)
        rightStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        if let secondaryTitle, let secondaryAction {
            let secBtn = NSButton(title: secondaryTitle, target: self, action: secondaryAction)
            secBtn.bezelStyle = .rounded
            secBtn.controlSize = .small
            rightStack.addArrangedSubview(secBtn)
        }
        if let primaryTitle {
            let priBtn = NSButton(title: primaryTitle, target: self, action: primaryAction)
            priBtn.bezelStyle = .rounded
            priBtn.controlSize = .small
            if secondaryTitle == nil {
                priBtn.widthAnchor.constraint(equalToConstant: 112).isActive = true
            }
            rightStack.addArrangedSubview(priBtn)
        }

        let row = NSStackView(views: [leftStack, rightStack])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        makeCardBox(content: row, in: stack)
        d.widthAnchor.constraint(equalTo: leftStack.widthAnchor).isActive = true
    }

    private func badgeText(for state: PermissionState, required: Bool) -> String {
        switch state {
        case .granted: return L10n.badgeGranted
        case .denied: return required ? L10n.badgeNeeded : L10n.badgeDenied
        case .notDetermined: return L10n.badgeNotDetermined
        case .skipped: return L10n.badgeSkipped
        }
    }

    private func badgeColor(for state: PermissionState) -> NSColor {
        switch state {
        case .granted: return .systemGreen
        case .denied: return .systemRed
        case .notDetermined: return .systemOrange
        case .skipped: return .secondaryLabelColor
        }
    }

    // MARK: - Actions

    func selectStep(_ target: WizardStep) {
        if target == .complete && !snapshot.requiredGranted { return }
        if step != target { cancelInputTest() }
        step = target
        renderAll()
        refreshPermissions()
    }

    @objc private func stepSelected(_ sender: NSButton) {
        guard let target = WizardStep(rawValue: sender.tag) else { return }
        selectStep(target)
    }

    @objc private func footerLeftPressed() {
        cancelInputTest()
        if step == .welcome {
            onDefer?()
            close()
            return
        }
        if let prev = WizardStep(rawValue: step.rawValue - 1) {
            step = prev
            renderAll()
        }
    }

    @objc func footerExtraPressed() {
        if step == .permissions {
            refreshPermissions()
        } else if step == .inputTest {
            selectStep(.complete)
        }
    }

    @objc private func footerNextPressed() {
        cancelInputTest()
        if step == .complete {
            if snapshot.requiredGranted { onComplete?() } else { onDefer?() }
            close()
            return
        }
        if let next = WizardStep(rawValue: step.rawValue + 1) {
            selectStep(next)
        }
    }

    @objc private func openAccessibilityPressed() {
        if snapshot.accessibility.isGranted {
            permissionManager.openAccessibilitySettings()
        } else {
            permissionManager.requestAccessibility()
        }
    }

    @objc private func revealAppPressed() {
        permissionManager.revealAppInFinder()
    }

    @objc private func automationActionPressed() {
        if snapshot.automation == .notDetermined {
            guard !isRequestingAutomation else { return }
            isRequestingAutomation = true
            permissionManager.requestAutomation { [weak self] _ in
                guard let self, !self.closed else { return }
                self.isRequestingAutomation = false
                self.refreshPermissions()
            }
        } else {
            permissionManager.openAutomationSettings()
        }
    }

    @objc private func notificationPrimaryPressed() {
        if snapshot.notifications == .notDetermined {
            permissionManager.requestNotifications { [weak self] _ in
                guard let self, !self.closed else { return }
                self.refreshPermissions()
            }
        } else {
            permissionManager.openNotificationSettings()
        }
    }

    @objc private func skipNotificationsPressed() {
        skipNotifications = true
        refreshPermissions()
    }

    @objc private func goToPermissionsPressed() {
        selectStep(.permissions)
    }

    @objc private func clearTestPressed() {
        lastTestOutput = ""
        testMatched = nil
        testErrorText = nil
        activeTestField?.stringValue = ""
        renderAll()
    }

    @objc private func runInputTestPressed() {
        guard snapshot.requiredGranted, !isTypingTest, activeTestField != nil else { return }
        testRunID += 1
        let runID = testRunID
        isTypingTest = true
        testMatched = nil
        testErrorText = nil
        lastTestOutput = ""
        renderAll()
        if let activeField = activeTestField {
            activeField.stringValue = ""
            makeFirstResponder(activeField)
        }

        let engine = TypingEngine(
            notify: { _ in },
            modifiersHeld: {
                let flags = CGEventSource.flagsState(.combinedSessionState)
                return !flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand]).isEmpty
            },
            targetIsCurrent: { [weak self] in
                DispatchQueue.main.sync { NSApp.isActive && self?.isKeyWindow == true }
            },
            onFinish: { [weak self] result in
                // shortcut: fixed 0.25s drain delay; replace with event-driven check if slow machines miss trailing chars
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    guard let self, !self.closed, self.testRunID == runID else { return }
                    self.isTypingTest = false
                    self.lastTestOutput = self.activeTestField?.stringValue ?? ""
                    if let stop = result.stop {
                        self.testMatched = false
                        self.testErrorText = L10n.stopped(stop, result.sent, result.skipped, result.remaining)
                    } else {
                        self.testMatched = (self.lastTestOutput == Self.testTargetText)
                        self.testErrorText = nil
                    }
                    self.testEngine = nil
                    self.renderAll()
                }
            }
        )
        testEngine = engine
        engine.perform(config: config, text: Self.testTargetText, queue: .global(qos: .userInitiated))
    }
}
