// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Android-Mobile Parity 3D CoverFlow Gallery & 4-Mode Switchable Collection Views

import MarcoIOSCore
import UIKit

// MARK: - Collection Layout Modes (Matches Android Mobile 0..3 Encoding & Pill Order)

public enum LibraryCollectionLayoutMode: Int, CaseIterable, Sendable {
    /// 1-col (2-col wide) Collectible Postcards on Favorites / Rich Cinema Progress Cards on History.
    case cards = 0
    /// Apple Wallet-style overlapping pinchable card stack with lifted card preview sheet.
    case stack = 1
    /// Responsive 3..7 column portrait poster wall.
    case grid = 2
    /// Grouped compact detail list rows with inset dividers.
    case rows = 3

    /// Exact 4-pill visual order in the section header capsule switcher.
    public static let switcherOrder: [LibraryCollectionLayoutMode] = [.cards, .rows, .grid, .stack]

    public var symbolName: String {
        switch self {
        case .cards: return "rectangle.grid.1x2"
        case .rows: return "list.bullet"
        case .grid: return "square.grid.3x2"
        case .stack: return "rectangle.stack"
        }
    }

    public var accessibilityTitle: String {
        switch self {
        case .cards: return "逐行卡片"
        case .rows: return "详列清单"
        case .grid: return "海报墙"
        case .stack: return "卡片堆叠"
        }
    }

    public static func fromStored(_ raw: Int) -> LibraryCollectionLayoutMode {
        LibraryCollectionLayoutMode(rawValue: raw) ?? .cards
    }
}

// MARK: - Shared Formatting & Color Extraction Helpers

@MainActor
internal enum LibraryHubFormatters {
    static let favoriteHeartColor = UIColor(red: 1.0, green: 0.302, blue: 0.427, alpha: 1.0) // #FF4D6D
    static let historyCompleteColor = UIColor(red: 0.376, green: 0.647, blue: 0.980, alpha: 1.0) // #60A5FA
    static let historyWatchingColor = UIColor(red: 0.361, green: 0.788, blue: 0.376, alpha: 1.0) // #5CC960

    private static let ambientColorCache = NSCache<NSString, UIColor>()

    static func relativeTimeAgo(_ updatedMs: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> String {
        guard updatedMs > 0 else { return "最近" }
        let diffSec = max(0, (nowMs - updatedMs) / 1000)
        if diffSec < 90 { return "刚刚" }
        let mins = diffSec / 60
        if mins < 60 { return "\(mins) 分钟前" }
        let hours = mins / 60
        if hours < 24 { return "\(hours) 小时前" }
        let days = hours / 24
        if days == 1 { return "昨天" }
        if days < 7 { return "\(days) 天前" }
        let weeks = days / 7
        if weeks < 5 { return "\(weeks) 周前" }
        let months = max(1, days / 30)
        return "\(months) 个月前"
    }

    static func episodeLabel(for item: WatchHistoryItem) -> String {
        let trimmed = item.episode.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "第 \(item.index + 1) 集" : trimmed
    }

    static func clockString(_ ms: Int) -> String {
        let total = max(0, ms) / 1000
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func progressSummary(for item: WatchHistoryItem) -> String {
        if item.complete {
            return "100%  ·  已看完"
        }
        if item.duration > 0 && item.position > 0 {
            let pct = max(1, min(99, Int((item.progressFraction * 100).rounded())))
            let remainMin = max(1, (max(0, item.duration - item.position) + 59_999) / 60_000)
            return "\(pct)%  ·  还剩 \(remainMin) 分钟"
        }
        if item.position > 0 {
            return "已看 \(clockString(item.position))"
        }
        return "刚刚开始"
    }

    static func compactRowProgressText(for item: WatchHistoryItem) -> String {
        let ep = episodeLabel(for: item)
        if item.complete {
            return "\(ep)  ·  已看完"
        }
        if item.duration > 0 && item.position > 0 {
            let pct = max(1, min(99, Int((item.progressFraction * 100).rounded())))
            return "\(ep)  ·  \(pct)%"
        }
        if item.position > 0 {
            return "\(ep)  ·  \(clockString(item.position))"
        }
        return ep
    }

    static func postcardDateStamp(_ updatedMs: Int64) -> String {
        let date = updatedMs > 0
            ? Date(timeIntervalSince1970: TimeInterval(updatedMs) / 1000.0)
            : Date()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d.%02d.%02d", y, m, d)
    }

    static func dominantAmbientColor(for image: UIImage?, cacheKey: String, isFavorites: Bool) -> UIColor {
        let fallback = isFavorites
            ? UIColor(red: 0.34, green: 0.13, blue: 0.22, alpha: 1.0)
            : UIColor(red: 0.11, green: 0.22, blue: 0.38, alpha: 1.0)
        guard let cgImage = image?.cgImage else { return fallback }
        let nsKey = cacheKey as NSString
        if let cached = ambientColorCache.object(forKey: nsKey) {
            return cached
        }

        let sampleSide = 6
        var raw = [UInt8](repeating: 0, count: sampleSide * sampleSide * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: &raw,
            width: sampleSide,
            height: sampleSide,
            bitsPerComponent: 8,
            bytesPerRow: sampleSide * 4,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else {
            return fallback
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSide, height: sampleSide))

        var rSum: CGFloat = 0
        var gSum: CGFloat = 0
        var bSum: CGFloat = 0
        var wSum: CGFloat = 0
        for idx in stride(from: 0, to: raw.count, by: 4) {
            let r = CGFloat(raw[idx]) / 255.0
            let g = CGFloat(raw[idx + 1]) / 255.0
            let b = CGFloat(raw[idx + 2]) / 255.0
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let sat = maxC > 0.01 ? (maxC - minC) / maxC : 0
            let weight: CGFloat = 0.35 + sat * 1.65
            rSum += r * weight
            gSum += g * weight
            bSum += b * weight
            wSum += weight
        }
        guard wSum > 0.001 else { return fallback }
        var r = rSum / wSum
        var g = gSum / wSum
        var b = bSum / wSum
        // Clamp luminance into a pleasant atmospheric glow band.
        let lum = 0.299 * r + 0.587 * g + 0.114 * b
        if lum < 0.18 {
            let boost = 0.24 / max(lum, 0.04)
            r = min(0.85, r * boost)
            g = min(0.85, g * boost)
            b = min(0.90, b * boost)
        } else if lum > 0.72 {
            let damp = 0.65 / lum
            r *= damp
            g *= damp
            b *= damp
        }
        let resolved = UIColor(red: r, green: g, blue: b, alpha: 1.0)
        ambientColorCache.setObject(resolved, forKey: nsKey)
        return resolved
    }
}

// MARK: - Top Poster-Extracted Radial Ambient Backdrop

internal final class HubAmbientGlowBackdropView: UIView {
    private let radialLayer = CAGradientLayer()
    private var currentTint: UIColor = UIColor(red: 0.12, green: 0.20, blue: 0.34, alpha: 1.0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        radialLayer.type = .radial
        radialLayer.startPoint = CGPoint(x: 0.5, y: 0.14)
        radialLayer.endPoint = CGPoint(x: 1.18, y: 0.72)
        radialLayer.locations = [0.0, 0.48, 1.0]
        layer.addSublayer(radialLayer)
        applyTint(currentTint, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        radialLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(max(bounds.height, 420), 680))
        CATransaction.commit()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyTint(currentTint, animated: false)
        }
    }

    func applyTint(_ color: UIColor, animated: Bool) {
        currentTint = color
        let isDark = traitCollection.userInterfaceStyle != .light
        let peakAlpha: CGFloat = isDark ? 0.34 : 0.16
        let midAlpha: CGFloat = isDark ? 0.12 : 0.06
        let newColors: [CGColor] = [
            color.withAlphaComponent(peakAlpha).cgColor,
            color.withAlphaComponent(midAlpha).cgColor,
            color.withAlphaComponent(0.0).cgColor,
        ]
        if animated && !UIAccessibility.isReduceMotionEnabled {
            let anim = CABasicAnimation(keyPath: "colors")
            anim.fromValue = radialLayer.presentation()?.colors ?? radialLayer.colors
            anim.toValue = newColors
            anim.duration = 0.32
            anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            radialLayer.colors = newColors
            radialLayer.add(anim, forKey: "marco.hub.ambient")
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            radialLayer.colors = newColors
            CATransaction.commit()
        }
    }
}

// MARK: - CoverFlow Pose & Velocity Math (1:1 Android Mobile CoverFlowGalleryView)

internal struct HubCoverFlowCardPose: Equatable {
    let tx: CGFloat
    let ty: CGFloat
    let scale: CGFloat
    let rotationYRadians: CGFloat
    let dimVeilAlpha: CGFloat
    let reflectionAlpha: CGFloat
    let cardAlpha: CGFloat
    let zPosition: CGFloat
}

internal enum HubCoverFlowMetrics {
    static func cardDimensions(forWidth width: CGFloat) -> (cardW: CGFloat, cardH: CGFloat, reflH: CGFloat, wideStage: Bool) {
        let w = max(280, width)
        let wideStage = w >= 700
        let cardW: CGFloat
        if w < 330 {
            cardW = 148
        } else if w < 410 {
            cardW = 166
        } else if w < 560 {
            cardW = 178
        } else if w < 920 {
            cardW = 196
        } else {
            cardW = 212
        }
        let cardH = (cardW * 1.42).rounded()
        let reflH: CGFloat = wideStage ? 46 : 40
        return (cardW, cardH, reflH, wideStage)
    }

    static func stageHeight(forWidth width: CGFloat, isHistory: Bool, isEmpty: Bool) -> CGFloat {
        if isEmpty {
            return 222
        }
        let dims = cardDimensions(forWidth: width)
        let carouselH = dims.cardH + 5 + dims.reflH + 10
        let readoutBase: CGFloat = isHistory ? 196 : 154
        return carouselH + readoutBase
    }

    static func computePose(
        delta: CGFloat,
        cardW: CGFloat,
        wideStage: Bool,
        reduceMotion: Bool
    ) -> HubCoverFlowCardPose {
        let absD = abs(delta)
        let sideStep = cardW * (wideStage ? 0.72 : 0.63)
        let compress = 1.0 - (wideStage ? 0.08 : 0.12) * min(1.0, absD)
        let tx = delta * sideStep * compress
        let ty: CGFloat = reduceMotion ? 0 : (min(2.0, absD) * 7.0)
        let minScale: CGFloat = wideStage ? 0.68 : 0.72
        let scaleDrop = (wideStage ? 0.155 : 0.185) * min(1.0, absD) + 0.065 * max(0.0, absD - 1.0)
        let scale = max(minScale, 1.0 - scaleDrop)
        let maxRotDeg: CGFloat = 19.0
        let rawRotDeg = -delta * (wideStage ? 11.5 : 13.5)
        let clampedRotDeg = reduceMotion ? 0 : min(max(rawRotDeg, -maxRotDeg), maxRotDeg)
        let rotRad = clampedRotDeg * .pi / 180.0
        let dimVeilAlpha = min(0.58, absD * (wideStage ? 0.28 : 0.38))
        let reflAlpha = max(0.0, 1.0 - absD * (wideStage ? 0.72 : 0.88))
        let fadeThreshold: CGFloat = wideStage ? 2.15 : 1.35
        let cardAlpha = min(max(1.0 - max(0.0, absD - fadeThreshold) * 0.95, 0.0), 1.0)
        let zPos = (4.0 - min(4.0, absD)) * 10.0
        return HubCoverFlowCardPose(
            tx: tx,
            ty: ty,
            scale: scale,
            rotationYRadians: rotRad,
            dimVeilAlpha: dimVeilAlpha,
            reflectionAlpha: reflAlpha,
            cardAlpha: cardAlpha,
            zPosition: zPos
        )
    }

