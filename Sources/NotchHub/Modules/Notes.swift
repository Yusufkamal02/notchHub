import AppKit
import SwiftUI

struct NoteItem: Identifiable, Equatable {
    let id: String
    let title: String
    let modified: Date
    let body: String
    /// Images, PDFs, drawings… Such notes are shown but not edited here: writing the
    /// body back as plain text would drop them.
    var attachments = 0

    /// The text under the title (Notes uses the first line as the title).
    var text: String {
        body.components(separatedBy: .newlines).dropFirst().joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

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
                                set out to out & (nid as text) & fs & (name of n) & fs & ((count of attachments of n) as text) & fs & (plaintext of n) & rs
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
                        guard f.count >= 4 else { continue }
                        let id = f[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let body = String(f[3...].joined(separator: " ").prefix(20000))
                        items.append(NoteItem(id: id, title: f[1], modified: dates[id] ?? Date(), body: body,
                                              attachments: Int(f[2].trimmingCharacters(in: .whitespaces)) ?? 0))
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

    /// Sample notes for the snapshot harness.
    func setPreview(_ items: [NoteItem]) { notes = items; error = nil }

    /// Notes-style HTML: the title as a heading, then one <div> per line.
    private static func html(title: String, text: String) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = "<div><h1>\(escape(t.isEmpty ? tr("Catatan Baru", "New Note") : t))</h1></div>"
        let lines = text.components(separatedBy: .newlines)
        if !(lines.count == 1 && lines[0].isEmpty) {
            out += lines.map { $0.isEmpty ? "<div><br></div>" : "<div>\(escape($0))</div>" }.joined()
        }
        return out
    }

    /// Creates a note (id nil) or rewrites an existing one. Calls back on the main queue
    /// with the note's id, or nil if Notes refused.
    func save(id: String?, title: String, text: String, completion: @escaping (String?) -> Void) {
        let body = Self.asString(Self.html(title: title, text: text))
        let script: String
        if let id {
            script = """
            tell application "Notes"
                set n to note id "\(Self.asString(id))"
                set body of n to "\(body)"
                return id of n
            end tell
            """
        } else {
            script = """
            tell application "Notes"
                set n to make new note with properties {body:"\(body)"}
                return id of n
            end tell
            """
        }
        // Show the change at once; the refresh below replaces it with what Notes stored.
        let shownTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? tr("Catatan Baru", "New Note") : title
        if let id, let i = notes.firstIndex(where: { $0.id == id }) {
            notes[i] = NoteItem(id: id, title: shownTitle, modified: Date(), body: shownTitle + "\n" + text, attachments: notes[i].attachments)
        }
        queue.async { [weak self] in
            let (out, err) = Self.osascript(script)
            let newID = out?.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                guard let self else { return }
                if let newID, !newID.isEmpty {
                    if id == nil {
                        self.notes.insert(NoteItem(id: newID, title: shownTitle, modified: Date(), body: shownTitle + "\n" + text), at: 0)
                    }
                    NotchController.shared.showToast(id == nil ? tr("Catatan dibuat", "Note created") : tr("Catatan disimpan", "Note saved"),
                                                     icon: "note.text")
                    completion(newID)
                } else {
                    self.error = err
                    NotchController.shared.showToast(tr("Gagal menyimpan catatan", "Couldn't save the note"), icon: "exclamationmark.triangle")
                    completion(nil)
                }
                self.lastFetch = .distantPast
                self.refresh(force: true)
            }
        }
    }

