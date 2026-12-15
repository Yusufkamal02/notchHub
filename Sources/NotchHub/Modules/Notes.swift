import AppKit
import SwiftUI

struct NoteItem: Identifiable, Equatable {
    let id: String
    let title: String
    let modified: Date
    let body: String

    var snippet: String {
        let lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.dropFirst().joined(separator: " ")
    }
}

/// Reads recent notes from Notes.app via AppleScript (Automation permission), in the background.
final class NotesService: ObservableObject {
    static let shared = NotesService()

    @Published private(set) var notes: [NoteItem] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    private var lastFetch = Date.distantPast
    private var timer: Timer?
    private let queue = DispatchQueue(label: "NotchHub.notes")
    private var pending = false

    private static let fieldSep = "\u{1F}"
    private static let recordSep = "\u{1E}"

    func moduleOpened() {
        guard !EventKitService.forceGranted else { return } // snapshot mode: never touch Notes
        refresh(force: Date().timeIntervalSince(lastFetch) > 60)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in self?.refresh(force: true) }
        }
    }

    /// Names of the trash folder in each account ("Recently Deleted" is localized).
    private static let trashNames = ["Recently Deleted", "Baru Dihapus", "Baru Saja Dihapus", "Terakhir Dihapus"]
    static let maxNotes = 30

    /// Current search ("" = most recent notes).
    @Published private(set) var query = ""
    private var searchWork: DispatchWorkItem?

    func search(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != query else { return }
        query = t
        searchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh(force: true) }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// Two passes: (1) id + modification date of every note (one Apple Event each, fast)
    /// and the ids in "Recently Deleted"; (2) title + text of only the newest ones.
    func refresh(force: Bool) {
        guard force || notes.isEmpty else { return }
        if loading { pending = true; return }
        loading = true
        let q = query
        let trash = Self.trashNames.map { "\"\(Self.asString($0))\"" }.joined(separator: ", ")
        let filter = q.isEmpty ? "every note" : "(every note whose (name contains \"\(Self.asString(q))\" or plaintext contains \"\(Self.asString(q))\"))"
        let listScript = """
        set fs to (ASCII character 31)
        set rs to (ASCII character 30)
        tell application "Notes"
            set ids to id of \(filter)
            set ds to modification date of \(filter)
            set trashIDs to {}
            repeat with a in accounts
                repeat with fname in {\(trash)}
                    try
                        set trashIDs to trashIDs & (id of notes of folder (fname as text) of a)
                    end try
                end repeat
            end repeat
        end tell
        set out to ""
        repeat with i from 1 to count of ids
            set out to out & (item i of ids) & fs & ((item i of ds) as «class isot» as string) & rs
        end repeat
        set out to out & "#TRASH#"
        repeat with t in trashIDs
            set out to out & t & rs
        end repeat
        return out
        """
        queue.async { [weak self] in
            let (listOut, listErr) = Self.osascript(listScript)
            var items: [NoteItem] = []
            var err = listErr
            if let listOut {
                let iso = DateFormatter()
                iso.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
                let parts = listOut.components(separatedBy: "#TRASH#")
                let trashIDs = Set((parts.count > 1 ? parts[1] : "").components(separatedBy: Self.recordSep)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                var rows: [(String, Date)] = []
                for rec in parts[0].components(separatedBy: Self.recordSep) {
                    let f = rec.components(separatedBy: Self.fieldSep)
                    guard f.count >= 2 else { continue }
                    let id = f[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !id.isEmpty, !trashIDs.contains(id) else { continue }
                    rows.append((id, iso.date(from: f[1]) ?? .distantPast))
                }
                rows.sort { $0.1 > $1.1 }
                let top = rows.prefix(Self.maxNotes)
                if !top.isEmpty {
                    let idList = top.map { "\"\(Self.asString($0.0))\"" }.joined(separator: ", ")
                    let detailScript = """
                    set fs to (ASCII character 31)
                    set rs to (ASCII character 30)
                    tell application "Notes"
                        set out to ""
                        repeat with nid in {\(idList)}
                            try
                                set n to note id (nid as text)
                                set out to out & (nid as text) & fs & (name of n) & fs & (plaintext of n) & rs
                            end try
                        end repeat
                        return out
                    end tell
                    """
                    let (out, e) = Self.osascript(detailScript, timeout: 30)
                    err = e
                    let dates = Dictionary(top.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
                    for rec in (out ?? "").components(separatedBy: Self.recordSep) {
                        let f = rec.components(separatedBy: Self.fieldSep)
                        guard f.count >= 3 else { continue }
                        let id = f[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let body = String(f[2...].joined(separator: " ").prefix(4000))
                        items.append(NoteItem(id: id, title: f[1], modified: dates[id] ?? Date(), body: body))
                    }
                    items.sort { $0.modified > $1.modified }
                    if out == nil { items = [] }
                } else {
                    err = nil
                }
            }
            let ok = listOut != nil && (err == nil || !items.isEmpty)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = false
                self.lastFetch = Date()
                if ok {
                    self.notes = items
                    self.error = nil
                } else {
                    self.error = err ?? "unknown"
                }
                if self.pending { self.pending = false; self.refresh(force: true) }
            }
        }
    }

    func create(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let lines = t.components(separatedBy: .newlines)
        let html = lines.map { "<div>\(Self.escape($0))</div>" }.joined()
        let script = """
        tell application "Notes"
            make new note with properties {body:"\(Self.asString(html))"}
        end tell
        """
        queue.async { [weak self] in
            _ = Self.osascript(script)
            DispatchQueue.main.async {
                NotchController.shared.showToast(tr("Catatan dibuat", "Note created"), icon: "note.text")
                self?.refresh(force: true)
            }
        }
    }

    func open(_ note: NoteItem) {
        let script = """
        tell application "Notes"
            show note id "\(Self.asString(note.id))"
            activate
        end tell
        """
        queue.async { _ = Self.osascript(script) }
        NotchController.shared.collapse(restoreFocus: false)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func asString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Runs AppleScript in a child osascript process (keeps NSAppleScript off background threads).
    static func osascript(_ source: String, timeout: TimeInterval = 20) -> (String?, String?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return (nil, error.localizedDescription) }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { p.terminate(); return (nil, "timeout") }
        let o = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        return p.terminationStatus == 0 ? (o?.trimmingCharacters(in: .newlines), nil) : (nil, e)
    }
}

struct NotesModuleView: View {
    @ObservedObject var service = NotesService.shared
    @Local private var selectedID: String?
    @Local private var draft = ""
    @Local private var searchText = ""

    private let yellow = Color(red: 1, green: 0.8, blue: 0.0)

    var body: some View {
        Group {
            if let err = service.error, service.notes.isEmpty, service.query.isEmpty {
                PermissionCard(icon: "note.text",
                               title: tr("Izinkan NotchHub mengakses Catatan", "Allow NotchHub to access Notes"),
                               message: err.contains("-1743") || err.lowercased().contains("not allowed")
                                ? tr("Buka Pengaturan Sistem → Privasi & Keamanan → Otomasi, lalu aktifkan Catatan untuk NotchHub.",
                                     "Open System Settings → Privacy & Security → Automation and enable Notes for NotchHub.")
                                : tr("Gagal membaca Catatan: \(err.prefix(120))", "Couldn't read Notes: \(err.prefix(120))"),
                               button: tr("Coba lagi", "Try again"),
                               action: {
                                   if err.contains("-1743") { openSystemSettings("Privacy_Automation") }
                                   service.refresh(force: true)
                               })
            } else {
                HStack(spacing: 14) {
                    list.frame(width: 380)
                    detail
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { service.moduleOpened() }
    }

    private var list: some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary)
                    TextField(tr("Cari semua catatan", "Search all notes"), text: Binding(get: { searchText }, set: { v in
                        searchText = v
                        service.search(v)
                    }))
                    .textFieldStyle(.plain).font(.system(size: 12.5))
                    if !searchText.isEmpty {
                        Button { searchText = ""; service.search("") } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.horizontal, 8).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
                HStack {
                    SectionLabel(text: service.query.isEmpty ? tr("Terbaru", "Recent") : tr("Hasil · \(service.notes.count)", "Results · \(service.notes.count)"), color: yellow)
                    Spacer()
                    if service.loading { ProgressView().controlSize(.mini) }
                    Button { service.refresh(force: true) } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).foregroundStyle(yellow).font(.system(size: 11, weight: .bold))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(service.notes) { n in
                            Button { selectedID = n.id } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(n.title).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(relative(n.modified)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                                        Text(n.snippet).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(current?.id == n.id ? yellow.opacity(0.28) : .clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var current: NoteItem? {
        service.notes.first { $0.id == selectedID } ?? service.notes.first
    }

    private var detail: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if let n = current {
                    HStack {
                        Text(n.modified.formatted("dMMMMyyyyHHmm")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        Spacer()
                        Button(tr("Buka di Catatan", "Open in Notes")) { service.open(n) }
                            .buttonStyle(PillButtonStyle(fill: yellow.opacity(0.2), foreground: yellow))
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(n.title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                            Text(n.body.components(separatedBy: .newlines).dropFirst().joined(separator: "\n")
                                .trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 6) {
                        if service.loading { ProgressView().controlSize(.small) }
                        Text(service.loading ? tr("Membaca Catatan…", "Reading Notes…")
                             : (service.query.isEmpty ? tr("Belum ada catatan", "No notes yet") : tr("Tidak ada catatan yang cocok", "No matching notes")))
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil").foregroundStyle(yellow)
                    TextField(tr("Catatan cepat… tekan Enter untuk menyimpan ke Catatan", "Quick note… press Enter to save to Notes"),
                              text: $draft)
                        .textFieldStyle(.plain).font(.system(size: 13))
                        .onSubmit { service.create(draft); draft = "" }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
            }
        }
    }

    private func relative(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return d.formatted("HHmm") }
        if Calendar.current.isDateInYesterday(d) { return tr("Kemarin", "Yesterday") }
        return d.formatted("dMMM")
    }
}
