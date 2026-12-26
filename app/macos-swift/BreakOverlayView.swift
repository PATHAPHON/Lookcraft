import AppKit
import ApplicationServices
import AVFoundation
import SwiftUI

private final class KeyableOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
private final class BreakKeyboardLock {
    private struct SuspensionReasons: OptionSet {
        let rawValue: Int
        static let screenLocked = SuspensionReasons(rawValue: 1 << 0)
        static let screenAsleep = SuspensionReasons(rawValue: 1 << 1)
    }

    private enum LockState {
        case idle
        case engaged(savedPresentationOptions: NSApplication.PresentationOptions)
        case suspended(reasons: SuspensionReasons, savedPresentationOptions: NSApplication.PresentationOptions)
    }

    private static let breakPresentationOptions: NSApplication.PresentationOptions = [
        .hideDock,
        .hideMenuBar,
        .disableProcessSwitching,
        .disableHideApplication,
        .disableAppleMenu,
    ]

    private var state: LockState = .idle
    private var localKeyMonitor: Any?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var onEscape: (() -> Void)?
    private var onFocusLost: (() -> Void)?
    private var onFocusRegained: (() -> Void)?

    var isEngaged: Bool {
        if case .engaged = state { return true }
        return false
    }

    func engage(
        onEscape: @escaping () -> Void,
        onFocusLost: @escaping () -> Void,
        onFocusRegained: @escaping () -> Void
    ) {
        release()

        let savedOptions = NSApp.presentationOptions
        self.onEscape = onEscape
        self.onFocusLost = onFocusLost
        self.onFocusRegained = onFocusRegained
        state = .engaged(savedPresentationOptions: savedOptions)
        registerObservers()
        activateGuards()
    }

    func release() {
        switch state {
        case .idle:
            break
        case .engaged(let saved), .suspended(_, let saved):
            deactivateGuards(restorePresentationOptions: saved)
        }
        removeObservers()
        onEscape = nil
        onFocusLost = nil
        onFocusRegained = nil
        state = .idle
    }

    private func suspend(for reason: SuspensionReasons) {
        switch state {
        case .idle:
            return
        case .engaged(let saved):
            deactivateGuards(restorePresentationOptions: saved)
            state = .suspended(reasons: reason, savedPresentationOptions: saved)
        case .suspended(var reasons, let saved):
            reasons.insert(reason)
            state = .suspended(reasons: reasons, savedPresentationOptions: saved)
        }
    }

    private func resume(from reason: SuspensionReasons) {
        guard case .suspended(var reasons, let saved) = state else { return }
        reasons.remove(reason)
        guard reasons.isEmpty else {
            state = .suspended(reasons: reasons, savedPresentationOptions: saved)
            return
        }
        state = .engaged(savedPresentationOptions: saved)
        activateGuards()
        onFocusLost?()
    }

    private func activateGuards() {
        NSApp.presentationOptions = Self.breakPresentationOptions

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            if event.type == .keyDown, event.keyCode == 53, !event.isARepeat {
                self?.scheduleEscape()
            }
            return nil
        }

        // Gate the global tap on existing trust so breaks never trigger an Accessibility prompt.
        // Omit flagsChanged so active modifiers cannot get stuck in WindowServer when the break ends.
        guard AXIsProcessTrusted() else {
            NSLog("LookCraft: Accessibility trust missing; using local keyboard lock only")
            return
        }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else {
                    return Unmanaged.passUnretained(event)
                }
                let lock = Unmanaged<BreakKeyboardLock>.fromOpaque(userInfo).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    lock.handleTapEvent(type: type, event: event)
                }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("LookCraft: Failed to create global keyboard tap; using local keyboard lock only")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        eventTap = tap
        runLoopSource = source
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        NSLog("LookCraft: Global keyboard tap active")
    }

    private func deactivateGuards(restorePresentationOptions saved: NSApplication.PresentationOptions) {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        NSApp.presentationOptions = saved
    }

    private func registerObservers() {
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        let appCenter = NotificationCenter.default

        observers.append((distributed, distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.suspend(for: .screenLocked) }
        }))
        observers.append((distributed, distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.resume(from: .screenLocked) }
        }))
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.suspend(for: .screenAsleep) }
        }))
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.resume(from: .screenAsleep) }
        }))
        observers.append((appCenter, appCenter.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEngaged else { return }
                self.onFocusLost?()
            }
        }))
        observers.append((appCenter, appCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEngaged else { return }
                self.onFocusRegained?()
            }
        }))
    }

    private func removeObservers() {
        for (center, token) in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
    }

    private func scheduleEscape() {
        let handler = onEscape
        DispatchQueue.main.async {
            handler?()
        }
    }

    private func handleTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if isEngaged, let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard isEngaged else {
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown || type == .keyUp {
            if type == .keyDown,
               event.getIntegerValueField(.keyboardEventKeycode) == 53,
               event.getIntegerValueField(.keyboardEventAutorepeat) == 0
            {
                scheduleEscape()
            }
            return nil
        }
        return Unmanaged.passUnretained(event)
    }
}

struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .fullScreenUI

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
    }
}

@MainActor
final class BreakOverlayVisibility: ObservableObject {
    @Published var isPresented = false
}

@MainActor
final class BreakOverlayController {
    static let shared = BreakOverlayController()

