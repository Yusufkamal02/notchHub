import AppKit
import UniformTypeIdentifiers

enum ClipKind: String, Codable {
    case text, url, image, file
}

struct ClipboardItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: ClipKind
    var text: String?
    /// Absolute path for `.file` items, or the stored PNG for `.image` items.
    var path: String?
    var thumbName: String?
    var date = Date()
    var sourceApp: String?
    var sourceBundleID: String?
    var byteSize: Int64?
    var pixelWidth: Int?
    var pixelHeight: Int?

    var isVisual: Bool { kind == .image || kind == .file }
    var isTextual: Bool { kind == .text || kind == .url }

    var fileURL: URL? { path.map { URL(fileURLWithPath: $0) } }

    /// Image-like (stored image or an image file).
    var isImageLike: Bool {
        if kind == .image { return true }
        guard kind == .file, let path else { return false }
        let ext = (path as NSString).pathExtension
        return UTType(filenameExtension: ext)?.conforms(to: .image) ?? false
    }

    var title: String {
        switch kind {
        case .text, .url:
            return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
        case .image:
            if let w = pixelWidth, let h = pixelHeight { return "\(L.t("kind.image")) \(w)×\(h)" }
            return L.t("kind.image")
        case .file:
            return (path as NSString?)?.lastPathComponent ?? L.t("kind.file")
        }
    }

    var shortTitle: String {
        let t = title
        return t.count > 32 ? String(t.prefix(30)) + "…" : t
    }

    var meta: String {
        var parts: [String] = []
        if let w = pixelWidth, let h = pixelHeight, kind == .file { parts.append("\(w)×\(h)") }
        if let s = byteSize { parts.append(ByteCountFormatter.string(fromByteCount: s, countStyle: .file)) }
        if kind == .file, let path, (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            parts = [L.t("kind.folder")]
        }
        if parts.isEmpty { parts.append(kind == .image ? "PNG" : L.t("kind.file")) }
        return parts.joined(separator: " · ")
    }

    /// Auto-guessed label for text rows.
    var label: String {
        guard isTextual, let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return L.t("label.text") }
        if kind == .url { return L.t("label.link") }
        return TextClassifier.label(for: raw)
    }
}

enum TextClassifier {
    static func label(for s: String) -> String {
        func matches(_ pattern: String) -> Bool {
            s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        if matches(#"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#) { return L.t("label.email") }
        if matches(#"^(https?://|www\.)\S+$"#) { return L.t("label.link") }
        let digits = s.filter(\.isNumber)
        if matches(#"^\d{2}\.\d{3}\.\d{3}\.\d-\d{3}\.\d{3}$"#) || (digits.count == 15 && matches(#"^[\d.\- ]+$"#)) {
            return L.t("label.npwp")
        }
        if digits.count == 16 && matches(#"^[\d.\- ]+$"#) { return L.t("label.nik") }
        if matches(#"^(\+?62|0)[\d\s\-()]{8,16}$"#) || matches(#"^\+\d[\d\s\-()]{7,16}$"#) { return L.t("label.phone") }
        if matches(#"^[\d.,\s]+$"#) { return L.t("label.number") }
        if matches(#"\b(jl\.?|jalan|gg\.?|gang|rt\s?\d|rw\s?\d|kec\.?|kecamatan|kel\.?|kelurahan|kab\.?|kabupaten|kota|street|st\.|avenue|road)\b"#),
           s.count < 240 {
            return L.t("label.address")
        }
        return L.t("label.text")
    }
}
