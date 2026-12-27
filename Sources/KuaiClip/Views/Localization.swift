import Foundation

enum L10n {
    static var lang: String {
        get { UserDefaults.standard.string(forKey: "appLanguage") ?? "en" }
        set { UserDefaults.standard.set(newValue, forKey: "appLanguage") }
    }

    static var isJP: Bool { lang == "ja" }
    static var isZH: Bool { lang == "zh" }

    static func text(_ en: String, _ ja: String, _ zh: String? = nil) -> String {
        if isJP { return ja }
        if isZH { return zh ?? chineseTranslations[en] ?? en }
        return en
    }

    private static let chineseTranslations: [String: String] = [
        "General": "通用", "Shortcuts": "快捷键", "About": "关于",
        "AI Polish": "AI 润色", "AI Providers": "AI 服务商",
        "AI Behavior": "AI 行为", "Default model": "默认模型", "No available models": "没有可用模型",
        "AI provider": "AI 服务商", "API key": "API Key", "Save API Key": "保存 API Key",
        "Apple Intelligence is ready.": "Apple Intelligence 已就绪。",
        "Apple Intelligence is unavailable on this Mac.": "这台 Mac 上的 Apple Intelligence 不可用。",
        "Apple Intelligence runs on device and does not require an API key.": "Apple Intelligence 在设备端运行，不需要 API Key。",
        "Ollama model": "Ollama 模型", "Refresh Ollama models": "刷新 Ollama 模型",
        "No local models found": "未找到本地模型", "Cannot connect to local Ollama.": "无法连接本地 Ollama。",
        "Ollama runs locally and does not require an API key.": "Ollama 在本机运行，不需要 API Key。",
        "Delete API Key": "删除 API Key", "API key deleted from macOS Keychain": "已从 macOS 钥匙串删除 API Key",
        "Save API Keys": "保存 API Key", "Saved securely in macOS Keychain": "已安全保存到 macOS 钥匙串",
        "Keys stay in macOS Keychain. Text is sent only to the provider selected when you polish it.": "Key 仅保存在 macOS 钥匙串。只有主动润色时，文本才会发送给所选服务商。",
        "Polish for work": "职场润色", "Professional polish": "职场润色", "AI model": "AI 模型",
        "Translate": "翻译", "Target language": "目标语言",
        "The translated result will appear here.": "翻译结果会显示在这里。",
        "Add an API key in Preferences → AI Polish first.": "请先在设置 → AI 润色中添加 API Key。",
        "The polished result will appear here.": "润色后的内容会显示在这里。",
        "The API key for this provider is missing.": "尚未设置此服务商的 API Key。",
        "The AI returned an unreadable response.": "AI 返回了无法读取的结果。",
        "The AI request failed.": "AI 请求失败。", "Behavior": "行为", "Data": "数据",
        "Max history": "最大历史记录", "Unpinned items kept (10–100)": "保留的未固定项目（10–100）",
        "Clipboard polling": "剪贴板检查间隔", "Launch at login": "登录时启动",
        "Strip formatting by default": "默认移除格式", "Language": "语言",
        "App & Menu Bar Icon": "App 与菜单栏图标",
        "Solid Fox": "实心狐狸", "Flying Squirrel": "飞翔松鼠", "Solid Panda": "实心熊猫",
        "History items": "历史项目",
        "Clear All History": "清空全部历史", "Popup Activation": "弹窗启动",
        "Activation mode": "启动方式", "Double-tap Left ⌘": "双击左侧 ⌘",
        "Custom shortcut": "自定义快捷键", "Current shortcut": "当前快捷键", "Record": "录制",
        "Reset": "重置", "Press keys…": "请按快捷键…", "Popup Actions": "弹窗内操作",
        "Accessibility permission is required; fallback shortcut is active.": "需要辅助功能权限；当前正在使用备用快捷键。",
        "Search…": "搜索…", "No clipboard history yet": "暂无剪贴板历史",
        "No matching items": "没有匹配项目", "Copy something to get started": "复制一些内容即可开始",
        "Clear Unpinned Items": "清除未固定项目", "Clear All Items": "清除全部项目",
        "Preferences…": "设置…", "KuaiClip Preferences": "KuaiClip 设置", "Quit KuaiClip": "退出 KuaiClip",
        "Pin": "固定", "Unpin": "取消固定", "Show Content": "显示内容", "Hide Content": "隐藏内容",
        "Delete": "删除", "Pinned item limit reached": "已达到固定项目上限",
        "You can pin up to 10 items. Unpin an existing item before adding another.": "最多可以固定 10 个项目。请先取消一个已有固定项目，再添加新的项目。",
        "OK": "好", "Toggle appearance: light or dark": "切换浅色或深色外观",
        "Clipboard Manager for macOS": "macOS 剪贴板管理器", "(empty)": "（空）", "Image": "图片",
        "needs permission": "需要权限", "Copy selected": "复制所选项目", "Copy & paste": "复制并粘贴",
        "Paste without formatting": "无格式粘贴", "Copy unpinned item 1–9": "复制未固定项目 1–9",
        "Copy pinned item a–j": "复制固定项目 a–j", "Delete selected": "删除所选项目",
        "Pin / unpin": "固定 / 取消固定", "Dismiss": "关闭", "Enable Double-Tap ⌘?": "启用双击 ⌘？",
        "Open System Settings": "打开系统设置", "Use ⇧⌘C (Default)": "使用 ⇧⌘C（默认）",
        "Open Preferences": "打开设置", "Local Usage": "本机使用统计",
        "Popup opens": "主窗口打开次数", "Polish window opens": "润色窗口打开次数",
        "Polish runs": "实际润色次数", "Tracking since": "统计开始日期",
        "Not started yet": "尚未开始", "Copy Usage Data": "复制使用数据",
        "Reset Usage Data": "重置使用统计", "Usage data copied": "使用数据已复制",
        "Reset local usage data?": "重置本机使用统计？",
        "This clears only the local counters. Clipboard history and settings are not affected.": "只会清除本机计数，不影响剪贴板历史和设置。",
        "Usage counts stay on this Mac and are never uploaded automatically.": "使用次数仅保存在本机，绝不会自动上传。",
        "Cancel": "取消", "Format JSON and copy": "格式化 JSON 并复制",
        "Recognize Text": "识别文字", "Recognizing text…": "正在识别文字…",
        "Recognized Text": "识别结果", "Copy Text": "复制文字",
        "No text was found in this image.": "未在图片中识别到文字。",
        "Text Recognition Failed": "文字识别失败",
        "Unable to recognize text in this image.": "无法识别此图片中的文字。"
    ]

