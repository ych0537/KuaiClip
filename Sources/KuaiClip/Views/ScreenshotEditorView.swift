import AppKit
import SwiftUI

/// Standalone editor used for images that don't fit the in-place overlay:
/// scrolling captures and pinned images sent back for editing.
@MainActor
final class ScreenshotEditorWindowController: NSObject {
    private static var controllers: [ScreenshotEditorWindowController] = []

    private let window: NSWindow
    private let canvas: EditorCanvasView
    private let toolbarModel = CaptureToolbarModel()
    private let scale: CGFloat

    static func show(image: CGImage, scale: CGFloat) {
        controllers.removeAll { !$0.window.isVisible }
        let controller = ScreenshotEditorWindowController(image: image, scale: scale)
        controllers.append(controller)
        controller.window.center()
        NSApp.activate(ignoringOtherApps: true)
        controller.window.makeKeyAndOrderFront(nil)
        controller.scrollToTop()
    }

    private init(image: CGImage, scale: CGFloat) {
        self.scale = scale
        let pointSize = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let toolbarHeight: CGFloat = 76
        let canvasWidth = min(pointSize.width, visible.width - 120)
        let zoom = canvasWidth / max(pointSize.width, 1)
        let canvasSize = CGSize(width: canvasWidth, height: pointSize.height * zoom)

        let windowSize = NSSize(
            width: min(max(canvasSize.width + 40, 720), visible.width - 40),
            height: min(max(canvasSize.height + 40 + toolbarHeight, 460), visible.height - 40)
        )
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        canvas = EditorCanvasView(frame: NSRect(origin: .zero, size: canvasSize), image: image)
        super.init()

        window.title = "\(L10n.screenshotEditor) — \(image.width) × \(image.height)"
        window.minSize = NSSize(width: 720, height: 420)
        window.isReleasedWhenClosed = false

        let scrollView = NSScrollView()
        scrollView.contentView = CenteringClipView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(white: 0.12, alpha: 1)
        scrollView.documentView = canvas
        // Let the end of the image scroll clear of the floating toolbar.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 76, right: 0)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        toolbarModel.showsScrollCapture = false
        let toolbar = NSHostingView(rootView: CaptureToolbar(model: toolbarModel))
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.setContentHuggingPriority(.required, for: .vertical)
        toolbar.setContentCompressionResistancePriority(.required, for: .vertical)

        let content = NSView()
        content.addSubview(scrollView)
        content.addSubview(toolbar)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: content.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            // The toolbar floats over the image like Xnip's, with no bar
            // behind it; it grows upward when its options row appears.
            toolbar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6),
            toolbar.centerXAnchor.constraint(equalTo: content.centerXAnchor)
        ])
        window.contentView = content

        // The window must never be narrower than the floating toolbar, or its
        // icons are clipped at both ends (narrow scrolling captures open at
        // the minimum width). Size from the toolbar's real fitting width.
        let toolbarWidth = ceil(toolbar.fittingSize.width)
        let minWidth = min(max(720, toolbarWidth + 20), visible.width - 40)
        window.minSize = NSSize(width: minWidth, height: window.minSize.height)
        if window.contentLayoutRect.width < minWidth {
            window.setContentSize(NSSize(width: minWidth, height: window.contentLayoutRect.height))
        }

        let annotations = canvas.annotations
        annotations.onChange = { [weak self] in
            guard let self else { return }
            toolbarModel.sync(from: canvas.annotations)
        }
        toolbarModel.onSelectTool = { [weak self] tool in
            guard let self else { return }
            canvas.annotations.tool = tool
            window.makeFirstResponder(canvas)
        }
        toolbarModel.onStyleChange = { [weak self] style in
            self?.canvas.annotations.style = style
            style.save()
        }
        toolbarModel.onAction = { [weak self] action in self?.perform(action) }
        canvas.onAction = { [weak self] action in self?.perform(action) }
        toolbarModel.sync(from: annotations)
        window.makeFirstResponder(canvas)
    }

    private func scrollToTop() {
        guard let clip = canvas.enclosingScrollView?.contentView else { return }
        let y = max(0, canvas.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        canvas.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    private func perform(_ action: CaptureToolbarAction) {
        switch action {
        case .undo:
            canvas.annotations.undo()
        case .redo:
            canvas.annotations.redo()
        case .cancel:
            window.performClose(nil)
        case .scrollCapture:
            break
        case .copy:
            guard let image = canvas.renderedImage() else { return }
            ScreenshotService.shared.copy(image: image, scale: scale)
            window.orderOut(nil)
        case .save:
            guard let image = canvas.renderedImage() else { return }
            ScreenshotService.shared.save(image: image, scale: scale)
        case .pin:
            guard let image = canvas.renderedImage() else { return }
            PinWindowController.show(image: image, scale: scale)
        case .ocr:
            guard let image = canvas.renderedImage() else { return }
            ScreenshotService.shared.recognizeText(image: image, scale: scale)
        case .share:
            guard let image = canvas.renderedImage() else { return }
            ScreenshotService.shared.share(image: image, scale: scale)
        case .preview:
            guard let image = canvas.renderedImage() else { return }
            ScreenshotService.shared.openInPreview(image: image, scale: scale)
        }
    }
}

final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width {
            rect.origin.x = (document.frame.width - rect.width) / 2
        }
        if rect.height > document.frame.height {
            rect.origin.y = (document.frame.height - rect.height) / 2
        }
        return rect
    }
}