    static func resolveReleaseIndex(scrollPage: CGFloat, velocityX: CGFloat, itemCount: Int) -> Int {
        guard itemCount > 1 else { return 0 }
        let baseAnchor = Int(scrollPage.rounded())
        let target: Int
        if abs(velocityX) >= 420 {
            let step = min(3, max(1, Int((abs(velocityX) / 2100.0).rounded())))
            target = velocityX < 0 ? (baseAnchor + step) : (baseAnchor - step)
        } else {
            let projected = scrollPage - velocityX / 2400.0
            target = Int(projected.rounded())
        }
        return min(max(target, 0), itemCount - 1)
    }
}

// MARK: - CoverFlow Gallery Entry Descriptor

internal struct HubGalleryEntry: Equatable {
    let key: String
    let title: String
    let subtitle: String
    let metaLine: String
    let posterURL: String
    let headers: [String: String]
    let isPrivate: Bool
    let statusDotColor: UIColor
    let statusLeadText: String
    let statusTrailText: String
    let progressFraction: Double?
    let progressBarColor: UIColor
    let progressSummaryText: String
    let primaryButtonTitle: String
    let isFavorite: Bool
}

// MARK: - Pooled 3D CoverFlow Slot View (Card + Floor Mirror Reflection)

private final class HubCoverFlowSlotView: UIView {
    let cardContainer = UIView()
    let posterImageView = UIImageView()
    let dimVeilView = UIView()
    let reflectionContainer = UIView()
    let reflectionImageView = UIImageView()
    private let reflectionMaskLayer = CAGradientLayer()

    var boundIndex: Int = -1
    private var currentItemKey: String = ""
    private var imageToken: PosterImageLoadToken?
    private(set) var loadedRealImage: UIImage?
    var onRealImageLoaded: ((Int, UIImage) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false

        cardContainer.backgroundColor = UIColor(red: 0.102, green: 0.118, blue: 0.161, alpha: 1.0)
        cardContainer.applyContinuousCorners(18)
        cardContainer.layer.borderWidth = 0.9
        cardContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.21).cgColor
        cardContainer.layer.shadowColor = UIColor.black.cgColor
        cardContainer.layer.shadowOpacity = 0.36
        cardContainer.layer.shadowRadius = 16
        cardContainer.layer.shadowOffset = CGSize(width: 0, height: 10)
        addSubview(cardContainer)

        posterImageView.contentMode = .scaleAspectFill
        posterImageView.clipsToBounds = true
        posterImageView.applyContinuousCorners(18)
        cardContainer.addSubview(posterImageView)

        dimVeilView.backgroundColor = UIColor(red: 0.024, green: 0.031, blue: 0.051, alpha: 1.0)
        dimVeilView.alpha = 0
        dimVeilView.applyContinuousCorners(18)
        dimVeilView.isUserInteractionEnabled = false
        cardContainer.addSubview(dimVeilView)

        reflectionContainer.backgroundColor = .clear
        reflectionContainer.clipsToBounds = true
        reflectionContainer.isUserInteractionEnabled = false
        addSubview(reflectionContainer)

        reflectionImageView.contentMode = .scaleAspectFill
        reflectionImageView.clipsToBounds = true
        reflectionImageView.layer.contentsRect = CGRect(x: 0, y: 0.76, width: 1, height: 0.24)
        reflectionImageView.transform = CGAffineTransform(scaleX: 1, y: -1)
        reflectionImageView.applyContinuousCorners(14)
        reflectionContainer.addSubview(reflectionImageView)

        reflectionMaskLayer.colors = [
            UIColor.white.withAlphaComponent(0.26).cgColor,
            UIColor.white.withAlphaComponent(0.09).cgColor,
            UIColor.white.withAlphaComponent(0.0).cgColor,
        ]
        reflectionMaskLayer.locations = [0.0, 0.52, 1.0]
        reflectionMaskLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        reflectionMaskLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        reflectionContainer.layer.mask = reflectionMaskLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        imageToken?.cancel()
    }

    func applySlotGeometry(cardW: CGFloat, cardH: CGFloat, reflH: CGFloat) {
        let cardFrame = CGRect(x: 0, y: 0, width: cardW, height: cardH)
        if cardContainer.frame != cardFrame {
            cardContainer.frame = cardFrame
            posterImageView.frame = cardContainer.bounds
            dimVeilView.frame = cardContainer.bounds
            cardContainer.layer.shadowPath = UIBezierPath(roundedRect: cardContainer.bounds, cornerRadius: 18).cgPath
        }
        let reflFrame = CGRect(x: 0, y: cardH + 5, width: cardW, height: reflH)
        if reflectionContainer.frame != reflFrame {
            reflectionContainer.frame = reflFrame
            reflectionImageView.bounds = CGRect(x: 0, y: 0, width: cardW, height: reflH)
            reflectionImageView.center = CGPoint(x: cardW * 0.5, y: reflH * 0.5)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            reflectionMaskLayer.frame = reflectionContainer.bounds
            CATransaction.commit()
        }
    }

    func bind(index: Int, entry: HubGalleryEntry) {
        boundIndex = index
        let expectedKey = "\(entry.key)|\(entry.posterURL)|\(entry.isPrivate ? 1 : 0)"
        guard currentItemKey != expectedKey else { return }
        currentItemKey = expectedKey
        imageToken?.cancel()
        imageToken = nil
        loadedRealImage = nil

        if let cached = PosterImageLoader.shared.cachedImage(
            urlString: entry.posterURL,
            headers: entry.headers,
            isPrivate: entry.isPrivate,
            title: entry.title,
            maxPixelDimension: 540
        ) {
            loadedRealImage = cached
            setDisplayedImage(cached)
            onRealImageLoaded?(index, cached)
            return
        }

        let placeholder = PosterImageLoader.makeStudioPlaceholder(
            title: entry.title,
            subtitle: entry.subtitle,
            seed: entry.key,
            aspectRatio: 1.0 / 1.42,
            includeText: true
        )
        setDisplayedImage(placeholder)

        guard !entry.posterURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !entry.title.isEmpty else {
            return
        }
        let capturedIndex = index
        imageToken = PosterImageLoader.shared.loadImage(
            urlString: entry.posterURL,
            headers: entry.headers,
            isPrivate: entry.isPrivate,
            title: entry.title,
            maxPixelDimension: 540
        ) { [weak self] image in
            guard let self = self, self.currentItemKey == expectedKey, let image = image else { return }
            self.loadedRealImage = image
            self.setDisplayedImage(image)
            if self.boundIndex == capturedIndex {
                self.onRealImageLoaded?(capturedIndex, image)
            }
        }
    }

    func resetSlot() {
        boundIndex = -1
        currentItemKey = ""
        imageToken?.cancel()
        imageToken = nil
        loadedRealImage = nil
        isHidden = true
    }

    private func setDisplayedImage(_ image: UIImage?) {
        posterImageView.image = image
        reflectionImageView.image = image
    }
}

// MARK: - Virtualized 7-Slot 3D CoverFlow Carousel View

@MainActor
private final class CoverFlowDisplayLinkProxy: NSObject {
    weak var target: HubCoverFlowCarouselView?

    init(target: HubCoverFlowCarouselView) {
        self.target = target
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let target = target else {
            link.invalidate()
            return
        }
        target.handleSnapTick(link)
    }
}

internal final class HubCoverFlowCarouselView: UIView, UIGestureRecognizerDelegate {
    private static let poolSize = 7

    private var entries: [HubGalleryEntry] = []
    private var slots: [HubCoverFlowSlotView] = []
    private(set) var scrollPage: CGFloat = 0
    private(set) var focusedIndex: Int = 0

    private var panStartPage: CGFloat = 0
    private var snapTargetPage: CGFloat?
    private var displayLink: CADisplayLink?
    private var lastTickTimestamp: CFTimeInterval = 0

