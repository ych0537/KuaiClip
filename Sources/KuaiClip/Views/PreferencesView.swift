import SwiftUI
import AppKit
import Carbon

struct PreferencesView: View {
    private enum SettingsTab: String, CaseIterable {
        case general, shortcuts, ai, about
    }

    @AppStorage("maxHistoryItems") private var maxHistoryItems: Int = HistoryStore.defaultUnpinnedItems
    @AppStorage("pollingInterval") private var pollingInterval: Double = 0.5
    @AppStorage(LoginItemManager.defaultsKey) private var launchAtLogin = LoginItemManager.defaultEnabled
    @AppStorage("stripFormattingByDefault") private var stripFormattingByDefault: Bool = false
    @AppStorage("hotkey_useDoubleTap") private var useDoubleTapCommand: Bool = true
    @AppStorage("hotkey_doubleTapSide") private var doubleTapSide: String = HotkeyManager.CommandKeySide.left.rawValue
    @AppStorage("hotkey_keyCode") private var hotkeyKeyCode: Int = 8
    @AppStorage("hotkey_modifiers") private var hotkeyModifiers: Int = 512 | 256
    @AppStorage("screenshot_hotkey_keyCode") private var screenshotHotkeyKeyCode: Int = 1
    @AppStorage("screenshot_hotkey_modifiers") private var screenshotHotkeyModifiers: Int = 512 | 256
    @AppStorage("appLanguage") private var appLanguage: String = "en"
    @AppStorage("appearanceMode") private var appearanceMode: String = "light"
    @AppStorage(AppIconTheme.defaultsKey) private var appIconTheme: String = AppIconTheme.squirrelSolid.rawValue

    @State private var historyCount: Int = 0
    @State private var isRecording: Bool = false
    @State private var isRecordingScreenshot: Bool = false
    @AppStorage(ScreenshotService.windowShadowKey) private var screenshotWindowShadow: Bool = true
    @AppStorage(ScreenshotService.fileNamePatternKey) private var screenshotFileNamePattern: String = ScreenshotService.defaultFileNamePattern
    @State private var recordMonitor: Any?
    @State private var selectedTab: SettingsTab = .general
    @State private var showResetUsageConfirmation = false
    @State private var usageReportCopied = false
    @State private var showShortcutConflict = false
    @State private var inputMonitoringGranted = CGPreflightListenEventAccess()
    @ObservedObject private var usageMetrics = UsageMetrics.shared
#if APP_STORE
    @ObservedObject private var purchaseManager = PurchaseManager.shared
#endif

    private var theme: AppTheme { AppTheme(appearanceMode) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                Text(L10n.general).tag(SettingsTab.general)
                Text(L10n.shortcuts).tag(SettingsTab.shortcuts)
                Text(L10n.aiPolish).tag(SettingsTab.ai)
                Text(L10n.about).tag(SettingsTab.about)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 430)
            .padding(.top, 12)
            .padding(.bottom, 8)

