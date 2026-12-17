import Foundation
import ServiceManagement

enum LoginItemManager {
    static let defaultsKey = "launchAtLogin"
    static let defaultEnabled = true

    static func configuredValue(defaults: UserDefaults = .standard) -> Bool {
        defaults.register(defaults: [defaultsKey: defaultEnabled])
        return defaults.bool(forKey: defaultsKey)
    }

    static func applyConfiguredValue(defaults: UserDefaults = .standard) {
        setEnabled(configuredValue(defaults: defaults))
    }

    /// `SMAppService.mainApp` registers whatever bundle is running. When KuaiClip
    /// runs as a bare SwiftPM executable (e.g. `.build/.../Debug/KuaiClip`), that
    /// registers the raw binary, which macOS opens in Terminal at every login.
    /// Only a real `.app` bundle may become a login item.
    static var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if !isRunningFromAppBundle {
                // Clean up a login item a previous dev build may have registered.
                if SMAppService.mainApp.status != .notRegistered {
                    try SMAppService.mainApp.unregister()
                    NSLog("%@", "[KuaiClip] Removed login item registered by non-bundled executable" as NSString)
                }
                return
            }
            if enabled {
                guard SMAppService.mainApp.status != .enabled else { return }
                try SMAppService.mainApp.register()
            } else {
                guard SMAppService.mainApp.status != .notRegistered else { return }
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("%@", "[KuaiClip] Login item error: \(error.localizedDescription)" as NSString)
        }
    }
}
