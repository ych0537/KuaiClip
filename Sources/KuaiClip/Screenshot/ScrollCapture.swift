import AppKit
import ApplicationServices
import ScreenCaptureKit

// MARK: - Stitching

/// Downsampled grayscale fingerprint of every pixel row of a frame.
struct RowFingerprint {
    static let columns = 48
    static let coarseColumns = 8

    let rows: Int
    private let fine: [UInt8]     // rows × columns
    private let coarse: [Float]   // rows × coarseColumns

    init?(_ image: CGImage) {
        let columns = Self.columns
        let rows = image.height
        guard rows > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: rows * columns)
        let drawn = buffer.withUnsafeMutableBytes { pointer -> Bool in
            guard let context = CGContext(
                data: pointer.baseAddress,
                width: columns,
                height: rows,
                bitsPerComponent: 8,
                bytesPerRow: columns,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard drawn else { return nil }

        // Bitmap memory is top-down: row 0 is the top of the frame.
        let group = columns / Self.coarseColumns
        var coarse = [Float](repeating: 0, count: rows * Self.coarseColumns)
        for row in 0..<rows {
            for band in 0..<Self.coarseColumns {
                var sum = 0
                for column in 0..<group {
                    sum += Int(buffer[row * columns + band * group + column])
                }
                coarse[row * Self.coarseColumns + band] = Float(sum) / Float(group)
            }
        }
        self.rows = rows
        self.fine = buffer
        self.coarse = coarse
    }

    func fineDiff(_ row: Int, _ other: RowFingerprint, _ otherRow: Int) -> Float {
        let columns = Self.columns
        var sum = 0
        let a = row * columns
        let b = otherRow * columns
        for column in 0..<columns {
            sum += abs(Int(fine[a + column]) - Int(other.fine[b + column]))
        }
        return Float(sum) / Float(columns)
    }

    func coarseDiff(_ row: Int, _ other: RowFingerprint, _ otherRow: Int) -> Float {
        let columns = Self.coarseColumns
        var sum: Float = 0
        let a = row * columns
        let b = otherRow * columns
        for column in 0..<columns {
            sum += abs(coarse[a + column] - other.coarse[b + column])
        }
        return sum / Float(columns)
    }
}

/// Builds one tall image from successive frames of the same screen region
/// while the user scrolls down. Static headers and footers (rows that do not
/// move between frames) are kept once.
struct ScrollStitcher {
    enum AddResult { case appended, unchanged, lostTrack, full }

    private struct Piece {
        let image: CGImage
        var rows: Int
    }

    let maxHeight: Int
    private var pieces: [Piece] = []
    private var last: RowFingerprint?
    private var lastOffset = 0
    private(set) var width = 0
    private(set) var height = 0

    init(maxHeight: Int) {
        self.maxHeight = maxHeight
    }

    var isEmpty: Bool { pieces.isEmpty }

    mutating func add(_ frame: CGImage) -> AddResult {
        guard let print = RowFingerprint(frame) else { return .unchanged }
        guard let previous = last, !pieces.isEmpty else {
            pieces = [Piece(image: frame, rows: frame.height)]
            width = frame.width
            height = frame.height
            last = print
            return .appended
        }
        guard frame.width == width, print.rows == previous.rows else { return .unchanged }

        let rows = print.rows
        let staticThreshold: Float = 1.5
        var top = 0
        while top < rows, print.fineDiff(top, previous, top) < staticThreshold { top += 1 }
        var bottom = 0
        while bottom < rows - top, print.fineDiff(rows - 1 - bottom, previous, rows - 1 - bottom) < staticThreshold {
            bottom += 1
        }
        let bandStart = top
        let bandEnd = rows - bottom
        guard bandEnd - bandStart >= 24 else { return .unchanged }

        guard let offset = findOffset(current: print, previous: previous, start: bandStart, end: bandEnd) else {
            return .lostTrack
        }
        guard offset > 0 else { return .unchanged }
        guard height + offset <= maxHeight else { return .full }

        // Drop the previous frame's footer, then append the newly revealed
        // rows followed by the (identical) footer of this frame.
        trimBottom(bottom)
        let newRows = offset + bottom
        guard let piece = Self.copyRows(of: frame, from: bandEnd - offset, count: newRows) else { return .unchanged }
        pieces.append(Piece(image: piece, rows: newRows))
        height = pieces.reduce(0) { $0 + $1.rows }
        last = print
        lastOffset = offset
        return .appended
    }