    var onFocusedIndexChanged: ((Int, UIImage?) -> Void)?
    var onActivateFocusedItem: ((Int, UIView?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false
        accessibilityIdentifier = "marco.library.hub_coverflow_carousel"

        for _ in 0..<Self.poolSize {
            let slot = HubCoverFlowSlotView()
            slot.isHidden = true
            slot.onRealImageLoaded = { [weak self] idx, img in
                guard let self = self, idx == self.focusedIndex else { return }
                self.onFocusedIndexChanged?(idx, img)
            }
            addSubview(slot)
            slots.append(slot)
        }

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            let target = snapTargetPage
            stopSnapAnimation()
            if let target = target {
                setScrollPageImmediate(target)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutVisibleSlots()
    }

    func configure(entries: [HubGalleryEntry], preferredIndex: Int?) {
        let previousFocusedKey: String? = (focusedIndex >= 0 && focusedIndex < self.entries.count)
            ? self.entries[focusedIndex].key
            : nil
        self.entries = entries
        stopSnapAnimation()

        guard !entries.isEmpty else {
            scrollPage = 0
            focusedIndex = 0
            for slot in slots { slot.resetSlot() }
            return
        }

        let resolvedIndex: Int
        if let explicit = preferredIndex, explicit >= 0, explicit < entries.count {
            resolvedIndex = explicit
        } else if let prevKey = previousFocusedKey,
                  let matched = entries.firstIndex(where: { $0.key == prevKey })
        {
            resolvedIndex = matched
        } else {
            resolvedIndex = min(max(focusedIndex, 0), entries.count - 1)
        }

        focusedIndex = resolvedIndex
        scrollPage = CGFloat(resolvedIndex)
        layoutVisibleSlots()
        notifyFocusedArtwork()
    }

    func animateToIndex(_ targetIndex: Int, animated: Bool = true) {
        guard !entries.isEmpty else { return }
        let clamped = min(max(targetIndex, 0), entries.count - 1)
        if !animated || UIAccessibility.isReduceMotionEnabled || window == nil {
            stopSnapAnimation()
            setScrollPageImmediate(CGFloat(clamped))
            return
        }
        startSnapAnimation(to: CGFloat(clamped))
    }

    func focusedZoomSourceView() -> UIView? {
        slots.first(where: { !$0.isHidden && $0.boundIndex == focusedIndex })?.cardContainer
    }

    // MARK: - Gesture Handling

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            guard entries.count > 1 else { return false }
            let v = pan.velocity(in: self)
            return abs(v.x) > abs(v.y) * 1.05
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard !entries.isEmpty else { return }
        let dims = HubCoverFlowMetrics.cardDimensions(forWidth: bounds.width)
        let dragUnit = max(96.0, dims.cardW * 0.72)

        switch pan.state {
        case .began:
            stopSnapAnimation()
            panStartPage = scrollPage

        case .changed:
            let dx = pan.translation(in: self).x
            var rawPage = panStartPage - dx / dragUnit
            let maxPage = CGFloat(max(0, entries.count - 1))
            if rawPage < 0 {
                rawPage *= 0.42
            } else if rawPage > maxPage {
                rawPage = maxPage + (rawPage - maxPage) * 0.42
            }
            updateScrollPage(rawPage, emitHapticOnCross: true)

        case .ended, .cancelled, .failed:
            let vx = pan.velocity(in: self).x
            let targetIdx = HubCoverFlowMetrics.resolveReleaseIndex(
                scrollPage: scrollPage,
                velocityX: vx,
                itemCount: entries.count
            )
            animateToIndex(targetIdx, animated: true)

        default:
            break
        }
    }

    @objc private func handleTap(_ tap: UITapGestureRecognizer) {
        guard !entries.isEmpty else { return }
        let loc = tap.location(in: self)
        let visibleSlots = slots
            .filter { !$0.isHidden && $0.boundIndex >= 0 && $0.boundIndex < entries.count }
            .sorted { $0.layer.zPosition > $1.layer.zPosition }

        for slot in visibleSlots {
            let localPt = slot.cardContainer.convert(loc, from: self)
            if slot.cardContainer.bounds.contains(localPt) {
                MarcoHaptics.selection()
                if slot.boundIndex == focusedIndex {
                    onActivateFocusedItem?(focusedIndex, slot.cardContainer)
                } else {
                    animateToIndex(slot.boundIndex, animated: true)
                }
                return
            }
        }
    }

    // MARK: - Spring Settling & Slot Virtualization

    private func setScrollPageImmediate(_ page: CGFloat) {
        let maxPage = CGFloat(max(0, entries.count - 1))
        updateScrollPage(min(max(page, 0), maxPage), emitHapticOnCross: false)
    }

    private func updateScrollPage(_ page: CGFloat, emitHapticOnCross: Bool) {
        scrollPage = page
        if !entries.isEmpty {
            let nextFocus = min(max(Int(page.rounded()), 0), entries.count - 1)
            if nextFocus != focusedIndex {
                focusedIndex = nextFocus
                if emitHapticOnCross {
                    MarcoHaptics.selection()
                }
                layoutVisibleSlots()
                notifyFocusedArtwork()
                return
            }
        }
        layoutVisibleSlots()
    }

    private func notifyFocusedArtwork() {
        guard focusedIndex >= 0, focusedIndex < entries.count else { return }
        let img = slots.first(where: { !$0.isHidden && $0.boundIndex == focusedIndex })?.loadedRealImage
        onFocusedIndexChanged?(focusedIndex, img)
    }

    private func startSnapAnimation(to target: CGFloat) {
        snapTargetPage = target
        lastTickTimestamp = 0
        if displayLink == nil {
            let proxy = CoverFlowDisplayLinkProxy(target: self)
            let link = CADisplayLink(target: proxy, selector: #selector(CoverFlowDisplayLinkProxy.tick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    private func stopSnapAnimation() {
        snapTargetPage = nil
        displayLink?.invalidate()
        displayLink = nil
        lastTickTimestamp = 0
    }

    fileprivate func handleSnapTick(_ link: CADisplayLink) {
        guard let target = snapTargetPage else {
            stopSnapAnimation()
            return
        }
        let dt: CGFloat
        if lastTickTimestamp > 0 {
            dt = CGFloat(min(max(link.timestamp - lastTickTimestamp, 1.0 / 240.0), 1.0 / 20.0))
        } else {
            dt = 1.0 / 60.0
        }
        lastTickTimestamp = link.timestamp

        let diff = target - scrollPage
        if abs(diff) < 0.004 {
            stopSnapAnimation()
            setScrollPageImmediate(target)
            return
        }
        let factor = 1.0 - exp(-15.0 * dt)
        updateScrollPage(scrollPage + diff * factor, emitHapticOnCross: true)
    }

    private func layoutVisibleSlots() {
        guard bounds.width > 10, bounds.height > 10, !entries.isEmpty else {
            for slot in slots { slot.isHidden = true }
            return
        }

        let dims = HubCoverFlowMetrics.cardDimensions(forWidth: bounds.width)
        let slotTotalH = dims.cardH + 5 + dims.reflH
        let centerIdx = min(max(Int(scrollPage.rounded()), 0), entries.count - 1)
        let radius = dims.wideStage ? 3 : 2
        let minIdx = max(0, centerIdx - radius)
        let maxIdx = min(entries.count - 1, centerIdx + radius)
        let wantedIndices = minIdx <= maxIdx ? Array(minIdx...maxIdx) : []
        let wantedSet = Set(wantedIndices)

        // Keep already-bound slots stable so images never flicker while panning.
        var assignedSlotByIndex: [Int: HubCoverFlowSlotView] = [:]
        var freeSlots: [HubCoverFlowSlotView] = []
        for slot in slots {
            if wantedSet.contains(slot.boundIndex), assignedSlotByIndex[slot.boundIndex] == nil {
                assignedSlotByIndex[slot.boundIndex] = slot
            } else {
                freeSlots.append(slot)
            }
        }

        for idx in wantedIndices where assignedSlotByIndex[idx] == nil {
            guard let slot = freeSlots.popLast() else { break }
            assignedSlotByIndex[idx] = slot
        }

        for unused in freeSlots {
            unused.resetSlot()
        }

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let stageMidX = bounds.midX
        let stageTopY: CGFloat = 4

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for idx in wantedIndices {
            guard let slot = assignedSlotByIndex[idx] else { continue }
            slot.isHidden = false
            slot.layer.transform = CATransform3DIdentity
            slot.bounds = CGRect(x: 0, y: 0, width: dims.cardW, height: slotTotalH)
            slot.center = CGPoint(x: stageMidX, y: stageTopY + slotTotalH * 0.5)
            slot.applySlotGeometry(cardW: dims.cardW, cardH: dims.cardH, reflH: dims.reflH)
            slot.bind(index: idx, entry: entries[idx])

            let delta = CGFloat(idx) - scrollPage
            let pose = HubCoverFlowMetrics.computePose(
                delta: delta,
                cardW: dims.cardW,
                wideStage: dims.wideStage,
                reduceMotion: reduceMotion
            )

            var t = CATransform3DIdentity
            if !reduceMotion {
                t.m34 = -1.0 / 600.0
            }
            t = CATransform3DTranslate(t, pose.tx, pose.ty, 0)
            t = CATransform3DScale(t, pose.scale, pose.scale, 1.0)
            if abs(pose.rotationYRadians) > 0.0005 {
                t = CATransform3DRotate(t, pose.rotationYRadians, 0, 1, 0)
            }
            slot.layer.transform = t
            slot.layer.zPosition = pose.zPosition
            slot.alpha = pose.cardAlpha
            slot.dimVeilView.alpha = pose.dimVeilAlpha
            slot.reflectionContainer.alpha = pose.reflectionAlpha
        }
        CATransaction.commit()
    }
}

// MARK: - Top CoverFlow Gallery + Readout Collection Cell (Section 0)

internal final class HubCoverFlowStageCell: UICollectionViewCell {
    static let reuseIdentifier = "HubCoverFlowStageCell"

    private let carouselView = HubCoverFlowCarouselView()
    private let readoutStack = UIStackView()

    private let statusRow = UIStackView()
    private let statusDot = UIView()
    private let statusLeadLabel = UILabel()
    private let statusTrailLabel = UILabel()

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    private let progressContainer = UIView()
    private let progressTrackView = UIView()
    private let progressFillView = UIView()
    private let progressSummaryLabel = UILabel()
    private var currentProgressFraction: CGFloat = 0

    private let actionRow = UIView()
    private let primaryCtaButton = UIButton(type: .system)
    private let secondaryCircleButton = UIButton(type: .system)

    private let pageDotsStack = UIStackView()
    private var dotButtons: [UIButton] = []
    private var dotWidthConstraints: [NSLayoutConstraint] = []

    // Empty state card inside the gallery stage (matches Android Mobile empty gallery card)
    private let emptyCard = UIView()
    private let emptyBadgeCircle = UIView()
    private let emptyBadgeIcon = UIImageView()
    private let emptyTitleLabel = UILabel()
    private let emptySubtitleLabel = UILabel()

    private var entries: [HubGalleryEntry] = []
    private var isFavoritesMode: Bool = true
    private var carouselHeightConstraint: NSLayoutConstraint?

    var onFocusedEntryChanged: ((Int, UIColor) -> Void)?
    var onPrimaryAction: ((Int, UIView?) -> Void)?
    var onSecondaryAction: ((Int) -> Void)?

    var focusedIndex: Int { carouselView.focusedIndex }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        contentView.backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false
        accessibilityIdentifier = "marco.library.hub_gallery_stage"

        carouselView.translatesAutoresizingMaskIntoConstraints = false
        carouselView.onFocusedIndexChanged = { [weak self] idx, img in
            self?.applyFocusedReadout(at: idx, loadedImage: img)
        }
        carouselView.onActivateFocusedItem = { [weak self] idx, srcView in
            self?.onPrimaryAction?(idx, srcView)
        }
        contentView.addSubview(carouselView)

        readoutStack.translatesAutoresizingMaskIntoConstraints = false
        readoutStack.axis = .vertical
        readoutStack.alignment = .center
        readoutStack.spacing = 5
        contentView.addSubview(readoutStack)

        statusRow.axis = .horizontal
        statusRow.alignment = .center
        statusRow.spacing = 6

        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.applyContinuousCorners(3.75)
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 7.5),
            statusDot.heightAnchor.constraint(equalToConstant: 7.5),
        ])

        statusLeadLabel.font = UIFont.systemFont(ofSize: 12.5, weight: .bold)
        statusTrailLabel.font = UIFont.systemFont(ofSize: 12.0, weight: .medium)
        statusTrailLabel.textColor = MarcoColors.secondaryText

        statusRow.addArrangedSubview(statusDot)
        statusRow.addArrangedSubview(statusLeadLabel)
        statusRow.addArrangedSubview(statusTrailLabel)
        readoutStack.addArrangedSubview(statusRow)

        titleLabel.font = UIFont.systemFont(ofSize: 21, weight: .bold)
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        readoutStack.addArrangedSubview(titleLabel)

        subtitleLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .medium)
        subtitleLabel.textColor = MarcoColors.secondaryText
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 1
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        readoutStack.addArrangedSubview(subtitleLabel)

        progressContainer.translatesAutoresizingMaskIntoConstraints = false
        progressTrackView.translatesAutoresizingMaskIntoConstraints = false
        progressTrackView.backgroundColor = MarcoColors.subtleFill
        progressTrackView.applyContinuousCorners(2.75)
        progressContainer.addSubview(progressTrackView)

        progressFillView.applyContinuousCorners(2.75)
        progressTrackView.addSubview(progressFillView)

        progressSummaryLabel.translatesAutoresizingMaskIntoConstraints = false
        progressSummaryLabel.font = MarcoTypography.monospacedDigits(size: 11.8, weight: .semibold, textStyle: .caption1)
        progressSummaryLabel.textColor = MarcoColors.secondaryText
        progressSummaryLabel.textAlignment = .center
        progressContainer.addSubview(progressSummaryLabel)

        NSLayoutConstraint.activate([
            progressTrackView.topAnchor.constraint(equalTo: progressContainer.topAnchor, constant: 4),
            progressTrackView.leadingAnchor.constraint(equalTo: progressContainer.leadingAnchor),
            progressTrackView.trailingAnchor.constraint(equalTo: progressContainer.trailingAnchor),
            progressTrackView.heightAnchor.constraint(equalToConstant: 5.5),

            progressSummaryLabel.topAnchor.constraint(equalTo: progressTrackView.bottomAnchor, constant: 5),
            progressSummaryLabel.leadingAnchor.constraint(equalTo: progressContainer.leadingAnchor),
            progressSummaryLabel.trailingAnchor.constraint(equalTo: progressContainer.trailingAnchor),
            progressSummaryLabel.bottomAnchor.constraint(equalTo: progressContainer.bottomAnchor),
        ])
        readoutStack.addArrangedSubview(progressContainer)
        readoutStack.setCustomSpacing(10, after: subtitleLabel)
        readoutStack.setCustomSpacing(10, after: progressContainer)

        actionRow.translatesAutoresizingMaskIntoConstraints = false
        primaryCtaButton.translatesAutoresizingMaskIntoConstraints = false
        primaryCtaButton.applyContinuousCorners(23)
        primaryCtaButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        primaryCtaButton.accessibilityIdentifier = "marco.library.hub_gallery_primary_cta"
        primaryCtaButton.addTarget(self, action: #selector(handlePrimaryTap), for: .touchUpInside)
        actionRow.addSubview(primaryCtaButton)

        secondaryCircleButton.translatesAutoresizingMaskIntoConstraints = false
        secondaryCircleButton.backgroundColor = MarcoColors.cardSurface
        secondaryCircleButton.applyContinuousCorners(23)
        secondaryCircleButton.applyHairlineBorder()
        secondaryCircleButton.accessibilityIdentifier = "marco.library.hub_gallery_secondary_cta"
        secondaryCircleButton.addTarget(self, action: #selector(handleSecondaryTap), for: .touchUpInside)
        actionRow.addSubview(secondaryCircleButton)

        NSLayoutConstraint.activate([
            actionRow.heightAnchor.constraint(equalToConstant: 46),
            secondaryCircleButton.trailingAnchor.constraint(equalTo: actionRow.trailingAnchor),
            secondaryCircleButton.centerYAnchor.constraint(equalTo: actionRow.centerYAnchor),
            secondaryCircleButton.widthAnchor.constraint(equalToConstant: 46),
            secondaryCircleButton.heightAnchor.constraint(equalToConstant: 46),

            primaryCtaButton.leadingAnchor.constraint(equalTo: actionRow.leadingAnchor),
            primaryCtaButton.trailingAnchor.constraint(equalTo: secondaryCircleButton.leadingAnchor, constant: -10),
            primaryCtaButton.centerYAnchor.constraint(equalTo: actionRow.centerYAnchor),
            primaryCtaButton.heightAnchor.constraint(equalToConstant: 46),
        ])
        readoutStack.addArrangedSubview(actionRow)
        readoutStack.setCustomSpacing(10, after: actionRow)

        pageDotsStack.axis = .horizontal
        pageDotsStack.alignment = .center
        pageDotsStack.spacing = 6
        for idx in 0..<7 {
            let dot = UIButton(type: .custom)
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.tag = idx
            dot.applyContinuousCorners(2.75)
            dot.addTarget(self, action: #selector(handleDotTapped(_:)), for: .touchUpInside)
            let wConstraint = dot.widthAnchor.constraint(equalToConstant: 5.5)
            NSLayoutConstraint.activate([
                wConstraint,
                dot.heightAnchor.constraint(equalToConstant: 5.5),
            ])
            dotButtons.append(dot)
            dotWidthConstraints.append(wConstraint)
            pageDotsStack.addArrangedSubview(dot)
        }
        readoutStack.addArrangedSubview(pageDotsStack)

        setupEmptyCard()

        let cHeight = carouselView.heightAnchor.constraint(equalToConstant: 300)
        cHeight.priority = UILayoutPriority(999)
        carouselHeightConstraint = cHeight

        let actionW = actionRow.widthAnchor.constraint(equalTo: readoutStack.widthAnchor)
        actionW.priority = .defaultHigh
        let progW = progressContainer.widthAnchor.constraint(equalTo: readoutStack.widthAnchor)
        progW.priority = .defaultHigh

        NSLayoutConstraint.activate([
            carouselView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            carouselView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            carouselView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            cHeight,

            readoutStack.topAnchor.constraint(equalTo: carouselView.bottomAnchor, constant: 6),
            readoutStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            readoutStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            titleLabel.widthAnchor.constraint(lessThanOrEqualTo: readoutStack.widthAnchor),
            subtitleLabel.widthAnchor.constraint(lessThanOrEqualTo: readoutStack.widthAnchor),
            actionRow.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            actionW,
            progressContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            progW,
        ])

        updatePrimaryButtonPalette()
    }

    private func setupEmptyCard() {
        emptyCard.translatesAutoresizingMaskIntoConstraints = false
        emptyCard.backgroundColor = MarcoColors.cardSurface
        emptyCard.applyContinuousCorners(20)
        emptyCard.applyHairlineBorder()
        emptyCard.isHidden = true
        contentView.addSubview(emptyCard)

        emptyBadgeCircle.translatesAutoresizingMaskIntoConstraints = false
        emptyBadgeCircle.applyContinuousCorners(24)
        emptyCard.addSubview(emptyBadgeCircle)

        emptyBadgeIcon.translatesAutoresizingMaskIntoConstraints = false
        emptyBadgeIcon.contentMode = .scaleAspectFit
        emptyBadgeCircle.addSubview(emptyBadgeIcon)

        emptyTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyTitleLabel.font = UIFont.systemFont(ofSize: 16.5, weight: .bold)
        emptyTitleLabel.textColor = MarcoColors.primaryText
        emptyTitleLabel.textAlignment = .center
        emptyCard.addSubview(emptyTitleLabel)

        emptySubtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        emptySubtitleLabel.font = UIFont.systemFont(ofSize: 12.5, weight: .regular)
        emptySubtitleLabel.textColor = MarcoColors.secondaryText
        emptySubtitleLabel.textAlignment = .center
        emptySubtitleLabel.numberOfLines = 2
        emptyCard.addSubview(emptySubtitleLabel)

        NSLayoutConstraint.activate([
            emptyCard.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            emptyCard.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            emptyCard.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            emptyCard.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),

            emptyBadgeCircle.topAnchor.constraint(equalTo: emptyCard.topAnchor, constant: 26),
            emptyBadgeCircle.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),
            emptyBadgeCircle.widthAnchor.constraint(equalToConstant: 48),
            emptyBadgeCircle.heightAnchor.constraint(equalToConstant: 48),

            emptyBadgeIcon.centerXAnchor.constraint(equalTo: emptyBadgeCircle.centerXAnchor),
            emptyBadgeIcon.centerYAnchor.constraint(equalTo: emptyBadgeCircle.centerYAnchor),
            emptyBadgeIcon.widthAnchor.constraint(equalToConstant: 22),
            emptyBadgeIcon.heightAnchor.constraint(equalToConstant: 22),

            emptyTitleLabel.topAnchor.constraint(equalTo: emptyBadgeCircle.bottomAnchor, constant: 12),
            emptyTitleLabel.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 20),
            emptyTitleLabel.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -20),

            emptySubtitleLabel.topAnchor.constraint(equalTo: emptyTitleLabel.bottomAnchor, constant: 6),
            emptySubtitleLabel.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 24),
            emptySubtitleLabel.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -24),
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let dims = HubCoverFlowMetrics.cardDimensions(forWidth: contentView.bounds.width)
        let targetH = dims.cardH + 5 + dims.reflH + 10
        if abs((carouselHeightConstraint?.constant ?? 0) - targetH) > 0.5 {
            carouselHeightConstraint?.constant = targetH
        }
        layoutProgressFill()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            updatePrimaryButtonPalette()
            emptyCard.applyHairlineBorder()
            secondaryCircleButton.applyHairlineBorder()
            updatePageDots(activeIndex: carouselView.focusedIndex, totalCount: entries.count)
        }
    }

    private func updatePrimaryButtonPalette() {
        let isDark = traitCollection.userInterfaceStyle != .light
        if isDark {
            primaryCtaButton.backgroundColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 1.0)
            primaryCtaButton.tintColor = UIColor(red: 0.039, green: 0.047, blue: 0.063, alpha: 1.0)
            primaryCtaButton.setTitleColor(UIColor(red: 0.039, green: 0.047, blue: 0.063, alpha: 1.0), for: .normal)
        } else {
            primaryCtaButton.backgroundColor = MarcoColors.accentTint
            primaryCtaButton.tintColor = .white
            primaryCtaButton.setTitleColor(.white, for: .normal)
        }
    }

    private func layoutProgressFill() {
        let b = progressTrackView.bounds
        guard !progressContainer.isHidden, b.width > 0, b.height > 0 else {
            progressFillView.frame = .zero
            return
        }
        let w = currentProgressFraction > 0 ? max(5.5, b.width * min(max(currentProgressFraction, 0), 1)) : 0
        progressFillView.frame = CGRect(x: 0, y: 0, width: w, height: b.height)
    }

    func configure(entries: [HubGalleryEntry], isFavorites: Bool, preferredIndex: Int?) {
        self.entries = entries
        self.isFavoritesMode = isFavorites

        if entries.isEmpty {
            carouselView.isHidden = true
            readoutStack.isHidden = true
            emptyCard.isHidden = false
            let tint = isFavorites ? LibraryHubFormatters.favoriteHeartColor : LibraryHubFormatters.historyCompleteColor
            emptyBadgeCircle.backgroundColor = tint.withAlphaComponent(0.16)
            emptyBadgeIcon.image = MarcoSymbols.image(
                isFavorites ? "heart.fill" : "clock.fill",
                pointSize: 21,
                weight: .semibold,
                hierarchicalColor: tint
            )
            emptyTitleLabel.text = isFavorites ? "暂无收藏作品" : "暂无播放历史"
            emptySubtitleLabel.text = isFavorites
                ? "遇到喜欢的作品点亮爱心，将以 3D 倒影画廊与专属明信片呈现"
                : "观看过的影片将以 3D 倒影画廊呈现在此，随时一键续播"
            carouselView.configure(entries: [], preferredIndex: nil)
            onFocusedEntryChanged?(0, UIColor(red: 0.11, green: 0.16, blue: 0.26, alpha: 1.0))
            return
        }

        emptyCard.isHidden = true
        carouselView.isHidden = false
        readoutStack.isHidden = false
        carouselView.configure(entries: entries, preferredIndex: preferredIndex)
    }

    func selectGalleryIndex(_ index: Int, animated: Bool) {
        carouselView.animateToIndex(index, animated: animated)
    }

    private func applyFocusedReadout(at index: Int, loadedImage: UIImage?) {
        guard index >= 0, index < entries.count else { return }
        let entry = entries[index]
        statusDot.backgroundColor = entry.statusDotColor
        statusLeadLabel.text = entry.statusLeadText
        statusLeadLabel.textColor = entry.statusDotColor
        statusTrailLabel.text = entry.statusTrailText.isEmpty ? "" : "·  \(entry.statusTrailText)"
        statusTrailLabel.isHidden = entry.statusTrailText.isEmpty

        titleLabel.text = entry.title
        let subParts = [entry.subtitle, entry.metaLine].filter { !$0.isEmpty }
        subtitleLabel.text = subParts.joined(separator: "  ·  ")

        if let frac = entry.progressFraction {
            progressContainer.isHidden = false
            currentProgressFraction = CGFloat(frac)
            progressFillView.backgroundColor = entry.progressBarColor
            progressSummaryLabel.text = entry.progressSummaryText
            layoutProgressFill()
        } else {
            progressContainer.isHidden = true
            currentProgressFraction = 0
        }

        let playImg = MarcoSymbols.image("play.fill", pointSize: 13, weight: .bold)
        primaryCtaButton.setImage(playImg, for: .normal)
        primaryCtaButton.setTitle("  \(entry.primaryButtonTitle)", for: .normal)

        if entry.isFavorite {
            secondaryCircleButton.setImage(
                MarcoSymbols.image("heart.fill", pointSize: 17, weight: .semibold, hierarchicalColor: LibraryHubFormatters.favoriteHeartColor),
                for: .normal
            )
            secondaryCircleButton.accessibilityLabel = "取消收藏"
        } else {
            secondaryCircleButton.setImage(
                MarcoSymbols.image("trash", pointSize: 16, weight: .semibold, hierarchicalColor: MarcoColors.secondaryText),
                for: .normal
            )
            secondaryCircleButton.accessibilityLabel = "删除观看记录"
        }

        updatePageDots(activeIndex: index, totalCount: entries.count)

        let ambient = LibraryHubFormatters.dominantAmbientColor(
            for: loadedImage,
            cacheKey: "\(entry.key)|\(entry.posterURL)",
            isFavorites: isFavoritesMode
        )
        onFocusedEntryChanged?(index, ambient)
    }

    private func updatePageDots(activeIndex: Int, totalCount: Int) {
        pageDotsStack.isHidden = totalCount <= 1
        guard totalCount > 1 else { return }
        let visibleCount = min(7, totalCount)
        let windowStart = min(max(0, activeIndex - visibleCount / 2), max(0, totalCount - visibleCount))
        let isDark = traitCollection.userInterfaceStyle != .light
        let activeColor = isDark ? UIColor.white : MarcoColors.accentTint
        let inactiveColor = isDark ? UIColor.white.withAlphaComponent(0.24) : MarcoColors.tertiaryText.withAlphaComponent(0.35)

        for slot in 0..<7 {
            let btn = dotButtons[slot]
            if slot < visibleCount {
                let itemIdx = windowStart + slot
                let isActive = (itemIdx == activeIndex)
                btn.isHidden = false
                btn.tag = itemIdx
                btn.backgroundColor = isActive ? activeColor : inactiveColor
                dotWidthConstraints[slot].constant = isActive ? 22 : 5.5
            } else {
                btn.isHidden = true
            }
        }
    }

    @objc private func handlePrimaryTap() {
        guard !entries.isEmpty else { return }
        MarcoHaptics.selection()
        onPrimaryAction?(carouselView.focusedIndex, carouselView.focusedZoomSourceView())
    }

    @objc private func handleSecondaryTap() {
        guard !entries.isEmpty else { return }
        MarcoHaptics.selection()
        onSecondaryAction?(carouselView.focusedIndex)
    }

    @objc private func handleDotTapped(_ sender: UIButton) {
        MarcoHaptics.selection()
        carouselView.animateToIndex(sender.tag, animated: true)
    }
}