    /// Moves a note to Recently Deleted (it can still be recovered in Notes for 30 days).
    func delete(id: String) {
        notes.removeAll { $0.id == id }
        let script = """
        tell application "Notes"
            delete note id "\(Self.asString(id))"
        end tell
        """
        queue.async { [weak self] in
            _ = Self.osascript(script)
            DispatchQueue.main.async {
                NotchController.shared.showToast(tr("Dipindah ke Baru Dihapus", "Moved to Recently Deleted"), icon: "trash")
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
    @Local private var searchText = ""
    // Editor state: the fields hold the note `loadedID` (nil + isNew = a new note).
    @Local private var isNew = false
    @Local private var loadedID: String?
    @Local private var editTitle = ""
    @Local private var editText = ""
    @Local private var saving = false
    @Local private var confirmDelete = false
    /// The fields as last saved: Notes may hand the text back slightly normalised, which
    /// must not count as an unsaved change.
    @Local private var savedKey: String?

    private let yellow = Color(red: 1, green: 0.8, blue: 0.0)

    var body: some View {
        Group {
            if let err = service.error, service.notes.isEmpty, service.query.isEmpty, !isNew {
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
                    list.frame(width: 340)
                    detail
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { service.moduleOpened(); loadIfNeeded() }
        .onChange(of: current?.id) { _, _ in loadIfNeeded() }
        .onChange(of: service.notes) { _, _ in loadIfNeeded() }
        // Like Notes, changes are kept when you leave: closing the notch saves them.
        .onDisappear { saveIfDirty() }
    }

    // MARK: List

    private var list: some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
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
                    Button { newNote() } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                            .frame(width: 28, height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(yellow))
                    }
                    .buttonStyle(.plain)
                    .help(tr("Catatan baru", "New note"))
                }
                HStack {
                    SectionLabel(text: service.query.isEmpty ? tr("Terbaru", "Recent") : tr("Hasil · \(service.notes.count)", "Results · \(service.notes.count)"), color: yellow)
                    Spacer()
                    if service.loading { ProgressView().controlSize(.mini) }
                    Button { service.refresh(force: true) } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).foregroundStyle(yellow).font(.system(size: 11, weight: .bold))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        if isNew { row(title: editTitle.isEmpty ? tr("Catatan Baru", "New Note") : editTitle,
                                       sub: tr("Belum disimpan", "Not saved yet"), selected: true) }
                        ForEach(service.notes) { n in
                            Button { select(n.id) } label: {
                                row(title: n.title, sub: n.snippet, date: relative(n.modified),
                                    selected: !isNew && current?.id == n.id, clip: n.attachments > 0)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func row(title: String, sub: String, date: String? = nil, selected: Bool, clip: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                if clip { Image(systemName: "paperclip").font(.system(size: 10)).foregroundStyle(Theme.secondary) }
            }
            HStack(spacing: 6) {
                if let date { Text(date).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)) }
                Text(sub).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? yellow.opacity(0.28) : .clear))
        .contentShape(Rectangle())
    }

    // MARK: Editor

    private var current: NoteItem? {
        isNew ? nil : (service.notes.first { $0.id == selectedID } ?? service.notes.first)
    }

    private var readOnly: Bool { (current?.attachments ?? 0) > 0 }

    private static func key(_ title: String, _ text: String) -> String {
        func norm(_ s: String) -> String {
            s.replacingOccurrences(of: "\u{A0}", with: " ")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return norm(title) + "\u{1}" + norm(text)
    }

    private var dirty: Bool {
        if isNew { return !(editTitle + editText).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let n = current, n.id == loadedID else { return false }
        let k = Self.key(editTitle, editText)
        return k != Self.key(n.title, n.text) && k != savedKey
    }

    private var detail: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if isNew || current != nil {
                    HStack(spacing: 8) {
                        if let n = current {
                            Text(n.modified.formatted("dMMMMyyyyHHmm")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        } else {
                            Text(tr("Catatan baru", "New note")).font(.system(size: 11, weight: .semibold)).foregroundStyle(yellow)
                        }
                        if saving { ProgressView().controlSize(.mini) }
                        Spacer()
                        if dirty {
                            Button(tr("Batal", "Discard")) { discard() }
                                .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
                            Button(tr("Simpan", "Save")) { save() }
                                .buttonStyle(PillButtonStyle(fill: yellow, foreground: .black, bold: true))
                                .keyboardShortcut("s", modifiers: .command)
                        }
                        if let n = current {
                            if confirmDelete {
                                Button(tr("Hapus catatan?", "Delete note?")) { confirmDelete = false; service.delete(id: n.id); selectedID = nil; loadedID = nil }
                                    .buttonStyle(PillButtonStyle(fill: Theme.red, foreground: .white, bold: true))
                            } else {
                                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                                    .buttonStyle(.plain).foregroundStyle(Theme.secondary).help(tr("Hapus", "Delete"))
                            }
                            Button { service.open(n) } label: { Image(systemName: "arrow.up.forward.app") }
                                .buttonStyle(.plain).foregroundStyle(yellow).help(tr("Buka di Catatan", "Open in Notes"))
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    TextField(tr("Judul", "Title"), text: $editTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        .disabled(readOnly)
                        .padding(.leading, 5)   // lines up with the text editor's inset
                    ZStack(alignment: .topLeading) {
                        if editText.isEmpty {
                            Text(tr("Tulis sesuatu…", "Start writing…"))
                                .font(.system(size: 13)).foregroundStyle(Theme.tertiary)
                                .padding(.top, 1).padding(.leading, 5)
                        }
                        TextEditor(text: $editText)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.9))
                            .scrollContentBackground(.hidden)
                            .scrollIndicators(.never)
                            .disabled(readOnly)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if readOnly {
                        Label(tr("Catatan ini berisi lampiran (gambar/berkas). Ubah di app Catatan agar lampirannya tidak hilang.",
                                 "This note has attachments. Edit it in Notes so they aren't lost."), systemImage: "paperclip")
                            .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(2)
                    } else {
                        Text(tr("Teks disimpan sebagai teks biasa; format seperti tebal atau daftar centang tidak dipertahankan.",
                                "Saved as plain text; formatting such as bold or checklists isn't kept."))
                            .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary).lineLimit(1)
                    }
                } else {
                    VStack(spacing: 8) {
                        if service.loading { ProgressView().controlSize(.small) }
                        Text(service.loading ? tr("Membaca Catatan…", "Reading Notes…")
                             : (service.query.isEmpty ? tr("Belum ada catatan", "No notes yet") : tr("Tidak ada catatan yang cocok", "No matching notes")))
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        Button(tr("Buat catatan baru", "New note")) { newNote() }
                            .buttonStyle(PillButtonStyle(fill: yellow, foreground: .black, bold: true))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: Actions

    private func loadIfNeeded() {
        guard !isNew, let n = current, n.id != loadedID else { return }
        loadedID = n.id
        editTitle = n.title
        editText = n.text
        savedKey = nil
        confirmDelete = false
    }

    private func select(_ id: String) {
        guard id != current?.id || isNew else { return }
        saveIfDirty()
        isNew = false
        selectedID = id
        loadIfNeeded()
    }

    private func newNote() {
        saveIfDirty()
        isNew = true
        loadedID = nil
        editTitle = ""
        editText = ""
        confirmDelete = false
    }

    private func discard() {
        if isNew { isNew = false; loadedID = nil; loadIfNeeded(); return }
        loadedID = nil
        loadIfNeeded()
    }

    private func saveIfDirty() { if dirty && !readOnly { save() } }

    private func save() {
        guard !readOnly else { return }
        let id = isNew ? nil : loadedID
        let title = editTitle, text = editText
        savedKey = Self.key(title, text)
        saving = true
        service.save(id: id, title: title, text: text) { newID in
            saving = false
            guard let newID else { savedKey = nil; return }
            if id == nil {
                isNew = false
                selectedID = newID
                loadedID = newID
            }
        }
    }

    private func relative(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return d.formatted("HHmm") }
        if Calendar.current.isDateInYesterday(d) { return tr("Kemarin", "Yesterday") }
        return d.formatted("dMMM")
    }
}