    private static let refocusBackoffDelays: [TimeInterval] = [0.05, 0.25, 0.75]

    private var windows: [NSWindow] = []
    private var primaryWindow: NSWindow?
    private let keyboardLock = BreakKeyboardLock()
    private var refocusWorkItem: DispatchWorkItem?
    private var refocusAttempts = 0
    private var visibility: BreakOverlayVisibility?
    private var showTask: Task<Void, Never>?
    private var activeMode: BreakMode = .frosted

    func show(bridge: CoreBridge) {
        closeImmediately()

        let mode = bridge.config.break_mode
        let customMedia = resolvedCustomMedia(for: bridge, mode: mode)
        activeMode = mode

        let screens = NSScreen.screens
        let mainDisplayID = CGMainDisplayID()
        let primaryScreen = screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == mainDisplayID
        }) ?? screens.first

        let targetScreens: [NSScreen]
        if bridge.config.break_style == .splitScreen, let primary = primaryScreen {
            targetScreens = [primary]
        } else {
            targetScreens = screens
        }

        if mode == .screen {
            showTask = Task { @MainActor [weak self, weak bridge] in
                guard let self, let bridge else { return }
                let captured = await ScreenSnapshotService.captureAll(screens: targetScreens)
                guard !Task.isCancelled else { return }
                self.presentWindows(
                    bridge: bridge,
                    mode: mode,
                    customMedia: customMedia,
                    targetScreens: targetScreens,
                    primaryScreen: primaryScreen,
                    splitSnapshots: captured
                )
            }
        } else {
            presentWindows(
                bridge: bridge,
                mode: mode,
                customMedia: customMedia,
                targetScreens: targetScreens,
                primaryScreen: primaryScreen,
                splitSnapshots: [:]
            )
        }
    }

    private func resolvedCustomMedia(for bridge: CoreBridge, mode: BreakMode) -> CustomMediaItem? {
        guard let item = bridge.config.customMedia(for: mode) else {
            return nil
        }
        let url = CustomMediaStore.shared.fileURL(for: item)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return item
    }

    private func presentWindows(
        bridge: CoreBridge,
        mode: BreakMode,
        customMedia: CustomMediaItem?,
        targetScreens: [NSScreen],
        primaryScreen: NSScreen?,
        splitSnapshots: [CGDirectDisplayID: CGImage]
    ) {
        let vis = BreakOverlayVisibility()
        visibility = vis

        for screen in targetScreens {
            let isPrimary = (screen == primaryScreen)
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                ?? CGMainDisplayID()
            let targetFrame: CGRect
            if bridge.config.break_style == .splitScreen {
                targetFrame = CGRect(
                    x: screen.frame.midX,
                    y: screen.frame.minY,
                    width: screen.frame.width / 2.0,
                    height: screen.frame.height
                )
            } else {
                targetFrame = screen.frame
            }

            let win = KeyableOverlayWindow(
                contentRect: targetFrame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isReleasedWhenClosed = false
            win.animationBehavior = .none
            win.colorSpace = screen.colorSpace
            win.isOpaque = false
            win.backgroundColor = .clear
            win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            win.hasShadow = (bridge.config.break_style == .splitScreen)
            win.ignoresMouseEvents = false

            let isSplitRight = (bridge.config.break_style == .splitScreen)
            let customImage: NSImage? = (customMedia?.kind == .image)
                ? CustomMediaStore.shared.loadFullImage(for: customMedia!)
                : nil
            let customVideoURL: URL? = (customMedia?.kind == .video)
                ? CustomMediaStore.shared.fileURL(for: customMedia!)
                : nil
            let wallpaper = (mode == .frosted && customImage == nil && customVideoURL == nil)
                ? WallpaperBackdropService.shared.blurredWallpaper(for: screen)
                : nil
            let splitCG: CGImage?
            if mode == .screen {
                if let captured = splitSnapshots[displayID] {
                    splitCG = captured
                } else {
                    splitCG = WallpaperBackdropService.shared.unblurredWallpaper(for: screen)?
                        .cgImage(forProposedRect: nil, context: nil, hints: nil)
                }
            } else {
                splitCG = nil
            }

            let rootView = BreakOverlayView(
                bridge: bridge,
                visibility: vis,
                isPrimary: isPrimary,
                topSafeInset: screen.safeAreaInsets.top,
                mode: mode,
                headline: bridge.config.break_headline,
                subtext: bridge.config.break_subtext,
                wallpaper: wallpaper,
                splitSnapshotCG: splitCG,
                customImage: customImage,
                customVideoURL: customVideoURL,
                screenSize: screen.frame.size,
                isSplitRightHalf: isSplitRight
            )
            let hosting = NSHostingView(rootView: rootView)
            hosting.frame = CGRect(origin: .zero, size: targetFrame.size)
            hosting.autoresizingMask = [.width, .height]
            win.contentView = hosting

            win.setFrame(targetFrame, display: true)
            win.displayIfNeeded()
            win.orderFrontRegardless()
            if isPrimary {
                win.makeKeyAndOrderFront(nil)
                primaryWindow = win
            }
            windows.append(win)
        }

        NSApp.activate(ignoringOtherApps: true)

        keyboardLock.engage(
            onEscape: { [weak bridge] in
                Task { @MainActor in
                    bridge?.registerEscapePress()
                }
            },
            onFocusLost: { [weak self] in
                self?.refocusOverlay()
            },
            onFocusRegained: { [weak self] in
                self?.cancelPendingRefocus()
            }
        )
    }

    func releaseSystemGuards() {
        cancelPendingRefocus()
        keyboardLock.release()
    }

    private func cancelPendingRefocus() {
        refocusWorkItem?.cancel()
        refocusWorkItem = nil
        refocusAttempts = 0
    }

    private func refocusOverlay() {
        guard refocusAttempts < Self.refocusBackoffDelays.count else { return }
        refocusWorkItem?.cancel()
        let delay = Self.refocusBackoffDelays[refocusAttempts]
        refocusAttempts += 1

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.refocusWorkItem = nil
            guard !self.windows.isEmpty, self.keyboardLock.isEngaged, !NSApp.isActive else {
                return
            }
            let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            if frontID == "com.apple.loginwindow" || frontID == "com.apple.SecurityAgent" {
                return
            }
            for win in self.windows {
                win.orderFrontRegardless()
            }
            self.primaryWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        refocusWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func hide() {
        showTask?.cancel()
        showTask = nil
        releaseSystemGuards()
        guard !windows.isEmpty else { return }

        let toClose = windows
        windows.removeAll()
        primaryWindow = nil
        visibility?.isPresented = false
        visibility = nil

        let closeDelay: TimeInterval = (activeMode == .screen) ? 1.22 : 0.36
        DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay) {
            for win in toClose {
                win.orderOut(nil)
                win.contentView = nil
                win.close()
            }
        }
    }

    private func closeImmediately() {
        showTask?.cancel()
        showTask = nil
        releaseSystemGuards()
        let toClose = windows
        windows.removeAll()
        primaryWindow = nil
        visibility = nil
        for win in toClose {
            win.orderOut(nil)
            win.contentView = nil
            win.close()
        }
    }
}