// MARK: - Bottom Collection Section Header + 4-Icon Layout Switcher (Section 1 Header)

internal final class HubCollectionHeaderView: UICollectionReusableView {
    static let reuseIdentifier = "HubCollectionHeaderView"
    static let elementKind = UICollectionView.elementKindSectionHeader

    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let switcherCapsule = UIView()
    private let switcherStack = UIStackView()
    private var modeButtons: [LibraryCollectionLayoutMode: UIButton] = [:]
    private var activeMode: LibraryCollectionLayoutMode = .cards

    var onSelectLayoutMode: ((LibraryCollectionLayoutMode) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        backgroundColor = .clear

        let leftStack = UIStackView()
        leftStack.translatesAutoresizingMaskIntoConstraints = false
        leftStack.axis = .vertical
        leftStack.spacing = 2
        addSubview(leftStack)

        titleLabel.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        titleLabel.textColor = MarcoColors.primaryText
        leftStack.addArrangedSubview(titleLabel)

        countLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        countLabel.textColor = MarcoColors.secondaryText
        leftStack.addArrangedSubview(countLabel)

        switcherCapsule.translatesAutoresizingMaskIntoConstraints = false
        switcherCapsule.backgroundColor = MarcoColors.cardSurface
        switcherCapsule.applyContinuousCorners(17)
        switcherCapsule.applyHairlineBorder()
        switcherCapsule.accessibilityIdentifier = "marco.library.hub_layout_switcher"
        addSubview(switcherCapsule)

        switcherStack.translatesAutoresizingMaskIntoConstraints = false
        switcherStack.axis = .horizontal
        switcherStack.spacing = 2
        switcherStack.alignment = .center
        switcherCapsule.addSubview(switcherStack)

        for mode in LibraryCollectionLayoutMode.switcherOrder {
            let btn = UIButton(type: .system)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.tag = mode.rawValue
            btn.applyContinuousCorners(14)
            btn.accessibilityLabel = mode.accessibilityTitle
            btn.accessibilityIdentifier = "marco.library.hub_layout_mode_\(mode.rawValue)"
            btn.addTarget(self, action: #selector(handleModeTap(_:)), for: .touchUpInside)
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 34),
                btn.heightAnchor.constraint(equalToConstant: 28),
            ])
            modeButtons[mode] = btn
            switcherStack.addArrangedSubview(btn)
        }

        NSLayoutConstraint.activate([
            leftStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            leftStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            leftStack.trailingAnchor.constraint(lessThanOrEqualTo: switcherCapsule.leadingAnchor, constant: -10),

            switcherCapsule.trailingAnchor.constraint(equalTo: trailingAnchor),
            switcherCapsule.centerYAnchor.constraint(equalTo: centerYAnchor),
            switcherCapsule.heightAnchor.constraint(equalToConstant: 34),

            switcherStack.leadingAnchor.constraint(equalTo: switcherCapsule.leadingAnchor, constant: 3),
            switcherStack.trailingAnchor.constraint(equalTo: switcherCapsule.trailingAnchor, constant: -3),
            switcherStack.centerYAnchor.constraint(equalTo: switcherCapsule.centerYAnchor),
        ])

        refreshModeButtonStyles()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            switcherCapsule.applyHairlineBorder()
            refreshModeButtonStyles()
        }
    }

    func configure(title: String, count: Int, emptyHint: String, layoutMode: LibraryCollectionLayoutMode) {
        titleLabel.text = title
        countLabel.text = count > 0 ? "共 \(count) 部" : emptyHint
        activeMode = layoutMode
        refreshModeButtonStyles()
    }

    private func refreshModeButtonStyles() {
        let isDark = traitCollection.userInterfaceStyle != .light
        let selectedBg = isDark
            ? UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 1.0)
            : MarcoColors.accentTint
        let selectedFg = isDark
            ? UIColor(red: 0.039, green: 0.047, blue: 0.063, alpha: 1.0)
            : UIColor.white
        let normalFg = MarcoColors.secondaryText

        for mode in LibraryCollectionLayoutMode.switcherOrder {
            guard let btn = modeButtons[mode] else { continue }
            let isSelected = (mode == activeMode)
            btn.backgroundColor = isSelected ? selectedBg : .clear
            let fg = isSelected ? selectedFg : normalFg
            btn.tintColor = fg
            btn.setImage(
                MarcoSymbols.image(mode.symbolName, pointSize: 13.5, weight: isSelected ? .bold : .medium, hierarchicalColor: fg),
                for: .normal
            )
        }
    }

    @objc private func handleModeTap(_ sender: UIButton) {
        guard let next = LibraryCollectionLayoutMode(rawValue: sender.tag), next != activeMode else { return }
        activeMode = next
        MarcoHaptics.selection()
        refreshModeButtonStyles()
        onSelectLayoutMode?(next)
    }
}

// MARK: - Mode 0 (Cards): Collectible Postcard Cell for Favorites

internal final class HubFavoritePostcardCell: UICollectionViewCell {
    static let reuseIdentifier = "HubFavoritePostcardCell"

    private let hostContainer = UIView()
    private var postcardView: CollectiblePostcardView?
    private let heartButton = UIButton(type: .system)
    private var currentBindKey: String = ""
    private var imageToken: PosterImageLoadToken?

    var zoomSourceView: UIView { hostContainer }
    var onUnfavorite: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        contentView.backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false

        hostContainer.translatesAutoresizingMaskIntoConstraints = false
        hostContainer.backgroundColor = .clear
        contentView.addSubview(hostContainer)