    /// Finds `d` such that row `i` of `current` shows what row `i + d` of
    /// `previous` showed, i.e. the content scrolled up by `d` rows.
    private func findOffset(current: RowFingerprint, previous: RowFingerprint, start: Int, end: Int) -> Int? {
        let length = end - start
        let minOverlap = max(16, length / 6)
        guard length > minOverlap else { return nil }

        var coarse: [(offset: Int, error: Float)] = []
        coarse.reserveCapacity(length - minOverlap + 1)
        for offset in 0...(length - minOverlap) {
            let overlap = length - offset
            let step = max(1, overlap / 160)
            var error: Float = 0
            var count = 0
            var row = start
            while row < end - offset {
                error += current.coarseDiff(row, previous, row + offset)
                count += 1
                row += step
            }
            coarse.append((offset, error / Float(max(count, 1))))
        }

        let candidates = coarse.sorted { $0.error < $1.error }.prefix(6)
        var refined: [(offset: Int, error: Float)] = []
        for candidate in candidates {
            let overlap = length - candidate.offset
            let step = max(1, overlap / 400)
            var error: Float = 0
            var count = 0
            var row = start
            while row < end - candidate.offset {
                error += current.fineDiff(row, previous, row + candidate.offset)
                count += 1
                row += step
            }
            refined.append((candidate.offset, error / Float(max(count, 1))))
        }
        guard let best = refined.min(by: { $0.error < $1.error }), best.error < 6 else { return nil }

        // Blank areas match many offsets equally well; prefer the one
        // closest to the last scroll step.
        let tied = refined.filter { $0.error <= best.error + 0.5 }
        return tied.min { abs($0.offset - lastOffset) < abs($1.offset - lastOffset) }?.offset ?? best.offset
    }

    private mutating func trimBottom(_ count: Int) {
        var remaining = count
        while remaining > 0, let lastPiece = pieces.last {
            if lastPiece.rows <= remaining, pieces.count > 1 {
                pieces.removeLast()
                remaining -= lastPiece.rows
            } else {
                pieces[pieces.count - 1].rows = max(1, lastPiece.rows - remaining)
                remaining = 0
            }
        }
    }

    /// Copies rows so the stitched image does not keep whole frames alive.
    private static func copyRows(of image: CGImage, from top: Int, count: Int) -> CGImage? {
        guard count > 0,
              let cropped = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: count)),
              let context = ScreenshotImageUtilities.makeContext(width: image.width, height: count)
        else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: image.width, height: count))
        return context.makeImage()
    }

    /// The stitched image; pass `targetWidth` for a scaled-down preview.
    func compose(targetWidth: Int? = nil) -> CGImage? {
        guard !pieces.isEmpty, width > 0, height > 0 else { return nil }
        let scale = targetWidth.map { min(1, CGFloat($0) / CGFloat(width)) } ?? 1
        let outputWidth = max(1, Int(CGFloat(width) * scale))
        let outputHeight = max(1, Int(CGFloat(height) * scale))
        guard let context = ScreenshotImageUtilities.makeContext(width: outputWidth, height: outputHeight) else { return nil }
        context.interpolationQuality = scale < 1 ? .medium : .none

        var y = 0
        for piece in pieces {
            // Each piece's rows start at its top (row 0).
            let rowsImage: CGImage? = piece.rows == piece.image.height
                ? piece.image
                : piece.image.cropping(to: CGRect(x: 0, y: 0, width: piece.image.width, height: piece.rows))
            guard let rows = rowsImage else { continue }
            let rect = CGRect(
                x: 0,
                y: CGFloat(height - y - piece.rows) * scale,
                width: CGFloat(width) * scale,
                height: CGFloat(piece.rows) * scale
            )
            context.draw(rows, in: rect)
            y += piece.rows
        }
        return context.makeImage()
    }
}

/// Detects whether the user scrolls vertically or horizontally and stitches
/// along that axis. Horizontal frames are rotated a quarter turn so the
/// vertical stitcher can be reused, then rotated back on compose.
struct AxisScrollStitcher {
    enum Axis { case vertical, horizontal }

    private(set) var axis: Axis?
    private var vertical: ScrollStitcher
    private var horizontal: ScrollStitcher

    init(maxLength: Int) {
        vertical = ScrollStitcher(maxHeight: maxLength)
        horizontal = ScrollStitcher(maxHeight: maxLength)
    }