            selectedTabContent
        }
        .frame(width: 520, height: 520)
        .background(theme.background)
        .preferredColorScheme(theme.colorScheme)
        .tint(theme.accent)
        .foregroundStyle(theme.foreground)
        .onAppear {
            maxHistoryItems = min(max(maxHistoryItems, 10), HistoryStore.maxUnpinnedItems)
            HistoryStore.shared.updateMaxItems(maxHistoryItems)
            historyCount = HistoryStore.shared.items.count
            refreshAccessibilityStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAccessibilityStatus()
        }
        .onDisappear { stopRecording() }
        .onChange(of: appLanguage) { _, _ in
            MenuBarManager.shared.refreshLocalization()
        }
        .alert(L10n.resetUsageTitle, isPresented: $showResetUsageConfirmation) {
            Button(L10n.cancel, role: .cancel) {}
            Button(L10n.resetUsageData, role: .destructive) {
                usageMetrics.reset()
                usageReportCopied = false
            }
        } message: {
            Text(L10n.resetUsageMessage)
        }
        .alert(L10n.shortcutConflictTitle, isPresented: $showShortcutConflict) {
            Button(L10n.ok) {}
        } message: {
            Text(L10n.shortcutConflictMessage)
        }
    }

    @ViewBuilder
    private var selectedTabContent: some View {
        switch selectedTab {
        case .general: generalTab
        case .shortcuts: shortcutsTab
        case .ai: AISettingsView()
        case .about: aboutTab
        }
    }

    private var generalTab: some View {
        Form {
            Section(L10n.behavior) {
                LabeledContent {
                    HStack(spacing: 8) {
                        Text("\(maxHistoryItems)")
                            .monospacedDigit()
                            .frame(minWidth: 42, alignment: .trailing)
                        Stepper("", value: $maxHistoryItems, in: 10...HistoryStore.maxUnpinnedItems, step: 10)
                            .labelsHidden()
                            .fixedSize()
                    }
                } label: {
                    settingLabel(L10n.maxHistory, detail: L10n.maxHistoryDetail, icon: "clock.arrow.circlepath")
                }
                .onChange(of: maxHistoryItems) { _, value in
                    HistoryStore.shared.updateMaxItems(value)
                    historyCount = HistoryStore.shared.items.count
                }

                LabeledContent {
                    Picker("", selection: $pollingInterval) {
                        Text("0.25s").tag(0.25)
                        Text("0.5s").tag(0.5)
                        Text("1s").tag(1.0)
                        Text("2s").tag(2.0)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 105)
                } label: {
                    settingLabel(L10n.polling, icon: "waveform.path.ecg")
                }
                .onChange(of: pollingInterval) { _, _ in
                    ClipboardMonitor.shared.updatePollingInterval()
                }

                Toggle(isOn: $launchAtLogin) {
                    settingLabel(L10n.launchAtLogin, icon: "power")
                }
                .onChange(of: launchAtLogin) { _, value in LoginItemManager.setEnabled(value) }

                Toggle(isOn: $stripFormattingByDefault) {
                    settingLabel(L10n.stripFmt, icon: "textformat")
                }
            }

            Section(L10n.language) {
                LabeledContent {
                    Picker("", selection: $appLanguage) {
                        Text("English").tag("en")
                        Text("日本語").tag("ja")
                        Text("简体中文").tag("zh")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 265)
                } label: {
                    settingLabel(L10n.language, icon: "globe")
                }
            }

            Section(L10n.appIcon) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(AppIconTheme.allCases) { icon in
                        Button {
                            appIconTheme = icon.rawValue
                            icon.apply()
                        } label: {
                            VStack(spacing: 6) {
                                if let image = icon.appImage {
                                    Image(nsImage: image)
                                        .resizable()
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                Text(icon.title)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(7)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(
                                        appIconTheme == icon.rawValue ? theme.accent : theme.border,
                                        lineWidth: appIconTheme == icon.rawValue ? 2 : 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section(L10n.data) {
                LabeledContent {
                    Text("\(historyCount)")
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                } label: {
                    settingLabel(L10n.historyItems, icon: "list.clipboard")
                }

                Button(role: .destructive) {
                    HistoryStore.shared.clearAll()
                    historyCount = 0
                } label: {
                    Label(L10n.clearAll, systemImage: "trash")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(theme.background)
    }

    private var shortcutsTab: some View {
        Form {
            Section(L10n.popupActivation) {
                VStack(alignment: .leading, spacing: 10) {
                    settingLabel(L10n.activationMode, icon: "command")

                    Picker("", selection: Binding(
                        get: { useDoubleTapCommand ? doubleTapSide : "custom" },
                        set: { value in
                            if let side = HotkeyManager.CommandKeySide(rawValue: value) {
                                doubleTapSide = side.rawValue
                                useDoubleTapCommand = true
                                HotkeyManager.shared.doubleTapSide = side
                                HotkeyManager.shared.useDoubleTap = true
                            } else {
                                useDoubleTapCommand = false
                                HotkeyManager.shared.useDoubleTap = false
                            }
                        }
                    )) {
                        Text(L10n.doubleTapLeftCompact).tag(HotkeyManager.CommandKeySide.left.rawValue)
                        Text(L10n.doubleTapRightCompact).tag(HotkeyManager.CommandKeySide.right.rawValue)
                        Text(L10n.custom).tag("custom")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity)
                }

                if useDoubleTapCommand && !inputMonitoringGranted {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(L10n.accWarning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(.orange)

                        Text(L10n.accessibilityGrantSteps)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            requestInputMonitoringAccess()
                        } label: {
                            Label(L10n.grantAccessibilityAccess, systemImage: "lock.open")
                        }
                    }
                }

                if !useDoubleTapCommand {
                    LabeledContent {
                        HStack(spacing: 8) {
                            shortcutBadge(HotkeyManager.shared.carbonDescription(
                                keyCode: UInt32(hotkeyKeyCode),
                                modifiers: UInt32(hotkeyModifiers)
                            ))
                            if isRecording {
                                Text(L10n.pressKeys).font(.caption).foregroundColor(.accentColor)
                                    .onAppear { installRecordMonitor() }
                            } else {
                                Button(L10n.record) { isRecording = true }
                                Button(L10n.reset) { resetHotkey() }
                            }
                        }
                    } label: {
                        settingLabel(L10n.currentShortcut, icon: "keyboard")
                    }
                }
            }

            Section(L10n.screenshotShortcut) {
                LabeledContent {
                    HStack(spacing: 8) {
                        shortcutBadge(HotkeyManager.shared.carbonDescription(
                            keyCode: UInt32(screenshotHotkeyKeyCode),
                            modifiers: UInt32(screenshotHotkeyModifiers)
                        ))
                        if isRecordingScreenshot {
                            Text(L10n.pressKeys).font(.caption).foregroundColor(.accentColor)
                                .onAppear { installScreenshotRecordMonitor() }
                        } else {
                            Button(L10n.record) {
                                stopRecording()
                                isRecordingScreenshot = true
                            }
                            Button(L10n.reset) { resetScreenshotHotkey() }
                        }
                    }
                } label: {
                    settingLabel(L10n.currentShortcut, icon: "camera.viewfinder")
                }
                Text(L10n.screenshotShortcutHelp)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Toggle(isOn: $screenshotWindowShadow) {
                    settingLabel(L10n.screenshotWindowShadow, icon: "macwindow")
                }
                LabeledContent {
                    TextField("", text: $screenshotFileNamePattern, prompt: Text(ScreenshotService.defaultFileNamePattern))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                } label: {
                    settingLabel(L10n.screenshotFileName, icon: "doc.text")
                }
                Text(L10n.screenshotFileNameHelp)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(L10n.withinPopup) {
                shortcutRow("↩", L10n.copySelected)
                shortcutRow("⌥↩", L10n.copyPaste)
                shortcutRow("⌥⇧↩", L10n.pastePlain)
                shortcutRow("⌘1–9", L10n.copyNumber)
                shortcutRow("⌘A–J", L10n.copyPinnedLetter)
                shortcutRow("⌥⌫", L10n.deleteSelected)
                shortcutRow("⌥P", L10n.pinUnpin)
                shortcutRow("⌥⌘⌫", L10n.clearUnpinned)
                shortcutRow("Esc", L10n.dismiss)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(theme.background)
    }

    private var aboutTab: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("KuaiClip").font(.title2).fontWeight(.semibold)
                        Text(L10n.appDescription).foregroundColor(.secondary)
                        Text("v\(appVersion)").font(.caption).foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

#if APP_STORE
            purchaseSection
#endif

            Section(L10n.localUsage) {
                usageRow(L10n.popupOpens, value: usageMetrics.popupOpenCount)
                usageRow(L10n.polishWindowOpens, value: usageMetrics.polishWindowOpenCount)
                usageRow(L10n.polishRuns, value: usageMetrics.polishRunCount)
                LabeledContent(L10n.trackingSince) {
                    Text(usageStartDate).foregroundColor(.secondary)
                }

                Text(L10n.usagePrivacy)
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack {
                    Button {
                        copyUsageReport()
                    } label: {
                        Label(L10n.copyUsageData, systemImage: "doc.on.doc")
                    }
                    if usageReportCopied {
                        Label(L10n.usageDataCopied, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                    Spacer()
                    Button(L10n.resetUsageData, role: .destructive) {
                        showResetUsageConfirmation = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(theme.background)
    }

#if APP_STORE
    @ViewBuilder
    private var purchaseSection: some View {
        Section(L10n.license) {
            LabeledContent(L10n.accessStatus) {
                switch purchaseManager.accessState {
                case .loading:
                    ProgressView().controlSize(.small)
                case .trialAvailable:
                    Text(L10n.trialAvailable).foregroundColor(.secondary)
                case .trial(let expiration):
                    Text(L10n.trialEnds(expiration)).foregroundColor(.secondary)
                case .lifetime:
                    Label(L10n.lifetimeUnlocked, systemImage: "checkmark.seal.fill")
                        .foregroundColor(.green)
                case .locked:
                    Text(L10n.trialExpired).foregroundColor(.orange)
                }
            }

            if purchaseManager.accessState == .trialAvailable {
                Button(L10n.startSevenDayTrial) {
                    Task { await purchaseManager.startTrial() }
                }
                .disabled(purchaseManager.isPurchasing)
            }

            if purchaseManager.accessState != .lifetime {
                Button {
                    Task { await purchaseManager.buyLifetime() }
                } label: {
                    if let product = purchaseManager.lifetimeProduct {
                        Text(L10n.buyLifetime(product.displayPrice))
                    } else {
                        Text(L10n.buyLifetimeUnavailable)
                    }
                }
                .disabled(purchaseManager.isPurchasing || purchaseManager.lifetimeProduct == nil)
            }

            Button(L10n.restorePurchases) {
                Task { await purchaseManager.restorePurchases() }
            }
            .disabled(purchaseManager.isPurchasing)

            if purchaseManager.isPurchasing {
                ProgressView().controlSize(.small)
            }
            if let error = purchaseManager.lastError {
                Text(error).font(.caption).foregroundColor(.red)
            }
        }
    }
#endif

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private var usageStartDate: String {
        guard let date = usageMetrics.trackingStartedAt else { return L10n.notStartedYet }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func usageRow(_ title: String, value: Int) -> some View {
        LabeledContent(title) {
            Text(value.formatted()).monospacedDigit().foregroundColor(.secondary)
        }
    }

    private func copyUsageReport() {
        ClipboardMonitor.shared.setIgnoreNextCopy(true)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            usageMetrics.surveyReport(appVersion: appVersion),
            forType: .string
        )
        usageReportCopied = true
    }

    private func settingLabel(_ title: String, detail: String? = nil, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    private func shortcutRow(_ key: String, _ description: String) -> some View {
        LabeledContent(description) {
            shortcutBadge(key)
        }
    }

    private func shortcutBadge(_ key: String) -> some View {
        Text(key)
            .font(theme.codeFont(size: 11, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
    }

    private func installRecordMonitor() {
        stopRecording()
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = HotkeyManager.carbonModifiersFromNSEvent(event)
            guard mods != 0 else { stopRecording(); return nil }
            if HotkeyManager.shared.conflictsWithScreenshot(
                keyCode: UInt32(event.keyCode), modifiers: mods
            ) {
                showShortcutConflict = true
                stopRecording()
                return nil
            }
            hotkeyKeyCode = Int(event.keyCode)
            hotkeyModifiers = Int(mods)
            HotkeyManager.shared.applyCustomFromStorage()
            isRecording = false
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = recordMonitor {
            NSEvent.removeMonitor(monitor)
            recordMonitor = nil
        }
        isRecording = false
        isRecordingScreenshot = false
    }

    private func installScreenshotRecordMonitor() {
        if let monitor = recordMonitor { NSEvent.removeMonitor(monitor) }
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = HotkeyManager.carbonModifiersFromNSEvent(event)
            guard mods != 0 else { stopRecording(); return nil }
            let accepted = HotkeyManager.shared.updateScreenshotHotkey(
                keyCode: UInt32(event.keyCode), modifiers: mods
            )
            if accepted {
                screenshotHotkeyKeyCode = Int(event.keyCode)
                screenshotHotkeyModifiers = Int(mods)
            } else {
                showShortcutConflict = true
            }
            stopRecording()
            return nil
        }
    }

    private func resetScreenshotHotkey() {
        guard HotkeyManager.shared.updateScreenshotHotkey(
            keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(shiftKey | cmdKey)
        ) else {
            showShortcutConflict = true
            return
        }
        screenshotHotkeyKeyCode = Int(kVK_ANSI_S)
        screenshotHotkeyModifiers = Int(shiftKey | cmdKey)
    }

    private func resetHotkey() {
        hotkeyKeyCode = 8
        hotkeyModifiers = 512 | 256
        HotkeyManager.shared.applyCustomFromStorage()
    }

    private func requestInputMonitoringAccess() {
        _ = CGRequestListenEventAccess()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
            ) else { return }
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshAccessibilityStatus() {
        let granted = CGPreflightListenEventAccess()
        inputMonitoringGranted = granted
        if granted && useDoubleTapCommand {
            HotkeyManager.shared.reregisterIfPermissionChanged()
        }
    }

}