        heartButton.translatesAutoresizingMaskIntoConstraints = false
        heartButton.backgroundColor = UIColor(white: 0.08, alpha: 0.72)
        heartButton.applyContinuousCorners(15)
        heartButton.layer.borderWidth = 0.6
        heartButton.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        heartButton.setImage(
            MarcoSymbols.image("heart.fill", pointSize: 13.5, weight: .bold, hierarchicalColor: LibraryHubFormatters.favoriteHeartColor),
            for: .normal
        )
        heartButton.accessibilityLabel = "取消收藏"
        heartButton.addTarget(self, action: #selector(handleHeartTap), for: .touchUpInside)
        contentView.addSubview(heartButton)

        NSLayoutConstraint.activate([
            hostContainer.topAnchor.constraint(equalTo: contentView.topAnchor),
            hostContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            hostContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            hostContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            heartButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            heartButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            heartButton.widthAnchor.constraint(equalToConstant: 30),
            heartButton.heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if hostContainer.bounds.width > 10, hostContainer.bounds.height > 10 {
            postcardView?.frame = hostContainer.bounds
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageToken?.cancel()
        imageToken = nil
    }

    func configure(item: FavoriteItem, siteSubtitle: String?, headers: [String: String], isPrivate: Bool) {
        let style = FavoritePostcardStyle.forFavoriteKey(item.key)
        let bindKey = "\(item.key)|\(item.poster)|\(item.title)|\(style.rawValue)|\(isPrivate ? 1 : 0)"
        guard currentBindKey != bindKey else { return }
        currentBindKey = bindKey

        imageToken?.cancel()
        imageToken = nil
        postcardView?.removeFromSuperview()

        let cached = PosterImageLoader.shared.cachedImage(
            urlString: item.poster,
            headers: headers,
            isPrivate: isPrivate,
            title: item.title,
            maxPixelDimension: 540
        )
        let video = CmsVideo(id: item.id, title: item.title, poster: item.poster, remarks: siteSubtitle ?? item.remarks)
        let initialFrame = (hostContainer.bounds.width > 10 && hostContainer.bounds.height > 10)
            ? hostContainer.bounds
            : CGRect(x: 0, y: 0, width: 320, height: 202)
        let card = CollectiblePostcardView(
            frame: initialFrame,
            style: style,
            video: video,
            posterImage: cached,
            dateStamp: LibraryHubFormatters.postcardDateStamp(item.updated),
            showDevelopWash: false
        )
        card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostContainer.addSubview(card)
        postcardView = card

        guard cached == nil, (!item.poster.isEmpty || !item.title.isEmpty) else { return }
        imageToken = PosterImageLoader.shared.loadImage(
            urlString: item.poster,
            headers: headers,
            isPrivate: isPrivate,
            title: item.title,
            maxPixelDimension: 540
        ) { [weak self] img in
            guard let self = self, self.currentBindKey == bindKey, let img = img else { return }
            self.postcardView?.updateArtwork(img, animated: true)
        }
    }

    @objc private func handleHeartTap() {
        MarcoHaptics.selection()
        onUnfavorite?()
    }
}

// MARK: - Mode 0 (Cards): Rich Cinema Progress Card Cell for Watch History

internal final class HubHistoryCinemaCardCell: UICollectionViewCell {
    static let reuseIdentifier = "HubHistoryCinemaCardCell"

    private let cardView = UIView()
    private let posterImageView = UIImageView()
    private let titleLabel = UILabel()
    private let episodeSiteLabel = UILabel()
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let summaryTimeLabel = UILabel()
    private let deleteButton = UIButton(type: .system)

    private var currentProgressFraction: CGFloat = 0
    private var currentKey: String = ""
    private var imageToken: PosterImageLoadToken?

    var zoomSourceView: UIView { posterImageView }
    var onDelete: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        contentView.backgroundColor = .clear

        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = MarcoColors.cardSurface
        cardView.applyContinuousCorners(18)
        cardView.applyHairlineBorder()
        contentView.addSubview(cardView)

        posterImageView.translatesAutoresizingMaskIntoConstraints = false
        posterImageView.backgroundColor = MarcoColors.posterPlaceholderBase
        posterImageView.contentMode = .scaleAspectFill
        posterImageView.applyContinuousCorners(12)
        cardView.addSubview(posterImageView)

        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.backgroundColor = MarcoColors.subtleFill
        deleteButton.applyContinuousCorners(17)
        deleteButton.setImage(
            MarcoSymbols.image("trash", pointSize: 13.5, weight: .medium, hierarchicalColor: MarcoColors.secondaryText),
            for: .normal
        )
        deleteButton.accessibilityLabel = "删除观看记录"
        deleteButton.addTarget(self, action: #selector(handleDeleteTap), for: .touchUpInside)
        cardView.addSubview(deleteButton)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 15.5, weight: .bold)
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        cardView.addSubview(titleLabel)

        episodeSiteLabel.translatesAutoresizingMaskIntoConstraints = false
        episodeSiteLabel.font = UIFont.systemFont(ofSize: 12.2, weight: .medium)
        episodeSiteLabel.textColor = MarcoColors.secondaryText
        episodeSiteLabel.numberOfLines = 1
        episodeSiteLabel.lineBreakMode = .byTruncatingTail
        cardView.addSubview(episodeSiteLabel)

        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.backgroundColor = MarcoColors.subtleFill
        progressTrack.applyContinuousCorners(2.25)
        cardView.addSubview(progressTrack)

        progressFill.applyContinuousCorners(2.25)
        progressTrack.addSubview(progressFill)

        summaryTimeLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryTimeLabel.font = MarcoTypography.monospacedDigits(size: 11.2, weight: .medium, textStyle: .caption2)
        summaryTimeLabel.textColor = MarcoColors.tertiaryText
        summaryTimeLabel.numberOfLines = 1
        summaryTimeLabel.lineBreakMode = .byTruncatingTail
        cardView.addSubview(summaryTimeLabel)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            posterImageView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            posterImageView.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            posterImageView.widthAnchor.constraint(equalToConstant: 64),
            posterImageView.heightAnchor.constraint(equalToConstant: 88),

            deleteButton.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
            deleteButton.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: 34),
            deleteButton.heightAnchor.constraint(equalToConstant: 34),

            titleLabel.topAnchor.constraint(equalTo: posterImageView.topAnchor, constant: 2),
            titleLabel.leadingAnchor.constraint(equalTo: posterImageView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: deleteButton.leadingAnchor, constant: -10),

            episodeSiteLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            episodeSiteLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            episodeSiteLabel.trailingAnchor.constraint(lessThanOrEqualTo: deleteButton.leadingAnchor, constant: -10),

            progressTrack.topAnchor.constraint(equalTo: episodeSiteLabel.bottomAnchor, constant: 10),
            progressTrack.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            progressTrack.trailingAnchor.constraint(equalTo: deleteButton.leadingAnchor, constant: -14),
            progressTrack.heightAnchor.constraint(equalToConstant: 4.5),

            summaryTimeLabel.topAnchor.constraint(equalTo: progressTrack.bottomAnchor, constant: 6),
            summaryTimeLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            summaryTimeLabel.trailingAnchor.constraint(lessThanOrEqualTo: deleteButton.leadingAnchor, constant: -10),
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutProgressFill()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            cardView.applyHairlineBorder()
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageToken?.cancel()
        imageToken = nil
    }

    private func layoutProgressFill() {
        let b = progressTrack.bounds
        guard b.width > 0, b.height > 0, currentProgressFraction > 0 else {
            progressFill.frame = .zero
            return
        }
        progressFill.frame = CGRect(x: 0, y: 0, width: max(4.5, b.width * currentProgressFraction), height: b.height)
    }

    func configure(item: WatchHistoryItem, siteName: String, headers: [String: String], isPrivate: Bool) {
        titleLabel.text = item.title
        let ep = LibraryHubFormatters.episodeLabel(for: item)
        episodeSiteLabel.text = siteName.isEmpty ? ep : "\(ep)  ·  \(siteName)"

        let frac = item.complete ? 1.0 : min(max(item.progressFraction, 0.0), 1.0)
        currentProgressFraction = item.duration > 0 ? CGFloat(max(frac, item.position > 0 ? 0.04 : 0.0)) : (item.position > 0 ? 0.12 : 0.0)
        progressFill.backgroundColor = item.complete
            ? LibraryHubFormatters.historyCompleteColor
            : LibraryHubFormatters.historyWatchingColor
        layoutProgressFill()

        let summary = LibraryHubFormatters.progressSummary(for: item)
        let ago = LibraryHubFormatters.relativeTimeAgo(item.updated)
        summaryTimeLabel.text = "\(summary)  ·  \(ago)"

        let expectedKey = "\(item.key)|\(item.poster)|\(isPrivate ? 1 : 0)"
        guard currentKey != expectedKey else { return }
        currentKey = expectedKey
        imageToken?.cancel()
        imageToken = nil

        if let cached = PosterImageLoader.shared.cachedImage(
            urlString: item.poster,
            headers: headers,
            isPrivate: isPrivate,
            title: item.title,
            maxPixelDimension: 480
        ) {
            posterImageView.image = cached
            return
        }

        posterImageView.image = PosterImageLoader.makeStudioPlaceholder(
            title: item.title,
            subtitle: ep,
            seed: item.key,
            aspectRatio: 64.0 / 88.0,
            includeText: false
        )
        imageToken = PosterImageLoader.shared.loadImage(
            urlString: item.poster,
            headers: headers,
            isPrivate: isPrivate,
            title: item.title,
            maxPixelDimension: 480
        ) { [weak self] img in
            guard let self = self, self.currentKey == expectedKey, let img = img else { return }
            self.posterImageView.image = img
        }
    }

    @objc private func handleDeleteTap() {
        MarcoHaptics.selection()
        onDelete?()
    }
}

// MARK: - Mode 3 (Rows): Compact Grouped Detail Row Cell

internal final class HubDetailRowCell: UICollectionViewCell {
    static let reuseIdentifier = "HubDetailRowCell"

    private let surfaceView = UIView()
    private let posterImageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let actionButton = UIButton(type: .system)
    private let dividerView = UIView()

    private var currentKey: String = ""
    private var imageToken: PosterImageLoadToken?

    var zoomSourceView: UIView { posterImageView }
    var onTrailingAction: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        contentView.backgroundColor = .clear

        surfaceView.translatesAutoresizingMaskIntoConstraints = false
        surfaceView.backgroundColor = MarcoColors.cardSurface
        surfaceView.layer.cornerCurve = .continuous
        surfaceView.clipsToBounds = true
        contentView.addSubview(surfaceView)

        posterImageView.translatesAutoresizingMaskIntoConstraints = false
        posterImageView.backgroundColor = MarcoColors.posterPlaceholderBase
        posterImageView.contentMode = .scaleAspectFill
        posterImageView.applyContinuousCorners(10)
        surfaceView.addSubview(posterImageView)

        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.backgroundColor = MarcoColors.subtleFill
        actionButton.applyContinuousCorners(16)
        actionButton.addTarget(self, action: #selector(handleActionTap), for: .touchUpInside)
        surfaceView.addSubview(actionButton)

        let textStack = UIStackView()
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 4
        surfaceView.addSubview(textStack)

        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        textStack.addArrangedSubview(titleLabel)

        subtitleLabel.font = UIFont.systemFont(ofSize: 12.2, weight: .medium)
        subtitleLabel.textColor = MarcoColors.secondaryText
        subtitleLabel.numberOfLines = 1
        subtitleLabel.lineBreakMode = .byTruncatingTail
        textStack.addArrangedSubview(subtitleLabel)

        dividerView.translatesAutoresizingMaskIntoConstraints = false
        dividerView.backgroundColor = MarcoColors.separator
        surfaceView.addSubview(dividerView)

        NSLayoutConstraint.activate([
            surfaceView.topAnchor.constraint(equalTo: contentView.topAnchor),
            surfaceView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            surfaceView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            surfaceView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            posterImageView.leadingAnchor.constraint(equalTo: surfaceView.leadingAnchor, constant: 12),
            posterImageView.centerYAnchor.constraint(equalTo: surfaceView.centerYAnchor),
            posterImageView.widthAnchor.constraint(equalToConstant: 54),
            posterImageView.heightAnchor.constraint(equalToConstant: 74),

            actionButton.trailingAnchor.constraint(equalTo: surfaceView.trailingAnchor, constant: -12),
            actionButton.centerYAnchor.constraint(equalTo: surfaceView.centerYAnchor),
            actionButton.widthAnchor.constraint(equalToConstant: 32),
            actionButton.heightAnchor.constraint(equalToConstant: 32),

            textStack.leadingAnchor.constraint(equalTo: posterImageView.trailingAnchor, constant: 12),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: actionButton.leadingAnchor, constant: -10),
            textStack.centerYAnchor.constraint(equalTo: surfaceView.centerYAnchor),

            dividerView.leadingAnchor.constraint(equalTo: surfaceView.leadingAnchor, constant: 78),
            dividerView.trailingAnchor.constraint(equalTo: surfaceView.trailingAnchor),
            dividerView.bottomAnchor.constraint(equalTo: surfaceView.bottomAnchor),
            dividerView.heightAnchor.constraint(equalToConstant: 1.0 / max(UIScreen.main.scale, 1.0)),
        ])
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageToken?.cancel()
        imageToken = nil
    }

