// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Multi-Period Viewing Report (周 / 月 / 季 / 年) & AI Favorite Genre Taste Recommender

import CoreText
import MarcoIOSCore
import UIKit

private func viewingDuration(_ milliseconds: Int) -> String {
    let minutes = milliseconds / 60_000
    if minutes == 0 { return milliseconds > 0 ? "不足 1 分钟" : "0 分钟" }
    if minutes < 60 { return "\(minutes) 分钟" }
    let rest = minutes % 60
    return "\(minutes / 60) 小时" + (rest == 0 ? "" : " \(rest) 分钟")
}

private func viewingDurationNumericAndUnit(_ milliseconds: Int) -> (formatted: String, numeric: Double, suffix: String) {
    let minutes = milliseconds / 60_000
    if minutes == 0 {
        return milliseconds > 0 ? ("<1", 0.5, "分钟") : ("0", 0, "分钟")
    }
    if minutes < 60 {
        return ("\(minutes)", Double(minutes), "分钟")
    }
    let hours = Double(minutes) / 60.0
    if minutes % 60 == 0 {
        return ("\(minutes / 60)", hours, "小时")
    }
    return (String(format: "%.1f", hours), hours, "小时")
}

// MARK: - Interactive Cubic-Bézier Bar Chart (7 Days / 28–31 Days / 3 Months / 12 Months)

@MainActor
private final class ViewingPeriodBarChart: UIControl {
    private var values: [Int] = []
    private var labels: [String] = []
    private var periodKey: ViewingPeriodKey = .year(2026)
    private let accent = UIColor(red: 0.43, green: 0.94, blue: 0.84, alpha: 1)
    private var barLayers: [CAShapeLayer] = []
    private var labelLayers: [CATextLayer] = []
    private(set) var selection: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = "观影时长分布"
        let chartHeight = heightAnchor.constraint(equalToConstant: 118)
        chartHeight.priority = UILayoutPriority(999)
        chartHeight.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var summary: String {
        guard values.indices.contains(selection) else { return "" }
        let bucketTitle = periodKey.bucketSummaryLabel(at: selection)
        return "\(bucketTitle)  ·  \(viewingDuration(values[selection]))"
    }

    func configure(report: ViewingPeriodReport, animated: Bool) {
        let countChanged = values.count != report.buckets.count
        values = report.buckets
        labels = report.bucketLabels
        periodKey = report.key
        let peakIdx = values.firstIndex(of: values.max() ?? 0) ?? 0
        selection = min(max(0, peakIdx), max(0, values.count - 1))
        accessibilityValue = summary
        if countChanged {
            rebuildSublayers()
        }
        setNeedsLayout()
        layoutIfNeeded()
        updateBarPaths(animated: animated && !countChanged)
    }

    private func rebuildSublayers() {
        for l in barLayers { l.removeFromSuperlayer() }
        for t in labelLayers { t.removeFromSuperlayer() }
        barLayers.removeAll()
        labelLayers.removeAll()

        let scale = UIScreen.main.scale
        let uiFont = UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        let ctFont = CTFontCreateWithFontDescriptor(uiFont.fontDescriptor as CTFontDescriptor, 10, nil)
        for _ in values.indices {
            let bar = CAShapeLayer()
            layer.addSublayer(bar)
            barLayers.append(bar)

            let txt = CATextLayer()
            txt.contentsScale = max(scale, 2.0)
            txt.alignmentMode = .center
            txt.font = ctFont
            txt.fontSize = 10
            layer.addSublayer(txt)
            labelLayers.append(txt)
        }
    }

    private func select(_ index: Int) {
        guard !values.isEmpty else { return }
        let next = max(0, min(values.count - 1, index))
        guard next != selection else { return }
        selection = next
        MarcoHaptics.selection()
        accessibilityValue = summary
        updateBarPaths(animated: false)
        sendActions(for: .valueChanged)
    }

    override func accessibilityIncrement() { select(selection + 1) }
    override func accessibilityDecrement() { select(selection - 1) }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard !values.isEmpty else { return false }
        let x = touch.location(in: self).x
        select(Int(x * CGFloat(values.count) / max(1, bounds.width)))
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        beginTracking(touch, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if barLayers.count != values.count {
            rebuildSublayers()
        }
        updateBarPaths(animated: false)
    }

