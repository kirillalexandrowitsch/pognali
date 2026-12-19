import AppKit

@MainActor
final class PanelView: NSView {
    static let width: CGFloat = 350
    private static let toolbarHeight: CGFloat = 52
    private static let dividerHeight: CGFloat = 1

    private let model: PanelModel
    private let stack = NSStackView()
    private let analysisSwitch = PanelSwitch()
    private let levelButton = PanelLevelButton()
    private let menuButton = PanelDisclosureButton()
    private let hintStyle = PanelHintStylePicker()
    private let showEvaluation = PanelSwitch()
    private let transparency = PanelSlider()
    private let stateIcon = NSImageView()
    private let stateTitle = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let moveText = NSTextField(labelWithString: "")
    private let permission = PanelActionButton()
    private let evaluation = EvaluationView()
    private let engine = NSTextField(labelWithString: "Stockfish")
    private let continuation = NSTextField(wrappingLabelWithString: "")
    private let fen = PanelActionButton()
    private let manual = PanelActionButton()
    private let automatic = PanelActionButton()
    private let settings = NSStackView()
    private let menuDivider = NSBox()
    private let levelPicker = NSStackView()
    private let levelOptions = PlayLevel.all.map(PanelLevelOption.init(level:))
    private var line: NSView?
    private var advanced: NSView?
    private static let resultHeight: CGFloat = 74