struct FrostedPillButton: View {
    let title: String
    var icon: AnyView? = nil
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        GlassButton(
            title: title,
            icon: icon,
            variant: .secondary,
            size: .regular,
            enabled: enabled,
            action: action
        )
    }
}

/// Vertical 3D stopwatch-drum roll transition modifier (GPU transform + opacity, zero per-frame blur).
private struct VerticalRollModifier: ViewModifier {
    let offsetY: CGFloat
    let angleX: Double
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .offset(y: offsetY)
            .rotation3DEffect(.degrees(angleX), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
    }
}

/// Renders a formatted countdown string (e.g. "00:18") where each individual
/// changing digit rotates vertically upward like a stopwatch drum.
private struct RollingCountdownText: View {
    let text: String
    var textColor: Color = .white.opacity(0.95)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                RollingDigitSlot(character: ch, textColor: textColor)
            }
        }
    }
}

private struct RollingDigitSlot: View {
    let character: Character
    var textColor: Color = .white.opacity(0.95)

    private var slotWidth: CGFloat {
        character == ":" ? 12 : 23
    }

    var body: some View {
        ZStack {
            Text(String(character))
                .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(textColor)
                .id(character)
                .transition(
                    .asymmetric(
                        insertion: .modifier(
                            active: VerticalRollModifier(offsetY: 18, angleX: 68, opacity: 0),
                            identity: VerticalRollModifier(offsetY: 0, angleX: 0, opacity: 1)
                        ),
                        removal: .modifier(
                            active: VerticalRollModifier(offsetY: -18, angleX: -68, opacity: 0),
                            identity: VerticalRollModifier(offsetY: 0, angleX: 0, opacity: 1)
                        )
                    )
                )
        }
        .frame(width: slotWidth, height: 50)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: character)
    }
}

private struct BreakCountdownObserverView: View {
    @ObservedObject var bridge: CoreBridge
    let isSplitMode: Bool

    var body: some View {
        RollingCountdownText(
            text: bridge.state.formatted_remaining,
            textColor: isSplitMode
                ? Color(red: 0.96, green: 0.80, blue: 0.68)
                : .white.opacity(0.95)
        )
    }
}

private struct BreakHeaderObserverView: View {
    @ObservedObject var bridge: CoreBridge
    let headline: String