    private func updateBarPaths(animated: Bool) {
        guard bounds.width > 8, bounds.height > 28, !values.isEmpty, barLayers.count == values.count else { return }
        let count = values.count
        let step = bounds.width / CGFloat(count)
        let barW: CGFloat = count > 16 ? max(4.5, min(9.0, step * 0.62)) : min(26.0, step * 0.56)
        let peak = CGFloat(max(1, values.max() ?? 0))
        let maxBarH = bounds.height - 26
        let labelStride = count > 16 ? 5 : 1

        for (index, duration) in values.enumerated() {
            let mid = (CGFloat(index) + 0.5) * step
            let h = max(3.5, CGFloat(duration) / peak * maxBarH)
            let barRect = CGRect(x: mid - barW / 2, y: bounds.height - 22 - h, width: barW, height: h)
            let newPath = UIBezierPath(roundedRect: barRect, cornerRadius: min(5, barW / 2)).cgPath
            let selected = (index == selection)
            let fill = selected ? accent : UIColor.white.withAlphaComponent(duration > 0 ? 0.56 : 0.16)

            let barLayer = barLayers[index]
            if animated, !UIAccessibility.isReduceMotionEnabled, let oldPath = barLayer.path {
                let anim = CABasicAnimation(keyPath: "path")
                anim.fromValue = oldPath
                anim.toValue = newPath
                anim.duration = 0.30
                anim.timingFunction = MarcoMotion.snappyTimingFunction
                barLayer.add(anim, forKey: "barPath")
            }
            barLayer.path = newPath
            barLayer.fillColor = fill.cgColor

            let txt = labelLayers[index]
            let showLabel = selected || (index % labelStride == 0) || (index == count - 1 && count <= 14)
            txt.isHidden = !showLabel
            if showLabel, labels.indices.contains(index) {
                txt.string = labels[index]
                txt.foregroundColor = (selected ? accent : UIColor.white.withAlphaComponent(0.70)).cgColor
                txt.frame = CGRect(x: mid - 18, y: bounds.height - 16, width: 36, height: 14)
            }
        }
    }
}

// MARK: - Persistent Hero Card Cell (Rolling Numbers + Period Switcher + Chart + Copy Action)

@MainActor
private final class ViewingReportHeroCell: UITableViewCell {
    static let reuseIdentifier = "ViewingReportHeroCell"

    private let card = UIView()
    private let periodBar = MarcoGlassSegmentedBar(titles: ViewingReportGranularity.allCases.map(\.shortTitle))
    private let eyebrowLabel = UILabel()
    private let durationNumberView = MarcoRollingNumberView(
        font: MarcoTypography.monospacedDigits(size: 34, weight: .bold, textStyle: .largeTitle),
        suffixFont: UIFont.systemFont(ofSize: 15, weight: .semibold),
        textColor: .white,
        suffixColor: UIColor.white.withAlphaComponent(0.78)
    )
    private let worksNumberView = MarcoRollingNumberView(
        font: MarcoTypography.monospacedDigits(size: 16, weight: .bold, textStyle: .headline),
        suffixFont: UIFont.systemFont(ofSize: 11.5, weight: .medium),
        textColor: .white,
        suffixColor: UIColor.white.withAlphaComponent(0.72)
    )
    private let daysNumberView = MarcoRollingNumberView(
        font: MarcoTypography.monospacedDigits(size: 16, weight: .bold, textStyle: .headline),
        suffixFont: UIFont.systemFont(ofSize: 11.5, weight: .medium),
        textColor: .white,
        suffixColor: UIColor.white.withAlphaComponent(0.72)
    )
    private let kpiRow = UIStackView()
    private let chartView = ViewingPeriodBarChart()
    private let chartSummaryLabel = UILabel()
    private let chartHintLabel = UILabel()
    private let emptyHintLabel = UILabel()
    private let copyButton = MarcoAsyncActionPillButton(
        title: "复制报告摘要",
        symbol: "doc.on.doc",
        accent: UIColor(red: 0.43, green: 0.94, blue: 0.84, alpha: 1)
    )

    var onSelectGranularity: ((ViewingReportGranularity) -> Void)?
    var onCopySummary: (() -> String)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(red: 0.055, green: 0.115, blue: 0.20, alpha: 1)
        card.applyContinuousCorners(20)
        card.applyHairlineBorder(color: UIColor.white.withAlphaComponent(0.14))
        contentView.addSubview(card)