    static var general: String { text("General", "一般") }
    static var shortcuts: String { text("Shortcuts", "ショートカット") }
    static var about: String { text("About", "情報") }
    static var license: String { text("License", "ライセンス", "许可") }
    static var accessStatus: String { text("Access status", "利用状況", "使用状态") }
    static var trialAvailable: String { text("7-day trial available", "7日間トライアルを利用できます", "可开始 7 天试用") }
    static var trialExpired: String { text("Trial expired", "トライアル終了", "试用已结束") }
    static var lifetimeUnlocked: String { text("Lifetime unlocked", "永久版を購入済み", "已永久解锁") }
    static var startSevenDayTrial: String { text("Start 7-Day Free Trial", "7日間無料トライアルを開始", "开始 7 天免费试用") }
    static var restorePurchases: String { text("Restore Purchases", "購入を復元", "恢复购买") }
    static var buyLifetimeUnavailable: String { text("Lifetime purchase unavailable", "永久版を購入できません", "暂时无法购买永久版") }
    static var purchaseVerificationFailed: String { text("The purchase could not be verified.", "購入を確認できませんでした。", "无法验证购买。") }
    static var purchasePending: String { text("The purchase is pending approval.", "購入は承認待ちです。", "购买正在等待批准。") }
    static var purchaseFailed: String { text("The purchase failed.", "購入に失敗しました。", "购买失败。") }
    static var premiumRequired: String { text("Trial or purchase required", "トライアルまたは購入が必要です", "需要试用或购买") }
    static var premiumRequiredDetail: String {
        text(
            "Start the 7-day trial or unlock KuaiClip permanently in Preferences → About.",
            "設定 → 情報から7日間トライアルを開始するか、永久版を購入してください。",
            "请在设置 → 关于中开始 7 天试用或永久解锁 KuaiClip。"
        )
    }
    static func buyLifetime(_ price: String) -> String {
        text("Unlock Lifetime — \(price)", "永久版を購入 — \(price)", "永久解锁 — \(price)")
    }
    static func trialEnds(_ date: Date) -> String {
        let formatted = date.formatted(date: .abbreviated, time: .shortened)
        return text("Trial ends \(formatted)", "トライアル終了: \(formatted)", "试用结束：\(formatted)")
    }
    static var aiPolish: String { text("AI Polish", "AI文章校正") }
    static var aiProviders: String { text("AI Providers", "AIプロバイダー") }
    static var aiBehavior: String { text("AI Behavior", "AIの動作") }
    static var defaultAIModel: String { text("Default model", "デフォルトモデル") }
    static var noAvailableAIModels: String { text("No available models", "利用可能なモデルがありません") }
    static var aiProvider: String { text("AI provider", "AIプロバイダー") }
    static var apiKey: String { text("API key", "APIキー") }
    static var ollamaModel: String { text("Ollama model", "Ollamaモデル") }
    static var refreshOllamaModels: String { text("Refresh Ollama models", "Ollamaモデルを更新") }
    static var noOllamaModels: String { text("No local models found", "ローカルモデルが見つかりません") }
    static var ollamaUnavailable: String { text("Cannot connect to local Ollama.", "ローカルOllamaに接続できません。") }
    static var ollamaLocalPrivacy: String { text("Ollama runs locally and does not require an API key.", "Ollamaはローカルで動作し、APIキーは不要です。") }
    static var saveAPIKey: String { text("Save API Key", "APIキーを保存") }
    static var deleteAPIKey: String { text("Delete API Key", "APIキーを削除") }
    static var saveAPIKeys: String { text("Save API Keys", "APIキーを保存") }
    static var savedInKeychain: String { text("Saved securely in macOS Keychain", "macOSキーチェーンに安全に保存しました") }
    static var keychainSaveFailed: String { text("Could not save the API key to macOS Keychain. Nothing was changed.", "APIキーをmacOSキーチェーンに保存できませんでした。変更はありません。", "无法将 API Key 保存到 macOS 钥匙串，未做任何更改。") }
    static var keychainDeleteFailed: String { text("Could not delete the API key. It is still in macOS Keychain.", "APIキーを削除できませんでした。macOSキーチェーンに残っています。", "无法删除 API Key，它仍保存在 macOS 钥匙串中。") }
    static var deletedFromKeychain: String { text("API key deleted from macOS Keychain", "macOSキーチェーンからAPIキーを削除しました") }
    static var apiKeyPrivacy: String { text("Keys stay in macOS Keychain. Text is sent only to the provider selected when you polish it.", "キーはmacOSキーチェーンに保存されます。文章は校正時に選択したプロバイダーにのみ送信されます。") }
    static var polishText: String { text("Polish for work", "ビジネス文章を校正") }
    static var professionalPolish: String { text("Professional polish", "ビジネス文章校正") }
    static var polishAction: String { text("Polish", "校正する", "润色") }
    static var translateAction: String { text("Translate", "翻訳する", "翻译") }
    static var targetLanguage: String { text("Target language", "翻訳先の言語", "目标语言") }
    static var translatedResultPlaceholder: String { text("The translated result will appear here.", "翻訳結果がここに表示されます。", "翻译结果会显示在这里。") }
    static var formatJSONAndCopy: String { text("Format JSON and copy", "JSONを整形してコピー", "格式化 JSON 并复制") }
    static var aiModel: String { text("AI model", "AIモデル") }
    static var configureAIKey: String { text("Add an API key in Preferences → AI Polish first.", "先に設定 → AI文章校正でAPIキーを追加してください。") }
    static var polishedResultPlaceholder: String { text("The polished result will appear here.", "校正した文章がここに表示されます。") }
    static var aiKeyMissing: String { text("The API key for this provider is missing.", "このプロバイダーのAPIキーが設定されていません。") }
    static var aiInvalidResponse: String { text("The AI returned an unreadable response.", "AIから読み取れない応答が返されました。") }
    static var aiRequestFailed: String { text("The AI request failed.", "AIへのリクエストに失敗しました。") }
    static var appleIntelligenceReady: String { text("Apple Intelligence is ready.", "Apple Intelligenceを使用できます。") }
    static var appleIntelligenceUnavailable: String { text("Apple Intelligence is unavailable on this Mac.", "このMacではApple Intelligenceを使用できません。") }
    static var appleIntelligencePrivacy: String { text("Apple Intelligence runs on device and does not require an API key.", "Apple Intelligenceはデバイス上で動作し、APIキーは不要です。") }
    static func translationLanguage(_ language: TranslationLanguage) -> String {
        switch language {
        case .simplifiedChinese: return text("Simplified Chinese", "簡体字中国語", "简体中文")
        case .english: return text("English", "英語", "英语")
        case .japanese: return text("Japanese", "日本語", "日语")
        case .korean: return text("Korean", "韓国語", "韩语")
        case .spanish: return text("Spanish", "スペイン語", "西班牙语")
        case .french: return text("French", "フランス語", "法语")
        case .german: return text("German", "ドイツ語", "德语")
        }
    }
    static func polishTextTooLong(_ limit: Int) -> String {
        text(
            "This text is too long to polish. The limit is \(limit.formatted()) characters.",
            "文章が長すぎます。校正できる上限は\(limit.formatted())文字です。",
            "文本过长，最多可润色 \(limit.formatted()) 个字符。"
        )
    }
    static func translationTextTooLong(_ limit: Int) -> String {
        text(
            "This text is too long to translate. The limit is \(limit.formatted()) characters.",
            "文章が長すぎます。翻訳できる上限は\(limit.formatted())文字です。",
            "文本过长，最多可翻译 \(limit.formatted()) 个字符。"
        )
    }
    static func characterCount(_ count: Int, limit: Int) -> String {
        text(
            "\(count.formatted()) / \(limit.formatted()) characters",
            "\(count.formatted()) / \(limit.formatted())文字",
            "\(count.formatted()) / \(limit.formatted()) 个字符"
        )
    }
    static var behavior: String { text("Behavior", "動作") }
    static var data: String { text("Data", "データ") }
    static var maxHistory: String { text("Max history", "最大履歴数") }
    static var maxHistoryDetail: String { text("Unpinned items kept (10–100)", "保持する未固定項目数（10～100）") }
    static var polling: String { text("Clipboard polling", "クリップボード監視間隔") }
    static var launchAtLogin: String { text("Launch at login", "ログイン時に起動") }
    static var stripFmt: String { text("Strip formatting by default", "デフォルトで書式なし貼り付け") }
    static var language: String { text("Language", "言語") }
    static var appIcon: String { text("App & Menu Bar Icon", "アプリとメニューバーのアイコン") }
    static var foxSolid: String { text("Solid Fox", "ソリッドキツネ", "实心狐狸") }
    static var squirrelSolid: String { text("Flying Squirrel", "ムササビ", "飞翔松鼠") }
    static var pandaSolid: String { text("Solid Panda", "ソリッドパンダ", "实心熊猫") }
    static var historyItems: String { text("History items", "履歴項目") }
    static var clearAll: String { text("Clear All History", "すべての履歴を消去") }
    static var popupActivation: String { text("Popup Activation", "ポップアップ起動") }
    static var activationMode: String { text("Activation mode", "起動方法") }
    static var doubleTap: String { doubleTapLeft }
    static var doubleTapLeft: String { text("Double-tap Left ⌘", "左⌘をダブルタップ", "双击左侧 ⌘") }
    static var doubleTapRight: String { text("Double-tap Right ⌘", "右⌘をダブルタップ", "双击右侧 ⌘") }
    static var doubleTapLeftCompact: String { text("Left ⌘ ×2", "左⌘ ×2", "左侧 ⌘ ×2") }
    static var doubleTapRightCompact: String { text("Right ⌘ ×2", "右⌘ ×2", "右侧 ⌘ ×2") }
    static var custom: String { text("Custom shortcut", "カスタムショートカット") }
    static var currentShortcut: String { text("Current shortcut", "現在のショートカット") }
    static var record: String { text("Record", "記録") }
    static var reset: String { text("Reset", "リセット") }
    static var pressKeys: String { text("Press keys…", "キーを押してください…") }
    static var withinPopup: String { text("Popup Actions", "ポップアップ内の操作") }
    static var accWarning: String { text("Input Monitoring permission is required; fallback shortcut is active.", "入力監視の権限が必要です。現在は代替ショートカットを使用しています。", "需要输入监控权限；当前正在使用备用快捷键。") }
    static var grantAccessibilityAccess: String {
        text("Grant Input Monitoring Access…", "入力監視を許可…", "授予输入监控权限…")
    }
    static var accessibilityGrantSteps: String {
        text(
            "In System Settings, enable KuaiClip under Privacy & Security → Input Monitoring, then return here.",
            "システム設定の「プライバシーとセキュリティ」→「入力監視」でKuaiClipをオンにしてから、ここに戻ってください。",
            "请在系统设置的“隐私与安全性 → 输入监控”中开启 KuaiClip，然后返回这里。"
        )
    }
    static var search: String { text("Search…", "検索…") }
    static var noHistory: String { text("No clipboard history yet", "クリップボード履歴はまだありません") }
    static var noMatches: String { text("No matching items", "一致する項目がありません") }
    static var copyToStart: String { text("Copy something to get started", "何かをコピーすると履歴が始まります") }
    static func itemCount(_ count: Int) -> String { text("\(count) items", "\(count) 件", "\(count) 项") }
    static func pinnedCount(_ count: Int) -> String { text("• \(count) pinned", "• 固定 \(count) 件", "• 已固定 \(count) 项") }
    static var clearUnpinned: String { text("Clear Unpinned Items", "未固定項目を消去") }
    static var clearAllItems: String { text("Clear All Items", "すべての項目を消去") }
    static var preferences: String { text("Preferences…", "設定…") }
    static var preferencesTitle: String { text("KuaiClip Preferences", "KuaiClip 設定") }
    static var pauseMonitoring: String { text("Pause Clipboard Monitoring", "クリップボード監視を一時停止", "暂停剪贴板监听") }
    static var resumeMonitoring: String { text("Resume Clipboard Monitoring", "クリップボード監視を再開", "恢复剪贴板监听") }
    static var ignoreNextCopy: String { text("Ignore Next Copy", "次のコピーを無視", "忽略下一次复制") }
    static var quit: String { text("Quit KuaiClip", "KuaiClip を終了") }
    static var pin: String { text("Pin", "固定") }
    static var unpin: String { text("Unpin", "固定解除") }
    static var showContent: String { text("Show Content", "内容を表示") }
    static var hideContent: String { text("Hide Content", "内容を隠す") }
    static var delete: String { text("Delete", "削除") }
    static var pinLimitTitle: String { text("Pinned item limit reached", "固定項目の上限") }
    static var pinLimitMessage: String { text("You can pin up to 10 items. Unpin an existing item before adding another.", "固定できる項目は10件までです。新しく固定する前に、既存の固定項目を解除してください。") }
    static var ok: String { text("OK", "OK") }
    static var themeHelp: String { text("Cycle color theme", "カラーテーマを切り替え", "循环切换颜色主题") }
    static var appDescription: String { text("Clipboard Manager for macOS", "macOS用クリップボードマネージャー") }
    static var empty: String { text("(empty)", "（空）") }
    static var image: String { text("Image", "画像") }
    static var dataContent: String { text("Data", "データ") }
    static var doubleTapCommand: String { doubleTapLeftCommand }
    static var doubleTapLeftCommand: String { text("Double-tap Left ⌘", "左⌘をダブルタップ", "双击左侧 ⌘") }
    static var doubleTapRightCommand: String { text("Double-tap Right ⌘", "右⌘をダブルタップ", "双击右侧 ⌘") }
    static var needsPermission: String { text("needs permission", "権限が必要") }