    var body: some View {
        Text(displayHeadline)
            .font(.system(size: 46, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
    }

    private var displayHeadline: String {
        if bridge.state.is_long_break {
            return "Long Break · \(bridge.config.long_break_minutes) min"
        }
        let trimmed = headline.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Eyes to the horizon" : trimmed
    }
}

struct BreakOverlayView: View {
    let bridge: CoreBridge
    @ObservedObject private var visibility: BreakOverlayVisibility
    let isPrimary: Bool
    let topSafeInset: CGFloat
    let mode: BreakMode
    let headline: String
    let subtext: String
    let wallpaper: BlurredWallpaper?
    let splitSnapshotCG: CGImage?
    let customImage: NSImage?
    let customVideoURL: URL?
    let screenSize: CGSize
    let isSplitRightHalf: Bool

    @State private var bgOpacity: Double = 0
    @State private var blurBridgeOpacity: Double = 0
    @State private var splitIsOpen: Bool = false

    // Center sequential entrance states (GPU transform + opacity only, zero per-frame blur)
    @State private var headlineOpacity: Double = 0
    @State private var headlineScale: CGFloat = 0.92
    @State private var headlineOffset: CGFloat = 14

    @State private var subtextOpacity: Double = 0
    @State private var subtextScale: CGFloat = 0.94
    @State private var subtextOffset: CGFloat = 12

    @State private var timerOpacity: Double = 0
    @State private var timerScale: CGFloat = 0.94
    @State private var timerOffset: CGFloat = 12

    // Top clock & bottom controls bounce in together after center completes
    @State private var topOpacity: Double = 0
    @State private var topOffset: CGFloat = -72
    @State private var bottomOpacity: Double = 0
    @State private var bottomOffset: CGFloat = 72

    init(
        bridge: CoreBridge,
        visibility: BreakOverlayVisibility,
        isPrimary: Bool,
        topSafeInset: CGFloat = 0,
        mode: BreakMode = .frosted,
        headline: String = "",
        subtext: String = "",
        wallpaper: BlurredWallpaper? = nil,
        splitSnapshotCG: CGImage? = nil,
        customImage: NSImage? = nil,
        customVideoURL: URL? = nil,
        screenSize: CGSize = .zero,
        isSplitRightHalf: Bool = false
    ) {
        self.bridge = bridge
        self.visibility = visibility
        self.isPrimary = isPrimary
        self.topSafeInset = topSafeInset
        self.mode = mode
        self.headline = headline
        self.subtext = subtext
        self.wallpaper = wallpaper
        self.splitSnapshotCG = splitSnapshotCG
        self.customImage = customImage
        self.customVideoURL = customVideoURL
        self.screenSize = screenSize
        self.isSplitRightHalf = isSplitRightHalf
    }

    private var isSplitMode: Bool {
        mode == .screen
    }

    private static let wallClockFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()

    var body: some View {
        ZStack {
            if isSplitMode {
                let hasCustomCenter = (customVideoURL != nil || customImage != nil)
                ZStack {
                    if hasCustomCenter {
                        BreakModeBackdropView(
                            mode: .frosted,
                            wallpaper: wallpaper,
                            customImage: customImage,
                            customVideoURL: customVideoURL,
                            screenSize: screenSize,
                            isSplitRightHalf: isSplitRightHalf
                        )
                        .opacity(bgOpacity)
                    }
                    if blurBridgeOpacity > 0.001 {
                        VisualEffectBackdrop(material: .fullScreenUI)
                            .opacity(blurBridgeOpacity)
                    }
                    SplitBackdropNSView(
                        snapshotCG: splitSnapshotCG,
                        isOpen: splitIsOpen,
                        showsDefaultLeather: !hasCustomCenter
                    )
                    .opacity(bgOpacity)
                }
            } else {
                BreakModeBackdropView(
                    mode: mode,
                    wallpaper: wallpaper,
                    customImage: customImage,
                    customVideoURL: customVideoURL,
                    screenSize: screenSize,
                    isSplitRightHalf: isSplitRightHalf
                )
                .opacity(bgOpacity)
            }

            if isPrimary {
                VStack(spacing: 0) {
                    // Top Clock: slides down from top simultaneously with bottom controls
                    TimelineView(.periodic(from: .now, by: 15.0)) { context in
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.system(size: 13.5, weight: .medium))
                            Text(Self.wallClockFormatter.string(from: context.date))
                                .font(.system(size: 14.5, weight: .medium, design: .rounded).monospacedDigit())
                        }
                        .foregroundStyle(.white.opacity(0.86))
                    }
                    .padding(.top, isSplitMode ? max(topSafeInset, 22) + 88 : max(topSafeInset, 22) + 28)
                    .opacity(topOpacity)
                    .offset(y: topOffset)

                    Spacer()

                    // Center: Sequential entrance (Headline -> Subtext -> Divider & Countdown)
                    VStack(spacing: 0) {
                        VStack(spacing: 10) {
                            BreakHeaderObserverView(bridge: bridge, headline: headline)
                                .opacity(headlineOpacity)
                                .scaleEffect(headlineScale)
                                .offset(y: headlineOffset)

                            Text(subtextText)
                                .font(.system(size: 16, weight: .medium, design: .default))
                                .foregroundStyle(.white.opacity(0.84))
                                .multilineTextAlignment(.center)
                                .opacity(subtextOpacity)
                                .scaleEffect(subtextScale)
                                .offset(y: subtextOffset)
                        }

                        VStack(spacing: 0) {
                            Spacer().frame(height: 24)

                            Rectangle()
                                .fill(.white.opacity(0.32))
                                .frame(width: 84, height: 1)

                            Spacer().frame(height: 24)

                            BreakCountdownObserverView(bridge: bridge, isSplitMode: isSplitMode)
                        }
                        .opacity(timerOpacity)
                        .scaleEffect(timerScale)
                        .offset(y: timerOffset)
                    }

                    Spacer()

                    // Bottom Controls: isolated observer view so 1Hz ticks only update controls
                    BreakControlsObserverView(bridge: bridge)
                        .padding(.bottom, isSplitMode ? 96 : 34)
                        .opacity(bottomOpacity)
                        .offset(y: bottomOffset)
                }
                .padding(.horizontal, 40)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            visibility.isPresented = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                guard visibility.isPresented else { return }
                runFadeIn()
            }
        }
        .onChange(of: visibility.isPresented) { _, presented in
            if !presented {
                runFadeOut()
            }
        }
    }

