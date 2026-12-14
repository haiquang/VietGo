import AppKit
@preconcurrency import ApplicationServices
import Carbon
import Combine
import Foundation
import IOKit
import VietGoEngine

private let kVietGoEventMarker: Int64 = 0x5647_4F31

@MainActor
public final class EventTapManager: ObservableObject {
    public static let shared = EventTapManager()

    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isTapRunning: Bool = false
    @Published public private(set) var isSecureInputActive: Bool = false
    @Published public private(set) var isFrontmostBlockedBySecureInput: Bool = false
    @Published public private(set) var secureInputHolderName: String?
    @Published public private(set) var secureInputHolderPID: pid_t?
    @Published public private(set) var secureInputHolderBundleID: String?
    public var isRecordingShortcut: Bool = false
    public var onAccessibilityChanged: (() -> Void)?
    public var onSecureInputStateChanged: (() -> Void)?

    private var engine = VietInputEngine()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var pollTimer: Timer?
    private var watchdogTimer: Timer?

    private let systemWideElement = AXUIElementCreateSystemWide()
    private let backspaceAXElement = AXUIElementCreateSystemWide()
    private let privateEventSource = CGEventSource(stateID: .privateState)
    private let axQueryQueue = DispatchQueue(label: "org.vietgo.VietGo.ax-query", qos: .userInitiated)
    private var pendingFocusRefreshWorkItem: DispatchWorkItem?
    private var focusGeneration: UInt64 = 0
    private var frontmostBundleID: String = ""
    private var cachedFocusedBundleID: String = ""
    private var cachedIsCanvasNonTextInDesignApp: Bool = false
    private var cachedIsSecureTextField: Bool = false
    private var cachedIsWebTerminal: Bool = false
    private var isIncompatibleInputSource: Bool = false
    private var currentInputSourceID: String = ""
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var hasPromptedInCurrentProcess: Bool = false

    // Modifier-only shortcut tracking (supports sequential lift + hold-duration guard)
    private var pendingModifierOnlyMatch = false
    private var modifierMatchStartedAt: Date?
    private var keyPressedDuringModifierHold = false

    // Serialize physical events & synthetic injections at the HID/session boundary
    private let injectionSemaphore = DispatchSemaphore(value: 1)
    private var isHIDTapActive: Bool = false
    private var isSessionOnConsole: Bool = true
    private var mouseMonitor: Any?
    private var secondaryFocusRefreshWorkItem: DispatchWorkItem?
    private var tertiaryFocusRefreshWorkItem: DispatchWorkItem?
    private var secureInputDetectedAt: CFAbsoluteTime?
    private var secureInputMonitorTimer: Timer?
    private var lastNonBackspaceKeyAt: CFAbsoluteTime = 0
    private var lastReplacementAt: CFAbsoluteTime = 0
    private static let systemAuthSecureInputBundleIDs: Set<String> = [
        "com.apple.loginwindow",
        "com.apple.SecurityAgent",
        "com.apple.LocalAuthentication.UIAgent",
        "com.apple.accessibility.universalAccessAuthWarn",
        "com.apple.systempreferences",
        "com.apple.Passwords",
        "com.apple.Passwords.MenuBarExtra",
        "com.apple.SafariPlatformSupport.Helper"
    ]
    private static let electronIDEBundleIDs: Set<String> = [
        "com.google.antigravity",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
        "com.exafunction.windsurf"
    ]
    private static let strippedModifierFlags: CGEventFlags = [
        .maskShift, .maskControl, .maskAlternate, .maskCommand, .maskAlphaShift, .maskSecondaryFn
    ]
    private static let inFieldCommandKeyCodes: Set<Int64> = [
        0,   // A (Select All)
        6,   // Z (Undo / Redo)
        7,   // X (Cut)
        8,   // C (Copy)
        9,   // V (Paste)
        11,  // B (Bold)
        32,  // U (Underline)
        34,  // I (Italic)
        51,  // Backspace
        117, // Forward Delete
        123, 124, 125, 126 // Arrow keys
    ]
    public var debugOverrideTargetBundleID: String?

