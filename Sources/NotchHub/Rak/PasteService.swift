import AppKit
import Carbon.HIToolbox

/// Writes shelf items to the pasteboard and synthesises ⌘V into the previous app.
final class PasteService {
    static let shared = PasteService()

    private var queue: [ClipboardItem] = []
    private var queueMonitor: Any?
    private let pasteboard = NSPasteboard.general

    // MARK: Pasteboard

    func write(_ item: ClipboardItem) {
        write([item])
    }

    func write(_ items: [ClipboardItem]) {
        pasteboard.clearContents()
        var objects: [NSPasteboardWriting] = []
        for item in items {
            switch item.kind {
            case .text, .url:
                objects.append((item.text ?? "") as NSString)
            case .file:
                if let url = item.fileURL { objects.append(url as NSURL) }
            case .image:
                let pbItem = NSPasteboardItem()
                if let path = item.path, let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                    pbItem.setData(data, forType: .png)
                    if let tiff = NSImage(data: data)?.tiffRepresentation { pbItem.setData(tiff, forType: .tiff) }
                    pbItem.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
                }
                objects.append(pbItem)
            }
        }
        pasteboard.writeObjects(objects)
        ClipboardStore.shared.ignoreCurrentPasteboard()
    }

    // MARK: Paste

    /// Paste the selection using the current mode, or the latest item when nothing is selected.
    func pasteSelectionOrLast() {
        let store = ClipboardStore.shared
        let selected = store.selectedItems
        if selected.isEmpty {
            guard let last = store.items.first else {
                NotchController.shared.showToast(L.t("rak.nothing"), icon: "tray")
                return
            }
            perform { self.write(last); self.sendCommandV() }
            return
        }
        switch AppSettings.shared.pasteMode {
        case .sequential: pasteSequential(selected)
        case .joined: pasteJoined(selected)
        case .queue: startQueue(selected)
        }
    }

    private func pasteSequential(_ items: [ClipboardItem]) {
        perform {
            self.runSequence(items, index: 0)
        }
    }

    private func runSequence(_ items: [ClipboardItem], index: Int) {
        guard index < items.count else { return }
        let item = items[index]
        write(item)
        sendCommandV()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let next = index + 1
            if next < items.count, item.isTextual, items[next].isTextual {
                self.sendKey(UInt16(kVK_Return))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self.runSequence(items, index: next)
            }
        }
    }

    private func pasteJoined(_ items: [ClipboardItem]) {
        let texts = items.filter(\.isTextual).compactMap(\.text)
        let others = items.filter { !$0.isTextual }
        perform {
            if !texts.isEmpty {
                self.write(ClipboardItem(kind: .text, text: texts.joined(separator: "\n")))
                self.sendCommandV()
            }
            if !others.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.runSequence(others, index: 0) }
            }
        }
    }

    /// Collapse the notch, give focus back to the target app, then run the paste.
    private func perform(_ block: @escaping () -> Void) {
        guard Accessibility.isTrusted else {
            Accessibility.requestAndOpenSettings()
            NotchController.shared.expand(module: .rak)
            return
        }
        let target = NotchController.shared.previousApp ?? NSWorkspace.shared.frontmostApplication
        let wasExpanded = NotchController.shared.isExpanded
        NotchController.shared.collapse(restoreFocus: false)
        if target?.bundleIdentifier != Bundle.main.bundleIdentifier { target?.activate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasExpanded ? 0.22 : 0.05), execute: block)
    }

    // MARK: Queue mode

    /// Arms a queue: each real ⌘V the user presses pastes the next item.
    func startQueue(_ items: [ClipboardItem]? = nil) {
        let list = items ?? ClipboardStore.shared.selectedItems
        guard !list.isEmpty else {
            NotchController.shared.showToast(L.t("rak.selectFirst"), icon: "exclamationmark.circle")
            return
        }
        guard Accessibility.isTrusted else {
            Accessibility.requestAndOpenSettings()
            return
        }
        stopQueue()
        queue = list
        write(queue[0])
        NotchController.shared.collapse()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NotchController.shared.showToast(L.f("rak.queueArmed", list.count), icon: "list.number")
        }
        queueMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_ANSI_V),
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) else { return }
            // Let the target app read the pasteboard first, then swap in the next item.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.advanceQueue() }
        }
    }

    private func advanceQueue() {
        guard !queue.isEmpty else { return }
        queue.removeFirst()
        if let next = queue.first {
            write(next)
            NotchController.shared.showToast(L.f("rak.queueNext", queue.count), icon: "list.number")
        } else {
            stopQueue()
            NotchController.shared.showToast(L.t("rak.queueDone"), icon: "checkmark.circle")
        }
    }

    func stopQueue() {
        if let m = queueMonitor { NSEvent.removeMonitor(m) }
        queueMonitor = nil
        queue.removeAll()
    }

    // MARK: Key events

    func sendCommandV() {
        sendKey(UInt16(kVK_ANSI_V), flags: .maskCommand)
    }

    func sendKey(_ key: UInt16, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