    private var subtextText: String {
        let trimmed = subtext.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Set your eyes on something distant until the countdown is over" : trimmed
    }

    private func runFadeIn() {
        if isSplitMode {
            // Stage 1 -> 2: Soft live-screen blur bridge (~0.32s fade-in + brief hold)
            withAnimation(.easeOut(duration: 0.32)) {
                blurBridgeOpacity = 1.0
            }
            // Stage 2 -> 3: Crisp captured screen fades in + splits open at 120fps
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                guard visibility.isPresented else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    bgOpacity = 1.0
                }
                splitIsOpen = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.66) {
                guard visibility.isPresented else { return }
                blurBridgeOpacity = 0.0
            }

            withAnimation(.spring(response: 0.56, dampingFraction: 0.82).delay(0.58)) {
                headlineOpacity = 1.0
                headlineScale = 1.0
                headlineOffset = 0
            }
            withAnimation(.spring(response: 0.56, dampingFraction: 0.82).delay(0.72)) {
                subtextOpacity = 1.0
                subtextScale = 1.0
                subtextOffset = 0
            }
            withAnimation(.spring(response: 0.56, dampingFraction: 0.82).delay(0.86)) {
                timerOpacity = 1.0
                timerScale = 1.0
                timerOffset = 0
            }
            withAnimation(.spring(response: 0.54, dampingFraction: 0.66).delay(1.00)) {
                topOpacity = 1.0
                topOffset = 0
                bottomOpacity = 1.0
                bottomOffset = 0
            }
        } else {
            withAnimation(.easeOut(duration: 0.42)) {
                bgOpacity = 1.0
            }
            withAnimation(.spring(response: 0.58, dampingFraction: 0.82).delay(0.12)) {
                headlineOpacity = 1.0
                headlineScale = 1.0
                headlineOffset = 0
            }
            withAnimation(.spring(response: 0.58, dampingFraction: 0.82).delay(0.28)) {
                subtextOpacity = 1.0
                subtextScale = 1.0
                subtextOffset = 0
            }
            withAnimation(.spring(response: 0.58, dampingFraction: 0.82).delay(0.44)) {
                timerOpacity = 1.0
                timerScale = 1.0
                timerOffset = 0
            }
            withAnimation(.spring(response: 0.54, dampingFraction: 0.60).delay(0.68)) {
                topOpacity = 1.0
                topOffset = 0
                bottomOpacity = 1.0
                bottomOffset = 0
            }
        }
    }

    private func runFadeOut() {
        withAnimation(.easeIn(duration: isSplitMode ? 0.18 : 0.26)) {
            topOpacity = 0
            topOffset = -48
            bottomOpacity = 0
            bottomOffset = 48
            headlineOpacity = 0
            headlineScale = 0.94
            subtextOpacity = 0
            subtextScale = 0.94
            timerOpacity = 0
            timerScale = 0.94
        }
        if isSplitMode {
            // Stage 3 -> 4: Halves close (~0.42s), reveal blur bridge (~0.22s + hold), then fade to live screen (~0.38s)
            splitIsOpen = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
                blurBridgeOpacity = 1.0
                withAnimation(.easeOut(duration: 0.22)) {
                    bgOpacity = 0.0
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.82) {
                withAnimation(.easeOut(duration: 0.38)) {
                    blurBridgeOpacity = 0.0
                }
            }
        } else {
            withAnimation(.easeIn(duration: 0.32)) {
                bgOpacity = 0
            }
        }
    }
}

private struct BreakControlsObserverView: View {
    @ObservedObject var bridge: CoreBridge

    var body: some View {
        VStack(spacing: 14) {
            liquidGlassControls

            VStack(spacing: 5) {
                Text(snoozeCountText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))

                footerHintView
            }
        }
    }

    @ViewBuilder
    private var liquidGlassControls: some View {
        let canSkip = bridge.state.can_skip_break
        let canEndEarly = bridge.state.can_end_early

        HStack(spacing: 12) {
            if bridge.config.enforcement != .hardcore {
                FrostedPillButton(
                    title: "Skip Break",
                    icon: AnyView(skipButtonIcon),
                    enabled: canSkip
                ) {
                    bridge.skipBreak()
                }
            }

            FrostedPillButton(
                title: "Lock Screen",
                icon: AnyView(
                    Image(systemName: "lock")
                        .font(.system(size: 12.5, weight: .semibold))
                ),
                enabled: true
            ) {
                SystemServices.lockScreen()
            }

            if canEndEarly {
                FrostedPillButton(title: "End Break Early", enabled: true) {
                    bridge.endBreakEarly()
                }
            }
        }
    }

    @ViewBuilder
    private var skipButtonIcon: some View {
        switch bridge.config.enforcement {
        case .casual:
            Image(systemName: "chevron.forward.2")
                .font(.system(size: 12, weight: .semibold))
        case .balanced:
            if bridge.state.can_skip_break {
                Image(systemName: "chevron.forward.2")
                    .font(.system(size: 12, weight: .semibold))
            } else {
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.28), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: CGFloat(bridge.state.balanced_skip_progress))
                        .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.22), value: bridge.state.balanced_skip_progress)
                }
                .frame(width: 14, height: 14)
            }
        case .hardcore:
            EmptyView()
        }
    }

    private var snoozeCountText: String {
        let left = bridge.state.snoozes_remaining
        let plural = left == 1 ? "" : "s"
        return "\(left) snooze\(plural) available"
    }

    @ViewBuilder
    private var footerHintView: some View {
        VStack(spacing: 4) {
            if bridge.config.enforcement == .hardcore && bridge.config.double_escape_action == .skipBreak {
                Text("Hardcore mode: skips disabled")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.68))
            } else {
                let actionText: String = {
                    switch bridge.config.double_escape_action {
                    case .snooze5Min:
                        return bridge.state.snoozes_remaining > 0
                            ? "twice to snooze 5 min"
                            : "twice (no snoozes left)"
                    case .skipBreak:
                        if bridge.config.enforcement == .balanced && !bridge.state.can_skip_break {
                            let remainingRatio = max(0.0, 1.0 - Double(bridge.state.balanced_skip_progress))
                            let waitSecs = max(1, Int(ceil(Double(bridge.config.balanced_skip_delay_secs) * remainingRatio)))
                            return "twice to skip (unlocks in \(waitSecs)s)"
                        }
                        return "twice to skip the break"
                    }
                }()

                HStack(spacing: 5) {
                    Text("Press")
                    Text("Esc")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(.white.opacity(0.16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(.white.opacity(0.28), lineWidth: 0.75)
                                )
                        )
                    Text(actionText)
                }
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.68))
            }

            Text("Keyboard paused during break")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