    init(model: PanelModel) {
        self.model = model
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.baseHeight))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        configure()
        update()
    }

    required init?(coder: NSCoder) { nil }

    private struct Layout: Equatable {
        let disclosure: PanelModel.Disclosure?
        let hasHint: Bool
        let detail: String
        let continuation: String
        let displaysEvaluation: Bool
        let permissionNeeded: Bool
        let manualAvailable: Bool
        let automaticAvailable: Bool
        let fenAvailable: Bool
    }

    private var lastLayout: Layout?
    private var fittingHeight: CGFloat?
    private let foundBoardIcon = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)
    private let searchBoardIcon = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: nil)

    var contentHeight: CGFloat {
        if let fittingHeight { return fittingHeight }
        let height = stack.fittingSize.height
        if height > 0 { fittingHeight = height }
        return height
    }
    private static let baseHeight = toolbarHeight + dividerHeight + resultHeight

    var collapsedHeight: CGFloat {
        Self.baseHeight + (evaluation.isHidden ? 0 : EvaluationView.height)
    }

    func update(keepDisclosureVisible: PanelModel.Disclosure? = nil) {
        let hint = model.hint
        let disclosure = model.disclosure ?? keepDisclosureVisible
        let layout = Layout(disclosure: disclosure, hasHint: hint != nil,
                            detail: hint == nil ? model.statusDetail : "",
                            continuation: disclosure == .settings ? hint?.continuation ?? "" : "",
                            displaysEvaluation: model.showEvaluation && model.analysisEnabled && (model.canAnalyze || model.evaluation != nil),
                            permissionNeeded: model.permissionNeeded, manualAvailable: model.manualSelectionAvailable,
                            automaticAvailable: model.manualSelectionAvailable && model.usingManualSelection,
                            fenAvailable: model.fenImportAvailable)
        if layout != lastLayout {
            fittingHeight = nil
            lastLayout = layout
        }
        analysisSwitch.state = model.analysisEnabled ? .on : .off
        levelButton.update(level: model.playLevel, expanded: model.disclosure == .levels)
        menuButton.setExpanded(model.disclosure == .settings)
        menuDivider.isHidden = disclosure == nil
        settings.isHidden = disclosure != .settings
        levelPicker.isHidden = disclosure != .levels
        if disclosure == .levels {
            for option in levelOptions {
                let state: NSControl.StateValue = option.level == model.playLevel ? .on : .off
                if option.state != state { option.state = state; option.needsDisplay = true }
            }
        }
        hintStyle.selectedSegment = model.hintStyle == .squares ? 0 : 1
        showEvaluation.state = model.showEvaluation ? .on : .off
        transparency.doubleValue = model.transparency

        stateTitle.stringValue = model.statusTitle
        stateTitle.font = hint == nil ? .systemFont(ofSize: 14, weight: .semibold) : .systemFont(ofSize: 12)
        stateTitle.textColor = hint == nil ? .black : .secondaryLabelColor
        stateIcon.isHidden = hint != nil
        stateIcon.image = model.canAnalyze ? foundBoardIcon : searchBoardIcon
        detail.stringValue = model.statusDetail
        detail.isHidden = hint != nil || model.statusDetail.isEmpty
        moveText.stringValue = hint?.move ?? ""
        moveText.isHidden = hint == nil
        evaluation.isHidden = !layout.displaysEvaluation
        evaluation.update(model.evaluation, pending: model.evaluationPending)
        engine.isHidden = hint == nil
        permission.isHidden = !model.permissionNeeded || hint != nil

        continuation.stringValue = hint?.continuation ?? ""
        line?.isHidden = continuation.stringValue.isEmpty
        fen.isHidden = !model.fenImportAvailable
        manual.isHidden = !model.manualSelectionAvailable
        automatic.isHidden = !model.manualSelectionAvailable || !model.usingManualSelection
        advanced?.isHidden = fen.isHidden && manual.isHidden && automatic.isHidden
    }

    private func configure() {
        prepareStack(stack, vertical: true)
        prepareStack(settings, vertical: true)
        settings.spacing = 9
        settings.edgeInsets = NSEdgeInsets(top: 12, left: 15, bottom: 13, right: 15)
        pinStack()

        analysisSwitch.onColor = NSColor(srgbRed: 32 / 255, green: 35 / 255, blue: 42 / 255, alpha: 1)
        analysisSwitch.identifier = NSUserInterfaceItemIdentifier("autoAnalysis")
        analysisSwitch.setAccessibilityLabel("Auto analysis")
        action(analysisSwitch, #selector(toggleAnalysis))
        levelButton.identifier = NSUserInterfaceItemIdentifier("playLevel")
        action(levelButton, #selector(toggleLevels))
        menuButton.identifier = NSUserInterfaceItemIdentifier("more")
        menuButton.setAccessibilityLabel("Settings")
        action(menuButton, #selector(toggleMenu))
        menuButton.widthAnchor.constraint(equalToConstant: 30).isActive = true
        menuButton.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let toolbar = row([label("♘", size: 23, weight: .medium),
                           label("Auto analysis", size: 13, weight: .semibold),
                           analysisSwitch, spacer(), levelButton, menuButton], height: Self.toolbarHeight, inset: 12)
        toolbar.spacing = 7
        addRow(toolbar, to: stack)
        addRow(separator(), to: stack)

        evaluation.heightAnchor.constraint(equalToConstant: EvaluationView.height).isActive = true
        addRow(evaluation, to: stack)

        stateIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        stateIcon.contentTintColor = .black
        stateIcon.widthAnchor.constraint(equalToConstant: 24).isActive = true
        stateIcon.heightAnchor.constraint(equalToConstant: 24).isActive = true
        detail.maximumNumberOfLines = 2
        detail.textColor = .secondaryLabelColor
        detail.font = .systemFont(ofSize: 12)
        moveText.font = .systemFont(ofSize: 23, weight: .bold)
        let resultText = vertical([stateTitle, detail, moveText], spacing: 3)
        resultText.setContentHuggingPriority(.defaultLow, for: .horizontal)
        engine.font = .systemFont(ofSize: 11)
        engine.textColor = .secondaryLabelColor
        let permissionTitle: String
        if #available(macOS 15.2, *) {
            permissionTitle = "Choose window"
        } else {
            permissionTitle = "Allow"
        }
        permission.identifier = NSUserInterfaceItemIdentifier("capturePermission")
        configureButton(permission, title: permissionTitle, selector: #selector(allowCapture))
        permission.primary = true
        permission.setContentCompressionResistancePriority(.required, for: .horizontal)
        let result = row([stateIcon, resultText, engine, permission], height: Self.resultHeight)
        result.spacing = 4
        addRow(result, to: stack)

        configureSeparator(menuDivider)
        addRow(menuDivider, to: stack)
        configureLevelPicker()
        addRow(settings, to: stack)

        continuation.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        continuation.maximumNumberOfLines = 2
        let continuationDivider = separator()
        continuationDivider.widthAnchor.constraint(equalToConstant: Self.width - 30).isActive = true
        let line = vertical([label("Continuation", size: 13, weight: .semibold), continuation,
                             continuationDivider], spacing: 6)
        self.line = line
        addRow(line, to: settings, inset: 30)

        hintStyle.identifier = NSUserInterfaceItemIdentifier("boardHintStyle")
        hintStyle.segmentCount = 2
        hintStyle.setLabel("Squares", forSegment: 0)
        hintStyle.setLabel("Arrows", forSegment: 1)
        hintStyle.trackingMode = .selectOne
        hintStyle.setAccessibilityLabel("Hint style")
        action(hintStyle, #selector(changeHintStyle))
        addRow(row([label("Hint style"), spacer(), hintStyle], height: 24, inset: 0),
               to: settings, inset: 30)

        showEvaluation.setAccessibilityLabel("Show evaluation")
        action(showEvaluation, #selector(toggleEvaluation))
        addRow(row([label("Show evaluation"), spacer(), showEvaluation], height: 24, inset: 0),
               to: settings, inset: 30)

        transparency.minValue = 0
        transparency.maxValue = 0.45
        transparency.isContinuous = true
        transparency.setAccessibilityLabel("Panel transparency")
        action(transparency, #selector(changeTransparency))
        transparency.widthAnchor.constraint(equalToConstant: 108).isActive = true
        addRow(row([label("Panel transparency"), spacer(), transparency], height: 24, inset: 0),
               to: settings, inset: 30)

        configureButton(fen, title: "Paste FEN position", symbol: "clipboard", selector: #selector(pastePosition))
        configureButton(manual, title: "Select board area", symbol: "viewfinder", selector: #selector(selectBoard))
        configureButton(automatic, title: "Detect board automatically", symbol: "magnifyingglass", selector: #selector(useAutomatic))
        let actionsDivider = separator()
        let advanced = vertical([actionsDivider, fen, manual, automatic], spacing: 5)
        for view in advanced.arrangedSubviews {
            view.widthAnchor.constraint(equalToConstant: Self.width - 30).isActive = true
        }
        self.advanced = advanced
        addRow(advanced, to: settings, inset: 30)
    }

    private func configureLevelPicker() {
        prepareStack(levelPicker, vertical: true)
        levelPicker.spacing = 9
        levelPicker.edgeInsets = NSEdgeInsets(top: 12, left: 15, bottom: 14, right: 15)
        let width = Self.width - 30
        addRow(label("Skill level", size: 14, weight: .semibold), to: levelPicker, inset: 30)

        let columns = 3
        let rows = stride(from: 0, to: levelOptions.count, by: columns).map { start in
            Array(levelOptions[start..<start + columns]) as [NSView]
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 5
        grid.columnSpacing = 5
        grid.xPlacement = .fill
        grid.yPlacement = .fill
        for column in 0..<grid.numberOfColumns {
            grid.column(at: column).width = (width - 2 * grid.columnSpacing) / CGFloat(columns)
        }
        for row in 0..<grid.numberOfRows { grid.row(at: row).height = 33 }
        grid.setAccessibilityLabel("Stockfish skill levels")
        addRow(grid, to: levelPicker, inset: 30)
        for option in levelOptions { action(option, #selector(selectLevel(_:))) }
        addRow(levelPicker, to: stack)
    }

    private func pinStack() {
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    private func addRow(_ row: NSView, to stack: NSStackView, inset: CGFloat = 0) {
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalToConstant: Self.width - inset).isActive = true
    }

    private func prepareStack(_ stack: NSStackView, vertical: Bool) {
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.distribution = .fill
        stack.spacing = 0
        stack.detachesHiddenViews = true
    }

    private func vertical(_ views: [NSView], spacing: CGFloat,
                          alignment: NSLayoutConstraint.Attribute = .leading) -> NSStackView {
        let stack = NSStackView(views: views)
        prepareStack(stack, vertical: true)
        stack.alignment = alignment
        stack.spacing = spacing
        return stack
    }

    private func row(_ views: [NSView], height: CGFloat? = nil, inset: CGFloat = 15) -> NSStackView {
        let stack = NSStackView(views: views)
        prepareStack(stack, vertical: false)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        stack.spacing = 9
        if let height { stack.heightAnchor.constraint(equalToConstant: height).isActive = true }
        return stack
    }

    private func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = .black
        return label
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    private func separator() -> NSBox {
        let box = NSBox()
        configureSeparator(box)
        return box
    }

    private func configureSeparator(_ box: NSBox) {
        box.boxType = .separator
        box.heightAnchor.constraint(equalToConstant: Self.dividerHeight).isActive = true
    }

    private func configureButton(_ button: PanelActionButton, title: String, symbol: String? = nil,
                                 selector: Selector) {
        button.title = title
        button.symbol = symbol
        action(button, selector)
    }

    private func action(_ control: NSControl, _ selector: Selector) {
        control.target = self
        control.action = selector
    }

    @objc private func toggleAnalysis() { model.analysisEnabled = analysisSwitch.state == .on }
    @objc private func toggleMenu() { model.toggleDisclosure(.settings) }
    @objc private func toggleLevels() { model.toggleDisclosure(.levels) }
    @objc private func selectLevel(_ option: PanelLevelOption) {
        if model.playLevel != option.level { model.playLevel = option.level }
        model.disclosure = nil
        if window?.firstResponder === option { window?.makeFirstResponder(levelButton) }
    }
    @objc private func changeHintStyle() { model.hintStyle = hintStyle.selectedSegment == 0 ? .squares : .arrows }
    @objc private func toggleEvaluation() { model.showEvaluation = showEvaluation.state == .on }
    @objc private func changeTransparency() { model.transparency = transparency.doubleValue }
    @objc private func allowCapture() { model.requestPermission() }
    @objc private func pastePosition() { model.pastePosition() }
    @objc private func selectBoard() { model.selectBoard() }
    @objc private func useAutomatic() { model.resumeAutomaticDetection() }
}

class PanelButton: NSButton {
    private var hoverTracking: NSTrackingArea?
    private(set) var hovered = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self)
        addTrackingArea(tracking)
        hoverTracking = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }
}

private final class PanelSlider: NSSlider {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class PanelHintStylePicker: NSSegmentedControl {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class PanelSwitch: PanelButton {
    var onColor = NSColor.black
    override var intrinsicContentSize: NSSize { NSSize(width: 38, height: 22) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setButtonType(.switch)
        title = ""
        isBordered = false
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: (bounds.width - 36) / 2, y: (bounds.height - 19) / 2, width: 36, height: 19)
        (state == .on ? onColor : NSColor(white: 0.76, alpha: 1)).setFill()
        NSBezierPath(roundedRect: track, xRadius: 9.5, yRadius: 9.5).fill()
        NSColor.white.setFill()
        let x = state == .on ? track.maxX - 17 : track.minX + 2
        NSBezierPath(ovalIn: NSRect(x: x, y: track.minY + 2, width: 15, height: 15)).fill()
    }
}