    func configure(
        key: String,
        title: String,
        subtitle: String,
        posterURL: String,
        headers: [String: String],
        isPrivate: Bool,
        isFavorite: Bool,
        isFirst: Bool,
        isLast: Bool
    ) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        dividerView.isHidden = isLast

        var masked: CACornerMask = []
        if isFirst {
            masked.insert([.layerMinXMinYCorner, .layerMaxXMinYCorner])
        }
        if isLast {
            masked.insert([.layerMinXMaxYCorner, .layerMaxXMaxYCorner])
        }
        surfaceView.layer.cornerRadius = masked.isEmpty ? 0 : 18
        surfaceView.layer.maskedCorners = masked

        if isFavorite {
            actionButton.setImage(
                MarcoSymbols.image("heart.fill", pointSize: 13.5, weight: .semibold, hierarchicalColor: LibraryHubFormatters.favoriteHeartColor),
                for: .normal
            )
            actionButton.accessibilityLabel = "取消收藏"
        } else {
            actionButton.setImage(
                MarcoSymbols.image("trash", pointSize: 13.5, weight: .medium, hierarchicalColor: MarcoColors.secondaryText),
                for: .normal
            )
            actionButton.accessibilityLabel = "删除观看记录"
        }

        let expectedKey = "\(key)|\(posterURL)|\(isPrivate ? 1 : 0)"
        guard currentKey != expectedKey else { return }
        currentKey = expectedKey
        imageToken?.cancel()
        imageToken = nil

        if let cached = PosterImageLoader.shared.cachedImage(
            urlString: posterURL,
            headers: headers,
            isPrivate: isPrivate,
            title: title,
            maxPixelDimension: 360
        ) {
            posterImageView.image = cached
            return
        }

        posterImageView.image = PosterImageLoader.makeStudioPlaceholder(
            title: title,
            subtitle: subtitle,
            seed: key,
            aspectRatio: 54.0 / 74.0,
            includeText: false
        )
        imageToken = PosterImageLoader.shared.loadImage(
            urlString: posterURL,
            headers: headers,
            isPrivate: isPrivate,
            title: title,
            maxPixelDimension: 360
        ) { [weak self] img in
            guard let self = self, self.currentKey == expectedKey, let img = img else { return }
            self.posterImageView.image = img
        }
    }

    @objc private func handleActionTap() {
        MarcoHaptics.selection()
        onTrailingAction?()
    }
}

// MARK: - Mode 1 (Stack): History Card Face & Pinchable Wallet Card Stack Cell

internal final class HubStackHistoryCardView: UIView {
    private let backdropImageView = UIImageView()
    private let darkOverlayView = UIView()
    private let thumbImageView = UIImageView()
    private let statusPill = UILabel()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let summaryLabel = UILabel()

    private var progressFraction: CGFloat = 0
    private var imageToken: PosterImageLoadToken?

    init(
        frame: CGRect,
        item: WatchHistoryItem,
        siteName: String,
        headers: [String: String],
        isPrivate: Bool
    ) {
        super.init(frame: frame)
        setup(item: item, siteName: siteName, headers: headers, isPrivate: isPrivate)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        imageToken?.cancel()
    }

    private func setup(item: WatchHistoryItem, siteName: String, headers: [String: String], isPrivate: Bool) {
        backgroundColor = UIColor(red: 0.082, green: 0.094, blue: 0.129, alpha: 1.0)
        applyContinuousCorners(20)
        layer.borderWidth = 0.9
        layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor

        backdropImageView.translatesAutoresizingMaskIntoConstraints = false
        backdropImageView.contentMode = .scaleAspectFill
        backdropImageView.clipsToBounds = true
        backdropImageView.alpha = 0.34
        addSubview(backdropImageView)

        darkOverlayView.translatesAutoresizingMaskIntoConstraints = false
        darkOverlayView.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 0.72)
        addSubview(darkOverlayView)

        thumbImageView.translatesAutoresizingMaskIntoConstraints = false
        thumbImageView.contentMode = .scaleAspectFill
        thumbImageView.applyContinuousCorners(12)
        thumbImageView.layer.borderWidth = 0.7
        thumbImageView.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
        addSubview(thumbImageView)

        statusPill.translatesAutoresizingMaskIntoConstraints = false
        statusPill.font = UIFont.systemFont(ofSize: 10.5, weight: .bold)
        statusPill.textColor = item.complete
            ? LibraryHubFormatters.historyCompleteColor
            : LibraryHubFormatters.historyWatchingColor
        statusPill.text = item.complete ? "● 已看完" : "● 继续观看"
        addSubview(statusPill)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 16.5, weight: .heavy)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        titleLabel.text = item.title
        addSubview(titleLabel)

        let ep = LibraryHubFormatters.episodeLabel(for: item)
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        metaLabel.font = UIFont.systemFont(ofSize: 12.2, weight: .medium)
        metaLabel.textColor = UIColor.white.withAlphaComponent(0.76)
        metaLabel.numberOfLines = 1
        metaLabel.text = siteName.isEmpty ? ep : "\(ep)  ·  \(siteName)"
        addSubview(metaLabel)

        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.20)
        progressTrack.applyContinuousCorners(2.5)
        addSubview(progressTrack)

        progressFill.applyContinuousCorners(2.5)
        progressFill.backgroundColor = item.complete
            ? LibraryHubFormatters.historyCompleteColor
            : LibraryHubFormatters.historyWatchingColor
        progressTrack.addSubview(progressFill)

        let frac = item.complete ? 1.0 : min(max(item.progressFraction, 0.0), 1.0)
        progressFraction = item.duration > 0 ? CGFloat(max(frac, item.position > 0 ? 0.04 : 0.0)) : 0.08

        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.font = MarcoTypography.monospacedDigits(size: 11.2, weight: .semibold, textStyle: .caption2)
        summaryLabel.textColor = UIColor.white.withAlphaComponent(0.66)
        summaryLabel.text = "\(LibraryHubFormatters.progressSummary(for: item))  ·  \(LibraryHubFormatters.relativeTimeAgo(item.updated))"
        addSubview(summaryLabel)

        NSLayoutConstraint.activate([
            backdropImageView.topAnchor.constraint(equalTo: topAnchor),
            backdropImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdropImageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdropImageView.bottomAnchor.constraint(equalTo: bottomAnchor),

            darkOverlayView.topAnchor.constraint(equalTo: topAnchor),
            darkOverlayView.leadingAnchor.constraint(equalTo: leadingAnchor),
            darkOverlayView.trailingAnchor.constraint(equalTo: trailingAnchor),
            darkOverlayView.bottomAnchor.constraint(equalTo: bottomAnchor),

            thumbImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            thumbImageView.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            thumbImageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            thumbImageView.widthAnchor.constraint(equalTo: thumbImageView.heightAnchor, multiplier: 0.70),

            statusPill.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            statusPill.leadingAnchor.constraint(equalTo: thumbImageView.trailingAnchor, constant: 14),
            statusPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),

            titleLabel.topAnchor.constraint(equalTo: statusPill.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor),

            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            metaLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor),
            metaLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor),

            summaryLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            summaryLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor),
            summaryLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor),

            progressTrack.bottomAnchor.constraint(equalTo: summaryLabel.topAnchor, constant: -6),
            progressTrack.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor),
            progressTrack.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor),
            progressTrack.heightAnchor.constraint(equalToConstant: 5),
        ])

        let cached = PosterImageLoader.shared.cachedImage(
            urlString: item.poster,
            headers: headers,
            isPrivate: isPrivate,
            title: item.title,
            maxPixelDimension: 540
        )
        let initial = cached ?? PosterImageLoader.makeStudioPlaceholder(
            title: item.title,
            subtitle: ep,
            seed: item.key,
            aspectRatio: 2.0 / 3.0,
            includeText: false
        )
        backdropImageView.image = initial
        thumbImageView.image = initial

        guard cached == nil, (!item.poster.isEmpty || !item.title.isEmpty) else { return }
        imageToken = PosterImageLoader.shared.loadImage(
            urlString: item.poster,
            headers: headers,
            isPrivate: isPrivate,
            title: item.title,
            maxPixelDimension: 540
        ) { [weak self] img in
            guard let self = self, let img = img else { return }
            self.backdropImageView.image = img
            self.thumbImageView.image = img
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = progressTrack.bounds
        if b.width > 0 && b.height > 0 {
            progressFill.frame = CGRect(x: 0, y: 0, width: max(5, b.width * progressFraction), height: b.height)
        }
    }
}

internal enum HubStackDeckMetrics {
    static let maxRenderedCards = 36

    static func geometry(containerWidth: CGFloat, itemCount: Int, spreadPermille: Int) -> (cardW: CGFloat, cardH: CGFloat, stepY: CGFloat, totalHeight: CGFloat) {
        let count = min(max(0, itemCount), maxRenderedCards)
        let cardW = min(max(260, containerWidth - 8), 388)
        let cardH = (cardW / 1.56).rounded()
        guard count > 0 else {
            return (cardW, cardH, 0, 64)
        }
        let minStep = max(46.0, cardH * 0.24)
        let maxStep = max(128.0, cardH * 0.78)
        let t = CGFloat(min(max(spreadPermille, 0), 1000)) / 1000.0
        let stepY = (minStep + (maxStep - minStep) * t).rounded()
        let deckH = cardH + CGFloat(max(0, count - 1)) * stepY
        // Top caption (26pt) + deck + bottom padding (18pt)
        return (cardW, cardH, stepY, 34 + deckH + 18)
    }
}

internal final class HubPinchableCardStackCell: UICollectionViewCell {
    static let reuseIdentifier = "HubPinchableCardStackCell"

    private let hintLabel = UILabel()
    private let deckContainer = UIView()
    private var cardHosts: [UIControl] = []
    private var postcardTokens: [PosterImageLoadToken] = []
    private var currentDigest: String = ""
    private var spreadPermille: Int = 460
    private var pinchBasePermille: Int = 460

    var onSpreadPermilleChanged: ((Int, Bool) -> Void)?
    var onSelectCardIndex: ((Int, UIView) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for token in postcardTokens { token.cancel() }
    }