    /// Stitched length in pixels along the scroll axis.
    var length: Int { axis == .horizontal ? horizontal.height : vertical.height }

    mutating func add(_ frame: CGImage) -> ScrollStitcher.AddResult {
        switch axis {
        case .vertical:
            return vertical.add(frame)
        case .horizontal:
            guard let rotated = Self.rotateClockwise(frame) else { return .unchanged }
            return horizontal.add(rotated)
        case nil:
            let rotated = Self.rotateClockwise(frame)
            if vertical.isEmpty {
                _ = vertical.add(frame)
                if let rotated { _ = horizontal.add(rotated) }
                return .appended
            }
            let verticalResult = vertical.add(frame)
            if verticalResult == .appended {
                axis = .vertical
                return verticalResult
            }
            guard let rotated else { return verticalResult }
            let horizontalResult = horizontal.add(rotated)
            if horizontalResult == .appended {
                axis = .horizontal
                return horizontalResult
            }
            if verticalResult == .lostTrack && horizontalResult == .lostTrack { return .lostTrack }
            return .unchanged
        }
    }

    func compose() -> CGImage? {
        switch axis {
        case .horizontal:
            return horizontal.compose().flatMap(Self.rotateCounterClockwise)
        default:
            return vertical.compose()
        }
    }

    /// A small preview: vertical captures at `width`, horizontal captures
    /// scaled so their full length fits in `width`.
    func preview(width: Int) -> CGImage? {
        switch axis {
        case .horizontal:
            let stitchedLength = max(horizontal.height, 1)
            let scale = min(1, CGFloat(width) / CGFloat(stitchedLength))
            let target = max(1, Int(CGFloat(horizontal.width) * scale))
            return horizontal.compose(targetWidth: target).flatMap(Self.rotateCounterClockwise)
        default:
            return vertical.compose(targetWidth: width)
        }
    }

