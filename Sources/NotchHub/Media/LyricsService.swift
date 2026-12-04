import Foundation
import CryptoKit

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

/// Synced lyrics from LRCLIB (https://lrclib.net), cached on disk.
final class LyricsService: ObservableObject {
    static let shared = LyricsService()

    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var trackKey = ""

    private var currentTask: Task<Void, Never>?
    private let cacheDir: URL

    private init() {
        cacheDir = ClipboardStore.shared.baseDir.appendingPathComponent("Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    var hasLyrics: Bool { !lines.isEmpty }

    /// Index of the line being sung at `time`.
    func index(at time: Double) -> Int? {
        guard !lines.isEmpty else { return nil }
        var lo = 0, hi = lines.count - 1, ans: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time + 0.25 { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return ans
    }

    func trackChanged(_ info: NowPlayingInfo) {
        let key = "\(info.artist)|\(info.title)"
        guard key != trackKey else { return }
        trackKey = key
        lines = []
        currentTask?.cancel()
        guard info.hasContent else { return }
        let artist = info.artist, title = info.title, album = info.album, duration = info.duration
        currentTask = Task { [weak self] in
            guard let self else { return }
            let lrc = await self.fetch(artist: artist, title: title, album: album, duration: duration)
            guard !Task.isCancelled else { return }
            let parsed = Self.parse(lrc ?? "")
            await MainActor.run {
                if self.trackKey == key { self.lines = parsed }
            }
        }
    }

    // MARK: Fetch

    private func cacheURL(for key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDir.appendingPathComponent("\(hash.prefix(24)).lrc")
    }

    private func fetch(artist: String, title: String, album: String, duration: Double) async -> String? {
        let cleanTitle = Self.clean(title)
        let cleanArtist = Self.clean(artist.replacingOccurrences(of: " - Topic", with: ""))
        let key = "\(cleanArtist.lowercased())|\(cleanTitle.lowercased())"
        let cache = cacheURL(for: key)
        if let cached = try? String(contentsOf: cache, encoding: .utf8) {
            return cached.isEmpty ? nil : cached
        }

        var result: String?
        if !cleanArtist.isEmpty {
            var c = URLComponents(string: "https://lrclib.net/api/get")!
            c.queryItems = [
                URLQueryItem(name: "artist_name", value: cleanArtist),
                URLQueryItem(name: "track_name", value: cleanTitle),
                URLQueryItem(name: "album_name", value: album),
            ]
            if duration > 0 { c.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
            if let obj = await getJSON(c.url!) as? [String: Any] {
                result = obj["syncedLyrics"] as? String
            }
        }
        if result == nil {
            var c = URLComponents(string: "https://lrclib.net/api/search")!
            c.queryItems = [URLQueryItem(name: "track_name", value: cleanTitle)]
            if !cleanArtist.isEmpty { c.queryItems?.append(URLQueryItem(name: "artist_name", value: cleanArtist)) }
            if let arr = await getJSON(c.url!) as? [[String: Any]] {
                let withSync = arr.filter { ($0["syncedLyrics"] as? String)?.isEmpty == false }
                let best = withSync.min { a, b in
                    abs((a["duration"] as? Double ?? 0) - duration) < abs((b["duration"] as? Double ?? 0) - duration)
                }
                result = best?["syncedLyrics"] as? String
            }
        }
        if !Task.isCancelled { try? (result ?? "").write(to: cache, atomically: true, encoding: .utf8) }
        return result
    }

    private func getJSON(_ url: URL) async -> Any? {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("NotchHub/0.1 (personal macOS app)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// Strip YouTube-style noise: "(Official Video)", "[Lyrics]", "ft. X", etc.
    static func clean(_ s: String) -> String {
        var t = s
        let patterns = [#"\s*[\(\[][^\)\]]*(official|video|audio|lyric|lirik|visualizer|mv|hd|4k|remaster)[^\)\]]*[\)\]]"#,
                        #"\s*\|.*$"#]
        for p in patterns {
            t = t.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parse(_ lrc: String) -> [LyricLine] {
        var out: [(Double, String)] = []
        let regex = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#)
        for raw in lrc.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let text = ns.substring(from: last.range.location + last.range.length).trimmingCharacters(in: .whitespaces)
            for m in matches {
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                out.append((min * 60 + sec, text.isEmpty ? "♪" : text))
            }
        }
        return out.sorted { $0.0 < $1.0 }.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}