        periodBar.overrideUserInterfaceStyle = .dark
        periodBar.addTarget(self, action: #selector(handlePeriodChanged), for: .valueChanged)

        let mint = UIColor(red: 0.43, green: 0.94, blue: 0.84, alpha: 1)
        eyebrowLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        eyebrowLabel.textColor = mint
        eyebrowLabel.numberOfLines = 1

        let heroTopRow = UIStackView(arrangedSubviews: [durationNumberView, UIView(), copyButton])
        heroTopRow.axis = .horizontal
        heroTopRow.alignment = .center
        heroTopRow.spacing = 10

        func makeKpiPill(numberView: MarcoRollingNumberView, caption: String) -> UIView {
            let pill = UIView()
            pill.backgroundColor = UIColor.white.withAlphaComponent(0.08)
            pill.applyContinuousCorners(12)
            let cap = UILabel()
            cap.text = caption
            cap.font = UIFont.systemFont(ofSize: 11.5, weight: .medium)
            cap.textColor = UIColor.white.withAlphaComponent(0.68)
            let vStack = UIStackView(arrangedSubviews: [numberView, cap])
            vStack.translatesAutoresizingMaskIntoConstraints = false
            vStack.axis = .vertical
            vStack.spacing = 2
            vStack.alignment = .leading
            pill.addSubview(vStack)
            NSLayoutConstraint.activate([
                vStack.topAnchor.constraint(equalTo: pill.topAnchor, constant: 9),
                vStack.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -9),
                vStack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 12),
                vStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -12),
            ])
            return pill
        }

        kpiRow.axis = .horizontal
        kpiRow.spacing = 10
        kpiRow.distribution = .fillEqually
        kpiRow.addArrangedSubview(makeKpiPill(numberView: worksNumberView, caption: "累计观看作品"))
        kpiRow.addArrangedSubview(makeKpiPill(numberView: daysNumberView, caption: "活跃观影天数"))

        chartSummaryLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
        chartSummaryLabel.textColor = mint

        chartHintLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .regular)
        chartHintLabel.textColor = UIColor.white.withAlphaComponent(0.66)

        emptyHintLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .regular)
        emptyHintLabel.textColor = UIColor.white.withAlphaComponent(0.82)
        emptyHintLabel.numberOfLines = 0
        emptyHintLabel.text = "当前周期暂无实际播放时长记录。播放任意公开影片后将按日自动沉淀统计（也可在下方通过近期观看与收藏直接体验 AI 类型分析与荐片）。"

        chartView.addTarget(self, action: #selector(handleChartScrub), for: .valueChanged)

        copyButton.onTap = { [weak self] in
            guard let self = self, let text = self.onCopySummary?(), !text.isEmpty else { return }
            UIPasteboard.general.string = text
            self.copyButton.flashCompleted(title: "已复制", symbol: "checkmark.circle.fill")
        }

        let stack = UIStackView(arrangedSubviews: [
            periodBar,
            eyebrowLabel,
            heroTopRow,
            kpiRow,
            chartView,
            chartSummaryLabel,
            chartHintLabel,
            emptyHintLabel,
        ])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(16, after: periodBar)
        stack.setCustomSpacing(6, after: eyebrowLabel)
        stack.setCustomSpacing(16, after: kpiRow)
        stack.setCustomSpacing(6, after: chartView)
        stack.setCustomSpacing(2, after: chartSummaryLabel)
        card.addSubview(stack)

        let cardBottom = card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4)
        cardBottom.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            cardBottom,

            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
        ])
    }

    func configure(report: ViewingPeriodReport, animated: Bool) {
        periodBar.setSelectedIndex(report.granularity.rawValue, animated: animated)
        eyebrowLabel.text = "\(report.periodLabel)  ·  \(report.bucketUnitHint)"
        let dur = viewingDurationNumericAndUnit(report.total)
        durationNumberView.setValue(dur.formatted, numericValue: dur.numeric, suffix: dur.suffix, animated: animated)
        worksNumberView.setValue("\(report.workCount)", numericValue: Double(report.workCount), suffix: "部", animated: animated)
        daysNumberView.setValue("\(report.activeDays)", numericValue: Double(report.activeDays), suffix: "天", animated: animated)

        let hasData = report.total > 0
        chartView.isHidden = !hasData
        chartSummaryLabel.isHidden = !hasData
        chartHintLabel.isHidden = !hasData
        emptyHintLabel.isHidden = hasData

        if hasData {
            chartView.configure(report: report, animated: animated)
            chartSummaryLabel.text = chartView.summary
            chartHintLabel.text = report.granularity.tapChartHint
        }
    }

    @objc private func handlePeriodChanged() {
        guard let next = ViewingReportGranularity(rawValue: periodBar.selectedIndex) else { return }
        onSelectGranularity?(next)
    }

    @objc private func handleChartScrub() {
        chartSummaryLabel.text = chartView.summary
    }
}