struct BreakModeBackdropView: View {
    let mode: BreakMode
    let wallpaper: BlurredWallpaper?
    var splitSnapshot: NSImage? = nil
    var splitProgress: CGFloat = 1.0
    var customImage: NSImage? = nil
    var customVideoURL: URL? = nil
    var screenSize: CGSize? = nil
    var isSplitRightHalf: Bool = false

    var body: some View {
        switch mode {
        case .frosted:
            if customVideoURL != nil || customImage != nil {
                customBackdrop
            } else {
                glassBackdrop
            }
        case .screen:
            SplitBreakBackdrop(
                snapshotImage: splitSnapshot,
                splitProgress: splitProgress,
                customCenterImage: customImage,
                screenSize: screenSize,
                isSplitRightHalf: isSplitRightHalf
            )
        }
    }

    @ViewBuilder
    private var glassBackdrop: some View {
        ZStack {
            // Opaque dark base ensures open windows behind the break screen disappear completely
            Color.black

            if let wallpaper {
                let scrimOpacity = min(max(0.14 + wallpaper.averageLuminance * 0.34, 0.16), 0.44)
                aspectFillImage(wallpaper.image)
                    .overlay(Color.black.opacity(scrimOpacity))
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.08, green: 0.14, blue: 0.24),
                        Color(red: 0.05, green: 0.08, blue: 0.15)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    @ViewBuilder
    private var customBackdrop: some View {
        ZStack {
            Color.black

            if let customVideoURL {
                LoopingVideoBackdropNSView(url: customVideoURL)
                    .overlay(Color.black.opacity(0.28))
            } else if let customImage {
                aspectFillImage(customImage)
                    .overlay(Color.black.opacity(0.28))
            } else {
                glassBackdrop
            }
        }
    }

    private func aspectFillImage(_ nsImage: NSImage) -> some View {
        GeometryReader { geo in
            let fullWidth = isSplitRightHalf
                ? max(screenSize?.width ?? geo.size.width * 2, geo.size.width)
                : geo.size.width
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: fullWidth, height: geo.size.height)
                .frame(
                    width: geo.size.width,
                    height: geo.size.height,
                    alignment: isSplitRightHalf ? .trailing : .center
                )
                .clipped()
        }
    }
}

struct LoopingVideoBackdropNSView: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
    }

    final class PlayerHostView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        let item = AVPlayerItem(url: url)
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        let looper = AVPlayerLooper(player: queuePlayer, templateItem: item)

        context.coordinator.player = queuePlayer
        context.coordinator.looper = looper
        view.playerLayer.player = queuePlayer
        queuePlayer.play()
        return view
    }

    func updateNSView(_ nsView: PlayerHostView, context: Context) {}

    static func dismantleNSView(_ nsView: PlayerHostView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.looper?.disableLooping()
        coordinator.looper = nil
        coordinator.player = nil
        nsView.playerLayer.player = nil
    }
}

struct SplitBackdropNSView: NSViewRepresentable {
    let snapshotCG: CGImage?
    let isOpen: Bool
    var showsDefaultLeather: Bool = true

    func makeNSView(context: Context) -> SplitBackdropHostView {
        let view = SplitBackdropHostView(showsDefaultLeather: showsDefaultLeather)
        view.configure(snapshotCG: snapshotCG)
        return view
    }

    func updateNSView(_ nsView: SplitBackdropHostView, context: Context) {
        nsView.setShowsDefaultLeather(showsDefaultLeather)
        nsView.setOpen(isOpen)
    }
}

final class SplitBackdropHostView: NSView {
    override var isFlipped: Bool { true }

