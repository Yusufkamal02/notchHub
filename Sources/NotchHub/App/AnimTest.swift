import AppKit
import SwiftUI

/// `NotchHub --animtest <dir>`: drives the real NotchRootView through open → every module
/// → close in an off-screen window of the panel's size, samples it at 60 fps and checks
/// each frame: the shape's top edge stays at 0, its centre x stays put, its height changes
/// in one direction per transition, and two modules' contents are never shown together.
/// Writes report.txt (and a contact sheet of PNG frames for each transition) to <dir>.
enum AnimTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--animtest"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let model = NotchController.shared.model
        model.notchSize = CGSize(width: 185, height: 32)
        model.hasNotch = true
        model.module = .rak
        let size = NotchController.windowSize(for: model)

        let root = NotchRootView()
            .environmentObject(model)
            .environmentObject(AppSettings.shared)
            .environmentObject(ClipboardStore.shared)
            .environmentObject(NowPlayingService.shared)
            .environmentObject(LyricsService.shared)
            .frame(width: size.width, height: size.height)
            .background(Color(red: 1, green: 0, blue: 1))   // magenta: never used by the UI
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()

        // Slow motion, so the (slow) offscreen capture still gets many frames per transition.
        let slow = 0.1
        NotchTiming.speed = slow
        var report: [String] = []
        var failures = 0
        func pump(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

        struct Frame { var top: Int; var bottom: Int; var left: Int; var right: Int; var image: NSBitmapImageRep }

        func capture() -> NSBitmapImageRep? {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: rep)
            return rep
        }
        /// RGB of a pixel straight from the bitmap (fast; colorAt is too slow per frame).
        func rgb(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> (Int, Int, Int) {
            guard let d = rep.bitmapData else { return (0, 0, 0) }
            let spp = rep.samplesPerPixel, row = rep.bytesPerRow
            let p = d + y * row + x * spp * (rep.bitsPerSample / 8)
            return (Int(p[0]), Int(p[1]), Int(p[2]))
        }
        func isMagenta(_ c: (Int, Int, Int)) -> Bool { c.0 > 230 && c.1 < 25 && c.2 > 230 }
        func analyse(_ rep: NSBitmapImageRep) -> Frame {
            let w = rep.pixelsWide, h = rep.pixelsHigh
            var top = h, bottom = -1, left = w, right = -1
            for y in 0..<h {
                for x in stride(from: 0, to: w, by: 2) where !isMagenta(rgb(rep, x, y)) {
                    top = min(top, y); bottom = max(bottom, y); left = min(left, x); right = max(right, x)
                }
            }
            let scale = Double(w) / size.width
            return Frame(top: Int(Double(top) / scale), bottom: Int((Double(bottom + 1) / scale).rounded()),
                         left: Int(Double(left) / scale), right: Int((Double(right + 2) / scale).rounded()), image: rep)
        }
        func grab() -> Frame? { capture().map(analyse) }

        /// Samples a transition at 60 fps and checks the shape geometry.
        func transition(_ name: String, duration: Double = 0.7 / slow, _ change: () -> Void) -> [Frame] {
            change()
            var frames: [Frame] = []
            var reps: [NSBitmapImageRep] = []
            let start = Date()
            while Date().timeIntervalSince(start) < duration {
                pump(1.0 / 60 / slow / 4)
                if let r = capture() { reps.append(r) }
            }
            frames = reps.map(analyse)
            var problems: [String] = []
            let heights = frames.map { $0.bottom - $0.top }
            if frames.contains(where: { $0.top != 0 }) { problems.append("top edge moved: \(Set(frames.map(\.top)).sorted())") }
            let centres = frames.map { Double($0.left + $0.right) / 2 }
            if let lo = centres.min(), let hi = centres.max(), hi - lo > 2 {
                problems.append("centre x moved \(lo)…\(hi)")
            }
            // Height must move one way only (allow 1 px jitter from the pixel scan).
            var up = false, down = false
            for (a, b) in zip(heights, heights.dropFirst()) {
                if b > a + 1 { up = true }
                if b < a - 1 { down = true }
            }
            if up && down { problems.append("height reversed: \(heights)") }
            failures += problems.isEmpty ? 0 : 1
            report.append("\(problems.isEmpty ? "PASS" : "FAIL") \(name): \(frames.count) frames, height \(heights.first ?? 0)→\(heights.last ?? 0), width \((frames.first.map { $0.right - $0.left }) ?? 0)→\((frames.last.map { $0.right - $0.left }) ?? 0)"
                          + (problems.isEmpty ? "" : "  " + problems.joined(separator: "; ")))
            return frames
        }

        /// Contact sheet of every 2nd frame, so the transition can be looked at as one image.
        func sheet(_ name: String, _ frames: [Frame]) {
            let picked = stride(from: 0, to: frames.count, by: 2).map { frames[$0] }
            let scale: CGFloat = 0.35
            let cw = size.width * scale, ch = size.height * scale
            let cols = 4, rows = (picked.count + cols - 1) / cols
            let img = NSImage(size: NSSize(width: cw * CGFloat(cols), height: ch * CGFloat(rows)))
            img.lockFocus()
            NSColor.darkGray.setFill(); NSRect(origin: .zero, size: img.size).fill()
            for (k, f) in picked.enumerated() {
                let r = NSRect(x: CGFloat(k % cols) * cw, y: img.size.height - CGFloat(k / cols + 1) * ch, width: cw - 2, height: ch - 2)
                f.image.draw(in: r)
            }
            img.unlockFocus()
            if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }

        /// Module switch: no frame may show both the old and the new content clearly.
        /// Each module is rendered alone first; a frame is then compared with both.
        func reference(_ m: Module) -> NSBitmapImageRep? {
            model.module = m
            pump(0.3)
            return grab()?.image
        }
        func mix(_ f: NSBitmapImageRep, _ o: NSBitmapImageRep, _ n: NSBitmapImageRep, top: Int, bottom: Int) -> (Double, Double) {
            let scale = Double(f.pixelsWide) / size.width
            let y0 = Int(Double(top) * scale), y1 = Int(Double(bottom) * scale)
            var oo = 0.0, nn = 0.0, on = 0.0, fo = 0.0, fn = 0.0
            for y in stride(from: y0, to: min(y1, f.pixelsHigh, o.pixelsHigh, n.pixelsHigh), by: 3) {
                for x in stride(from: 0, to: f.pixelsWide, by: 3) {
                    let p = rgb(f, x, y), q = rgb(o, x, y), r = rgb(n, x, y)
                    if isMagenta(p) || isMagenta(q) || isMagenta(r) { continue }
                    let fv = Double(p.0 + p.1 + p.2) / 765, ov = Double(q.0 + q.1 + q.2) / 765, nv = Double(r.0 + r.1 + r.2) / 765
                    oo += ov * ov; nn += nv * nv; on += ov * nv; fo += fv * ov; fn += fv * nv
                }
            }
            let det = oo * nn - on * on
            guard abs(det) > 1e-9 else { return (0, 0) }
            return ((fo * nn - fn * on) / det, (fn * oo - fo * on) / det)
        }

        pump(0.5)
        // Open, every module, close.
        let open = transition("open (pill → \(model.module.rawValue))") { withAnimation(.notch) { model.mode = .expanded } }
        sheet("open", open)
        let only = ProcessInfo.processInfo.environment["ANIM_ONLY"]?.split(separator: ",").compactMap { Module(rawValue: String($0)) }
        let modules = only ?? Module.allCases
        var previous = model.module
        for m in modules + [Module.rak] where m != previous {
            // References for the overlap check (rendered without animation).
            let refOld = reference(previous)
            let refNew = reference(m)
            model.module = previous
            pump(0.5)
            let frames = transition("switch \(previous.rawValue) → \(m.rawValue)") { withAnimation(.notch) { model.module = m } }
            if [Module.media, .dashboard].contains(m) { sheet("switch-\(previous.rawValue)-\(m.rawValue)", frames) }
            if let refOld, let refNew {
                let headerBottom = Int(model.notchSize.height + 2 + NotchModel.headerHeight)
                let contentBottom = Int(min(previous.height, m.height))
                // Fading over black is linear, so fit each frame as a·old + b·new
                // (least squares on pixel brightness): a and b are the two opacities.
                var worst = 0.0
                for f in frames {
                    let (va, vb) = mix(f.image, refOld, refNew, top: headerBottom, bottom: contentBottom)
                    worst = max(worst, min(va, vb))
                }
                let ok = worst <= 0.3
                if !ok { failures += 1; sheet("overlap-\(previous.rawValue)-\(m.rawValue)", frames)
                    for (n, r) in [("ref-old", refOld), ("ref-new", refNew)] {
                        try? r.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(n)-\(previous.rawValue)-\(m.rawValue).png"))
                    } }
                report.append("\(ok ? "PASS" : "FAIL")   overlap \(previous.rawValue)/\(m.rawValue): max opacity of both at once ≈ \(Int(worst * 100))%")
            }
            previous = m
        }
        let close = transition("close (\(model.module.rawValue) → pill)") { withAnimation(.notch) { model.mode = .collapsed } }
        sheet("close", close)
        report.append("failures: \(failures)")
        try? report.joined(separator: "\n").write(to: dir.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        print(report.joined(separator: "\n"))
        exit(failures == 0 ? 0 : 1)
    }
}