    /// Right edge becomes the bottom edge.
    static func rotateClockwise(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = ScreenshotImageUtilities.makeContext(width: height, height: width) else { return nil }
        context.translateBy(x: 0, y: CGFloat(width))
        context.rotate(by: -.pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Inverse of `rotateClockwise`.
    static func rotateCounterClockwise(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = ScreenshotImageUtilities.makeContext(width: height, height: width) else { return nil }
        context.translateBy(x: CGFloat(height), y: 0)
        context.rotate(by: .pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

// MARK: - Capture UI

/// Frames the selected region, samples it while the user scrolls the app
/// underneath, and shows a live preview with Done / Cancel.
@MainActor
final class ScrollCaptureController: NSObject {
    var onFinish: ((CGImage?) -> Void)?

    private let globalRect: CGRect
    private let display: CaptureDisplay
    private let excludedApplications: [SCRunningApplication]
    /// KuaiClip's own on-screen windows (frame and control panel), looked up
    /// after they appear so they never end up in the captured frames.
    private var ownWindows: [SCWindow] = []
    private var stitcher = AxisScrollStitcher(maxLength: 30_000)
    private let autoButton = NSButton(title: "", target: nil, action: nil)
    private var isAutoScrolling = false
    private var unchangedStreak = 0
    private var lostTrackStreak = 0
    private var autoScrollSteps = 0
    /// Hard limits so auto scroll can never run unattended forever
    /// (endless feeds, animated content, stitching that keeps losing track).
    private let maxAutoScrollSteps = 300
    private let maxLostTrackStreak = 8
    private var autoStepFraction: CGFloat = 0.5
    private var loop: Task<Void, Never>?
    private var borderPanel: NSPanel?
    private var controlPanel: NSPanel?
    private let previewView = NSImageView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var isFinished = false
    private var framesSincePreview = 0
    private var keyMonitor: Any?
    /// Esc must work even while another app is active (the panels are
    /// non-activating, so the local monitor alone never sees the key).
    private var globalKeyMonitor: Any?

    private let previewWidth: CGFloat = 170

    init(globalRect: CGRect, display: CaptureDisplay, excludedApplications: [SCRunningApplication]) {
        self.globalRect = globalRect
        self.display = display
        self.excludedApplications = excludedApplications
        super.init()
    }

    func start() {
        showBorder()
        showControls()
        statusLabel.stringValue = L10n.scrollCaptureHint
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 53: finish(cancelled: true); return nil
            case 36, 76: finish(cancelled: false); return nil
            default: return event
            }
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor in self?.finish(cancelled: true) }
        }
        loop = Task { [weak self] in
            await self?.refreshOwnWindows()
            while !Task.isCancelled {
                guard let self else { return }
                await captureFrame()
                if isAutoScrolling, !isFinished {
                    // The user moved the pointer out of the frame: hand control back.
                    guard globalRect.contains(NSEvent.mouseLocation) else {
                        stopAutoScroll()
                        continue
                    }
                    autoScrollSteps += 1
                    if autoScrollSteps >= maxAutoScrollSteps {
                        stopAutoScroll()
                        continue
                    }
                    postAutoScroll()
                    // Give the app time to finish its scroll animation.
                    try? await Task.sleep(nanoseconds: 300_000_000)
                } else {
                    try? await Task.sleep(nanoseconds: 110_000_000)
                }
            }
        }
    }

    private func refreshOwnWindows() async {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        ) else { return }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
    }

    private func captureFrame() async {
        let screenFrame = display.screen.frame
        // Exclude our own frame and control panel window by window: the app
        // list taken when the capture started may not contain KuaiClip yet.
        let filter = ownWindows.isEmpty
            ? SCContentFilter(display: display.scDisplay, excludingApplications: excludedApplications, exceptingWindows: [])
            : SCContentFilter(display: display.scDisplay, excludingWindows: ownWindows)
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = CGRect(
            x: globalRect.minX - screenFrame.minX,
            y: screenFrame.maxY - globalRect.maxY,
            width: globalRect.width,
            height: globalRect.height
        )
        configuration.width = max(1, Int((globalRect.width * display.scale).rounded()))
        configuration.height = max(1, Int((globalRect.height * display.scale).rounded()))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false

        guard let frame = try? await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        ), !isFinished else { return }

        let isFirstFrame = stitcher.length == 0
        switch stitcher.add(frame) {
        case .appended:
            unchangedStreak = 0
            lostTrackStreak = 0
            statusLabel.stringValue = "\(L10n.scrollCaptureHint)\n\(stitcher.length) px"
            statusLabel.textColor = .secondaryLabelColor
            framesSincePreview += 1
            if framesSincePreview >= 2 || isFirstFrame {
                framesSincePreview = 0
                updatePreview()
            }
        case .lostTrack:
            statusLabel.stringValue = L10n.scrollCaptureTooFast
            statusLabel.textColor = .systemOrange
            if isAutoScrolling {
                lostTrackStreak += 1
                if lostTrackStreak >= maxLostTrackStreak {
                    // Stitching keeps failing; stop instead of bouncing forever.
                    stopAutoScroll()
                    return
                }
                // Scroll in smaller steps and back up a little to regain overlap.
                autoStepFraction = max(0.15, autoStepFraction * 0.6)
                postAutoScroll(reverse: true)
            }
        case .full:
            statusLabel.stringValue = L10n.scrollCaptureFull
            statusLabel.textColor = .systemOrange
            updatePreview()
            if isAutoScrolling { finish(cancelled: false) }
        case .unchanged:
            if isAutoScrolling {
                unchangedStreak += 1
                // Nothing moved for a while: the end of the content.
                if unchangedStreak >= 4 { finish(cancelled: false) }
            }
        }
    }

    private func updatePreview() {
        let pixelWidth = Int(previewWidth * 2)
        guard let thumbnail = stitcher.preview(width: pixelWidth) else { return }
        // Show the most recent part, like a ticker.
        let maxHeight = Int(previewView.bounds.height * 2)
        var shown = thumbnail
        if maxHeight > 0, thumbnail.height > maxHeight,
           let bottom = thumbnail.cropping(to: CGRect(
               x: 0,
               y: thumbnail.height - maxHeight,
               width: thumbnail.width,
               height: maxHeight
           )) {
            shown = bottom
        }
        previewView.image = NSImage(
            cgImage: shown,
            size: NSSize(width: CGFloat(shown.width) / 2, height: CGFloat(shown.height) / 2)
        )
    }

    private func showBorder() {
        let frame = globalRect.insetBy(dx: -3, dy: -3)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = ScrollCaptureBorderView(frame: NSRect(origin: .zero, size: frame.size))
        panel.orderFrontRegardless()
        borderPanel = panel
    }