// MARK: - AI Taste Portrait & Genre Recommendation Header Cell

@MainActor
private final class ViewingReportAiHeaderCell: UITableViewCell {
    static let reuseIdentifier = "ViewingReportAiHeaderCell"

    private let iconBadge = MarcoGradientSquircleView(cornerRadius: 10, iconSize: 18)
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let actionButton = MarcoAsyncActionPillButton(
        title: "AI 分析荐片",
        symbol: "sparkles",
        accent: UIColor(red: 0.56, green: 0.36, blue: 0.94, alpha: 1)
    )
    private let genreChipsStack = UIStackView()
    private let summaryLabel = UILabel()

    var onActionTapped: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        selectionStyle = .none
        backgroundColor = MarcoColors.cardSurface
        accessibilityIdentifier = "marco.viewing.ai_card"

        let purpleStart = UIColor(red: 0.58, green: 0.36, blue: 0.96, alpha: 1)
        let purpleEnd = UIColor(red: 0.36, green: 0.24, blue: 0.82, alpha: 1)
        iconBadge.configure(
            colorStart: purpleStart,
            colorEnd: purpleEnd,
            image: MarcoSymbols.image("sparkles", pointSize: 16, weight: .bold, hierarchicalColor: .white),
            iconSize: 18,
            cornerRadius: 10
        )
        iconBadge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconBadge.widthAnchor.constraint(equalToConstant: 36),
            iconBadge.heightAnchor.constraint(equalToConstant: 36),
        ])

        titleLabel.font = MarcoTypography.cardTitle
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.text = "AI 最爱类型总结与智能荐片"

        statusLabel.font = MarcoTypography.caption
        statusLabel.textColor = MarcoColors.secondaryText
        statusLabel.numberOfLines = 1

        let titleCol = UIStackView(arrangedSubviews: [titleLabel, statusLabel])
        titleCol.axis = .vertical
        titleCol.spacing = 2
        titleCol.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let topRow = UIStackView(arrangedSubviews: [iconBadge, titleCol, actionButton])
        topRow.axis = .horizontal
        topRow.spacing = 10
        topRow.alignment = .center
        actionButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        actionButton.setContentHuggingPriority(.required, for: .horizontal)

        genreChipsStack.axis = .horizontal
        genreChipsStack.spacing = 6
        genreChipsStack.alignment = .center
        genreChipsStack.distribution = .fill
        genreChipsStack.isHidden = true

        summaryLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .regular)
        summaryLabel.textColor = MarcoColors.secondaryText
        summaryLabel.numberOfLines = 0

        actionButton.onTap = { [weak self] in
            self?.onActionTapped?()
        }

        let root = UIStackView(arrangedSubviews: [topRow, genreChipsStack, summaryLabel])
        root.translatesAutoresizingMaskIntoConstraints = false
        root.axis = .vertical
        root.spacing = 10
        contentView.addSubview(root)

        let rootBottom = root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14)
        rootBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            rootBottom,
        ])
    }

    func configure(
        isUnlocked: Bool,
        isConfigured: Bool,
        isAiEnabled: Bool,
        isLoading: Bool,
        insight: AiService.ViewingReportInsight?,
        errorText: String?
    ) {
        let purple = UIColor(red: 0.56, green: 0.36, blue: 0.94, alpha: 1)
        for v in genreChipsStack.arrangedSubviews {
            genreChipsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        if !isUnlocked || !isConfigured {
            statusLabel.text = !isUnlocked ? "解锁 AI 实验室并接入模型后可用" : "尚未填入 API Key 或 OAuth 授权"
            actionButton.updateIdleContent(title: "接入 AI 配置", symbol: "slider.horizontal.3", accent: MarcoColors.accentTint)
            genreChipsStack.isHidden = true
            summaryLabel.text = "接入 AI 模型配置后，可一键总结周 / 月 / 季 / 年观影报告、深度剖析你最爱的影视类型，并生成可直达播放的定制片单。"
            return
        }

        if !isAiEnabled {
            statusLabel.text = "AI 观影总开关当前已关闭"
            actionButton.updateIdleContent(title: "启用 AI 能力", symbol: "switch.2", accent: MarcoColors.accentTint)
            genreChipsStack.isHidden = true
            summaryLabel.text = "您已完成模型配置，前往开启「启用 AI 观影能力」开关后即可总结当前报告并智能荐片。"
            return
        }

        statusLabel.text = insight == nil ? "结合当前周期报告、观看记录与收藏深度分析" : "AI 已完成最爱类型画像与定制荐片"
        if isLoading {
            actionButton.setLoading(true, loadingTitle: "分析中…")
        } else {
            actionButton.updateIdleContent(
                title: insight == nil ? "总结并荐片" : "重新分析",
                symbol: "sparkles",
                accent: purple
            )
        }

        if let errorText = errorText, !errorText.isEmpty {
            genreChipsStack.isHidden = true
            summaryLabel.text = "AI 分析未能完成：\(errorText)"
            return
        }

        if let insight = insight {
            if !insight.favoriteGenres.isEmpty {
                for genre in insight.favoriteGenres.prefix(4) {
                    let pill = UILabel()
                    pill.text = "  # \(genre)  "
                    pill.font = UIFont.systemFont(ofSize: 11.5, weight: .semibold)
                    pill.textColor = purple
                    pill.backgroundColor = purple.withAlphaComponent(0.13)
                    pill.lineBreakMode = .byTruncatingTail
                    pill.applyContinuousCorners(8)
                    pill.setContentHuggingPriority(.required, for: .horizontal)
                    pill.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
                    genreChipsStack.addArrangedSubview(pill)
                }
                let spacer = UIView()
                spacer.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
                spacer.setContentCompressionResistancePriority(.fittingSizeLevel, for: .horizontal)
                genreChipsStack.addArrangedSubview(spacer)
                genreChipsStack.isHidden = false
            } else {
                genreChipsStack.isHidden = true
            }
            summaryLabel.text = "\(insight.reportSummary)\n\n💡 类型偏好：\(insight.genreAnalysis)"
        } else {
            genreChipsStack.isHidden = true
            summaryLabel.text = "轻点右上角「总结并荐片」，AI 将综合当前周期报告统计与收藏历史，提炼你最爱的影视类型并推荐高契合度好片。"
        }
    }
}

