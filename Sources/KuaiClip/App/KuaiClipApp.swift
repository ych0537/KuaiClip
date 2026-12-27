import SwiftUI
import AppKit

/// Main application entry point
@main
struct KuaiClipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            PreferencesView()
        }
    }
}

/// Application delegate - manages lifecycle, clipboard, hotkeys, menu bar
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // KuaiClip is a menu bar app and never wants macOS to restore its windows
        // at login ("Reopen windows when logging back in"), otherwise the SwiftUI
        // Settings scene reappears on every boot. Must be set before restoration.
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("[KuaiClip] Application launched")

        // Migrate large clipboard history out of UserDefaults before StoreKit
        // or any other subsystem attempts to update the preferences domain.
        _ = HistoryStore.shared

        // Screenshots left over from a previous run (for example after a crash).
        ScreenshotService.removeTemporaryImages()

        NSApp.setActivationPolicy(.accessory)
        AppTheme.applyAppearance(AppTheme.migrateStoredAppearance())
        if let icon = AppIconTheme.selected.appImage {
            NSApp.applicationIconImage = icon
        }

        // New installations launch at login by default. A persisted user choice
        // still takes precedence over the registered default.
        LoginItemManager.applyConfiguredValue()

        // Set up menu bar
        MenuBarManager.shared.setup()

        // Start clipboard monitoring
        ClipboardMonitor.shared.start()

        // Register global hotkey
        HotkeyManager.shared.onHotkeyPressed = { [weak self] in
            self?.handleHotkeyPressed()
        }
        HotkeyManager.shared.onScreenshotHotkeyPressed = {
            ScreenshotService.shared.startCapture()
        }
        HotkeyManager.shared.register()

        // Intercept CMD+, globally since LSUIElement hides the app menu
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 43, event.modifierFlags.contains(.command) {
                self?.openPreferences()
                return nil
            }
            return event
        }

        // First-launch accessibility check (only once)
        showAccessibilityPromptIfNeeded()

        // Close any SwiftUI Settings window that the system opened during launch
        // (state restoration / login launch). Preferences are shown only on demand
        // through MenuBarManager.showPreferences().
        closeAutoOpenedSettingsWindows()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.closeAutoOpenedSettingsWindows()
        }

        print("[KuaiClip] Initialization complete")
    }

    func applicationShouldSaveApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldRestoreApplicationState(_ app: NSApplication) -> Bool { false }

    private func closeAutoOpenedSettingsWindows() {
        for window in NSApp.windows {
            guard let id = window.identifier?.rawValue,
                  id.localizedCaseInsensitiveContains("Settings") else { continue }
            window.isRestorable = false
            window.close()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        print("[KuaiClip] Application terminating")
        ClipboardMonitor.shared.stop()
        HotkeyManager.shared.unregister()
        ScreenshotService.removeTemporaryImages()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        HotkeyManager.shared.reregisterIfPermissionChanged()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MenuBarManager.shared.showPopup()
        }
        // We handled it ourselves; returning true would let SwiftUI perform its
        // default reopen behaviour, which can open the Settings scene.
        return false
    }

    private func handleHotkeyPressed() {
        MenuBarManager.shared.togglePopup()
    }

    private func openPreferences() {
        MenuBarManager.shared.showPreferences()
    }

    // MARK: - Accessibility Prompt

    private func showAccessibilityPromptIfNeeded() {
        let key = "kuaiclip_hasShownAccessibilityPrompt"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)

        // Only prompt if double-tap is the selected mode AND accessibility not granted
        guard HotkeyManager.shared.useDoubleTap, !CGPreflightListenEventAccess() else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let alert = NSAlert()
            alert.messageText = L10n.accessibilityTitle
            alert.informativeText = L10n.accessibilityBody
            alert.alertStyle = .informational
            alert.addButton(withTitle: L10n.openSystemSettings)
            alert.addButton(withTitle: L10n.useFallback)
            alert.addButton(withTitle: L10n.openPreferences)

            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                _ = CGRequestListenEventAccess()
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
                )
            case .alertSecondButtonReturn:
                // Switch to Carbon hotkey mode
                HotkeyManager.shared.useDoubleTap = false
                HotkeyManager.shared.register()
            case .alertThirdButtonReturn:
                self.openPreferences()
            default:
                break
            }
        }
    }
}