    private func showControls() {
        let visible = display.screen.visibleFrame
        let previewHeight = min(max(globalRect.height, 160), 380)
        let size = NSSize(width: previewWidth + 24, height: previewHeight + 144)

        var x = globalRect.maxX + 12
        if x + size.width > visible.maxX { x = globalRect.minX - 12 - size.width }
        if x < visible.minX { x = globalRect.maxX - size.width - 12 }
        let y = min(max(globalRect.maxY - size.height, visible.minY + 8), visible.maxY - size.height - 8)

        let panel = ScrollCapturePanel(
            contentRect: NSRect(origin: CGPoint(x: x, y: y), size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true

        previewView.frame = NSRect(x: 12, y: 128, width: previewWidth, height: previewHeight)
        previewView.imageScaling = .scaleProportionallyDown
        previewView.imageAlignment = .alignBottom
        previewView.wantsLayer = true
        previewView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
        previewView.layer?.cornerRadius = 4
        background.addSubview(previewView)

        statusLabel.frame = NSRect(x: 12, y: 80, width: previewWidth, height: 42)
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        background.addSubview(statusLabel)

        autoButton.title = L10n.scrollCaptureAuto
        autoButton.target = self
        autoButton.action = #selector(autoPressed)
        autoButton.bezelStyle = .rounded
        autoButton.frame = NSRect(x: 10, y: 44, width: size.width - 20, height: 28)
        background.addSubview(autoButton)

        let cancel = NSButton(title: L10n.cancel, target: self, action: #selector(cancelPressed))
        cancel.bezelStyle = .rounded
        cancel.frame = NSRect(x: 10, y: 10, width: (size.width - 28) / 2, height: 28)
        background.addSubview(cancel)

        let done = NSButton(title: L10n.done, target: self, action: #selector(donePressed))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        done.frame = NSRect(x: 18 + (size.width - 28) / 2, y: 10, width: (size.width - 28) / 2, height: 28)
        background.addSubview(done)

        panel.contentView = background
        panel.orderFrontRegardless()
        controlPanel = panel
    }

    private func stopAutoScroll() {
        isAutoScrolling = false
        autoButton.title = L10n.scrollCaptureAuto
    }

    @objc private func autoPressed() {
        if isAutoScrolling {
            stopAutoScroll()
            return
        }
        // Synthetic scroll events need Accessibility permission, which
        // KuaiClip already asks for to paste.
        guard AXIsProcessTrusted() else {
            statusLabel.stringValue = L10n.scrollCaptureNeedsAccessibility
            statusLabel.textColor = .systemOrange
            return
        }
        unchangedStreak = 0
        lostTrackStreak = 0
        autoScrollSteps = 0
        autoStepFraction = 0.5
        isAutoScrolling = true
        autoButton.title = L10n.scrollCaptureStop
        // Scroll events go to the window under the pointer.
        _ = CGWarpMouseCursorPosition(quartzPoint(CGPoint(x: globalRect.midX, y: globalRect.midY)))
    }

    private func quartzPoint(_ point: CGPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    private func postAutoScroll(reverse: Bool = false) {
        let horizontal = stitcher.axis == .horizontal
        let span = horizontal ? globalRect.width : globalRect.height
        let fraction = reverse ? autoStepFraction * 0.5 : autoStepFraction
        let distance = Int32(max(20, span * fraction)) * (reverse ? -1 : 1)
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: horizontal ? 0 : -distance,
            wheel2: horizontal ? -distance : 0,
            wheel3: 0
        ) else { return }
        // Do NOT set event.location: an event posted at the HID tap with a
        // location moves the real pointer there, which pinned the cursor inside
        // the frame and left no way to reach Stop/Cancel. Without it the event
        // goes to the window under the pointer (warped into the frame on start).
        event.post(tap: .cghidEventTap)
    }

    @objc private func donePressed() { finish(cancelled: false) }
    @objc private func cancelPressed() { finish(cancelled: true) }

    private func finish(cancelled: Bool) {
        guard !isFinished else { return }
        isFinished = true
        isAutoScrolling = false
        loop?.cancel()
        loop = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        globalKeyMonitor = nil
        borderPanel?.orderOut(nil)
        controlPanel?.orderOut(nil)
        let image = cancelled ? nil : stitcher.compose()
        DispatchQueue.main.async { [self] in
            borderPanel = nil
            controlPanel = nil
            let completion = onFinish
            onFinish = nil
            completion?(image)
        }
    }
}

final class ScrollCapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class ScrollCaptureBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        path.lineWidth = 2
        path.setLineDash([8, 4], count: 2, phase: 0)
        NSColor(srgbRed: 0.16, green: 0.55, blue: 1.0, alpha: 1).setStroke()
        path.stroke()
    }
}