    private func setup() {
        contentView.backgroundColor = .clear
        accessibilityIdentifier = "marco.library.hub_pinch_stack"

        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.text = "轻点卡片拉起品鉴  ·  双指捏合可调间距（已记忆）"
        hintLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        hintLabel.textColor = MarcoColors.secondaryText
        hintLabel.textAlignment = .center
        contentView.addSubview(hintLabel)

        deckContainer.translatesAutoresizingMaskIntoConstraints = false
        deckContainer.backgroundColor = .clear
        contentView.addSubview(deckContainer)

        NSLayoutConstraint.activate([
            hintLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            hintLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            hintLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            hintLabel.heightAnchor.constraint(equalToConstant: 20),

            deckContainer.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 10),
            deckContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            deckContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            deckContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        contentView.addGestureRecognizer(pinch)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutDeckCards()
    }

    func configureFavorites(
        items: [FavoriteItem],
        spreadPermille: Int,
        headersProvider: (String) -> [String: String],
        isPrivateProvider: (String) -> Bool
    ) {
        self.spreadPermille = spreadPermille
        let capped = Array(items.prefix(HubStackDeckMetrics.maxRenderedCards))
        let digest = "fav|" + capped.map { "\($0.key):\($0.poster):\($0.updated)" }.joined(separator: ";")
        guard currentDigest != digest else {
            layoutDeckCards()
            return
        }
        currentDigest = digest
        clearCards()

        let geom = HubStackDeckMetrics.geometry(containerWidth: max(320, contentView.bounds.width), itemCount: capped.count, spreadPermille: spreadPermille)
        for (idx, fav) in capped.enumerated() {
            let host = makeCardHost(index: idx, size: CGSize(width: geom.cardW, height: geom.cardH))
            let headers = headersProvider(fav.site)
            let isPriv = isPrivateProvider(fav.site)
            let style = FavoritePostcardStyle.forFavoriteKey(fav.key)
            let cached = PosterImageLoader.shared.cachedImage(
                urlString: fav.poster,
                headers: headers,
                isPrivate: isPriv,
                title: fav.title,
                maxPixelDimension: 540
            )
            let video = CmsVideo(id: fav.id, title: fav.title, poster: fav.poster, remarks: fav.remarks)
            let postcard = CollectiblePostcardView(
                frame: host.bounds,
                style: style,
                video: video,
                posterImage: cached,
                dateStamp: LibraryHubFormatters.postcardDateStamp(fav.updated),
                showDevelopWash: false
            )
            postcard.isUserInteractionEnabled = false
            postcard.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(postcard)
            deckContainer.addSubview(host)
            cardHosts.append(host)

            if cached == nil, (!fav.poster.isEmpty || !fav.title.isEmpty) {
                if let token = PosterImageLoader.shared.loadImage(
                    urlString: fav.poster,
                    headers: headers,
                    isPrivate: isPriv,
                    title: fav.title,
                    maxPixelDimension: 540
                ) { [weak postcard] img in
                    guard let img = img else { return }
                    postcard?.updateArtwork(img, animated: true)
                } {
                    postcardTokens.append(token)
                }
            }
        }
        layoutDeckCards()
    }

    func configureHistory(
        items: [WatchHistoryItem],
        spreadPermille: Int,
        siteNameProvider: (WatchHistoryItem) -> String,
        headersProvider: (String) -> [String: String],
        isPrivateProvider: (String) -> Bool
    ) {
        self.spreadPermille = spreadPermille
        let capped = Array(items.prefix(HubStackDeckMetrics.maxRenderedCards))
        let digest = "hist|" + capped.map { "\($0.key):\($0.position):\($0.updated)" }.joined(separator: ";")
        guard currentDigest != digest else {
            layoutDeckCards()
            return
        }
        currentDigest = digest
        clearCards()

        let geom = HubStackDeckMetrics.geometry(containerWidth: max(320, contentView.bounds.width), itemCount: capped.count, spreadPermille: spreadPermille)
        for (idx, hist) in capped.enumerated() {
            let host = makeCardHost(index: idx, size: CGSize(width: geom.cardW, height: geom.cardH))
            let card = HubStackHistoryCardView(
                frame: host.bounds,
                item: hist,
                siteName: siteNameProvider(hist),
                headers: headersProvider(hist.site),
                isPrivate: isPrivateProvider(hist.site)
            )
            card.isUserInteractionEnabled = false
            card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(card)
            deckContainer.addSubview(host)
            cardHosts.append(host)
        }
        layoutDeckCards()
    }

    private func clearCards() {
        for token in postcardTokens { token.cancel() }
        postcardTokens.removeAll()
        for host in cardHosts { host.removeFromSuperview() }
        cardHosts.removeAll()
    }

    private func makeCardHost(index: Int, size: CGSize) -> UIControl {
        let ctrl = UIControl(frame: CGRect(origin: .zero, size: size))
        ctrl.tag = index
        ctrl.backgroundColor = .clear
        ctrl.layer.shadowColor = UIColor.black.cgColor
        ctrl.layer.shadowOpacity = 0.34
        ctrl.layer.shadowRadius = 16
        ctrl.layer.shadowOffset = CGSize(width: 0, height: -3)
        ctrl.addTarget(self, action: #selector(handleCardTap(_:)), for: .touchUpInside)
        return ctrl
    }

    private func layoutDeckCards() {
        guard !cardHosts.isEmpty, contentView.bounds.width > 10 else { return }
        let geom = HubStackDeckMetrics.geometry(
            containerWidth: contentView.bounds.width,
            itemCount: cardHosts.count,
            spreadPermille: spreadPermille
        )
        let originX = ((contentView.bounds.width - geom.cardW) * 0.5).rounded()
        for (idx, host) in cardHosts.enumerated() {
            let y = CGFloat(idx) * geom.stepY
            host.frame = CGRect(x: originX, y: y, width: geom.cardW, height: geom.cardH)
            host.layer.zPosition = CGFloat(idx)
            host.layer.shadowPath = UIBezierPath(roundedRect: host.bounds, cornerRadius: 18).cgPath
        }
    }

    @objc private func handleCardTap(_ sender: UIControl) {
        MarcoHaptics.selection()
        onSelectCardIndex?(sender.tag, sender)
    }

    @objc private func handlePinch(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .began:
            pinchBasePermille = spreadPermille
        case .changed:
            guard pinch.scale.isFinite else { return }
            let clampedScale = min(max(pinch.scale, 0.05), 4.0)
            let delta = Int(((clampedScale - 1.0) * 620.0).rounded())
            let next = min(max(pinchBasePermille + delta, 0), 1000)
            if abs(next - spreadPermille) >= 8 {
                spreadPermille = next
                layoutDeckCards()
                onSpreadPermilleChanged?(next, false)
            }
        case .ended, .cancelled, .failed:
            MarcoHaptics.selection()
            onSpreadPermilleChanged?(spreadPermille, true)
        default:
            break
        }
    }
}

// MARK: - Lifted Stack Card Preview Modal Sheet

internal final class HubLiftedCardSheetViewController: UIViewController {
    private let cardPreviewBuilder: () -> UIView
    private let workTitle: String
    private let detailSubtitle: String
    private let primaryTitle: String
    private let destructiveTitle: String
    private let onPrimary: () -> Void
    private let onDestructive: () -> Void

    init(
        workTitle: String,
        detailSubtitle: String,
        primaryTitle: String,
        destructiveTitle: String,
        cardPreviewBuilder: @escaping () -> UIView,
        onPrimary: @escaping () -> Void,
        onDestructive: @escaping () -> Void
    ) {
        self.workTitle = workTitle
        self.detailSubtitle = detailSubtitle
        self.primaryTitle = primaryTitle
        self.destructiveTitle = destructiveTitle
        self.cardPreviewBuilder = cardPreviewBuilder
        self.onPrimary = onPrimary
        self.onDestructive = onDestructive
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MarcoColors.elevatedSurface
        navigationItem.title = "卡片品鉴"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "收起",
            style: .done,
            target: self,
            action: #selector(handleClose)
        )

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        stack.alignment = .fill
        view.addSubview(stack)

        let cardWrap = UIView()
        cardWrap.translatesAutoresizingMaskIntoConstraints = false
        let preview = cardPreviewBuilder()
        preview.translatesAutoresizingMaskIntoConstraints = false
        cardWrap.addSubview(preview)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: cardWrap.topAnchor),
            preview.leadingAnchor.constraint(equalTo: cardWrap.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: cardWrap.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: cardWrap.bottomAnchor),
            preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: 1.0 / 1.56),
        ])
        stack.addArrangedSubview(cardWrap)

        let infoCard = UIView()
        infoCard.translatesAutoresizingMaskIntoConstraints = false
        infoCard.backgroundColor = MarcoColors.cardSurface
        infoCard.applyContinuousCorners(16)
        infoCard.applyHairlineBorder()

        let titleLbl = UILabel()
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.text = workTitle
        titleLbl.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        titleLbl.textColor = MarcoColors.primaryText
        titleLbl.numberOfLines = 2
        infoCard.addSubview(titleLbl)

        let subLbl = UILabel()
        subLbl.translatesAutoresizingMaskIntoConstraints = false
        subLbl.text = detailSubtitle
        subLbl.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        subLbl.textColor = MarcoColors.secondaryText
        subLbl.numberOfLines = 2
        infoCard.addSubview(subLbl)

        NSLayoutConstraint.activate([
            titleLbl.topAnchor.constraint(equalTo: infoCard.topAnchor, constant: 12),
            titleLbl.leadingAnchor.constraint(equalTo: infoCard.leadingAnchor, constant: 14),
            titleLbl.trailingAnchor.constraint(equalTo: infoCard.trailingAnchor, constant: -14),

            subLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 4),
            subLbl.leadingAnchor.constraint(equalTo: titleLbl.leadingAnchor),
            subLbl.trailingAnchor.constraint(equalTo: titleLbl.trailingAnchor),
            subLbl.bottomAnchor.constraint(equalTo: infoCard.bottomAnchor, constant: -12),
        ])
        stack.addArrangedSubview(infoCard)

        let btnRow = UIStackView()
        btnRow.axis = .horizontal
        btnRow.spacing = 10
        btnRow.distribution = .fillProportionally

        let primaryBtn = UIButton(type: .system)
        primaryBtn.translatesAutoresizingMaskIntoConstraints = false
        primaryBtn.backgroundColor = MarcoColors.accentTint
        primaryBtn.tintColor = .white
        primaryBtn.setTitleColor(.white, for: .normal)
        primaryBtn.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        primaryBtn.setImage(MarcoSymbols.image("play.fill", pointSize: 13, weight: .bold, hierarchicalColor: .white), for: .normal)
        primaryBtn.setTitle("  \(primaryTitle)", for: .normal)
        primaryBtn.applyContinuousCorners(14)
        primaryBtn.heightAnchor.constraint(equalToConstant: 46).isActive = true
        primaryBtn.addTarget(self, action: #selector(handlePrimaryTap), for: .touchUpInside)

        let destructBtn = UIButton(type: .system)
        destructBtn.translatesAutoresizingMaskIntoConstraints = false
        destructBtn.backgroundColor = MarcoColors.destructive.withAlphaComponent(0.14)
        destructBtn.setTitleColor(MarcoColors.destructive, for: .normal)
        destructBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        destructBtn.setTitle(destructiveTitle, for: .normal)
        destructBtn.applyContinuousCorners(14)
        NSLayoutConstraint.activate([
            destructBtn.heightAnchor.constraint(equalToConstant: 46),
            destructBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 108),
        ])
        destructBtn.addTarget(self, action: #selector(handleDestructiveTap), for: .touchUpInside)

        btnRow.addArrangedSubview(primaryBtn)
        btnRow.addArrangedSubview(destructBtn)
        stack.addArrangedSubview(btnRow)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -18),
        ])
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    @objc private func handlePrimaryTap() {
        MarcoHaptics.selection()
        let action = onPrimary
        dismiss(animated: true) {
            action()
        }
    }

    @objc private func handleDestructiveTap() {
        MarcoHaptics.warning()
        let action = onDestructive
        dismiss(animated: true) {
            action()
        }
    }
}
