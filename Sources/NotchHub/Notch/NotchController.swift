import AppKit
import SwiftUI

/// Borderless, non-activating panel that can become key (for Esc) without activating the app.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Never let AppKit push the panel below the menu bar: it must sit flush with the top edge.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Owns the notch panel: geometry, hover/click behaviour, state transitions.
final class NotchController {
    static let shared = NotchController()

    let model = NotchModel()
    private(set) var panel: NotchPanel!
    private var monitors: [Any] = []
    private var hoverWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var openedByHover = false
    private var pinned = false
    private var mouseInside = false
    /// Cursor is in the hot zone, so a slimmed/hidden pill is shown in full.
    private var pillRevealed = false
    /// Front app is in full screen, or the menu bar hides itself.
    private var menuBarHidden = false
    private var pillTimer: Timer?
    /// App that was frontmost when the notch opened (paste target).
    private(set) var previousApp: NSRunningApplication?
    /// Set while a drag that started in the notch is in progress.
    var isDraggingOut = false

    func start() {
        let panel = NotchPanel(contentRect: .zero,
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.isFloatingPanel = true
        // Set after isFloatingPanel (which resets the level to .floating). Above the menu bar.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: NotchRootView()
            .environmentObject(model)
            .environmentObject(AppSettings.shared)
            .environmentObject(ClipboardStore.shared)
            .environmentObject(NowPlayingService.shared)
            .environmentObject(LyricsService.shared))
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        self.panel = panel

        updateGeometry()
        layoutWindow()
        panel.orderFrontRegardless()

        installMonitors()
        refreshMenuBarState()
        pillTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshMenuBarState()
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // Full-screen windows settle after the space animation.
                self?.refreshMenuBarState()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.refreshMenuBarState() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.updateGeometry()
            self?.layoutWindow()
        }
    }

    // MARK: Geometry

    var screen: NSScreen {
        NSScreen.screens.first { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func updateGeometry() {
        let s = screen
        let top = s.safeAreaInsets.top
        if top > 0, let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            let width = s.frame.width - left.width - right.width
            model.notchSize = CGSize(width: width, height: top)
            model.hasNotch = true
        } else {
            let menuBar = s.frame.maxY - s.visibleFrame.maxY
            model.notchSize = CGSize(width: 200, height: max(24, min(menuBar, 40)))
            model.hasNotch = false
        }
        NSLog("NotchHub: screen frame=\(NSStringFromRect(s.frame)) visible=\(NSStringFromRect(s.visibleFrame)) safeTop=\(top) notch=\(model.hasNotch) size=\(NSStringFromSize(model.notchSize))")
    }

    /// Screen rect occupied by a shape of the given size (top edge flush with the screen).
    private func rect(for size: CGSize) -> NSRect {
        let f = screen.frame
        return NSRect(x: (f.midX - size.width / 2).rounded(), y: f.maxY - size.height,
                      width: size.width.rounded(), height: size.height)
    }

    /// Where the black shape is (or is heading to) on screen.
    var shapeFrame: NSRect { rect(for: model.currentSize) }

    /// The panel never moves or resizes: it is as big as the largest state, pinned to the
    /// top centre of the screen, and the black shape grows and shrinks inside it in
    /// SwiftUI. So there is no window-frame animation that could fight the spring.
    static func windowSize(for model: NotchModel) -> CGSize {
        let maxHeight = Module.allCases.map(\.height).max() ?? 440
        let wings = model.notchSize.width + NotchModel.wingWidth * 2
        return CGSize(width: max(NotchModel.expandedWidth, model.toastSize.width, wings),
                      height: max(maxHeight, model.toastSize.height))
    }

    private func layoutWindow() {
        panel.setFrame(rect(for: Self.windowSize(for: model)), display: true)
        updateMousePassthrough()
        NSLog("NotchHub: panel frame=\(NSStringFromRect(panel.frame))")
    }

    /// Clicks and drags outside the black shape go to whatever is underneath, and so do
    /// clicks on a slimmed or hidden pill.
    func updateMousePassthrough(at point: NSPoint = NSEvent.mouseLocation) {
        let idlePill = model.mode == .collapsed && model.pillStyle != .full
        let ignore = idlePill || !shapeFrame.insetBy(dx: -2, dy: -2).contains(point)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    // MARK: Closed pill

    /// Pill changes go to ~/Library/Logs/NotchHub.log (unified logging hides NSLog text).
    private func debugLog(_ text: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NotchHub.log")
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(text)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Full screen = the front app has a normal-level window covering the whole display;
    /// also treat an auto-hiding menu bar like full screen. (CGWindowList bounds and owner
    /// need no screen-recording permission.)
    private func refreshMenuBarState() {
        var hidden = UserDefaults.standard.bool(forKey: "_HIHideMenuBar")
        if !hidden, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           pid != ProcessInfo.processInfo.processIdentifier,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            let s = screen
            // CG coordinates: origin at the top-left of the main display.
            let mainHeight = NSScreen.screens.first?.frame.height ?? s.frame.height
            let cgFrame = CGRect(x: s.frame.minX, y: mainHeight - s.frame.maxY, width: s.frame.width, height: s.frame.height)
            hidden = list.contains { w in
                guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                      (w[kCGWindowLayer as String] as? Int) == 0,
                      let b = w[kCGWindowBounds as String] as? [String: Any],
                      let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
                return abs(r.minX - cgFrame.minX) < 1 && abs(r.minY - cgFrame.minY) < 1
                    && abs(r.width - cgFrame.width) < 1 && abs(r.height - cgFrame.height) < 1
            }
        }
        guard hidden != menuBarHidden else { return }
        menuBarHidden = hidden
        updatePill()
    }

    /// Strip at the top centre that reveals a slimmed/hidden pill (and from there,
    /// hovering opens the notch as usual).
    private var hotZone: NSRect {
        let f = screen.frame
        let w = max(220, model.notchSize.width + 20)
        let h: CGFloat = baseStyle == .slim ? model.notchSize.height : 6
        return NSRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h)
    }

    private var baseStyle: PillStyle {
        switch AppSettings.shared.pillMode {
        case .always: return .full
        case .hidden: return .hidden
        case .auto:
            if menuBarHidden { return .hidden }
            if model.hasNotch || model.liveActivity { return .full }
            return .slim
        }
    }

    func updatePill() {
        let style = pillRevealed ? .full : baseStyle
        if model.pillStyle != style {
            debugLog("pill \(style) (mode=\(AppSettings.shared.pillMode.rawValue) menuBarHidden=\(menuBarHidden) revealed=\(pillRevealed))")
            withAnimation(.notch) { model.pillStyle = style }
        }
        updateMousePassthrough()
    }

    private func updateReveal(at p: NSPoint) {
        let full = rect(for: CGSize(width: max(model.notchSize.width, 200), height: model.notchSize.height))
        let reveal = model.mode == .collapsed && baseStyle != .full
            && (hotZone.contains(p) || (pillRevealed && full.insetBy(dx: -6, dy: -6).contains(p)))
        guard reveal != pillRevealed else { return }
        pillRevealed = reveal
        updatePill()
    }

    // MARK: Transitions

    var isExpanded: Bool { model.mode == .expanded }

    func expand(module: Module? = nil, byHover: Bool = false) {
        toastWork?.cancel()
        if model.mode != .expanded {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp = front }
        }
        openedByHover = byHover
        pinned = !byHover
        withAnimation(.notch) {
            if let module { model.module = module }
            model.mode = .expanded
        }
        updateMousePassthrough()
        if !byHover { panel.makeKey() }
    }

    func setModule(_ module: Module) {
        pinned = true
        withAnimation(.notch) { model.module = module }
        updateMousePassthrough()
    }

    func collapse(restoreFocus: Bool = true) {
        guard model.mode != .collapsed else { return }
        let wasKey = panel.isKeyWindow
        openedByHover = false
        pinned = false
        withAnimation(.notch) { model.mode = .collapsed }
        pillRevealed = false
        updateReveal(at: NSEvent.mouseLocation)
        updatePill()
        if wasKey && restoreFocus { previousApp?.activate() }
    }

    func toggle() {
        isExpanded ? collapse() : expand()
    }

    func showToast(_ text: String, icon: String = "doc.on.clipboard") {
        guard model.mode != .expanded else { return }
        toastWork?.cancel()
        model.toastText = text
        model.toastIcon = icon
        withAnimation(.notch) { model.mode = .toast }
        updateMousePassthrough()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.mode == .toast else { return }
            withAnimation(.notch) { self.model.mode = .collapsed }
            self.updateMousePassthrough()
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    /// Live activity = music playing or a Pomodoro in progress.
    func refreshLiveActivity() {
        let music = NowPlayingService.shared.info.hasContent && NowPlayingService.shared.info.isPlaying
        setLiveActivity(music || PomodoroTimer.shared.isActive)
    }

    func setLiveActivity(_ on: Bool) {
        guard model.liveActivity != on else { return }
        withAnimation(.notch) { model.liveActivity = on }
        updatePill()
    }

    /// Temporarily hide the panel while dragging a card out over other apps.
    func setPanelHiddenForDrag(_ hidden: Bool) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = hidden ? 0 : 1
        }
    }

    // MARK: Mouse & keyboard

    private func installMonitors() {
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moveMask, handler: { [weak self] _ in
            self?.mouseMoved()
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moveMask, handler: { [weak self] e in
            self?.mouseMoved(); return e
        }) { monitors.append(m) }

        // Click outside (in another app) closes the expanded notch.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            guard let self, self.isExpanded, !self.isDraggingOut else { return }
            if !self.shapeFrame.contains(NSEvent.mouseLocation) { self.collapse(restoreFocus: false) }
        }) { monitors.append(m) }

        // Any click inside pins the notch open (so hover-exit doesn't close it mid-drag).
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            if e.window === self?.panel { self?.pinned = true }
            return e
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] e in
            guard let self, e.window === self.panel else { return e }
            if e.keyCode == 53 { // Esc
                if TasksUIState.shared.editingID != nil { return e } // cancels the inline rename
                self.collapse()
                return nil
            }
            // ⌫ / Delete removes the selected reminder, unless a text field is being typed in.
            if (e.keyCode == 51 || e.keyCode == 117), self.model.module == .tasks,
               !(self.panel.firstResponder is NSText), TasksUIState.shared.deleteSelected() {
                return nil
            }
            return e
        }) { monitors.append(m) }
    }

    private func mouseMoved() {
        updateReveal(at: NSEvent.mouseLocation)
        updateMousePassthrough()
        let inside = shapeFrame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        guard inside != mouseInside else { return }
        mouseInside = inside
        hoverWork?.cancel()
        if inside {
            guard model.mode != .expanded, AppSettings.shared.openOnHover, !isDraggingOut else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.mouseInside, self.model.mode != .expanded else { return }
                self.expand(byHover: true)
            }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        } else {
            guard isExpanded, openedByHover, !pinned, !isDraggingOut else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.mouseInside, self.openedByHover, !self.pinned else { return }
                self.collapse()
            }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }
}
