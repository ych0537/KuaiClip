import AppKit
import CoreImage
import ScreenCaptureKit
import SwiftUI

// MARK: - Shared types

struct CaptureDisplay {
    let screen: NSScreen
    let scDisplay: SCDisplay
    /// Frozen full-display image taken when the capture started.
    let image: CGImage
    let scale: CGFloat
}

struct CaptureWindowInfo {
    let windowID: CGWindowID
    /// AppKit global coordinates (origin at the bottom-left of the primary display).
    let frame: CGRect
    let ownerPID: pid_t
}

struct CaptureResult {
    let image: CGImage
    let scale: CGFloat
    /// Where the captured content was on screen, in AppKit global coordinates.
    let globalFrame: CGRect

    var pointSize: CGSize {
        CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    }
}

enum CaptureOutcome {
    case output(CaptureToolbarAction, CaptureResult)
    case scrollCapture(globalRect: CGRect, display: CaptureDisplay)
}

enum ScreenshotImageUtilities {
    static func pixellate(_ image: CGImage, blockSize: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(blockSize, forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext(options: nil).createCGImage(output, from: input.extent)
    }

    static func makeContext(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// Adds a macOS-style window shadow around an image with transparent corners.
    static func addingShadow(to image: CGImage, scale: CGFloat) -> CGImage? {
        let padX = Int(36 * scale)
        let padTop = Int(24 * scale)
        let padBottom = Int(48 * scale)
        guard let context = makeContext(
            width: image.width + padX * 2,
            height: image.height + padTop + padBottom
        ) else { return nil }
        context.setShadow(
            offset: CGSize(width: 0, height: -14 * scale),
            blur: 34 * scale,
            color: CGColor(gray: 0, alpha: 0.45)
        )
        context.draw(image, in: CGRect(x: padX, y: padBottom, width: image.width, height: image.height))
        return context.makeImage()
    }

    static func pngData(_ image: CGImage, scale: CGFloat) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - Session

/// One capture: a frozen overlay on every display. The selection lives on
/// the display where the user first clicks.
@MainActor
final class CaptureSession {
    let displays: [CaptureDisplay]
    /// On-screen windows, front to back, excluding KuaiClip's own.
    let windows: [CaptureWindowInfo]
    var onComplete: ((CaptureOutcome?) -> Void)?

    private var panels: [CaptureOverlayPanel] = []
    private(set) weak var activeView: CaptureOverlayView?
    private var isClosed = false

    init(displays: [CaptureDisplay], windows: [CaptureWindowInfo]) {
        self.displays = displays
        self.windows = windows
    }

    func begin() {
        for display in displays {
            let frame = display.screen.frame
            let panel = CaptureOverlayPanel(
                contentRect: frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.level = .screenSaver
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            panel.acceptsMouseMovedEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = CaptureOverlayView(
                frame: NSRect(origin: .zero, size: frame.size),
                display: display,
                session: self
            )
            panel.contentView = view
            panel.setFrame(frame, display: false)
            panel.orderFrontRegardless()
            panels.append(panel)
        }

        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let keyPanel = panels.first { NSMouseInRect(mouse, $0.frame, false) } ?? panels.first
        keyPanel?.makeKeyAndOrderFront(nil)
        if let view = keyPanel?.contentView { keyPanel?.makeFirstResponder(view) }
        overlayViews.forEach { $0.refreshMouseLocation() }
        NSCursor.crosshair.set()
    }

    var overlayViews: [CaptureOverlayView] {
        panels.compactMap { $0.contentView as? CaptureOverlayView }
    }

    func canInteract(_ view: CaptureOverlayView) -> Bool {
        activeView == nil || activeView === view
    }

    func activate(_ view: CaptureOverlayView) {
        guard activeView !== view else { return }
        activeView = view
        overlayViews.forEach { $0.needsDisplay = true }
    }

    func cancel() { close(with: nil) }

    func finish(_ outcome: CaptureOutcome) { close(with: outcome) }

    private func close(with outcome: CaptureOutcome?) {
        guard !isClosed else { return }
        isClosed = true
        panels.forEach { $0.orderOut(nil) }
        NSCursor.arrow.set()
        // Release the panels and run the follow-up (save panel, pin, …)
        // after the current event — often a SwiftUI button action inside one
        // of these panels — has finished unwinding.
        DispatchQueue.main.async { [self] in
            panels.removeAll()
            let completion = onComplete
            onComplete = nil
            completion?(outcome)
        }
    }
}

final class CaptureOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Overlay view

@MainActor
final class CaptureOverlayView: NSView {
    private weak var session: CaptureSession?
    let display: CaptureDisplay

    private enum Phase { case choosing, editing }
    private enum Drag {
        case none
        case creating(CGPoint)
        case moving(CGPoint, CGRect)
        case resizing(Handle, CGPoint, CGRect)
        case annotating
    }
    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private var phase: Phase = .choosing
    private var drag: Drag = .none
    private var selection: CGRect = .zero
    private var hoverRect: CGRect?
    private var hoverWindow: CaptureWindowInfo?
    private var mouse: CGPoint?
    private var colorCopiedUntil: Date?

    /// Windows picked with ⌘-click while choosing.
    private var pickedWindows: [CaptureWindowInfo] = []

    /// Occlusion-free window captures used instead of the frozen screen when
    /// the selection came from one or more window clicks. Back to front.
    private struct WindowLayer {
        let info: CaptureWindowInfo
        let rect: CGRect
        var image: CGImage?
        var pixellated: CGImage?
    }
    private var windowLayers: [WindowLayer] = []

    private var hasCompleteWindowLayers: Bool {
        !windowLayers.isEmpty && windowLayers.allSatisfy { $0.image != nil }
    }

    /// Physical size of one point on this display, when the display reports it.
    private lazy var millimetersPerPoint: CGFloat? = {
        let size = CGDisplayScreenSize(self.display.scDisplay.displayID)
        let width = self.display.screen.frame.width
        guard size.width > 0, width > 0 else { return nil }
        return size.width / width
    }()

    private lazy var bitmap = NSBitmapImageRep(cgImage: display.image)
    private lazy var pixellated: CGImage? = ScreenshotImageUtilities.pixellate(
        display.image,
        blockSize: 10 * display.scale
    )

    private let annotations = AnnotationController()
    private let toolbarModel = CaptureToolbarModel()
    private var toolbarHost: NSHostingView<CaptureToolbar>?
    private var pinHost: NSHostingView<PinCornerButton>?
    private var trackingArea: NSTrackingArea?

    private let accent = NSColor(srgbRed: 0.16, green: 0.55, blue: 1.0, alpha: 1)

    init(frame: NSRect, display: CaptureDisplay, session: CaptureSession) {
        self.display = display
        self.session = session
        super.init(frame: frame)

        annotations.hostView = self
        annotations.mosaicSource = { [weak self] in self?.drawPixellatedBackground() }
        annotations.onChange = { [weak self] in
            guard let self else { return }
            toolbarModel.sync(from: annotations)
        }
        toolbarModel.onSelectTool = { [weak self] tool in
            self?.annotations.tool = tool
            self?.window?.makeFirstResponder(self)
        }
        toolbarModel.onStyleChange = { [weak self] style in
            self?.annotations.style = style
            style.save()
        }
        toolbarModel.onAction = { [weak self] action in self?.perform(action) }
        toolbarModel.onLayoutChange = { [weak self] in self?.layoutToolbar() }
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var isPassive: Bool {
        guard let session else { return true }
        return !session.canInteract(self)
    }

    private var isCreating: Bool {
        if case .creating = drag { return true }
        return false
    }

    private var isAdjustingSelection: Bool {
        switch drag {
        case .moving, .resizing: return true
        default: return false
        }
    }

    // MARK: Tracking

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func refreshMouseLocation() {
        guard let window else { return }
        let global = NSEvent.mouseLocation
        guard NSMouseInRect(global, window.frame, false) else {
            mouse = nil
            needsDisplay = true
            return
        }
        let point = CGPoint(x: global.x - window.frame.minX, y: global.y - window.frame.minY)
        mouse = point
        updateHover(at: point)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        mouse = point
        if phase == .choosing, !isPassive { updateHover(at: point) }
        updateCursor(at: point)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        mouse = nil
        if phase == .choosing { hoverRect = nil; hoverWindow = nil }
        needsDisplay = true
    }

    private func updateHover(at point: CGPoint) {
        guard let session else { return }
        let origin = display.screen.frame.origin
        let global = CGPoint(x: point.x + origin.x, y: point.y + origin.y)
        if let window = session.windows.first(where: { $0.frame.contains(global) }) {
            hoverWindow = window
            hoverRect = localRect(window.frame).intersection(bounds)
        } else {
            hoverWindow = nil
            hoverRect = bounds
        }
    }

    private func localRect(_ global: CGRect) -> CGRect {
        global.offsetBy(dx: -display.screen.frame.minX, dy: -display.screen.frame.minY)
    }

    private func updateCursor(at point: CGPoint) {
        if isPassive {
            NSCursor.arrow.set()
            return
        }
        if let host = toolbarHost, !host.isHidden, host.frame.contains(point) || (pinHost.map { !$0.isHidden && $0.frame.contains(point) } ?? false) {
            NSCursor.arrow.set()
            return
        }
        switch phase {
        case .choosing:
            NSCursor.crosshair.set()
        case .editing:
            if annotations.isOverHandle(point) {
                NSCursor.crosshair.set()
            } else if let handle = handle(at: point) {
                switch handle {
                case .left, .right: NSCursor.resizeLeftRight.set()
                case .top, .bottom: NSCursor.resizeUpDown.set()
                default: NSCursor.crosshair.set()
                }
            } else if selection.contains(point) {
                (annotations.cursor(at: point) ?? .openHand).set()
            } else {
                (annotations.hasAnnotations ? NSCursor.arrow : NSCursor.crosshair).set()
            }
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let session, session.canInteract(self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(self)

        switch phase {
        case .choosing:
            session.activate(self)
            if !event.modifierFlags.intersection([.shift, .command]).isEmpty {
                // Shift- (as in Xnip) or ⌘-click toggles windows; releasing
                // the key captures them together.
                updateHover(at: point)
                if let window = hoverWindow {
                    if let index = pickedWindows.firstIndex(where: { $0.windowID == window.windowID }) {
                        pickedWindows.remove(at: index)
                    } else {
                        pickedWindows.append(window)
                    }
                }
                needsDisplay = true
                return
            }
            beginCreating(at: point)

        case .editing:
            if event.clickCount >= 2,
               selection.contains(point),
               !annotations.isEditingText,
               annotations.annotation(at: point)?.tool != .text {
                perform(.copy)
                return
            }
            if annotations.isOverHandle(point) {
                annotations.mouseDown(at: point, clickCount: event.clickCount)
                drag = .annotating
            } else if !annotations.isEditingText, let handle = handle(at: point) {
                drag = .resizing(handle, point, selection)
            } else if selection.contains(point) {
                if annotations.mouseDown(at: point, clickCount: event.clickCount) {
                    drag = .annotating
                } else {
                    drag = .moving(point, selection)
                    NSCursor.closedHand.set()
                }
            } else {
                annotations.commitText()
                if !annotations.hasAnnotations && annotations.tool == nil {
                    // Start over with a new selection, like Xnip.
                    beginCreating(at: point)
                }
            }
        }
        layoutToolbar()
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        mouse = point
        switch drag {
        case .none:
            return
        case .creating(let start):
            selection = CGRect(
                x: min(start.x, point.x),
                y: min(start.y, point.y),
                width: abs(point.x - start.x),
                height: abs(point.y - start.y)
            ).intersection(bounds)
        case .moving(let start, let original):
            var moved = original.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
            moved.origin.x = min(max(moved.minX, bounds.minX), bounds.maxX - moved.width)
            moved.origin.y = min(max(moved.minY, bounds.minY), bounds.maxY - moved.height)
            if moved != selection {
                selection = moved
                clearWindowLayer()
            }
        case .resizing(let handle, let start, let original):
            selection = resized(original, handle: handle, dx: point.x - start.x, dy: point.y - start.y)
            clearWindowLayer()
        case .annotating:
            annotations.mouseDragged(to: point, constrain: event.modifierFlags.contains(.shift))
        }
        annotations.clampRect = selection
        layoutToolbar()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let finished = drag
        drag = .none
        switch finished {
        case .creating(let start):
            if selection.width < 4 || selection.height < 4 {
                // A click rather than a drag: take the window under the
                // pointer, or the whole display over the desktop.
                updateHover(at: start)
                var picked = pickedWindows
                if let window = hoverWindow, !picked.contains(where: { $0.windowID == window.windowID }) {
                    picked.append(window)
                }
                if picked.isEmpty {
                    selection = bounds
                } else {
                    selectWindows(picked)
                }
            }
            pickedWindows.removeAll()
            enterEditing()
        case .annotating:
            annotations.mouseUp(at: point)
        default:
            break
        }
        layoutToolbar()
        updateCursor(at: point)
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        // Right click cancels, matching most capture tools.
        session?.cancel()
    }

    private func beginCreating(at point: CGPoint) {
        hideToolbar()
        clearWindowLayer()
        phase = .choosing
        selection = CGRect(origin: point, size: .zero)
        drag = .creating(point)
    }

    private func enterEditing() {
        phase = .editing
        annotations.clampRect = selection
        session?.activate(self)
        showToolbar()
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard phase == .choosing, !isCreating, !pickedWindows.isEmpty,
              event.modifierFlags.intersection([.shift, .command]).isEmpty else { return }
        finishPickedWindows()
    }

    private func finishPickedWindows() {
        let picked = pickedWindows
        pickedWindows.removeAll()
        selectWindows(picked)
        enterEditing()
        needsDisplay = true
    }

    private func selectWindows(_ picked: [CaptureWindowInfo]) {
        guard let session else { return }
        // Keep the on-screen stacking order (session.windows is front to back).
        let ordered = session.windows.filter { window in
            picked.contains { $0.windowID == window.windowID }
        }
        let rects = ordered.map { localRect($0.frame) }
        guard let first = rects.first else { return }
        selection = rects.dropFirst().reduce(first) { $0.union($1) }.intersection(bounds)

        // Use occlusion-free window captures only when every window is fully
        // on this display; otherwise fall back to the frozen screen.
        guard rects.allSatisfy({ bounds.contains($0) }) else { return }
        windowLayers = Array(zip(ordered, rects)).reversed().map { WindowLayer(info: $0.0, rect: $0.1) }
        let scale = display.scale
        for layer in windowLayers {
            let windowID = layer.info.windowID
            Task { [weak self] in
                let image = await ScreenshotService.shared.captureWindowImage(windowID: windowID)
                guard let self, let image,
                      let index = windowLayers.firstIndex(where: { $0.info.windowID == windowID }) else { return }
                windowLayers[index].image = image
                windowLayers[index].pixellated = ScreenshotImageUtilities.pixellate(image, blockSize: 10 * scale)
                needsDisplay = true
            }
        }
    }

    private func clearWindowLayer() {
        windowLayers.removeAll()
    }

    private func handleRects() -> [(Handle, CGRect)] {
        let r = selection
        let size: CGFloat = 14
        func box(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
        }
        return [
            (.topLeft, box(r.minX, r.maxY)),
            (.top, box(r.midX, r.maxY)),
            (.topRight, box(r.maxX, r.maxY)),
            (.right, box(r.maxX, r.midY)),
            (.bottomRight, box(r.maxX, r.minY)),
            (.bottom, box(r.midX, r.minY)),
            (.bottomLeft, box(r.minX, r.minY)),
            (.left, box(r.minX, r.midY))
        ]
    }

    private func handle(at point: CGPoint) -> Handle? {
        guard phase == .editing else { return nil }
        return handleRects().first { $0.1.contains(point) }?.0
    }

    private func resized(_ original: CGRect, handle: Handle, dx: CGFloat, dy: CGFloat) -> CGRect {
        var minX = original.minX, maxX = original.maxX
        var minY = original.minY, maxY = original.maxY
        switch handle {
        case .left, .topLeft, .bottomLeft: minX += dx
        case .right, .topRight, .bottomRight: maxX += dx
        default: break
        }
        switch handle {
        case .top, .topLeft, .topRight: maxY += dy
        case .bottom, .bottomLeft, .bottomRight: minY += dy
        default: break
        }
        let rect = CGRect(
            x: min(minX, maxX),
            y: min(minY, maxY),
            width: max(1, abs(maxX - minX)),
            height: max(1, abs(maxY - minY))
        )
        return rect.intersection(bounds)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let session else { return }
        if let active = session.activeView, active !== self {
            active.keyDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        switch event.keyCode {
        case 53: // Esc
            session.cancel()
            return
        case 36, 76: // Return, keypad Enter
            if phase == .editing {
                perform(.copy)
            } else if !pickedWindows.isEmpty {
                session.activate(self)
                finishPickedWindows()
            }
            return
        case 51, 117: // Delete, forward delete
            if annotations.deleteSelected() { return }
        case 123, 124, 125, 126: // Arrows nudge the selection
            if phase == .editing, !annotations.hasAnnotations {
                nudgeSelection(keyCode: event.keyCode, step: flags.contains(.shift) ? 10 : 1)
            }
            return
        default:
            break
        }

        if flags.contains(.command) {
            switch key {
            case "c":
                if phase == .editing { perform(.copy) }
                return
            case "s":
                if phase == .editing { perform(.save) }
                return
            case "z":
                if flags.contains(.shift) { annotations.redo() } else { annotations.undo() }
                return
            default:
                break
            }
        }

        if flags.isDisjoint(with: [.command, .control, .option]) {
            if phase == .choosing, key == "c" {
                copyColorUnderPointer()
                return
            }
            if phase == .editing, let tool = AnnotationTool.allCases.first(where: { $0.shortcutKey == key }) {
                annotations.tool = annotations.tool == tool ? nil : tool
                return
            }
        }
        super.keyDown(with: event)
    }

    private func nudgeSelection(keyCode: UInt16, step: CGFloat) {
        var moved = selection
        switch keyCode {
        case 123: moved.origin.x -= step
        case 124: moved.origin.x += step
        case 125: moved.origin.y -= step
        default: moved.origin.y += step
        }
        moved.origin.x = min(max(moved.minX, bounds.minX), bounds.maxX - moved.width)
        moved.origin.y = min(max(moved.minY, bounds.minY), bounds.maxY - moved.height)
        selection = moved
        clearWindowLayer()
        annotations.clampRect = selection
        layoutToolbar()
        needsDisplay = true
    }

    private func copyColorUnderPointer() {
        guard let mouse, let color = pixelColor(at: mouse) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(Self.hex(color), forType: .string)
        colorCopiedUntil = Date().addingTimeInterval(1.2)
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.needsDisplay = true }
    }

    // MARK: Toolbar

    private func showToolbar() {
        if toolbarHost == nil {
            toolbarModel.showsPin = false
            let host = NSHostingView(rootView: CaptureToolbar(model: toolbarModel))
            addSubview(host)
            toolbarHost = host
        }
        if pinHost == nil {
            let host = NSHostingView(rootView: PinCornerButton { [weak self] in self?.perform(.pin) })
            addSubview(host)
            pinHost = host
        }
        toolbarHost?.isHidden = false
        toolbarModel.sync(from: annotations)
        layoutToolbar()
    }

    private func hideToolbar() {
        toolbarHost?.isHidden = true
        pinHost?.isHidden = true
    }

    private func layoutToolbar() {
        guard let host = toolbarHost else { return }
        guard phase == .editing, !isAdjustingSelection else {
            host.isHidden = true
            pinHost?.isHidden = true
            return
        }
        host.isHidden = false
        layoutPinButton()
        let size = host.fittingSize
        // The hosting view already includes padding around the capsule.
        let gap: CGFloat = 0
        let x = min(max(selection.maxX - size.width, bounds.minX + 4), bounds.maxX - size.width - 4)
        var y = selection.minY - gap - size.height
        if y < bounds.minY + 4 {
            y = selection.maxY + gap
            if y + size.height > bounds.maxY - 4 {
                y = max(selection.minY + gap, bounds.minY + 4)
            }
        }
        host.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func layoutPinButton() {
        guard let pin = pinHost else { return }
        pin.isHidden = false
        let size = pin.fittingSize
        // Just outside the selection's top-right corner, or inside it when
        // the selection reaches the right edge of the screen.
        // Keep clear of the selection's top-right resize handle.
        var x = selection.maxX + 8
        var y = min(selection.maxY - size.height + 8, bounds.maxY - size.height)
        if x + size.width > bounds.maxX {
            x = selection.maxX - size.width - 10
            y = selection.maxY - size.height - 10
        }
        pin.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    // MARK: Actions

    private func perform(_ action: CaptureToolbarAction) {
        guard let session else { return }
        switch action {
        case .undo:
            annotations.undo()
        case .redo:
            annotations.redo()
        case .cancel:
            session.cancel()
        case .scrollCapture:
            let global = selection.offsetBy(dx: display.screen.frame.minX, dy: display.screen.frame.minY)
            session.finish(.scrollCapture(globalRect: global, display: display))
        case .copy, .save, .pin, .ocr, .share, .preview:
            guard let result = renderResult() else {
                session.cancel()
                return
            }
            session.finish(.output(action, result))
        }
    }

    private func renderResult() -> CaptureResult? {
        annotations.commitText()
        annotations.clearSelection()
        let scale = display.scale
        let pixelRect = CGRect(
            x: selection.minX * scale,
            y: selection.minY * scale,
            width: selection.width * scale,
            height: selection.height * scale
        ).integral
        let rect = CGRect(
            x: pixelRect.minX / scale,
            y: pixelRect.minY / scale,
            width: pixelRect.width / scale,
            height: pixelRect.height / scale
        )

        // Window captures keep transparent corners and gaps between windows,
        // and get a macOS-style shadow each (with room around them for it).
        let layered = hasCompleteWindowLayers
        let wantsShadow = layered
            && (UserDefaults.standard.object(forKey: ScreenshotService.windowShadowKey) as? Bool ?? true)
        let padLeft: CGFloat = wantsShadow ? 36 : 0
        let padRight: CGFloat = wantsShadow ? 36 : 0
        let padTop: CGFloat = wantsShadow ? 24 : 0
        let padBottom: CGFloat = wantsShadow ? 48 : 0
        let canvas = CGRect(
            x: rect.minX - padLeft,
            y: rect.minY - padBottom,
            width: rect.width + padLeft + padRight,
            height: rect.height + padTop + padBottom
        )

        guard let context = ScreenshotImageUtilities.makeContext(
            width: Int((canvas.width * scale).rounded()),
            height: Int((canvas.height * scale).rounded())
        ) else { return nil }

        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -canvas.minX, y: -canvas.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        if layered {
            for layer in windowLayers {
                guard let image = layer.image else { continue }
                context.saveGState()
                if wantsShadow {
                    context.setShadow(
                        offset: CGSize(width: 0, height: -14 * scale),
                        blur: 34 * scale,
                        color: CGColor(gray: 0, alpha: 0.45)
                    )
                }
                context.draw(image, in: layer.rect)
                context.restoreGState()
            }
        } else {
            context.draw(display.image, in: bounds)
        }
        context.saveGState()
        context.clip(to: rect)
        annotations.draw(includeChrome: false)
        context.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        guard let image = context.makeImage() else { return nil }
        let globalFrame = canvas.offsetBy(dx: display.screen.frame.minX, dy: display.screen.frame.minY)
        return CaptureResult(image: image, scale: scale, globalFrame: globalFrame)
    }

    // MARK: Drawing

    private func drawPixellatedBackground() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if let pixellated { context.draw(pixellated, in: bounds) }
        for layer in windowLayers {
            if let pixellated = layer.pixellated { context.draw(pixellated, in: layer.rect) }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let showsSelection = !isPassive && (phase == .editing || isCreating)
        let pickedRects = pickedWindows.map { localRect($0.frame).intersection(bounds) }

        // Frozen screen, dimmed, with the selection / hovered / picked
        // windows shown at full brightness.
        context.draw(display.image, in: bounds)
        context.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
        context.fill(bounds)
        var holes: [CGRect] = []
        if showsSelection {
            holes = [selection]
        } else if !isPassive {
            holes = pickedRects + (hoverRect.map { [$0] } ?? [])
        }
        holes = holes.filter { !$0.isEmpty }
        if !holes.isEmpty {
            context.saveGState()
            context.addRects(holes)
            context.clip()
            context.draw(display.image, in: bounds)
            context.restoreGState()
        }

        if phase == .editing {
            context.saveGState()
            context.clip(to: selection)
            for layer in windowLayers {
                // Occlusion-free window pixels on top of the frozen screen.
                if let image = layer.image { context.draw(image, in: layer.rect) }
            }
            annotations.draw(includeChrome: true)
            context.restoreGState()
        }

        if !isPassive, phase == .choosing, !isCreating {
            context.saveGState()
            context.setFillColor(accent.withAlphaComponent(0.12).cgColor)
            context.setStrokeColor(accent.cgColor)
            context.setLineWidth(3)
            for rect in pickedRects where !rect.isEmpty {
                context.fill(rect)
                context.stroke(rect.insetBy(dx: 1.5, dy: 1.5))
            }
            if let hoverRect, !hoverRect.isEmpty {
                context.fill(hoverRect)
                context.stroke(hoverRect.insetBy(dx: 1.5, dy: 1.5))
            }
            context.restoreGState()
        }

        if showsSelection, !selection.isEmpty {
            context.saveGState()
            context.setStrokeColor(accent.cgColor)
            context.setLineWidth(1)
            context.stroke(selection.insetBy(dx: -0.5, dy: -0.5))
            context.restoreGState()
            if phase == .editing { drawHandles() }
            drawSizeLabel()
        }

        if !isPassive, phase == .choosing, let mouse, bounds.contains(mouse) {
            drawMagnifier(at: mouse)
        }
    }

    private func drawHandles() {
        for (_, rect) in handleRects() {
            let dot = rect.insetBy(dx: 3, dy: 3)
            let path = NSBezierPath(ovalIn: dot)
            NSColor.white.setFill()
            path.fill()
            path.lineWidth = 1.5
            accent.setStroke()
            path.stroke()
        }
    }

    private func drawSizeLabel() {
        let scale = display.scale
        var label = "\(Int((selection.width * scale).rounded())) × \(Int((selection.height * scale).rounded()))"
        if let millimetersPerPoint {
            // Physical size on this display, like Xnip's physical-unit indicator.
            label += String(
                format: "  ·  %.1f × %.1f cm",
                selection.width * millimetersPerPoint / 10,
                selection.height * millimetersPerPoint / 10
            )
        }
        let text = label as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attributes)
        var origin = CGPoint(x: selection.minX, y: selection.maxY + 6)
        if origin.y + size.height + 4 > bounds.maxY {
            origin = CGPoint(x: selection.minX + 6, y: selection.maxY - size.height - 10)
        }
        origin.x = min(origin.x, bounds.maxX - size.width - 12)
        let background = CGRect(x: origin.x, y: origin.y, width: size.width + 10, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: background, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: origin.x + 5, y: origin.y + 2), withAttributes: attributes)
    }

    private func pixelColor(at point: CGPoint) -> NSColor? {
        let scale = display.scale
        let x = Int(point.x * scale)
        let y = Int((bounds.height - point.y) * scale)
        guard x >= 0, y >= 0, x < bitmap.pixelsWide, y < bitmap.pixelsHigh else { return nil }
        return bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
    }

    private static func hex(_ color: NSColor) -> String {
        String(
            format: "#%02X%02X%02X",
            Int((color.redComponent * 255).rounded()),
            Int((color.greenComponent * 255).rounded()),
            Int((color.blueComponent * 255).rounded())
        )
    }

    private func drawMagnifier(at point: CGPoint) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = display.scale
        let radius = 7
        let cell: CGFloat = 8
        let zoomSize = CGFloat(radius * 2 + 1) * cell
        let infoHeight: CGFloat = 52

        var origin = CGPoint(x: point.x + 22, y: point.y - 22 - zoomSize - infoHeight)
        if origin.x + zoomSize > bounds.maxX { origin.x = point.x - 22 - zoomSize }
        if origin.y < bounds.minY { origin.y = point.y + 22 }
        let zoomRect = CGRect(x: origin.x, y: origin.y + infoHeight, width: zoomSize, height: zoomSize)
        let infoRect = CGRect(x: origin.x, y: origin.y, width: zoomSize, height: infoHeight)

        context.saveGState()
        context.setFillColor(NSColor.black.cgColor)
        context.fill(zoomRect)

        let px = Int(point.x * scale)
        let py = Int((bounds.height - point.y) * scale)
        let crop = CGRect(x: px - radius, y: py - radius, width: radius * 2 + 1, height: radius * 2 + 1)
        let imageRect = CGRect(x: 0, y: 0, width: display.image.width, height: display.image.height)
        let visible = crop.intersection(imageRect)
        if !visible.isEmpty, let cropped = display.image.cropping(to: visible) {
            let destination = CGRect(
                x: zoomRect.minX + (visible.minX - crop.minX) * cell,
                y: zoomRect.maxY - (visible.maxY - crop.minY) * cell,
                width: visible.width * cell,
                height: visible.height * cell
            )
            context.interpolationQuality = .none
            context.draw(cropped, in: destination)
        }

        // Crosshair through the centre pixel.
        let centerCell = CGRect(
            x: zoomRect.minX + CGFloat(radius) * cell,
            y: zoomRect.minY + CGFloat(radius) * cell,
            width: cell,
            height: cell
        )
        context.setFillColor(accent.withAlphaComponent(0.35).cgColor)
        context.fill(CGRect(x: zoomRect.minX, y: centerCell.minY, width: zoomRect.width, height: cell))
        context.fill(CGRect(x: centerCell.minX, y: zoomRect.minY, width: cell, height: zoomRect.height))
        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(1)
        context.stroke(centerCell.insetBy(dx: 0.5, dy: 0.5))
        context.stroke(zoomRect.insetBy(dx: 0.5, dy: 0.5))

        context.setFillColor(NSColor.black.withAlphaComponent(0.8).cgColor)
        context.fill(infoRect)
        context.restoreGState()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.white
        ]
        let line1: String
        if isCreating {
            line1 = "\(Int((selection.width * scale).rounded())) × \(Int((selection.height * scale).rounded()))"
        } else {
            line1 = "\(Int(point.x)), \(Int(bounds.height - point.y))"
        }
        (line1 as NSString).draw(at: CGPoint(x: infoRect.minX + 6, y: infoRect.maxY - 16), withAttributes: attributes)

        if let color = pixelColor(at: point) {
            let swatch = CGRect(x: infoRect.minX + 6, y: infoRect.maxY - 31, width: 11, height: 11)
            color.setFill()
            NSBezierPath(rect: swatch).fill()
            NSColor.white.setStroke()
            NSBezierPath(rect: swatch).stroke()
            (Self.hex(color) as NSString).draw(
                at: CGPoint(x: swatch.maxX + 5, y: swatch.minY - 1),
                withAttributes: attributes
            )
        }

        let copied = (colorCopiedUntil ?? .distantPast) > Date()
        let hint = copied ? L10n.screenshotColorCopied : L10n.screenshotColorHint
        let hintAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5),
            .foregroundColor: copied ? NSColor.systemGreen : NSColor.white.withAlphaComponent(0.65)
        ]
        (hint as NSString).draw(at: CGPoint(x: infoRect.minX + 6, y: infoRect.minY + 4), withAttributes: hintAttributes)
    }
}