    static var copySelected: String { text("Copy selected", "選択項目をコピー") }
    static var copyPaste: String { text("Copy & paste", "コピーして貼り付け") }
    static var pastePlain: String { text("Paste without formatting", "書式なしで貼り付け") }
    static var copyNumber: String { text("Copy unpinned item 1–9", "未固定項目 1〜9 をコピー") }
    static var copyPinnedLetter: String { text("Copy pinned item a–j", "固定項目 a〜j をコピー") }
    static var deleteSelected: String { text("Delete selected", "選択項目を削除") }
    static var pinUnpin: String { text("Pin / unpin", "固定 / 固定解除") }
    static var dismiss: String { text("Dismiss", "閉じる") }

    static var accessibilityTitle: String { text("Enable Double-Tap ⌘?", "⌘ ダブルタップを有効にしますか？") }
    static var accessibilityBody: String {
        text(
            "Double-tapping a Command key needs Input Monitoring permission.\n\nCurrent shortcut: ⇧⌘C (works immediately)\n\nGrant permission in System Settings → Privacy & Security → Input Monitoring, then return to KuaiClip.\n\nYou can choose the left or right Command key, or a custom shortcut, in Preferences (⌘,).",
            "Commandキーのダブルタップには入力監視の権限が必要です。\n\n現在のショートカット：⇧⌘C（すぐに使用できます）\n\nシステム設定 → プライバシーとセキュリティ → 入力監視で権限を許可し、KuaiClipに戻ってください。\n\n設定（⌘,）で左右のCommandキーまたはカスタムショートカットを選択できます。",
            "双击 Command 键需要输入监控权限。\n\n当前快捷键：⇧⌘C（可立即使用）\n\n请前往系统设置 → 隐私与安全性 → 输入监控授予权限，然后返回 KuaiClip。\n\n可以在设置（⌘,）中选择左侧、右侧 Command 或自定义快捷键。"
        )
    }
    static var openSystemSettings: String { text("Open System Settings", "システム設定を開く") }
    static var useFallback: String { text("Use ⇧⌘C (Default)", "⇧⌘C を使用（デフォルト）") }
    static var openPreferences: String { text("Open Preferences", "設定を開く") }
    static var localUsage: String { text("Local Usage", "このMacでの利用状況") }
    static var popupOpens: String { text("Popup opens", "ポップアップ表示回数") }
    static var polishWindowOpens: String { text("Polish window opens", "校正画面の表示回数") }
    static var polishRuns: String { text("Polish runs", "校正実行回数") }
    static var trackingSince: String { text("Tracking since", "集計開始日") }
    static var notStartedYet: String { text("Not started yet", "まだ開始していません") }
    static var copyUsageData: String { text("Copy Usage Data", "利用データをコピー") }
    static var resetUsageData: String { text("Reset Usage Data", "利用データをリセット") }
    static var usageDataCopied: String { text("Usage data copied", "利用データをコピーしました") }
    static var resetUsageTitle: String { text("Reset local usage data?", "このMacの利用データをリセットしますか？") }
    static var resetUsageMessage: String {
        text(
            "This clears only the local counters. Clipboard history and settings are not affected.",
            "このMacのカウンターだけを消去します。クリップボード履歴と設定には影響しません。"
        )
    }
    static var usagePrivacy: String {
        text(
            "Usage counts stay on this Mac and are never uploaded automatically.",
            "利用回数はこのMacにのみ保存され、自動送信されることはありません。"
        )
    }
    static var cancel: String { text("Cancel", "キャンセル") }
    static var takeScreenshot: String { text("Take Screenshot…", "スクリーンショット…", "截图…") }
    static var screenshotShortcut: String { text("Screenshot", "スクリーンショット", "截图") }
    static var screenshotShortcutHelp: String { text("Click a window or drag to select an area, then annotate in place. Shift-click picks several windows. Return copies, Esc cancels.", "ウィンドウをクリックするかドラッグで範囲を選択し、その場で注釈を追加します。Shiftクリックで複数ウィンドウを選択。Returnでコピー、Escでキャンセル。", "点击窗口或拖动选择区域，然后直接在原位标注。按住 Shift 点击可选多个窗口。回车复制，Esc 取消。") }
    static var shortcutConflictTitle: String { text("Shortcut already in use", "ショートカットが重複しています", "快捷键已被使用") }
    static var shortcutConflictMessage: String { text("The clipboard popup and screenshot shortcuts must be different.", "クリップボードとスクリーンショットには異なるショートカットを設定してください。", "剪贴板窗口与截图不能使用相同的快捷键。") }
    static var captureRegion: String { text("Capture Region", "範囲を撮影", "区域截图") }
    static var captureWindow: String { text("Capture Window", "ウィンドウを撮影", "窗口截图") }
    static var windowSelectionHint: String { text("Move the pointer over a window and click · Esc to cancel", "ウィンドウにポインタを合わせてクリック · Escでキャンセル", "将光标移到窗口上并点击 · 按 Esc 取消") }
    static var captureFullScreen: String { text("Capture Full Screen", "全画面を撮影", "全屏截图") }
    static var screenshotEditor: String { text("Screenshot Editor", "スクリーンショット編集", "截图编辑") }
    static var screenshotFailed: String { text("Screenshot Failed", "スクリーンショットに失敗しました", "截图失败") }
    static var screenCapturePermissionTitle: String {
        text("Screen Recording Permission Required", "画面収録の権限が必要です", "需要屏幕录制权限")
    }
    static var screenCapturePermissionMessage: String {
        text(
            "Allow KuaiClip in System Settings → Privacy & Security → Screen & System Audio Recording, then try again. You may need to restart KuaiClip after granting access.",
            "システム設定 → プライバシーとセキュリティ → 画面収録とシステムオーディオ録音で KuaiClip を許可してから、もう一度お試しください。許可後に KuaiClip の再起動が必要な場合があります。",
            "请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许 KuaiClip，然后重试。授权后可能需要重新启动 KuaiClip。"
        )
    }
    static var screenshotNoDisplay: String { text("No display is available for capture.", "撮影できるディスプレイがありません。", "没有可供截图的显示器。") }
    static var screenshotNoWindow: String { text("No window is available for capture.", "撮影できるウィンドウがありません。", "没有可供截图的窗口。") }
    static var download: String { text("Download", "ダウンロード", "下载") }
    static var copy: String { text("Copy", "コピー", "复制") }
    static var undo: String { text("Undo", "取り消す", "撤销") }
    static var clearAnnotations: String { text("Clear annotations", "注釈をすべて消去", "清除标注") }
    static var enterText: String { text("Enter annotation text", "注釈テキストを入力", "输入标注文字") }
    static var annotationRectangle: String { text("Rectangle", "四角形", "矩形") }
    static var annotationEllipse: String { text("Ellipse", "楕円", "圆形") }
    static var annotationLine: String { text("Line", "直線", "直线") }
    static var annotationArrow: String { text("Arrow", "矢印", "箭头") }
    static var annotationPen: String { text("Pen", "ペン", "画笔") }
    static var annotationMosaic: String { text("Mosaic", "モザイク", "马赛克") }
    static var annotationRedact: String { text("Redact (solid black)", "黒塗り", "纯色遮盖") }
    static var annotationText: String { text("Text", "テキスト", "文字") }
    static var annotationNumber: String { text("Number", "番号", "编号") }
    static var annotationHighlighter: String { text("Highlighter", "蛍光ペン", "荧光笔") }
    static var redo: String { text("Redo", "やり直す", "重做") }
    static var close: String { text("Close", "閉じる", "关闭") }
    static var done: String { text("Done", "完了", "完成") }
    static var screenshotScrollCapture: String { text("Scrolling Capture", "スクロールキャプチャ", "滚动截图") }
    static var screenshotPin: String { text("Pin to Screen", "画面に固定", "钉在屏幕上") }
    static var screenshotSave: String { text("Save…", "保存…", "保存…") }
    static var screenshotColorHint: String { text("C: copy color", "C: 色をコピー", "C：复制颜色") }
    static var screenshotColorCopied: String { text("Color copied", "色をコピーしました", "已复制颜色") }
    static var screenshotActualSize: String { text("Actual Size", "実際のサイズ", "实际大小") }
    static var screenshotEditInEditor: String { text("Edit…", "編集…", "编辑…") }
    static var screenshotWindowShadow: String { text("Add shadow to window captures", "ウィンドウの撮影に影を付ける", "窗口截图添加阴影") }
    static var scrollCaptureHint: String { text("Scroll slowly down or right inside the frame, or use Auto Scroll. Click Done when finished.", "枠内をゆっくり下または右へスクロールするか、自動スクロールを使います。終わったら完了をクリック。", "在框内缓慢向下或向右滚动，或使用自动滚动。完成后点击完成。") }
    static var scrollCaptureTooFast: String { text("Scrolled too fast. Scroll back up a little.", "スクロールが速すぎます。少し上に戻してください。", "滚动太快，请向上回滚一点。") }
    static var annotationSpotlight: String { text("Spotlight", "スポットライト", "聚光灯") }
    static var screenshotShare: String { text("Share…", "共有…", "分享…") }
    static var screenshotOpenInPreview: String { text("Open in Preview", "プレビューで開く", "在预览中打开") }
    static var screenshotFileName: String { text("File name", "ファイル名", "文件名") }
    static var screenshotFileNameHelp: String { text("Used when saving, sharing or opening in Preview. {date}, {time}, {width} and {height} are replaced.", "保存・共有・プレビューで開くときに使います。{date}、{time}、{width}、{height} は置き換えられます。", "保存、分享或在预览中打开时使用。{date}、{time}、{width}、{height} 会被替换。") }
    static var menuAnnotateImage: String { text("Annotate Image…", "画像に注釈…", "标注图片…") }
    static var menuPinImage: String { text("Pin Image…", "画像を固定…", "钉住图片…") }
    static var menuPinClipboard: String { text("Pin Clipboard Image", "クリップボードの画像を固定", "钉住剪贴板图片") }
    static var scrollCaptureAuto: String { text("Auto Scroll", "自動スクロール", "自动滚动") }
    static var scrollCaptureStop: String { text("Stop Auto Scroll", "自動スクロールを停止", "停止自动滚动") }
    static var scrollCaptureNeedsAccessibility: String { text("Auto Scroll needs Accessibility permission for KuaiClip (System Settings → Privacy & Security → Accessibility).", "自動スクロールには KuaiClip のアクセシビリティ権限が必要です（システム設定 → プライバシーとセキュリティ → アクセシビリティ）。", "自动滚动需要为 KuaiClip 开启辅助功能权限（系统设置 → 隐私与安全性 → 辅助功能）。") }
    static var scrollCaptureFull: String { text("Maximum length reached.", "最大の長さに達しました。", "已达到最大长度。") }
    static var ocrAction: String { text("Recognize Text", "テキストを認識", "识别文字") }
    static var ocrRecognizing: String { text("Recognizing text…", "テキストを認識中…", "正在识别文字…") }
    static var ocrResultTitle: String { text("Recognized Text", "認識したテキスト", "识别结果") }
    static var ocrCopy: String { text("Copy Text", "テキストをコピー", "复制文字") }
    static var ocrNoText: String {
        text("No text was found in this image.", "画像内にテキストが見つかりませんでした。", "未在图片中识别到文字。")
    }
    static var ocrFailedTitle: String { text("Text Recognition Failed", "テキスト認識に失敗", "文字识别失败") }
    static var ocrFailed: String {
        text("Unable to recognize text in this image.", "画像内のテキストを認識できませんでした。", "无法识别此图片中的文字。")
    }

    static func timeAgo(_ interval: TimeInterval, date: Date) -> String {
        if interval < 60 { return text("Just now", "たった今", "刚刚") }
        if interval < 3600 { return text("\(Int(interval / 60))m ago", "\(Int(interval / 60))分前", "\(Int(interval / 60)) 分钟前") }
        if interval < 86400 { return text("\(Int(interval / 3600))h ago", "\(Int(interval / 3600))時間前", "\(Int(interval / 3600)) 小时前") }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: isJP ? "ja_JP" : (isZH ? "zh_CN" : "en_US"))
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: date)
    }
}