    private nonisolated static let browserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "org.chromium.Chromium",
        "com.apple.Safari",
        "company.thebrowser.Browser",
        "company.thebrowser.dia",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.operasoftware.Opera",
        "com.operasoftware.OperaAir",
        "com.vivaldi.Vivaldi",
        "com.kagi.kagimacOS",
        "app.zen-browser.zen",
        "ai.perplexity.comet",
        "com.openai.atlas",
        "net.imput.helium",
        "com.coccoc.Coccoc"
    ]

    private let alwaysAutocompleteBundleIDs: Set<String> = [
        "com.apple.Spotlight",
        "com.raycast.macos",
        "com.runningwithcrayons.Alfred",
        "com.runningwithcrayons.Alfred-3",
        "com.apple.mail",
        "com.microsoft.Excel"
    ]

    private let microsoftOfficeBundleIDs: Set<String> = [
        "com.microsoft.Word",
        "com.microsoft.Powerpoint",
        "com.microsoft.Outlook",
        "com.microsoft.Excel"
    ]

    private let designCanvasBundleIDs: Set<String> = [
        "com.adobe.Photoshop",
        "com.adobe.illustrator",
        "com.seriflabs.affinitydesigner2",
        "com.seriflabs.affinityphoto2",
        "com.figma.Desktop"
    ]

    /// Terminal / PTY / TUI / IDE apps that benefit from paced Backspace -> Unicode delivery
    /// so raw PTY reads (e.g. Claude Code CLI, tmux, vim, Warp, Ghostty) do not drop characters.
    private let terminalAndPTYBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "io.alacritty",
        "com.github.wez.wezterm",
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92",
        "com.google.antigravity",
        "com.vng.zalo",
        "dev.zed.Zed"
    ]

    private let navigationKeyCodes: Set<Int64> = [
        36,  // Return
        76,  // Keypad Enter
        48,  // Tab
        53,  // Escape
        117, // Forward Delete
        123, // Left Arrow
        124, // Right Arrow
        125, // Down Arrow
        126, // Up Arrow
        115, // Home
        119, // End
        116, // Page Up
        121  // Page Down
    ]

    private init() {
        AXUIElementSetMessagingTimeout(systemWideElement, 0.035)
        AXUIElementSetMessagingTimeout(backspaceAXElement, 0.025)
        isSessionOnConsole = (CGSessionCopyCurrentDictionary() as? [String: Any])?[kCGSessionOnConsoleKey as String] as? Bool ?? true
        let initialBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        frontmostBundleID = initialBundle
        cachedFocusedBundleID = initialBundle
        engine.config = AppSettings.shared.engineConfig

        refreshInputSourceCompatibility()
        registerWorkspaceObservers()
    }

    public func updateEngineConfig(_ config: EngineConfig) {
        engine.config = config
    }

    private nonisolated static func runOnMainActor(_ block: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                block()
            }
        } else {
            Task { @MainActor in
                block()
            }
        }
    }

    private func registerWorkspaceObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter

        observers.append(wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let strongSelf = self else { return }
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier ?? ""
            Self.runOnMainActor {
                guard !bundleID.isEmpty else { return }
                let didSwitchApp = (bundleID != strongSelf.frontmostBundleID)
                strongSelf.pendingFocusRefreshWorkItem?.cancel()
                strongSelf.pendingFocusRefreshWorkItem = nil
                strongSelf.secondaryFocusRefreshWorkItem?.cancel()
                strongSelf.secondaryFocusRefreshWorkItem = nil
                strongSelf.tertiaryFocusRefreshWorkItem?.cancel()
                strongSelf.tertiaryFocusRefreshWorkItem = nil
                strongSelf.focusGeneration &+= 1
                strongSelf.frontmostBundleID = bundleID
                strongSelf.cachedFocusedBundleID = bundleID
                if didSwitchApp {
                    strongSelf.cachedIsCanvasNonTextInDesignApp = false
                    strongSelf.cachedIsSecureTextField = false
                    strongSelf.cachedIsWebTerminal = false
                    strongSelf.engine.reset(clearHistory: true)
                }
                strongSelf.refreshSecureInputStatus()
                strongSelf.refreshFocusedBundleAsync()
            }
        })

        let wakeHandler: @Sendable (Notification) -> Void = { [weak self] _ in
            guard let strongSelf = self else { return }
            Self.runOnMainActor {
                strongSelf.handleSystemWakeOrSessionActive()
            }
        }
        observers.append(wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: wakeHandler))
        observers.append(wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: wakeHandler))
        observers.append(wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main, using: wakeHandler))

        observers.append(wsCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Self.runOnMainActor {
                strongSelf.isSessionOnConsole = false
                strongSelf.engine.reset(clearHistory: true)
            }
        })

        let distCenter = DistributedNotificationCenter.default()
        distributedObservers.append(distCenter.addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Self.runOnMainActor {
                let changed = strongSelf.refreshInputSourceCompatibility()
                if changed {
                    strongSelf.engine.reset(clearHistory: true)
                }
            }
        })

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Self.runOnMainActor {
                strongSelf.refreshAccessibilityAndStartIfPossible()
            }
        })
    }

    private func handleSystemWakeOrSessionActive() {
        isSessionOnConsole = (CGSessionCopyCurrentDictionary() as? [String: Any])?[kCGSessionOnConsoleKey as String] as? Bool ?? true
        engine.reset(clearHistory: true)
        pendingModifierOnlyMatch = false
        keyPressedDuringModifierHold = false
        refreshInputSourceCompatibility()

        if !checkAccessibility() {
            teardownTapOnly()
            startPollingForAccessibility()
            return
        }

        if let tap = eventTap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            if !CGEvent.tapIsEnabled(tap: tap) {
                teardownTapOnly()
                setupEventTap()
            }
        } else {
            setupEventTap()
        }
    }

    @discardableResult
    private func refreshInputSourceCompatibility() -> Bool {
        guard let sourceRef = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            let changed = !currentInputSourceID.isEmpty || isIncompatibleInputSource
            currentInputSourceID = ""
            isIncompatibleInputSource = false
            return changed
        }

        var incompatible = false
        var sourceID = ""

        if let typeRef = TISGetInputSourceProperty(sourceRef, kTISPropertyInputSourceType) {
            let sourceType = Unmanaged<CFString>.fromOpaque(typeRef).takeUnretainedValue() as String
            if sourceType.localizedCaseInsensitiveContains("InputMethod") ||
               sourceType.localizedCaseInsensitiveContains("InputMode") {
                incompatible = true
            }
        }

        if let idRef = TISGetInputSourceProperty(sourceRef, kTISPropertyInputSourceID) {
            sourceID = Unmanaged<CFString>.fromOpaque(idRef).takeUnretainedValue() as String
            let blockedPatterns = [
                "Japanese", "Kotoeri", "SCIM", "TCIM", "Korean",
                "Vietnamese", "InputMethod", "com.apple.inputmethod"
            ]
            if blockedPatterns.contains(where: { sourceID.localizedCaseInsensitiveContains($0) }) {
                incompatible = true
            }
        }

        let changed = (!currentInputSourceID.isEmpty && sourceID != currentInputSourceID) ||
            (incompatible != isIncompatibleInputSource)
        currentInputSourceID = sourceID
        isIncompatibleInputSource = incompatible
        return changed
    }

    private func scheduleDelayedFocusRefresh(after delay: TimeInterval) {
        pendingFocusRefreshWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.pendingFocusRefreshWorkItem = nil
                self.refreshFocusedBundleAsync()
            }
        }
        pendingFocusRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func scheduleFocusRefreshPair() {
        scheduleDelayedFocusRefresh(after: 0.05)
        secondaryFocusRefreshWorkItem?.cancel()
        tertiaryFocusRefreshWorkItem?.cancel()

        let second = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.secondaryFocusRefreshWorkItem = nil
                self.refreshFocusedBundleAsync()
            }
        }
        secondaryFocusRefreshWorkItem = second
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: second)

        let third = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.tertiaryFocusRefreshWorkItem = nil
                self.refreshFocusedBundleAsync()
            }
        }
        tertiaryFocusRefreshWorkItem = third
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48, execute: third)
    }

    private static func readSecureInputStateFromIOKit() -> (screenLocked: Bool, holderPID: pid_t?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOResources"))
        defer {
            if service != 0 {
                IOObjectRelease(service)
            }
        }
        if service != 0,
           let entries = IORegistryEntryCreateCFProperty(
               service,
               "IOConsoleUsers" as CFString,
               kCFAllocatorDefault,
               0
           )?.takeRetainedValue() as? [[String: Any]],
           !entries.isEmpty {
            let currentUID = getuid()
            let userEntry = entries.first { entry in
                let uidMatch = (entry["kCGSSessionUserIDKey"] as? NSNumber)?.uint32Value == currentUID
                let onConsole = (entry["kCGSSessionOnConsoleKey"] as? Bool) != false
                return uidMatch && onConsole
            } ?? entries.first { entry in
                (entry["kCGSSessionOnConsoleKey"] as? Bool) != false
            } ?? entries.first

            if let entry = userEntry {
                let locked = (entry["CGSSessionScreenIsLocked"] as? Bool) ?? false
                let rawPID = (entry["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value
                let holderPID = (rawPID ?? 0) > 0 ? rawPID : nil
                return (locked, holderPID)
            }
        }

        if let dict = CGSessionCopyCurrentDictionary() as? [String: Any] {
            let locked = (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
            let rawPID = (dict["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value
            let holderPID = (rawPID ?? 0) > 0 ? rawPID : nil
            return (locked, holderPID)
        }
        return (false, nil)
    }

    private func startSecureInputMonitorTimer() {
        guard secureInputMonitorTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSecureInputStatus()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        secureInputMonitorTimer = timer
    }

    private func stopSecureInputMonitorTimer() {
        secureInputMonitorTimer?.invalidate()
        secureInputMonitorTimer = nil
    }

    private func publishSecureInputState(
        active: Bool,
        blockedFrontmost: Bool,
        holderName: String?,
        holderPID: pid_t?,
        holderBundleID: String?
    ) {
        let changed = (isSecureInputActive != active) ||
            (isFrontmostBlockedBySecureInput != blockedFrontmost) ||
            (secureInputHolderName != holderName) ||
            (secureInputHolderPID != holderPID) ||
            (secureInputHolderBundleID != holderBundleID)

        isSecureInputActive = active
        isFrontmostBlockedBySecureInput = blockedFrontmost
        secureInputHolderName = holderName
        secureInputHolderPID = holderPID
        secureInputHolderBundleID = holderBundleID

        if changed {
            onSecureInputStateChanged?()
        }
    }

    /// Reads macOS session Secure Event Input state (`IsSecureEventInputEnabled` + `IOKit` `IOConsoleUsers` holder PID)
    /// without self-blaming VietGo or misattributing the lock to whichever window happens to be frontmost.
    public func refreshSecureInputStatus(bypassDebounce: Bool = false) {
        let rawSecure = IsSecureEventInputEnabled()
        guard rawSecure && !cachedIsSecureTextField else {
            secureInputDetectedAt = nil
            stopSecureInputMonitorTimer()
            publishSecureInputState(
                active: false,
                blockedFrontmost: false,
                holderName: nil,
                holderPID: nil,
                holderBundleID: nil
            )
            return
        }

        let (screenLocked, rawPID) = Self.readSecureInputStateFromIOKit()
        if screenLocked {
            secureInputDetectedAt = nil
            stopSecureInputMonitorTimer()
            publishSecureInputState(
                active: false,
                blockedFrontmost: false,
                holderName: nil,
                holderPID: nil,
                holderBundleID: nil
            )
            return
        }

        var resolvedPID: pid_t?
        var resolvedName: String?
        var resolvedBundle: String?

        if let pid = rawPID, pid > 0 {
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let app = NSRunningApplication(processIdentifier: pid)
            let bundle = app?.bundleIdentifier
            if let bundle, Self.systemAuthSecureInputBundleIDs.contains(bundle) {
                secureInputDetectedAt = nil
                startSecureInputMonitorTimer()
                publishSecureInputState(
                    active: false,
                    blockedFrontmost: false,
                    holderName: nil,
                    holderPID: nil,
                    holderBundleID: nil
                )
                return
            }
            if pid != ownPID && bundle != "org.vietgo.VietGo" {
                resolvedPID = pid
                resolvedBundle = bundle
                resolvedName = app?.localizedName ?? bundle ?? "PID \(pid)"
            }
        }

        startSecureInputMonitorTimer()

        let now = CFAbsoluteTimeGetCurrent()
        if secureInputDetectedAt == nil {
            secureInputDetectedAt = now
        }
        let effectiveActive = bypassDebounce || isSecureInputActive || (now - (secureInputDetectedAt ?? now) >= 1.5)

        let blockedFrontmost: Bool
        if effectiveActive, let resolvedPID {
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            blockedFrontmost = (resolvedPID == frontPID)
        } else {
            blockedFrontmost = false
        }

        publishSecureInputState(
            active: effectiveActive,
            blockedFrontmost: blockedFrontmost,
            holderName: effectiveActive ? resolvedName : nil,
            holderPID: effectiveActive ? resolvedPID : nil,
            holderBundleID: effectiveActive ? resolvedBundle : nil
        )
    }

    public var secureInputBannerTitle: String {
        if let holder = secureInputHolderName {
            return "\(holder) đang bật khóa bảo vệ bàn phím (Secure Input)"
        }
        return "macOS đang bật chế độ bảo vệ bàn phím (Secure Input)"
    }

    public var secureInputBannerMessage: String {
        if let bundle = secureInputHolderBundleID, Self.electronIDEBundleIDs.contains(bundle),
           let holder = secureInputHolderName {
            return "macOS đang tạm chặn bộ gõ riêng trong \(holder) (các ứng dụng khác vẫn gõ tiếng Việt bình thường). Hãy chạy Reload Window trong \(holder) hoặc nhấn ⌃⌘Q để nhả khóa."
        }
        if let bundle = secureInputHolderBundleID, isBrowserBundle(bundle),
           let holder = secureInputHolderName {
            return "Một tab hoặc hộp thoại mật khẩu trong \(holder) đang bật chế độ bảo vệ bàn phím (các ứng dụng khác vẫn gõ tiếng Việt bình thường). Hãy rời con trỏ khỏi ô mật khẩu trong \(holder), tải lại tab (⌘R) hoặc nhấn ⌃⌘Q để nhả khóa."
        }
        if let holder = secureInputHolderName {
            return "macOS đang tạm chặn bộ gõ riêng trong \(holder) (các ứng dụng khác vẫn gõ tiếng Việt bình thường). Hãy đóng ô nhập mật khẩu trong \(holder), khởi động lại ứng dụng hoặc nhấn ⌃⌘Q để nhả khóa."
        }
        return "Một hộp thoại mật khẩu vừa bật khóa bảo vệ bàn phím hệ thống. Các ứng dụng thông thường vẫn gõ được tiếng Việt; nếu một cửa sổ bị mất dấu, hãy đóng hộp thoại mật khẩu hoặc nhấn ⌃⌘Q rồi mở lại."
    }

    public var secureInputMenuTitle: String {
        if let holder = secureInputHolderName {
            return isFrontmostBlockedBySecureInput
                ? "Secure Input đang khóa phím (\(holder))"
                : "Secure Input đang bật ở \(holder)"
        }
        return "Secure Input đang bật trên macOS"
    }

    public var secureInputMenuHint: String {
        if !isFrontmostBlockedBySecureInput {
            return "Cửa sổ hiện tại và các app khác vẫn gõ tiếng Việt bình thường"
        }
        if let bundle = secureInputHolderBundleID, Self.electronIDEBundleIDs.contains(bundle) {
            return "Chạy Reload Window trong app này hoặc nhấn Ctrl+Cmd+Q"
        }
        if let bundle = secureInputHolderBundleID, isBrowserBundle(bundle) {
            return "Rời con trỏ khỏi ô mật khẩu trên tab đang mở (hoặc nhấn ⌘R / Ctrl+Cmd+Q)"
        }
        return "Đóng ô nhập mật khẩu hoặc nhấn Ctrl+Cmd+Q để nhả khóa"
    }

    /// Synchronously checks whether the focused AX element is still an `AXSecureTextField`.
    /// Runs ONLY when `cachedIsSecureTextField == true` and a keyDown still reaches `handleCGEvent`
    /// (e.g., right after `Tab` exited a password field while WindowServer hid `Tab` under `SecureInput`).
    private func recheckIsStillSecureTextField() -> Bool {
        guard isAccessibilityGranted, AXIsProcessTrusted() else { return false }
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.02)
        var focusedUIRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            sys,
            kAXFocusedUIElementAttribute as CFString,
            &focusedUIRef
        ) == .success, let focusedUIRef else {
            return false
        }
        // swiftlint:disable:next force_cast
        let uiElement = focusedUIRef as! AXUIElement
        AXUIElementSetMessagingTimeout(uiElement, 0.02)
        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(uiElement, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String {
            return subrole == "AXSecureTextField"
        }
        return false
    }

    private nonisolated static func isWebTerminalElement(_ uiElement: AXUIElement, role: String) -> Bool {
        if role == "AXCanvas" {
            return true
        }

        func hasTerminalClass(_ element: AXUIElement, includeContainers: Bool) -> Bool {
            var clsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXDOMClassList" as CFString, &clsRef) == .success,
                  let classes = clsRef as? [String] else {
                return false
            }
            for rawClass in classes {
                let c = rawClass.lowercased()
                if c == "xterm-helper-textarea" ||
                    c.hasPrefix("xterm-") ||
                    c == "xterm" ||
                    c.contains("hterm") ||
                    c.contains("novnc") ||
                    c.contains("guacamole") ||
                    c.contains("terminal-input") ||
                    c.contains("term-input") {
                    return true
                }
                if includeContainers && (c == "xterm-helpers" || c == "xterm-screen") {
                    return true
                }
            }
            return false
        }

        if hasTerminalClass(uiElement, includeContainers: false) {
            return true
        }

        var domIdRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(uiElement, "AXDOMIdentifier" as CFString, &domIdRef) == .success,
           let domId = (domIdRef as? String)?.lowercased(),
           !domId.isEmpty {
            if domId.contains("xterm") ||
                domId.contains("hterm") ||
                domId.contains("novnc") ||
                domId.contains("guacamole") ||
                domId.contains("terminal-input") {
                return true
            }
        }

        for attr in [kAXDescriptionAttribute, kAXTitleAttribute] {
            var textRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(uiElement, attr as CFString, &textRef) == .success,
               let value = (textRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !value.isEmpty {
                if value == "terminal input" || value.contains("xterm") {
                    return true
                }
            }
        }

        if role == "AXTextField" || role == "AXTextArea" || role.isEmpty {
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(uiElement, kAXParentAttribute as CFString, &parentRef) == .success,
               let parentRef {
                // swiftlint:disable:next force_cast
                let parent = parentRef as! AXUIElement
                AXUIElementSetMessagingTimeout(parent, 0.02)
                if hasTerminalClass(parent, includeContainers: true) {
                    return true
                }
            }
        }

        return false
    }

    private func refreshFocusedBundleAsync() {
        guard isAccessibilityGranted, AXIsProcessTrusted() else {
            refreshSecureInputStatus()
            return
        }
        focusGeneration &+= 1
        let generation = focusGeneration
        let element = systemWideElement
        let designApps = designCanvasBundleIDs
        let fallbackBundle = frontmostBundleID
        axQueryQueue.async { [weak self] in
            var focusedAppRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(
                element,
                kAXFocusedApplicationAttribute as CFString,
                &focusedAppRef
            )
            var resolvedBundle: String?
            if err == .success, let focusedAppRef {
                // swiftlint:disable:next force_cast
                let appElement = focusedAppRef as! AXUIElement
                var pid: pid_t = 0
                if AXUIElementGetPid(appElement, &pid) == .success, pid != 0 {
                    resolvedBundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
                }
            }
            let effectiveBundle = (resolvedBundle?.isEmpty == false) ? resolvedBundle! : fallbackBundle

            var isCanvasNonText = false
            var isSecureTextField = false
            var isWebTerminal = false
            var focusedUIRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focusedUIRef) == .success,
               let focusedUIRef {
                // swiftlint:disable:next force_cast
                let uiElement = focusedUIRef as! AXUIElement
                AXUIElementSetMessagingTimeout(uiElement, 0.035)
                var roleRef: CFTypeRef?
                var role = ""
                if AXUIElementCopyAttributeValue(uiElement, kAXRoleAttribute as CFString, &roleRef) == .success,
                   let r = roleRef as? String {
                    role = r
                }

                if role == "AXTextField" || role.isEmpty {
                    var subroleRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(uiElement, kAXSubroleAttribute as CFString, &subroleRef) == .success,
                       let s = subroleRef as? String {
                        isSecureTextField = (s == "AXSecureTextField")
                    }
                }

                if Self.isBrowserBundleStatic(effectiveBundle) {
                    isWebTerminal = Self.isWebTerminalElement(uiElement, role: role)
                }

                if let bundle = resolvedBundle, designApps.contains(bundle) {
                    let editableRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXWebArea"]
                    isCanvasNonText = !role.isEmpty && !editableRoles.contains(role)
                }
            }

            Task { @MainActor in
                guard let self, self.focusGeneration == generation else { return }
                if let resolvedBundle, !resolvedBundle.isEmpty {
                    self.cachedFocusedBundleID = resolvedBundle
                } else if !self.frontmostBundleID.isEmpty {
                    self.cachedFocusedBundleID = self.frontmostBundleID
                }
                if !self.cachedIsSecureTextField && isSecureTextField {
                    self.engine.reset(clearHistory: true)
                }
                self.cachedIsCanvasNonTextInDesignApp = isCanvasNonText
                self.cachedIsSecureTextField = isSecureTextField
                self.cachedIsWebTerminal = isWebTerminal
                self.refreshSecureInputStatus()
            }
        }
    }

    public func start() {
        refreshAccessibilityAndStartIfPossible()
        if !isAccessibilityGranted {
            startPollingForAccessibility()
        }
        refreshSecureInputStatus()
        startWatchdogTimer()
    }

    public func stop() {
        pendingFocusRefreshWorkItem?.cancel()
        pendingFocusRefreshWorkItem = nil
        secondaryFocusRefreshWorkItem?.cancel()
        secondaryFocusRefreshWorkItem = nil
        tertiaryFocusRefreshWorkItem?.cancel()
        tertiaryFocusRefreshWorkItem = nil
        stopSecureInputMonitorTimer()
        pollTimer?.invalidate()
        pollTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        teardownTapOnly()
    }

    private func teardownTapOnly() {
        stopMouseMonitor()
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        isHIDTapActive = false
        isTapRunning = false
    }

    private func startMouseMonitor() {
        stopMouseMonitor()
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Self.runOnMainActor {
                if strongSelf.pendingModifierOnlyMatch {
                    strongSelf.keyPressedDuringModifierHold = true
                }
                if let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, !frontBundle.isEmpty {
                    strongSelf.frontmostBundleID = frontBundle
                    strongSelf.cachedFocusedBundleID = frontBundle
                }
                strongSelf.cachedIsSecureTextField = false
                strongSelf.engine.reset(clearHistory: true)
                strongSelf.refreshFocusedBundleAsync()
                strongSelf.scheduleFocusRefreshPair()
            }
        }
    }

    private func stopMouseMonitor() {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
    }

    public func resetEngine() {
        engine.reset(clearHistory: true)
        cachedIsWebTerminal = false
        lastNonBackspaceKeyAt = 0
        lastReplacementAt = 0
        scheduleFocusRefreshPair()
    }

    private func setAccessibilityGranted(_ granted: Bool) {
        if isAccessibilityGranted != granted {
            isAccessibilityGranted = granted
            onAccessibilityChanged?()
        }
    }

    @discardableResult
    public func checkAccessibility() -> Bool {
        let trusted = AXIsProcessTrusted()
        setAccessibilityGranted(trusted)
        return trusted
    }

    public func refreshNow() {
        refreshAccessibilityAndStartIfPossible()
    }

    public func refreshNowOrRelaunch() {
        refreshAccessibilityAndStartIfPossible()
        if !isAccessibilityGranted {
            relaunchApp()
        }
    }

    public func relaunchApp() {
        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app") else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["-n", bundlePath]
        try? proc.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.terminate(nil)
        }
    }

    public func resetAndPromptAccessibility() {
        teardownTapOnly()
        setAccessibilityGranted(false)
        hasPromptedInCurrentProcess = false

        let bundleID = Bundle.main.bundleIdentifier ?? "org.vietgo.VietGo"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        proc.arguments = ["reset", "Accessibility", bundleID]
        try? proc.run()
        proc.waitUntilExit()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.promptAccessibility()
        }
    }

    public func promptAccessibility() {
        if AXIsProcessTrusted() {
            refreshAccessibilityAndStartIfPossible()
            return
        }
        startPollingForAccessibility()

        if !hasPromptedInCurrentProcess {
            hasPromptedInCurrentProcess = true
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [promptKey: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        } else {
            openAccessibilitySettings()
        }
    }

    public func openAccessibilitySettings() {
        if AXIsProcessTrusted() {
            refreshAccessibilityAndStartIfPossible()
            return
        }
        startPollingForAccessibility()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func startPollingForAccessibility() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAccessibilityAndStartIfPossible()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func startWatchdogTimer() {
        guard watchdogTimer == nil else { return }
        let timer = Timer(timeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let liveGranted = AXIsProcessTrusted()
                self.setAccessibilityGranted(liveGranted)
                self.refreshSecureInputStatus()
                if !liveGranted {
                    if self.isTapRunning {
                        self.teardownTapOnly()
                    }
                    self.startPollingForAccessibility()
                    return
                }
                if let tap = self.eventTap {
                    if !CGEvent.tapIsEnabled(tap: tap) {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                } else {
                    self.setupEventTap()
                }
            }
        }
        timer.tolerance = 0.8
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    private func refreshAccessibilityAndStartIfPossible() {
        let trusted = AXIsProcessTrusted()
        if trusted {
            if !isTapRunning {
                setupEventTap()
            }
            if isTapRunning {
                pollTimer?.invalidate()
                pollTimer = nil
            }
        } else if isTapRunning {
            teardownTapOnly()
        }
        setAccessibilityGranted(trusted && isTapRunning)
    }

    private func setupEventTap() {
        guard eventTap == nil else { return }
        guard AXIsProcessTrusted() else {
            isTapRunning = false
            return
        }

        let eventMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let callback: CGEventTapCallBack = { proxy, type, event, refcon in
            guard let refcon else {
                return Unmanaged.passUnretained(event)
            }
            let manager = Unmanaged<EventTapManager>.fromOpaque(refcon).takeUnretainedValue()
            return manager.handleCGEvent(proxy: proxy, type: type, event: event)
        }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        )
        if tap != nil {
            isHIDTapActive = true
        } else {
            isHIDTapActive = false
            tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: eventMask,
                callback: callback,
                userInfo: refcon
            )
        }

        guard let tap else {
            isTapRunning = false
            isHIDTapActive = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isTapRunning = true
        startMouseMonitor()
    }

    private func handleCGEvent(proxy: CGEventTapProxy?, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            engine.reset(clearHistory: true)
            let stillGranted = AXIsProcessTrusted()
            setAccessibilityGranted(stillGranted)
            if stillGranted, let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                teardownTapOnly()
                startPollingForAccessibility()
            }
            return Unmanaged.passUnretained(event)
        }

        // Ignore keystrokes belonging to another active console user (Fast User Switching)
        if !isSessionOnConsole {
            return Unmanaged.passUnretained(event)
        }

        // Never intercept our own synthetic events
        if event.getIntegerValueField(.eventSourceUserData) == kVietGoEventMarker {
            return Unmanaged.passUnretained(event)
        }

        // Ensure any prior replacement injection has finished entering the session stream
        injectionSemaphore.wait()
        injectionSemaphore.signal()

        let settings = AppSettings.shared
        let shortcut = settings.toggleShortcut

        if type == .flagsChanged {
            let activeControlOrCommand = event.flags.intersection([.maskControl, .maskCommand])
            if !activeControlOrCommand.isEmpty {
                engine.reset(clearHistory: true)
            }
            if !isRecordingShortcut && shortcut.isModifierOnly {
                handleModifierOnlyShortcutFlags(event.flags, shortcut: shortcut, settings: settings)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        if pendingModifierOnlyMatch {
            keyPressedDuringModifierHold = true
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let currentModifiers = event.flags.intersection(ToggleShortcut.supportedModifierMask)

        // Check Key + Modifier toggle shortcut
        if !isRecordingShortcut && !shortcut.isModifierOnly,
           let targetKeyCode = shortcut.keyCode,
           keyCode == targetKeyCode,
           currentModifiers == shortcut.modifiers {
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if !isRepeat {
                settings.isEnabled.toggle()
                engine.reset(clearHistory: true)
            }
            return nil
        }

        // Refresh focus caches on shortcuts that can move focus into Chrome's Omnibox,
        // a new tab/window, find bar, or system launcher
        // (e.g. Cmd+T, Cmd+L, Cmd+N, Cmd+W, Cmd+K, Cmd+F, Cmd+1..9, Cmd+[/], Cmd/Opt+Space, Ctrl+Tab).
        let isCommandNavigationShortcut = currentModifiers.contains(.maskCommand) &&
            !Self.inFieldCommandKeyCodes.contains(keyCode)
        let isAltSpaceLauncher = (keyCode == 49 && currentModifiers.contains(.maskAlternate))
        let isControlTabSwitch = (keyCode == 48 && currentModifiers.contains(.maskControl))
        if isCommandNavigationShortcut || isAltSpaceLauncher || isControlTabSwitch {
            cachedIsCanvasNonTextInDesignApp = false
            cachedIsSecureTextField = false
            cachedIsWebTerminal = false
            scheduleFocusRefreshPair()
        }

        // Tab / Return / Enter / Escape can move focus out of a password field or modal.
        if keyCode == 48 || keyCode == 36 || keyCode == 76 || keyCode == 53 {
            cachedIsSecureTextField = false
            engine.reset(clearHistory: true)
            scheduleFocusRefreshPair()
            return Unmanaged.passUnretained(event)
        }

        if cachedIsSecureTextField {
            if recheckIsStillSecureTextField() {
                engine.reset(clearHistory: true)
                return Unmanaged.passUnretained(event)
            }
            cachedIsSecureTextField = false
            scheduleFocusRefreshPair()
        }

        // Bypass if disabled, incompatible Input Source, or design-app non-text canvas
        if !settings.isEnabled ||
            isIncompatibleInputSource ||
            cachedIsCanvasNonTextInDesignApp {
            engine.reset(clearHistory: true)
            return Unmanaged.passUnretained(event)
        }

        // Bypass command/control/option key combinations
        if currentModifiers.contains(.maskCommand) ||
            currentModifiers.contains(.maskControl) ||
            currentModifiers.contains(.maskAlternate) {
            engine.reset(clearHistory: true)
            return Unmanaged.passUnretained(event)
        }

        // Pass through key-repeat events cleanly except Backspace (51), which must stay synced with engine buffer
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 && keyCode != 51 {
            engine.reset(clearHistory: true)
            return Unmanaged.passUnretained(event)
        }

        // Handle Backspace (supports post-Space recovery, inline-selection sync & tone re-placement)
        if keyCode == 51 {
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let targetBundle = activeTargetBundleID
            if lastReplacementAt > 0 {
                let expectsInlineAutocomplete = alwaysAutocompleteBundleIDs.contains(targetBundle) ||
                    (isBrowserBundle(targetBundle) && !cachedIsWebTerminal)
                let minGap: CFAbsoluteTime = expectsInlineAutocomplete ? 0.038 : 0.026
                let elapsed = CFAbsoluteTimeGetCurrent() - lastReplacementAt
                if elapsed >= 0 && elapsed < minGap {
                    usleep(UInt32((minGap - elapsed) * 1_000_000))
                }
                lastReplacementAt = 0
            }
            let didSyncSelection = !isRepeat && syncActiveSelectionBeforeBackspaceIfNeeded(targetBundle: targetBundle)
            lastNonBackspaceKeyAt = 0
            if didSyncSelection {
                return Unmanaged.passUnretained(event)
            }
            let decomposeAcuteY = requiresDecomposedAcuteY(targetBundle)
            let previousLast = decomposeAcuteY ? engine.lastDisplayedCharacter : nil
            let previousDisplayed = decomposeAcuteY ? Array(engine.currentWord) : nil

            switch engine.handleBackspace(allowToneReposition: !isRepeat) {
            case .passThrough:
                if decomposeAcuteY, let previousLast, isNonMacRomanLatin1Vowel(previousLast) {
                    injectReplacement(backspaceCount: 2, text: "", useAutocompleteFix: false, proxy: proxy)
                    return nil
                }
                return Unmanaged.passUnretained(event)
            case .replace(let backspaceCount, let text):
                let extraBS = decomposeAcuteY
                    ? (previousDisplayed?.suffix(backspaceCount).filter { isNonMacRomanLatin1Vowel($0) }.count ?? 0)
                    : 0
                injectReplacement(
                    backspaceCount: backspaceCount + extraBS,
                    text: text,
                    useAutocompleteFix: false,
                    proxy: proxy
                )
                return nil
            }
        }

        // Reset on navigation or control keys
        if navigationKeyCodes.contains(keyCode) {
            engine.reset(clearHistory: true)
            return Unmanaged.passUnretained(event)
        }

        // Extract Unicode scalar(s) from the event
        var actualLength = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(
            maxStringLength: 4,
            actualStringLength: &actualLength,
            unicodeString: &buffer
        )

        guard actualLength == 1, let scalar = UnicodeScalar(buffer[0]) else {
            engine.reset(clearHistory: true)
            return Unmanaged.passUnretained(event)
        }

        let scalarValue = scalar.value
        if (scalarValue < 0x20 && scalarValue != 0x09 && scalarValue != 0x0A && scalarValue != 0x0D) ||
            scalarValue == 0x7F ||
            (scalarValue >= 0xF700 && scalarValue <= 0xF8FF) {
            engine.reset(clearHistory: true)
            return Unmanaged.passUnretained(event)
        }

        let char = Character(scalar)
        let decomposeAcuteY = requiresDecomposedAcuteY(activeTargetBundleID)
        let previousDisplayed = decomposeAcuteY ? Array(engine.currentWord) : nil

        switch engine.processKey(char) {
        case .passThrough:
            lastNonBackspaceKeyAt = CFAbsoluteTimeGetCurrent()
            return Unmanaged.passUnretained(event)
        case .replace(let backspaceCount, let text):
            let extraBS = decomposeAcuteY
                ? (previousDisplayed?.suffix(backspaceCount).filter { isNonMacRomanLatin1Vowel($0) }.count ?? 0)
                : 0
            injectReplacement(
                backspaceCount: backspaceCount + extraBS,
                text: text,
                useAutocompleteFix: settings.autocompleteFix,
                proxy: proxy
            )
            return nil
        }
    }

    private func handleModifierOnlyShortcutFlags(
        _ flags: CGEventFlags,
        shortcut: ToggleShortcut,
        settings: AppSettings
    ) {
        let active = flags.intersection(ToggleShortcut.supportedModifierMask)
        let target = shortcut.modifiers
        guard !target.isEmpty else { return }

        if active == target {
            pendingModifierOnlyMatch = true
            modifierMatchStartedAt = Date()
            keyPressedDuringModifierHold = false
            return
        }

        guard pendingModifierOnlyMatch else { return }

        // Trigger only when ALL modifiers are released cleanly without pressing any other key
        // and within 1.5s hold threshold (supports sequential lift of 2-modifier shortcuts like ⌘⇧).
        if active.isEmpty {
            let withinHoldLimit = modifierMatchStartedAt.map {
                let elapsed = Date().timeIntervalSince($0)
                return elapsed >= 0.025 && elapsed < 1.5
            } ?? false
            if !keyPressedDuringModifierHold && withinHoldLimit {
                settings.isEnabled.toggle()
                engine.reset(clearHistory: true)
            }
            pendingModifierOnlyMatch = false
            modifierMatchStartedAt = nil
            keyPressedDuringModifierHold = false
            return
        }

        // Only cancel if an unrelated modifier not in `target` was pressed
        if !target.isSuperset(of: active) {
            pendingModifierOnlyMatch = false
            modifierMatchStartedAt = nil
            keyPressedDuringModifierHold = false
        }
    }

    private func syncActiveSelectionBeforeBackspaceIfNeeded(targetBundle: String) -> Bool {
        guard isAccessibilityGranted,
              !engine.currentWord.isEmpty,
              !isTerminalOrPTYApp(targetBundle),
              !cachedIsWebTerminal else {
            return false
        }
        // Avoid synchronous AX round-trips against our own process while inside an HID tap callback
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == ownPID {
            return false
        }

        let expectsInlineAutocomplete = alwaysAutocompleteBundleIDs.contains(targetBundle) ||
            isBrowserBundle(targetBundle)
        if expectsInlineAutocomplete && lastNonBackspaceKeyAt > 0 {
            let elapsed = CFAbsoluteTimeGetCurrent() - lastNonBackspaceKeyAt
            if elapsed >= 0 && elapsed < 0.038 {
                usleep(UInt32((0.038 - elapsed) * 1_000_000))
            }
        }

        var focusedUIRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(backspaceAXElement, kAXFocusedUIElementAttribute as CFString, &focusedUIRef) == .success,
              let focusedUIRef else {
            return false
        }
        // swiftlint:disable:next force_cast
        let uiElement = focusedUIRef as! AXUIElement
        AXUIElementSetMessagingTimeout(uiElement, 0.025)

        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(uiElement, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeRef else {
            return false
        }
        var cfRange = CFRange(location: 0, length: 0)
        // swiftlint:disable:next force_cast
        guard AXValueGetValue(rangeRef as! AXValue, .cfRange, &cfRange), cfRange.length > 0 else {
            return false
        }

        var valueRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(uiElement, kAXValueAttribute as CFString, &valueRef) == .success,
           let value = valueRef as? String {
            let clampedLoc = max(0, cfRange.location)
            let prefixEnd = value.utf16.index(
                value.utf16.startIndex,
                offsetBy: clampedLoc,
                limitedBy: value.utf16.endIndex
            ) ?? value.utf16.endIndex
            let prefix = String(value[..<prefixEnd])
            let normalizedPrefix = prefix.precomposedStringWithCanonicalMapping

            var trailingRev: [Character] = []
            for ch in normalizedPrefix.reversed() {
                if VietnameseTables.isWordCharacter(
                    ch,
                    inputMethod: engine.config.inputMethod,
                    hasActiveWord: true,
                    bracketShortcuts: engine.config.bracketShortcuts
                ) {
                    trailingRev.append(ch)
                } else {
                    break
                }
            }
            let trailingWord = String(trailingRev.reversed())
            if trailingWord == engine.currentWord {
                return true
            }
            engine.resyncToDisplayedWord(trailingWord)
            return true
        }

        var selectedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(uiElement, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
           let selectedText = selectedRef as? String,
           !selectedText.isEmpty,
           !engine.currentWord.hasSuffix(selectedText.precomposedStringWithCanonicalMapping) {
            return true
        }

        engine.reset(clearHistory: true)
        return true
    }

    private var activeTargetBundleID: String {
        if let override = debugOverrideTargetBundleID, !override.isEmpty {
            return override
        }
        if !cachedFocusedBundleID.isEmpty {
            return cachedFocusedBundleID
        }
        if !frontmostBundleID.isEmpty {
            return frontmostBundleID
        }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    }

    private nonisolated static func isBrowserBundleStatic(_ bundleID: String) -> Bool {
        if browserBundleIDs.contains(bundleID) {
            return true
        }
        return bundleID.hasPrefix("com.google.Chrome") ||
            bundleID.hasPrefix("org.chromium.") ||
            bundleID.hasPrefix("com.brave.Browser") ||
            bundleID.hasPrefix("com.microsoft.edgemac") ||
            bundleID.hasPrefix("com.microsoft.Edge") ||
            bundleID.hasPrefix("company.thebrowser.") ||
            bundleID.hasPrefix("com.operasoftware.") ||
            bundleID.hasPrefix("com.vivaldi.") ||
            bundleID.hasPrefix("org.mozilla.") ||
            bundleID.hasPrefix("com.coccoc.")
    }

    private func isBrowserBundle(_ bundleID: String) -> Bool {
        Self.isBrowserBundleStatic(bundleID)
    }

    private func isTerminalOrPTYApp(_ bundleID: String) -> Bool {
        if terminalAndPTYBundleIDs.contains(bundleID) {
            return true
        }
        return bundleID.hasPrefix("com.jetbrains.")
    }

    private func requiresDecomposedAcuteY(_ bundleID: String) -> Bool {
        bundleID == "com.microsoft.Word" ||
            bundleID == "com.microsoft.Powerpoint" ||
            bundleID == "com.microsoft.Outlook"
    }

    private func isNonMacRomanLatin1Vowel(_ ch: Character) -> Bool {
        ch == "\u{00FD}" || ch == "\u{00DD}"
    }

    private func injectReplacement(
        backspaceCount: Int,
        text: String,
        useAutocompleteFix: Bool,
        proxy: CGEventTapProxy?
    ) {
        injectionSemaphore.wait()
        defer { injectionSemaphore.signal() }

        guard let source = privateEventSource ?? CGEventSource(stateID: .privateState) else { return }

        let targetBundle = activeTargetBundleID
        let isBrowser = isBrowserBundle(targetBundle)
        let isWebTerminal = isBrowser && cachedIsWebTerminal
        let isSafari = (targetBundle == "com.apple.Safari" || targetBundle == "com.apple.SafariTechnologyPreview")
        let isMicrosoftOffice = microsoftOfficeBundleIDs.contains(targetBundle)
        let decomposeAcuteY = requiresDecomposedAcuteY(targetBundle)
        let applyAutocompleteFix = useAutocompleteFix &&
            backspaceCount > 0 &&
            (alwaysAutocompleteBundleIDs.contains(targetBundle) || (isBrowser && !isWebTerminal))
        let applyTerminalPacing = isTerminalOrPTYApp(targetBundle) || isWebTerminal
        let sendCharByChar = isSafari && !applyAutocompleteFix

        let backspaceStepDelay: UInt32 = (applyTerminalPacing || isMicrosoftOffice)
            ? 2000
            : (applyAutocompleteFix ? 900 : 250)
        let afterBackspaceWait: UInt32 = isMicrosoftOffice
            ? 5000
            : (applyTerminalPacing ? 4000 : (applyAutocompleteFix ? 1600 : 500))
        let chunkStepDelay: UInt32 = (applyTerminalPacing || isMicrosoftOffice) ? 2000 : 400
        let settleDelay: UInt32 = (applyTerminalPacing || isMicrosoftOffice) ? 3000 : 200

        if applyAutocompleteFix {
            if isBrowser {
                // Chromium's OmniboxViewViews places inline autocompletion as a backward selection
                // {display_text.size(), user_text.length()}, while regular web fields have an empty
                // caret selection. A single Shift+Left extends selection left by 1 character (consuming
                // both any inline autocompletion and the first typed character to replace) before
                // sending `backspaceCount` Backspaces—requiring no invisible sentinel character that
                // Chromium UTS #46 IDNA would strip (`U+3164`/`U+2060`) or WebKit/UAX #29 would
                // swallow/merge (`U+200C`/`U+200E`).
                postShiftLeftArrow(source: source, proxy: proxy)
                usleep(500)
                postBackspaces(count: backspaceCount, source: source, delayMicros: backspaceStepDelay, proxy: proxy)
                usleep(afterBackspaceWait)
            } else {
                postUnicodeChunk([0x3164], source: source, proxy: proxy)
                usleep(1000)
                postBackspaces(count: backspaceCount + 1, source: source, delayMicros: backspaceStepDelay, proxy: proxy)
                usleep(afterBackspaceWait)
            }
        } else if backspaceCount > 0 {
            postBackspaces(count: backspaceCount, source: source, delayMicros: backspaceStepDelay, proxy: proxy)
            usleep(afterBackspaceWait)
        }

        if !text.isEmpty {
            postUnicodeText(
                text,
                source: source,
                decomposeAcuteY: decomposeAcuteY,
                chunkSize: sendCharByChar ? 1 : 20,
                chunkDelayMicros: chunkStepDelay,
                proxy: proxy
            )
        }
        usleep(settleDelay)
        if !text.isEmpty {
            let now = CFAbsoluteTimeGetCurrent()
            lastNonBackspaceKeyAt = now
            lastReplacementAt = now
        }
    }

    private func postSyntheticEvent(
        _ event: CGEvent,
        additionalFlags: CGEventFlags = [],
        proxy: CGEventTapProxy?
    ) {
        // Strip modifier bits while preserving system flags (e.g. NX_NONCOALESCEDMASK / 0x20000000)
        event.flags.subtract(Self.strippedModifierFlags)
        if !additionalFlags.isEmpty {
            event.flags.formUnion(additionalFlags)
        }
        event.setIntegerValueField(.eventSourceUserData, value: kVietGoEventMarker)
        if let proxy {
            event.tapPostEvent(proxy)
        } else {
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func postShiftLeftArrow(source: CGEventSource, proxy: CGEventTapProxy?) {
        if let down = CGEvent(keyboardEventSource: source, virtualKey: 123, keyDown: true) {
            postSyntheticEvent(down, additionalFlags: .maskShift, proxy: proxy)
        }
        if let up = CGEvent(keyboardEventSource: source, virtualKey: 123, keyDown: false) {
            postSyntheticEvent(up, additionalFlags: .maskShift, proxy: proxy)
        }
    }

    private func postBackspaces(count: Int, source: CGEventSource, delayMicros: UInt32, proxy: CGEventTapProxy?) {
        guard count > 0 else { return }
        for index in 0..<count {
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: true) {
                postSyntheticEvent(down, proxy: proxy)
            }
            if let up = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: false) {
                postSyntheticEvent(up, proxy: proxy)
            }
            if delayMicros > 0 && index + 1 < count {
                usleep(delayMicros)
            }
        }
    }

    private func postUnicodeText(
        _ text: String,
        source: CGEventSource,
        decomposeAcuteY: Bool,
        chunkSize: Int,
        chunkDelayMicros: UInt32,
        proxy: CGEventTapProxy?
    ) {
        let maxChunkUTF16 = max(1, chunkSize)
        var currentChunk: [UniChar] = []
        currentChunk.reserveCapacity(maxChunkUTF16)
        var didPostSegment = false

        func paceIfNeeded() {
            if didPostSegment && chunkDelayMicros > 0 {
                usleep(chunkDelayMicros)
            }
        }

        func flushChunk() {
            guard !currentChunk.isEmpty else { return }
            paceIfNeeded()
            postUnicodeChunk(currentChunk, source: source, proxy: proxy)
            didPostSegment = true
            currentChunk.removeAll(keepingCapacity: true)
        }

        for char in text {
            if char == "\n" || char == "\r" {
                flushChunk()
                paceIfNeeded()
                postSpecialKey(36, source: source, proxy: proxy)
                didPostSegment = true
                continue
            }
            if char == "\t" {
                flushChunk()
                paceIfNeeded()
                postSpecialKey(48, source: source, proxy: proxy)
                didPostSegment = true
                continue
            }

            let normalized = (decomposeAcuteY && isNonMacRomanLatin1Vowel(char))
                ? String(char).decomposedStringWithCanonicalMapping
                : String(char).precomposedStringWithCanonicalMapping
            let charUTF16 = Array(normalized.utf16)
            guard !charUTF16.isEmpty else { continue }

            if !currentChunk.isEmpty && currentChunk.count + charUTF16.count > maxChunkUTF16 {
                flushChunk()
            }
            currentChunk.append(contentsOf: charUTF16)
        }

        flushChunk()
    }

    private func postUnicodeChunk(_ utf16: [UniChar], source: CGEventSource, proxy: CGEventTapProxy?) {
        guard !utf16.isEmpty else { return }
        if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
            down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            postSyntheticEvent(down, proxy: proxy)
        }
        if let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
            up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            postSyntheticEvent(up, proxy: proxy)
        }
    }

    private func postSpecialKey(_ keyCode: CGKeyCode, source: CGEventSource, proxy: CGEventTapProxy?) {
        if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
            postSyntheticEvent(down, proxy: proxy)
        }
        if let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            postSyntheticEvent(up, proxy: proxy)
        }
    }
}