    private let leatherTileLayer = CALayer()
    private let leatherShadeLayer = CAGradientLayer()
    private let topHalfLayer = CALayer()
    private let bottomHalfLayer = CALayer()
    private let topEdgeShadow = CAGradientLayer()
    private let bottomEdgeShadow = CAGradientLayer()

    private var currentIsOpen = false
    private var hasConfigured = false
    private var showsDefaultLeather: Bool

    init(showsDefaultLeather: Bool = true) {
        self.showsDefaultLeather = showsDefaultLeather
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setShowsDefaultLeather(_ shows: Bool) {
        guard shows != showsDefaultLeather else { return }
        showsDefaultLeather = shows
        leatherTileLayer.isHidden = !shows
        leatherShadeLayer.isHidden = !shows
    }

    private func setupLayers() {
        guard let root = layer else { return }

        // 1. Pre-baked leather tile background
        if let tile = LeatherTextureService.shared.tileSync() {
            leatherTileLayer.backgroundColor = NSColor(patternImage: tile).cgColor
        } else {
            leatherTileLayer.backgroundColor = NSColor(red: 0x6A / 255.0, green: 0x3F / 255.0, blue: 0x1C / 255.0, alpha: 1.0).cgColor
        }
        leatherTileLayer.isHidden = !showsDefaultLeather
        root.addSublayer(leatherTileLayer)

        // Subtle vertical depth gradient over leather
        leatherShadeLayer.colors = [
            NSColor(red: 0x7A / 255.0, green: 0x4A / 255.0, blue: 0x22 / 255.0, alpha: 0.25).cgColor,
            NSColor.clear.cgColor,
            NSColor.black.withAlphaComponent(0.28).cgColor
        ]
        leatherShadeLayer.locations = [0.0, 0.45, 1.0]
        leatherShadeLayer.isHidden = !showsDefaultLeather
        root.addSublayer(leatherShadeLayer)

        // 2. Top & bottom screen halves
        topHalfLayer.contentsGravity = .resize
        topHalfLayer.masksToBounds = true
        root.addSublayer(topHalfLayer)

        bottomHalfLayer.contentsGravity = .resize
        bottomHalfLayer.masksToBounds = true
        root.addSublayer(bottomHalfLayer)

        // 3. Lightweight CAGradientLayer cut-edge shadows (zero offscreen blur pass)
        topEdgeShadow.colors = [
            NSColor.black.withAlphaComponent(0.42).cgColor,
            NSColor.clear.cgColor
        ]
        topEdgeShadow.startPoint = CGPoint(x: 0.5, y: 0.0)
        topEdgeShadow.endPoint = CGPoint(x: 0.5, y: 1.0)
        topEdgeShadow.opacity = 0
        root.addSublayer(topEdgeShadow)

        bottomEdgeShadow.colors = [
            NSColor.clear.cgColor,
            NSColor.black.withAlphaComponent(0.42).cgColor
        ]
        bottomEdgeShadow.startPoint = CGPoint(x: 0.5, y: 0.0)
        bottomEdgeShadow.endPoint = CGPoint(x: 0.5, y: 1.0)
        bottomEdgeShadow.opacity = 0
        root.addSublayer(bottomEdgeShadow)
    }

    func configure(snapshotCG: CGImage?) {
        guard !hasConfigured else { return }
        hasConfigured = true

        if let cg = snapshotCG {
            let halfH = cg.height / 2
            topHalfLayer.contents = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: halfH))
            bottomHalfLayer.contents = cg.cropping(to: CGRect(x: 0, y: halfH, width: cg.width, height: cg.height - halfH))
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let w = bounds.width
        let h = bounds.height
        let halfH = h * 0.5
        let shadowH: CGFloat = 18

        leatherTileLayer.frame = bounds
        leatherShadeLayer.frame = bounds
        topHalfLayer.frame = CGRect(x: 0, y: 0, width: w, height: halfH)
        bottomHalfLayer.frame = CGRect(x: 0, y: halfH, width: w, height: h - halfH)
        topEdgeShadow.frame = CGRect(x: 0, y: halfH, width: w, height: shadowH)
        bottomEdgeShadow.frame = CGRect(x: 0, y: halfH - shadowH, width: w, height: shadowH)

        CATransaction.commit()
    }

