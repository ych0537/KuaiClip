import AppKit
import CoreGraphics
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Xnip-style screenshots: one hotkey freezes every display, the user clicks
/// a window or drags a region, annotates in place, then copies, saves, pins,
/// runs OCR or starts a scrolling capture.
@MainActor
final class ScreenshotService: NSObject {
    static let shared = ScreenshotService()
    nonisolated static let windowShadowKey = "screenshot_window_shadow"
    private static let saveDirectoryKey = "screenshot_save_directory"
    nonisolated static let fileNamePatternKey = "screenshot_filename_pattern"
    nonisolated static let defaultFileNamePattern = "KuaiClip {date} {time}"

    private var session: CaptureSession?
    private var isStarting = false
    private var latestContent: SCShareableContent?
    private var scrollCapture: ScrollCaptureController?

    // MARK: Start

    func startCapture() {
        guard PurchaseManager.shared.accessState.hasFullAccess else {
            presentUpgradeRequired()
            return
        }
        guard session == nil, scrollCapture == nil, !isStarting else { return }
        MenuBarManager.shared.dismissPopup()

        guard ensureScreenCaptureAccess() else {
            presentScreenCapturePermissionRequired()
            return
        }

        isStarting = true
        Task { [self] in
            defer { isStarting = false }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                latestContent = content

                var displays: [CaptureDisplay] = []
                for screen in NSScreen.screens {
                    guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                          let scDisplay = content.displays.first(where: {
                              $0.displayID == CGDirectDisplayID(number.uint32Value)
                          }) else { continue }
                    let image = try await captureFrozenImage(of: scDisplay, screen: screen, content: content)
                    displays.append(CaptureDisplay(
                        screen: screen,
                        scDisplay: scDisplay,
                        image: image,
                        scale: screen.backingScaleFactor
                    ))
                }
                guard !displays.isEmpty else { throw ScreenshotCaptureError.noDisplay }

                let newSession = CaptureSession(displays: displays, windows: Self.onScreenWindows())
                newSession.onComplete = { [weak self, weak newSession] outcome in
                    guard let self else { return }
                    if session === newSession { session = nil }
                    if let outcome { handle(outcome) }
                }
                session = newSession
                newSession.begin()
            } catch {
                presentError(error.localizedDescription)
            }
        }
    }

    private func captureFrozenImage(
        of display: SCDisplay,
        screen: NSScreen,
        content: SCShareableContent
    ) async throws -> CGImage {
        // Hide KuaiClip's own windows (the popup may still be fading out),
        // but keep pinned screenshots visible like any other window.
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApplications = content.applications.filter { $0.processID == ownPID }
        let pinNumbers = Set(PinWindowController.windowNumbers.map { CGWindowID($0) })
        let pinned = content.windows.filter { pinNumbers.contains($0.windowID) }
        let filter = SCContentFilter(
            display: display,
            excludingApplications: ownApplications,
            exceptingWindows: pinned
        )
        let configuration = SCStreamConfiguration()
        let scale = screen.backingScaleFactor
        configuration.width = max(1, Int(screen.frame.width * scale))
        configuration.height = max(1, Int(screen.frame.height * scale))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    /// Normal-layer windows on screen, front to back, in AppKit coordinates.
    private static func onScreenWindows() -> [CaptureWindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let pinNumbers = Set(PinWindowController.windowNumbers)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0

        return list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pidValue = info[kCGWindowOwnerPID as String] as? Int,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let boundsValue = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsValue as CFDictionary)
            else { return nil }
            let pid = pid_t(pidValue)
            if pid == ownPID && !pinNumbers.contains(number) { return nil }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha < 0.01 { return nil }
            guard bounds.width >= 40, bounds.height >= 30 else { return nil }
            let frame = CGRect(
                x: bounds.minX,
                y: primaryHeight - bounds.maxY,
                width: bounds.width,
                height: bounds.height
            )
            return CaptureWindowInfo(windowID: CGWindowID(number), frame: frame, ownerPID: pid)
        }
    }

    /// Occlusion-free pixels of one window, without its system shadow. The
    /// overlay adds its own shadow on export so annotations line up exactly.
    func captureWindowImage(windowID: CGWindowID) async -> CGImage? {
        guard let window = latestContent?.windows.first(where: { $0.windowID == windowID }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let rect = filter.contentRect
        let scale = CGFloat(filter.pointPixelScale)
        configuration.width = max(1, Int(rect.width * scale))
        configuration.height = max(1, Int(rect.height * scale))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    // MARK: Outcomes

    private func handle(_ outcome: CaptureOutcome) {
        switch outcome {
        case .scrollCapture(let rect, let display):
            startScrollCapture(globalRect: rect, display: display)
        case .output(let action, let result):
            switch action {
            case .copy: copy(image: result.image, scale: result.scale)
            case .save: save(image: result.image, scale: result.scale)
            case .pin: PinWindowController.show(result)
            case .ocr: recognizeText(image: result.image, scale: result.scale)
            case .share: share(image: result.image, scale: result.scale)
            case .preview: openInPreview(image: result.image, scale: result.scale)
            default: break
            }
        }
    }

    private func startScrollCapture(globalRect: CGRect, display: CaptureDisplay) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApplications = latestContent?.applications.filter { $0.processID == ownPID } ?? []
        let controller = ScrollCaptureController(
            globalRect: globalRect,
            display: display,
            excludedApplications: ownApplications
        )
        controller.onFinish = { [weak self] image in
            guard let self else { return }
            scrollCapture = nil
            if let image { openEditor(image: image, scale: display.scale) }
        }
        scrollCapture = controller
        controller.start()
    }

    func openEditor(image: CGImage, scale: CGFloat) {
        ScreenshotEditorWindowController.show(image: image, scale: scale)
    }

    func copy(image: CGImage, scale: CGFloat) {
        guard let png = ScreenshotImageUtilities.pngData(image, scale: scale) else { return }
        let nsImage = NSImage(
            cgImage: image,
            size: NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        )
        ClipboardMonitor.shared.setIgnoreNextCopy(true)
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = nsImage.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        HistoryStore.shared.addItem(
            "[\(L10n.image): \(image.width)×\(image.height)]",
            contentType: .image,
            imageData: png
        )
    }

    func save(image: CGImage, scale: CGFloat) {
        guard let data = ScreenshotImageUtilities.pngData(image, scale: scale) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = fileName(for: image)
        let defaults = UserDefaults.standard
        if let path = defaults.string(forKey: Self.saveDirectoryKey) {
            panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try data.write(to: destination, options: .atomic)
            defaults.set(destination.deletingLastPathComponent().path, forKey: Self.saveDirectoryKey)
        } catch {
            presentError(error.localizedDescription)
        }
    }

    /// File name from the user's pattern (Preferences): {date}, {time},
    /// {width} and {height} are replaced.
    func fileName(for image: CGImage) -> String {
        let stored = UserDefaults.standard.string(forKey: Self.fileNamePatternKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pattern = stored.isEmpty ? Self.defaultFileNamePattern : stored
        let now = Date()
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH.mm.ss"
        var name = pattern
            .replacingOccurrences(of: "{date}", with: dateFormatter.string(from: now))
            .replacingOccurrences(of: "{time}", with: timeFormatter.string(from: now))
            .replacingOccurrences(of: "{width}", with: "\(image.width)")
            .replacingOccurrences(of: "{height}", with: "\(image.height)")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        if name.lowercased().hasSuffix(".png") { name = String(name.dropLast(4)) }
        return "\(name).png"
    }

    private static var temporaryImageDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("KuaiClip", isDirectory: true)
    }

    /// Deletes images written for Share and Open in Preview. Called at launch
    /// and quit, when no share or Preview hand-off should still need them.
    static func removeTemporaryImages() {
        let directory = temporaryImageDirectory
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            NSLog("%@", "[KuaiClip] Unable to remove temporary images: \(error.localizedDescription)" as NSString)
        }
    }

    /// Writes the image to a temporary file named by the user's pattern.
    private func temporaryFile(image: CGImage, scale: CGFloat) -> URL? {
        guard let data = ScreenshotImageUtilities.pngData(image, scale: scale) else { return nil }
        let directory = Self.temporaryImageDirectory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(fileName(for: image))
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            presentError(error.localizedDescription)
            return nil
        }
    }

    func share(image: CGImage, scale: CGFloat) {
        guard let url = temporaryFile(image: image, scale: scale) else { return }
        ShareController.show(items: [url], at: NSEvent.mouseLocation)
    }

    func openInPreview(image: CGImage, scale: CGFloat) {
        guard let url = temporaryFile(image: image, scale: scale) else { return }
        if let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
            NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Local images

    /// Choose an image file and annotate it in the editor window.
    func annotateImageFile() {
        guard let picked = chooseImageFile() else { return }
        openEditor(image: picked.image, scale: picked.scale)
    }

    /// Choose an image file and pin it to the screen.
    func pinImageFile() {
        guard let picked = chooseImageFile() else { return }
        PinWindowController.show(image: picked.image, scale: picked.scale)
    }

    /// Pin the image currently on the clipboard.
    func pinClipboardImage() {
        guard let image = NSImage(pasteboard: .general), let picked = Self.cgImage(from: image) else {
            NSSound.beep()
            return
        }
        PinWindowController.show(image: picked.image, scale: picked.scale)
    }

    private func chooseImageFile() -> (image: CGImage, scale: CGFloat)? {
        MenuBarManager.shared.dismissPopup()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return nil }
        return Self.cgImage(from: image)
    }

    private static func cgImage(from image: NSImage) -> (image: CGImage, scale: CGFloat)? {
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let scale = image.size.width > 0 ? max(1, CGFloat(cgImage.width) / image.size.width) : 1
        return (cgImage, scale)
    }

    func recognizeText(image: CGImage, scale: CGFloat) {
        guard let data = ScreenshotImageUtilities.pngData(image, scale: scale) else { return }
        Task {
            do {
                let text = try await OCRService.recognizeText(in: data)
                OCRResultWindowController.show(text: text)
            } catch {
                let alert = NSAlert()
                alert.messageText = L10n.ocrFailedTitle
                alert.informativeText = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    // MARK: Alerts and permissions

    func presentError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = L10n.screenshotFailed
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func ensureScreenCaptureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        return CGRequestScreenCaptureAccess()
    }

    private func presentScreenCapturePermissionRequired() {
        let alert = NSAlert()
        alert.messageText = L10n.screenCapturePermissionTitle
        alert.informativeText = L10n.screenCapturePermissionMessage
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.openSystemSettings)
        alert.addButton(withTitle: L10n.cancel)

        if alert.runModal() == .alertFirstButtonReturn,
           let settingsURL = URL(
               string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
           ) {
            NSWorkspace.shared.open(settingsURL)
        }
    }

    private func presentUpgradeRequired() {
        let alert = NSAlert()
        alert.messageText = L10n.premiumRequired
        alert.informativeText = L10n.premiumRequiredDetail
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.openPreferences)
        alert.addButton(withTitle: L10n.cancel)
        if alert.runModal() == .alertFirstButtonReturn {
            MenuBarManager.shared.showPreferences()
        }
    }
}

enum ScreenshotCaptureError: LocalizedError {
    case noDisplay
    case noWindow

    var errorDescription: String? {
        switch self {
        case .noDisplay: L10n.screenshotNoDisplay
        case .noWindow: L10n.screenshotNoWindow
        }
    }
}