// MARK: - Multi-Period Viewing Report View Controller ("观影报告")

@MainActor
public final class ViewingYearViewController: UITableViewController {
    private let store: AppStateStore
    private var granularity: ViewingReportGranularity
    private var selectedKey: ViewingPeriodKey
    private var availableKeys: [ViewingPeriodKey] = []
    private var report: ViewingPeriodReport?
    private var groups: [(String, [ViewingYear.Rank])] = []
    private var loadTask: Task<Void, Never>?

    private var aiInsightByPeriod: [ViewingPeriodKey: AiService.ViewingReportInsight] = [:]
    private var aiErrorText: String?
    private var isAnalyzingAi: Bool = false
    private var aiTask: Task<Void, Never>?
    private var shouldAutoRunAiOnce: Bool
    private var hasAnimatedPeriodSwitch: Bool = false

    public init(
        store: AppStateStore = .shared,
        initialGranularity: ViewingReportGranularity = .year,
        autoRunAiAnalysis: Bool = false
    ) {
        self.store = store
        self.granularity = initialGranularity
        self.selectedKey = ViewingPeriodKey.current(for: initialGranularity)
        self.shouldAutoRunAiOnce = autoRunAiAnalysis
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        loadTask?.cancel()
        aiTask?.cancel()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "观影报告"
        navigationItem.largeTitleDisplayMode = .never
        tableView.accessibilityIdentifier = "marco.viewing.year"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 76
        tableView.register(ViewingReportHeroCell.self, forCellReuseIdentifier: ViewingReportHeroCell.reuseIdentifier)
        tableView.register(ViewingReportAiHeaderCell.self, forCellReuseIdentifier: ViewingReportAiHeaderCell.reuseIdentifier)
        for name in [Notification.Name.marcoPrivacyDidChange, .marcoStateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(reload), name: name, object: nil)
        }
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        reload()
    }

    private func switchGranularity(_ next: ViewingReportGranularity) {
        guard next != granularity else { return }
        aiTask?.cancel()
        aiTask = nil
        isAnalyzingAi = false
        granularity = next
        selectedKey = ViewingPeriodKey.current(for: next)
        aiErrorText = nil
        hasAnimatedPeriodSwitch = true
        reload()
    }

    @objc private func reload() {
        loadTask?.cancel()
        guard !store.isPrivacySpaceUnlocked else {
            aiTask?.cancel()
            aiTask = nil
            isAnalyzingAi = false
            aiErrorText = nil
            aiInsightByPeriod.removeAll()
            report = nil
            groups = []
            navigationItem.rightBarButtonItem = nil
            tableView.reloadData()
            if let nav = navigationController {
                if nav.topViewController === self {
                    nav.popViewController(animated: false)
                } else if nav.viewControllers.contains(where: { $0 === self }) {
                    nav.setViewControllers(nav.viewControllers.filter { $0 !== self }, animated: false)
                }
            }
            return
        }

        let storage = store.storage
        let config = store.config
        let targetGranularity = granularity
        let requestedKey = selectedKey

        loadTask = Task { [weak self] in
            let (periods, computed) = await Task.detached(priority: .userInitiated) {
                let journal = storage.visibleViewingJournal(for: config)
                let periods = journal.availablePeriods(for: targetGranularity)
                let resolvedKey = periods.contains(requestedKey)
                    ? requestedKey
                    : (periods.first ?? ViewingPeriodKey.current(for: targetGranularity))
                return (periods, journal.report(for: resolvedKey))
            }.value
            guard !Task.isCancelled, let self, !self.store.isPrivacySpaceUnlocked else { return }
            self.availableKeys = periods
            self.selectedKey = computed.key
            self.report = computed
            self.groups = computed.total == 0 ? [] : [
                ("偏好类型", computed.genres),
                ("常看演员", computed.actors),
                ("常看导演", computed.directors),
            ]
            self.rebuildPeriodNavigationMenu()
            self.tableView.reloadData()

            if self.shouldAutoRunAiOnce {
                self.shouldAutoRunAiOnce = false
                if self.store.isAiLabUnlocked && self.store.hasUsableAiCredentials() && self.store.storage.aiConfig().enabled {
                    self.runAiGenreAnalysisAndRecommend()
                }
            }
        }
    }

    private func rebuildPeriodNavigationMenu() {
        guard let currentReport = report else {
            navigationItem.rightBarButtonItem = nil
            return
        }
        let actions = availableKeys.map { key in
            let tempTitle = (key == currentReport.key) ? currentReport.menuTitle : key.menuTitle()
            return UIAction(title: tempTitle, state: key == currentReport.key ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                self.aiTask?.cancel()
                self.aiTask = nil
                self.isAnalyzingAi = false
                self.selectedKey = key
                self.aiErrorText = nil
                self.hasAnimatedPeriodSwitch = true
                self.reload()
            }
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: currentReport.menuTitle,
            image: MarcoSymbols.image("calendar", pointSize: 14, weight: .semibold),
            primaryAction: nil,
            menu: UIMenu(title: "选择\(granularity.shortTitle)周期", children: actions)
        )
    }

    private func composeShareableSummaryText() -> String {
        guard let r = report else { return "" }
        var lines = [
            "🎬 Marco Movie · \(r.periodLabel)观影报告",
            "• 累计时长：\(viewingDuration(r.total))",
            "• 观看作品：\(r.workCount) 部 · 活跃 \(r.activeDays) 天",
        ]
        let topG = r.genres.prefix(3).map(\.name)
        if !topG.isEmpty {
            lines.append("• 最爱类型：\(topG.joined(separator: " / "))")
        }
        if let ai = aiInsightByPeriod[r.key] {
            if !ai.favoriteGenres.isEmpty && topG.isEmpty {
                lines.append("• AI 类型画像：\(ai.favoriteGenres.joined(separator: " / "))")
            }
            lines.append("• AI 总结：\(ai.reportSummary)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - AI Taste Summary & Genre Recommendations

    private func handleAiCardActionTapped() {
        guard !store.isPrivacySpaceUnlocked else { return }
        if !store.isAiLabUnlocked || !store.hasUsableAiCredentials() {
            let aiSettings = AiLabSettingsViewController(store: store)
            navigationController?.pushViewController(aiSettings, animated: true)
            return
        }
        if !store.storage.aiConfig().enabled {
            let featuresVC = AiFeaturesSubpageViewController(store: store)
            navigationController?.pushViewController(featuresVC, animated: true)
            return
        }
        runAiGenreAnalysisAndRecommend()
    }

    private func runAiGenreAnalysisAndRecommend() {
        guard !isAnalyzingAi, let currentReport = report, !store.isPrivacySpaceUnlocked else { return }
        guard store.isAiLabUnlocked, store.hasUsableAiCredentials(), store.storage.aiConfig().enabled else { return }

        aiTask?.cancel()
        isAnalyzingAi = true
        aiErrorText = nil
        if tableView.numberOfSections > 1 {
            tableView.reloadSections(IndexSet(integer: 1), with: .none)
        }

        let targetKey = currentReport.key
        let periodLabel = currentReport.periodLabel
        let totalMinutes = currentReport.total / 60_000
        let workCount = currentReport.workCount
        let activeDays = currentReport.activeDays
        let topGenres = currentReport.genres.prefix(5).map(\.name)
        let topCreators = (currentReport.directors.prefix(3).map(\.name) + currentReport.actors.prefix(3).map(\.name))
        let historyTitles = store.visibleWatchHistory().prefix(16).map(\.title)
        let favoriteTitles = store.storage.visiblePublicFavorites(for: store.config)
            .prefix(16)
            .map(\.title)
        let catalogTitles = store.activeSiteHomeVideos.prefix(50).map(\.title)
        let aiService = store.aiService

        aiTask = Task { [weak self] in
            do {
                let insight = try await aiService.analyzeViewingReportAndRecommend(
                    periodLabel: periodLabel,
                    totalMinutes: totalMinutes,
                    workCount: max(workCount, historyTitles.count),
                    activeDays: activeDays,
                    topGenres: topGenres,
                    topCreators: topCreators,
                    recentHistoryTitles: Array(historyTitles),
                    favoriteTitles: Array(favoriteTitles),
                    availableCatalogTitles: Array(catalogTitles),
                    isPrivateSpace: false
                )
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self,
                          !self.store.isPrivacySpaceUnlocked,
                          self.report != nil,
                          self.tableView.numberOfSections > 1
                    else { return }
                    self.isAnalyzingAi = false
                    self.aiErrorText = nil
                    self.aiInsightByPeriod[targetKey] = insight
                    MarcoHaptics.success()
                    self.tableView.reloadSections(IndexSet(integer: 1), with: .fade)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                let msg = AiService.redactSecret(error.localizedDescription)
                await MainActor.run { [weak self] in
                    guard let self = self,
                          !self.store.isPrivacySpaceUnlocked,
                          self.report != nil,
                          self.tableView.numberOfSections > 1
                    else { return }
                    self.isAnalyzingAi = false
                    self.aiErrorText = msg
                    MarcoHaptics.warning()
                    self.tableView.reloadSections(IndexSet(integer: 1), with: .fade)
                }
            }
        }
    }

    private func openRecommendedPick(_ pick: AiCuratedPick) {
        let cleanedTarget = CanonicalTitleCleaner.clean(pick.title).lowercased()
        let rawTarget = pick.title.trimmingCharacters(in: CharacterSet(charactersIn: "《》 \t\r\n"))
        guard !rawTarget.isEmpty else { return }

        if let activeSite = store.activeSite,
           let matchedVideo = store.activeSiteHomeVideos.first(where: {
               $0.title == rawTarget || (!cleanedTarget.isEmpty && CanonicalTitleCleaner.clean($0.title).lowercased() == cleanedTarget)
           })
        {
            let detail = VideoDetailViewController(store: store, site: activeSite, video: matchedVideo, autoResumeHistory: nil)
            if presentingViewController != nil, let coordinator = marcoRootCoordinator {
                presentingViewController?.dismiss(animated: false)
                coordinator.currentActiveNavigationController()?.pushViewController(detail, animated: true)
            } else {
                navigationController?.pushViewController(detail, animated: true)
            }
            return
        }

        if let coordinator = marcoRootCoordinator {
            coordinator.openSearch(withQuery: rawTarget)
        } else {
            let searchVC = SearchViewController(store: store, initialQuery: rawTarget)
            navigationController?.pushViewController(searchVC, animated: true)
        }
    }

    // MARK: - UITableViewDataSource & UITableViewDelegate

    public override func numberOfSections(in tableView: UITableView) -> Int {
        report == nil ? 0 : (2 + groups.count)
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return 1
        case 1:
            let picksCount = (report.flatMap { aiInsightByPeriod[$0.key]?.picks.count }) ?? 0
            return 1 + picksCount
        default:
            let list = groups[section - 2].1
            return max(1, min(list.count, 5))
        }
    }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return nil
        case 1: return "AI 实验室 · 类型画像与荐片"
        default: return groups[section - 2].0
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let lastSection = 1 + groups.count
        guard section == lastSection else { return nil }
        return "仅统计本机公开观影记录中实际播放的时间，支持按周、月、季、年多维聚合；删除记录会同步移除对应统计。"
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0, let currentReport = report {
            let cell = tableView.dequeueReusableCell(
                withIdentifier: ViewingReportHeroCell.reuseIdentifier,
                for: indexPath
            ) as! ViewingReportHeroCell
            cell.configure(report: currentReport, animated: hasAnimatedPeriodSwitch)
            cell.onSelectGranularity = { [weak self] next in
                self?.switchGranularity(next)
            }
            cell.onCopySummary = { [weak self] in
                self?.composeShareableSummaryText() ?? ""
            }
            return cell
        }

        if indexPath.section == 1 {
            let currentInsight = report.flatMap { aiInsightByPeriod[$0.key] }
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(
                    withIdentifier: ViewingReportAiHeaderCell.reuseIdentifier,
                    for: indexPath
                ) as! ViewingReportAiHeaderCell
                cell.configure(
                    isUnlocked: store.isAiLabUnlocked,
                    isConfigured: store.hasUsableAiCredentials(),
                    isAiEnabled: store.storage.aiConfig().enabled,
                    isLoading: isAnalyzingAi,
                    insight: currentInsight,
                    errorText: aiErrorText
                )
                cell.onActionTapped = { [weak self] in
                    self?.handleAiCardActionTapped()
                }
                return cell
            }

            let pickIdx = indexPath.row - 1
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "ViewingReportAiPickCell")
            cell.backgroundColor = MarcoColors.cardSurface
            cell.accessoryType = .disclosureIndicator
            if let picks = currentInsight?.picks, picks.indices.contains(pickIdx) {
                let pick = picks[pickIdx]
                let yearPart = pick.year.isEmpty ? "" : " (\(pick.year))"
                let tagPart = pick.moodTag.isEmpty ? "" : "  ·  \(pick.moodTag)"
                cell.textLabel?.text = "《\(pick.title)》\(yearPart)\(tagPart)"
                cell.textLabel?.font = MarcoTypography.cardTitle
                cell.textLabel?.textColor = MarcoColors.primaryText
                cell.textLabel?.numberOfLines = 1
                cell.detailTextLabel?.text = pick.reason.isEmpty ? "契合你的最爱类型偏好，轻点立即检索片源播放" : pick.reason
                cell.detailTextLabel?.font = MarcoTypography.caption
                cell.detailTextLabel?.textColor = MarcoColors.secondaryText
                cell.detailTextLabel?.numberOfLines = 2
                cell.imageView?.image = MarcoSymbols.image(
                    "film.fill",
                    pointSize: 17,
                    weight: .semibold,
                    hierarchicalColor: UIColor(red: 0.56, green: 0.36, blue: 0.94, alpha: 1)
                )
            }
            return cell
        }

        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "ViewingReportRankCell")
        cell.selectionStyle = .none
        cell.backgroundColor = MarcoColors.cardSurface
        let list = groups[indexPath.section - 2].1
        guard list.indices.contains(indexPath.row) else {
            cell.textLabel?.text = "已看作品暂无相关资料"
            cell.textLabel?.textColor = MarcoColors.secondaryText
            return cell
        }
        let rank = list[indexPath.row]
        let peakMs = max(1, list.first?.milliseconds ?? 1)
        let pct = Int((Double(rank.milliseconds) / Double(peakMs) * 100.0).rounded())
        cell.textLabel?.text = String(format: "%02d   ", indexPath.row + 1) + rank.name
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .headline)
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
        cell.detailTextLabel?.text = "\(rank.works) 部作品  ·  \(viewingDuration(rank.milliseconds))（热度 \(pct)%）"
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText
        cell.detailTextLabel?.numberOfLines = 0
        cell.imageView?.image = UIImage(systemName: indexPath.row == 0 ? "star.fill" : "star")
        cell.imageView?.tintColor = indexPath.row == 0 ? .systemOrange : .tertiaryLabel
        return cell
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, indexPath.row > 0,
              let key = report?.key,
              let picks = aiInsightByPeriod[key]?.picks,
              picks.indices.contains(indexPath.row - 1)
        else { return }
        MarcoHaptics.selection()
        openRecommendedPick(picks[indexPath.row - 1])
    }
}
