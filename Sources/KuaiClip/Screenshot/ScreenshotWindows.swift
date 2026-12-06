import AppKit

// MARK: - Pinned image

/// A screenshot pinned above other windows. Drag to move, scroll or pinch
/// to zoom, double-click or Esc to close, right-click for more.
@MainActor
final class PinWindowController: NSObject {
    private static var controllers: [PinWindowController] = []

    /// Window numbers of open pins, so captures can keep them visible.
    static var windowNumbers: [Int] { controllers.map { $0.panel.windowNumber } }

    let image: CGImage
    let scale: CGFloat
    private let panel: PinPanel
    private let imageView: PinImageView
    private var zoom: CGFloat = 1

    private var pointSize: CGSize {
        CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    }

    static func show(_ result: CaptureResult) {
        let size = result.pointSize
        let frame = CGRect(
            x: result.globalFrame.midX - size.width / 2,
            y: result.globalFrame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        show(image: result.image, scale: result.scale, frame: frame)
    }

    static func show(image: CGImage, scale: CGFloat, frame: CGRect? = nil) {
        let controller = PinWindowController(image: image, scale: scale, frame: frame)
        controllers.append(controller)
        NSApp.activate(ignoringOtherApps: true)
        controller.panel.makeKeyAndOrderFront(nil)
    }

    private init(image: CGImage, scale: CGFloat, frame: CGRect?) {
        self.image = image
        self.scale = scale
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        var initialFrame = frame ?? CGRect(origin: .zero, size: size)
        if frame == nil, let screen = NSScreen.main {
            initialFrame.origin = CGPoint(
                x: screen.visibleFrame.midX - size.width / 2,
                y: screen.visibleFrame.midY - size.height / 2
            )
        }
        panel = PinPanel(contentRect: initialFrame, styleMask: [.borderless], backing: .buffered, defer: false)
        imageView = PinImageView(frame: NSRect(origin: .zero, size: initialFrame.size))
        super.init()

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        imageView.image = image
        imageView.controller = self
        imageView.autoresizingMask = [.width, .height]
        panel.contentView = imageView
        panel.makeFirstResponder(imageView)
    }

    func setZoom(_ value: CGFloat, anchor: CGPoint? = nil) {
        let newZoom = min(max(value, 0.1), 8)
        let old = panel.frame
        let newSize = CGSize(width: pointSize.width * newZoom, height: pointSize.height * newZoom)
        let anchorPoint = anchor ?? CGPoint(x: old.midX, y: old.midY)
        let rx = (anchorPoint.x - old.minX) / max(old.width, 1)
        let ry = (anchorPoint.y - old.minY) / max(old.height, 1)
        let origin = CGPoint(x: anchorPoint.x - rx * newSize.width, y: anchorPoint.y - ry * newSize.height)
        panel.setFrame(CGRect(origin: origin, size: newSize), display: true)
        zoom = newZoom
        imageView.showZoomBadge(newZoom)
    }

    func zoom(by factor: CGFloat, anchor: CGPoint?) {
        setZoom(zoom * factor, anchor: anchor)
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
        }
        add(L10n.copy, #selector(copyImage), "c")
        add(L10n.screenshotSave, #selector(saveImage), "s")
        add(L10n.ocrAction, #selector(recognizeText))
        add(L10n.screenshotShare, #selector(shareImage))
        add(L10n.screenshotOpenInPreview, #selector(openInPreview))
        add(L10n.screenshotEditInEditor, #selector(openInEditor))
        menu.addItem(.separator())
        add(L10n.screenshotActualSize, #selector(actualSize), "0")
        menu.addItem(.separator())
        add(L10n.close, #selector(close), "w")
        return menu
    }

    @objc func copyImage() {
        ScreenshotService.shared.copy(image: image, scale: scale)
    }

    @objc func saveImage() {
        ScreenshotService.shared.save(image: image, scale: scale)
    }

    @objc func shareImage() {
        ScreenshotService.shared.share(image: image, scale: scale)
    }

    @objc func openInPreview() {
        ScreenshotService.shared.openInPreview(image: image, scale: scale)
    }

    @objc func recognizeText() {
        ScreenshotService.shared.recognizeText(image: image, scale: scale)
    }

    @objc func openInEditor() {
        ScreenshotService.shared.openEditor(image: image, scale: scale)
        close()
    }

    @objc func actualSize() {
        setZoom(1)
    }

    @objc func close() {
        panel.orderOut(nil)
        DispatchQueue.main.async { [self] in
            Self.controllers.removeAll { $0 === self }
        }
    }
}

final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class PinImageView: NSView {
    var image: CGImage?
    weak var controller: PinWindowController?
    private var zoomBadge: String?
    private var badgeToken = 0

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if let image {
            context.interpolationQuality = .high
            context.draw(image, in: bounds)
        }
        context.setStrokeColor(NSColor(srgbRed: 0.16, green: 0.55, blue: 1.0, alpha: 0.85).cgColor)
        context.setLineWidth(1)
        context.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))

        if let zoomBadge {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let size = (zoomBadge as NSString).size(withAttributes: attributes)
            let rect = CGRect(x: 6, y: bounds.maxY - size.height - 10, width: size.width + 10, height: size.height + 4)
            NSColor.black.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            (zoomBadge as NSString).draw(at: CGPoint(x: rect.minX + 5, y: rect.minY + 2), withAttributes: attributes)
        }
    }

    func showZoomBadge(_ zoom: CGFloat) {
        zoomBadge = "\(Int((zoom * 100).rounded()))%"
        badgeToken += 1
        let token = badgeToken
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, badgeToken == token else { return }
            zoomBadge = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            controller?.close()
            return
        }
        window?.performDrag(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
        guard delta != 0 else { return }
        controller?.zoom(by: 1 + delta, anchor: NSEvent.mouseLocation)
    }

    override func magnify(with event: NSEvent) {
        controller?.zoom(by: 1 + event.magnification, anchor: NSEvent.mouseLocation)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.makeMenu()
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 53 {
            controller?.close()
            return
        }
        if flags.contains(.command) {
            switch key {
            case "c": controller?.copyImage(); return
            case "s": controller?.saveImage(); return
            case "w": controller?.close(); return
            case "0": controller?.actualSize(); return
            case "=", "+": controller?.zoom(by: 1.25, anchor: nil); return
            case "-": controller?.zoom(by: 0.8, anchor: nil); return
            default: break
            }
        }
        super.keyDown(with: event)
    }
}

// MARK: - OCR result

@MainActor
final class OCRResultWindowController: NSObject {
    private static var controllers: [OCRResultWindowController] = []

    private let window: NSWindow
    private let textView: NSTextView

    static func show(text: String) {
        // Drop controllers whose windows were closed.
        controllers.removeAll { !$0.window.isVisible }
        let controller = OCRResultWindowController(text: text)
        controllers.append(controller)
        controller.window.center()
        NSApp.activate(ignoringOtherApps: true)
        controller.window.makeKeyAndOrderFront(nil)
    }

    private init(text: String) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 320),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        textView = NSTextView(frame: .zero)
        super.init()

        window.title = L10n.ocrResultTitle
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 320, height: 200)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = true
        textView.isRichText = false
        textView.font = .systemFont(ofSize: 13)
        textView.string = text
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView

        let copyButton = NSButton(title: L10n.ocrCopy, target: self, action: #selector(copyText))
        copyButton.bezelStyle = .rounded
        copyButton.keyEquivalent = "\r"
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(scrollView)
        content.addSubview(copyButton)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: content.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: copyButton.topAnchor, constant: -10),
            copyButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            copyButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])
        window.contentView = content
    }

    @objc private func copyText() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(textView.string, forType: .string)
        window.orderOut(nil)
        DispatchQueue.main.async { [self] in
            Self.controllers.removeAll { $0 === self }
        }
    }
}

// MARK: - Share menu

/// Shows the macOS share menu at a screen point. The menu needs a view to
/// anchor to, so a tiny transparent panel is placed there while it is open.
@MainActor
final class ShareController: NSObject, NSSharingServicePickerDelegate {
    private static var current: ShareController?
    private let panel: NSPanel

    static func show(items: [Any], at point: CGPoint) {
        current?.close()
        let controller = ShareController(point: point)
        current = controller
        controller.present(items)
    }

    private init(point: CGPoint) {
        panel = NSPanel(
            contentRect: CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    private func present(_ items: [Any]) {
        guard let anchor = panel.contentView else { return }
        panel.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = self
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        // Called on the main thread once a service is picked or the menu is dismissed.
        MainActor.assumeIsolated {
            self.close()
        }
    }

    private func close() {
        panel.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }
}