    func setOpen(_ open: Bool) {
        guard open != currentIsOpen else { return }
        currentIsOpen = open

        let h = max(bounds.height, 1)
        let travel = h * 0.42

        if open {
            let topAnim = CASpringAnimation(keyPath: "transform.translation.y")
            topAnim.fromValue = 0
            topAnim.toValue = -travel
            topAnim.mass = 1.0
            topAnim.stiffness = 95
            topAnim.damping = 18
            topAnim.initialVelocity = 0
            topAnim.duration = topAnim.settlingDuration

            let bottomAnim = CASpringAnimation(keyPath: "transform.translation.y")
            bottomAnim.fromValue = 0
            bottomAnim.toValue = travel
            bottomAnim.mass = 1.0
            bottomAnim.stiffness = 95
            bottomAnim.damping = 18
            bottomAnim.initialVelocity = 0
            bottomAnim.duration = bottomAnim.settlingDuration

            let topShadowAnim = CASpringAnimation(keyPath: "transform.translation.y")
            topShadowAnim.fromValue = 0
            topShadowAnim.toValue = -travel
            topShadowAnim.mass = 1.0
            topShadowAnim.stiffness = 95
            topShadowAnim.damping = 18
            topShadowAnim.duration = topShadowAnim.settlingDuration

            let bottomShadowAnim = CASpringAnimation(keyPath: "transform.translation.y")
            bottomShadowAnim.fromValue = 0
            bottomShadowAnim.toValue = travel
            bottomShadowAnim.mass = 1.0
            bottomShadowAnim.stiffness = 95
            bottomShadowAnim.damping = 18
            bottomShadowAnim.duration = bottomShadowAnim.settlingDuration

            let fadeInShadow = CABasicAnimation(keyPath: "opacity")
            fadeInShadow.fromValue = 0
            fadeInShadow.toValue = 1
            fadeInShadow.duration = 0.25

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            topHalfLayer.transform = CATransform3DMakeTranslation(0, -travel, 0)
            bottomHalfLayer.transform = CATransform3DMakeTranslation(0, travel, 0)
            topEdgeShadow.transform = CATransform3DMakeTranslation(0, -travel, 0)
            bottomEdgeShadow.transform = CATransform3DMakeTranslation(0, travel, 0)
            topEdgeShadow.opacity = 1
            bottomEdgeShadow.opacity = 1
            CATransaction.commit()

            topHalfLayer.add(topAnim, forKey: "splitOpen")
            bottomHalfLayer.add(bottomAnim, forKey: "splitOpen")
            topEdgeShadow.add(topShadowAnim, forKey: "splitOpen")
            topEdgeShadow.add(fadeInShadow, forKey: "shadowOpacity")
            bottomEdgeShadow.add(bottomShadowAnim, forKey: "splitOpen")
            bottomEdgeShadow.add(fadeInShadow, forKey: "shadowOpacity")
        } else {
            let closeTop = CABasicAnimation(keyPath: "transform.translation.y")
            closeTop.fromValue = -travel
            closeTop.toValue = 0
            closeTop.duration = 0.42
            closeTop.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

            let closeBottom = CABasicAnimation(keyPath: "transform.translation.y")
            closeBottom.fromValue = travel
            closeBottom.toValue = 0
            closeBottom.duration = 0.42
            closeBottom.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

            let fadeOutShadow = CABasicAnimation(keyPath: "opacity")
            fadeOutShadow.fromValue = 1
            fadeOutShadow.toValue = 0
            fadeOutShadow.duration = 0.35

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            topHalfLayer.transform = CATransform3DIdentity
            bottomHalfLayer.transform = CATransform3DIdentity
            topEdgeShadow.transform = CATransform3DIdentity
            bottomEdgeShadow.transform = CATransform3DIdentity
            topEdgeShadow.opacity = 0
            bottomEdgeShadow.opacity = 0
            CATransaction.commit()

            topHalfLayer.add(closeTop, forKey: "splitClose")
            bottomHalfLayer.add(closeBottom, forKey: "splitClose")
            topEdgeShadow.add(closeTop, forKey: "splitClose")
            topEdgeShadow.add(fadeOutShadow, forKey: "shadowOpacity")
            bottomEdgeShadow.add(closeBottom, forKey: "splitClose")
            bottomEdgeShadow.add(fadeOutShadow, forKey: "shadowOpacity")
        }
    }
}

struct SplitBreakBackdrop: View {
    let snapshotImage: NSImage?
    let splitProgress: CGFloat
    var customCenterImage: NSImage? = nil
    var screenSize: CGSize? = nil
    var isSplitRightHalf: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let edgeFraction: CGFloat = 0.08
            let travel = h * (0.5 - edgeFraction) * splitProgress

            ZStack {
                if let customCenterImage {
                    Image(nsImage: customCenterImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: w, height: h)
                        .clipped()
                        .overlay(Color.black.opacity(0.24))
                } else {
                    LeatherPanelView()
                }

                if let snapshotImage {
                    let fullWidth = isSplitRightHalf
                        ? max(screenSize?.width ?? w * 2, w)
                        : w

                    // Top half
                    Image(nsImage: snapshotImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: fullWidth, height: h)
                        .frame(width: w, height: h, alignment: isSplitRightHalf ? .trailing : .center)
                        .clipped()
                        .mask(
                            VStack(spacing: 0) {
                                Color.white.frame(height: h * 0.5)
                                Color.clear
                            }
                        )
                        .offset(y: -travel)

                    // Bottom half
                    Image(nsImage: snapshotImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: fullWidth, height: h)
                        .frame(width: w, height: h, alignment: isSplitRightHalf ? .trailing : .center)
                        .clipped()
                        .mask(
                            VStack(spacing: 0) {
                                Color.clear.frame(height: h * 0.5)
                                Color.white
                            }
                        )
                        .offset(y: travel)
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }
}

struct LeatherPanelView: View {
    var body: some View {
        ZStack {
            if let tile = LeatherTextureService.shared.tileSync() {
                Image(nsImage: tile)
                    .resizable(resizingMode: .tile)
            } else {
                Color(red: 0x6A / 255.0, green: 0x3F / 255.0, blue: 0x1C / 255.0)
            }

            LinearGradient(
                colors: [
                    Color(red: 0x7A / 255.0, green: 0x4A / 255.0, blue: 0x22 / 255.0).opacity(0.24),
                    .clear,
                    Color.black.opacity(0.26)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}
