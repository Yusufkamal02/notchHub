import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        NotchController.shared.start()
        ClipboardStore.shared.start()
        NowPlayingService.shared.start()
        WeatherService.shared.start()

        registerHotKeys()
        buildStatusItem()

        if !Accessibility.isTrusted {
            // Ask once on first launch; the Rak module also shows a banner until granted.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NowPlayingService.shared.stop()
    }

    private func registerHotKeys() {
        let hk = HotKeyCenter.shared
        hk.register(keyCode: kVK_Space, modifiers: optionKey) { NotchController.shared.toggle() }
        hk.register(keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey) { PasteService.shared.pasteSelectionOrLast() }
        hk.register(keyCode: kVK_ANSI_V, modifiers: controlKey | optionKey) { PasteService.shared.startQueue() }
        hk.register(keyCode: kVK_ANSI_P, modifiers: controlKey | optionKey) { PomodoroTimer.shared.toggle() }
        hk.register(keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey) {
            NotchController.shared.expand(module: .tasks)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { TasksUIState.shared.focusRequest += 1 }
        }
    }

    // MARK: Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled",
                                           accessibilityDescription: "NotchHub")
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: L.t("menu.toggle") + "  ⌥Space", action: #selector(toggleNotch), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        for m in [Module.rak, .media, .settings] {
            let item = NSMenuItem(title: m.title, action: #selector(openModule(_:)), keyEquivalent: "")
            item.representedObject = m.rawValue
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let langItem = NSMenuItem(title: L.t("menu.language"), action: nil, keyEquivalent: "")
        let langMenu = NSMenu()
        for lang in AppLanguage.allCases {
            let li = NSMenuItem(title: lang.label, action: #selector(setLanguage(_:)), keyEquivalent: "")
            li.representedObject = lang.rawValue
            li.state = AppSettings.shared.language == lang ? .on : .off
            li.target = self
            langMenu.addItem(li)
        }
        langItem.submenu = langMenu
        menu.addItem(langItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L.t("menu.quit"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc private func toggleNotch() { NotchController.shared.toggle() }

    @objc private func openModule(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = Module(rawValue: raw) else { return }
        NotchController.shared.expand(module: m)
    }

    @objc private func setLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lang = AppLanguage(rawValue: raw) else { return }
        AppSettings.shared.language = lang
        rebuildMenu()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

Snapshot.runIfRequested()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