@MainActor
final class EditorCanvasView: NSView {
    let annotations = AnnotationController()
    var onAction: ((CaptureToolbarAction) -> Void)?

    private let image: CGImage
    private lazy var pixellated: CGImage? = ScreenshotImageUtilities.pixellate(
        image,
        blockSize: max(8, CGFloat(image.width) / bounds.width * 10)
    )
    private var trackingArea: NSTrackingArea?

    init(frame: NSRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
        annotations.hostView = self
        annotations.clampRect = bounds
        annotations.mosaicSource = { [weak self] in
            guard let self, let pixellated, let context = NSGraphicsContext.current?.cgContext else { return }
            context.draw(pixellated, in: bounds)
        }
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow, .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.draw(image, in: bounds)
        annotations.draw(includeChrome: true)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        (annotations.cursor(at: point) ?? .arrow).set()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        annotations.mouseDown(at: convert(event.locationInWindow, from: nil), clickCount: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        annotations.mouseDragged(
            to: convert(event.locationInWindow, from: nil),
            constrain: event.modifierFlags.contains(.shift)
        )
        autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        annotations.mouseUp(at: convert(event.locationInWindow, from: nil))
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch event.keyCode {
        case 51, 117:
            if annotations.deleteSelected() { return }
        case 53:
            if annotations.tool != nil {
                annotations.tool = nil
                return
            }
        default:
            break
        }
        if flags.contains(.command) {
            switch key {
            case "z":
                if flags.contains(.shift) { annotations.redo() } else { annotations.undo() }
                return
            case "c": onAction?(.copy); return
            case "s": onAction?(.save); return
            default: break
            }
        }
        if flags.isDisjoint(with: [.command, .control, .option]),
           let tool = AnnotationTool.allCases.first(where: { $0.shortcutKey == key }) {
            annotations.tool = annotations.tool == tool ? nil : tool
            return
        }
        super.keyDown(with: event)
    }

    func renderedImage() -> CGImage? {
        annotations.commitText()
        annotations.clearSelection()
        guard let context = ScreenshotImageUtilities.makeContext(width: image.width, height: image.height) else {
            return nil
        }
        context.scaleBy(x: CGFloat(image.width) / bounds.width, y: CGFloat(image.height) / bounds.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.draw(image, in: bounds)
        annotations.draw(includeChrome: false)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
