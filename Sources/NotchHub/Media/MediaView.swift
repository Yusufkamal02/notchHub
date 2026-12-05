import SwiftUI

struct MediaView: View {
    @EnvironmentObject var player: NowPlayingService
    @EnvironmentObject var lyrics: LyricsService

    var body: some View {
        let info = player.info
        Group {
            if !info.hasContent {
                NothingPlayingView()
            } else if lyrics.hasLyrics {
                HStack(alignment: .center, spacing: 28) {
                    PlayerColumn(info: info, artworkSize: 140, compact: true)
                        .frame(width: 380)
                    LyricsView(info: info)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                PlayerColumn(info: info, artworkSize: 200, compact: false)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 4)
        .padding(.bottom, 20)
        .animation(.notch, value: lyrics.hasLyrics)
    }
}

struct NothingPlayingView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            Text(L.t("media.nothing")).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
            Text(L.t("media.nothing.sub")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                // Browsers (Safari, YouTube Music web, …) often send no artwork.
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.09))
        .shadow(color: .black.opacity(0.6), radius: 18, y: 8)
    }
}

struct PlayerColumn: View {
    let info: NowPlayingInfo
    let artworkSize: CGFloat
    let compact: Bool

    var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 16) {
                    Artwork(image: info.artwork, size: artworkSize)
                    TrackInfo(info: info, titleSize: 19)
                }
                ProgressRow(info: info)
                ControlsRow(info: info)
            }
        } else {
            HStack(alignment: .center, spacing: 28) {
                Artwork(image: info.artwork, size: artworkSize)
                VStack(alignment: .leading, spacing: 14) {
                    TrackInfo(info: info, titleSize: 26)
                    Spacer(minLength: 0)
                    ProgressRow(info: info)
                    ControlsRow(info: info)
                }
                .frame(height: artworkSize)
            }
        }
    }
}

struct TrackInfo: View {
    let info: NowPlayingInfo
    let titleSize: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(info.title)
                .font(.system(size: titleSize, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text([info.artist, info.album].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
            SourceChip(source: info.source, name: info.sourceName)
                .padding(.top, 2)
        }
    }
}

struct SourceChip: View {
    let source: MediaSource
    let name: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: source.icon).font(.system(size: 9, weight: .bold))
            Text(name).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(source.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(source.color.opacity(0.16)))
    }
}

struct ProgressRow: View {
    @EnvironmentObject var player: NowPlayingService
    let info: NowPlayingInfo

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let elapsed = info.elapsedNow(at: ctx.date)
            let fraction = info.duration > 0 ? elapsed / info.duration : 0
            VStack(spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Color.white.opacity(0.85))
                            .frame(width: max(4, geo.size.width * fraction))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard info.duration > 0 else { return }
                        player.seek(to: Double(location.x / geo.size.width) * info.duration)
                    }
                }
                .frame(height: 5)
                HStack {
                    Text(Self.format(elapsed))
                    Spacer()
                    Text("-" + Self.format(max(0, info.duration - elapsed)))
                }
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.secondary)
            }
        }
    }

    static func format(_ t: Double) -> String {
        let s = Int(t.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct ControlsRow: View {
    @EnvironmentObject var player: NowPlayingService
    let info: NowPlayingInfo

    var body: some View {
        HStack(spacing: 0) {
            small("shuffle", active: info.shuffle) { player.toggleShuffle() }
            Spacer()
            big("backward.fill", size: 20) { player.previous() }
            Spacer()
            Button { player.togglePlayPause() } label: {
                Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(Color.white.opacity(0.16)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            Spacer()
            big("forward.fill", size: 20) { player.next() }
            Spacer()
            small("repeat", active: info.repeatOn) { player.toggleRepeat() }
            Spacer()
            small("airplayaudio", active: false) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private func big(_ icon: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func small(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? Theme.accent : Theme.secondary)
                .frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Apple Music–style synced lyrics: current line large and bright, centered vertically,
/// stretched across the full width of the column.
struct LyricsView: View {
    @EnvironmentObject var lyrics: LyricsService
    let info: NowPlayingInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("media.lyrics"))
                .font(.system(size: 11, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(Theme.tertiary)
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let current = lyrics.index(at: info.elapsedNow(at: ctx.date)) ?? -1
                LyricsScroller(lines: lyrics.lines, current: current)
            }
        }
    }
}

private struct LyricsScroller: View {
    let lines: [LyricLine]
    let current: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    // Padding so the first/last lines can sit in the vertical center.
                    Color.clear.frame(height: 80)
                    ForEach(lines) { line in
                        let isCurrent = line.id == current
                        Text(line.text)
                            .font(.system(size: isCurrent ? 34 : 25, weight: isCurrent ? .heavy : .bold))
                            .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(abs(line.id - current) == 1 ? 0.38 : 0.22))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                    Color.clear.frame(height: 80)
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: current)
            }
            .scrollDisabled(true)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onChange(of: current) { _, idx in
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
                    proxy.scrollTo(max(0, idx), anchor: .center)
                }
            }
            .onAppear { proxy.scrollTo(max(0, current), anchor: .center) }
        }
    }
}

extension NSImage {
    /// True for artwork that is effectively empty: fully transparent or a single flat colour
    /// (some browsers send a black or blank square instead of no artwork).
    var isBlankArtwork: Bool {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return true }
        let n = 8
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var lo = 255.0, hi = 0.0, alpha = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let l = 0.299 * Double(px[i]) + 0.587 * Double(px[i + 1]) + 0.114 * Double(px[i + 2])
            lo = min(lo, l); hi = max(hi, l); alpha += Double(px[i + 3])
        }
        return alpha / Double(n * n) < 25 || hi - lo < 8
    }
}
