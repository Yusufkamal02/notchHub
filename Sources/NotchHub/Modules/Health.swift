import AppKit
import SwiftUI

struct HealthData: Codable {
    var steps: Double?
    var moveKcal: Double?
    var moveGoal: Double?
    var exerciseMin: Double?
    var exerciseGoal: Double?
    var standHours: Double?
    var standGoal: Double?
    var sleepMinutes: Double?
    var updatedAt: String?

    var updatedDate: Date? {
        guard let s = updatedAt else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "d MMM yyyy HH.mm", "d MMM yyyy 'at' HH.mm", "yyyy-MM-dd HH:mm"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}

/// Health data written by an iPhone Shortcuts automation to iCloud Drive, plus a local water counter.
final class HealthStore: ObservableObject {
    static let shared = HealthStore()

    @Published private(set) var data: HealthData?
    @Published private(set) var fileMissing = true
    @Published private(set) var water: Int = 0
    var waterGoal = 8

    let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/NotchHub/health.json")
    private var timer: Timer?

    private init() {
        loadWater()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.reload() }
    }

    private var frozen = false

    func reload() {
        loadWater()
        guard !frozen else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            // Ask iCloud to download the file if it is only a placeholder.
            try? FileManager.default.startDownloadingUbiquitousItem(at: self.fileURL)
            let raw = try? Data(contentsOf: self.fileURL)
            let decoded = raw.flatMap { Self.decode($0) }
            DispatchQueue.main.async {
                self.fileMissing = raw == nil
                self.data = decoded
            }
        }
    }

    /// Shortcuts sometimes writes numbers as strings ("1234" or "1.234,5"); accept both.
    private static func decode(_ data: Data) -> HealthData? {
        if let d = try? JSONDecoder().decode(HealthData.self, from: data) { return d }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func num(_ k: String) -> Double? {
            if let n = obj[k] as? Double { return n }
            if let s = obj[k] as? String {
                let cleaned = s.replacingOccurrences(of: " ", with: "")
                if let v = Double(cleaned) { return v }
                return Double(cleaned.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
            }
            return nil
        }
        return HealthData(steps: num("steps"), moveKcal: num("moveKcal"), moveGoal: num("moveGoal"),
                          exerciseMin: num("exerciseMin"), exerciseGoal: num("exerciseGoal"),
                          standHours: num("standHours"), standGoal: num("standGoal"),
                          sleepMinutes: num("sleepMinutes"), updatedAt: obj["updatedAt"] as? String)
    }

    private func loadWater() {
        let d = UserDefaults.standard
        water = d.string(forKey: "waterDay") == PomodoroTimer.dayKey() ? d.integer(forKey: "waterCount") : 0
    }

    func addWater(_ delta: Int = 1) {
        loadWater()
        water = max(0, water + delta)
        UserDefaults.standard.set(PomodoroTimer.dayKey(), forKey: "waterDay")
        UserDefaults.standard.set(water, forKey: "waterCount")
        if delta > 0 {
            NotchController.shared.showToast(tr("+1 gelas air · \(water)/\(waterGoal) hari ini", "+1 glass of water · \(water)/\(waterGoal) today"),
                                             icon: "drop.fill")
        }
    }

    func openGuide() {
        if let url = Bundle.main.url(forResource: "health-shortcut", withExtension: "md") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Snapshot helper.
    func setPreview(_ d: HealthData) { data = d; fileMissing = false; frozen = true }
}

struct ActivityRings: View {
    var move: Double
    var exercise: Double
    var stand: Double
    var size: CGFloat = 130

    static let moveColor = Color(red: 0.98, green: 0.07, blue: 0.31)
    static let exerciseColor = Color(red: 0.6, green: 1, blue: 0.0)
    static let standColor = Color(red: 0.12, green: 0.9, blue: 0.95)

    var body: some View {
        let lw = size * 0.12
        ZStack {
            RingView(progress: move, color: Self.moveColor, lineWidth: lw, trackOpacity: 0.22)
            RingView(progress: exercise, color: Self.exerciseColor, lineWidth: lw, trackOpacity: 0.22)
                .padding(lw * 1.1)
            RingView(progress: stand, color: Self.standColor, lineWidth: lw, trackOpacity: 0.22)
                .padding(lw * 2.2)
        }
        .frame(width: size, height: size)
    }
}

struct HealthView: View {
    @ObservedObject var health = HealthStore.shared

    var body: some View {
        Group {
            if let d = health.data {
                content(d)
            } else {
                setupCard
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { health.reload() }
    }

    private func ratio(_ v: Double?, _ g: Double?) -> Double {
        guard let v, let g, g > 0 else { return 0 }
        return v / g
    }

    private func content(_ d: HealthData) -> some View {
        HStack(spacing: 12) {
            Card(padding: 14) {
                HStack(spacing: 18) {
                    ActivityRings(move: ratio(d.moveKcal, d.moveGoal), exercise: ratio(d.exerciseMin, d.exerciseGoal),
                                  stand: ratio(d.standHours, d.standGoal), size: 150)
                    VStack(alignment: .leading, spacing: 8) {
                        ringLabel(tr("Gerak", "Move"), "\(Int(d.moveKcal ?? 0))/\(Int(d.moveGoal ?? 0)) kkal", ActivityRings.moveColor)
                        ringLabel(tr("Latihan", "Exercise"), "\(Int(d.exerciseMin ?? 0))/\(Int(d.exerciseGoal ?? 30)) \(tr("mnt", "min"))", ActivityRings.exerciseColor)
                        ringLabel(tr("Berdiri", "Stand"), "\(Int(d.standHours ?? 0))/\(Int(d.standGoal ?? 12)) \(tr("jam", "hr"))", ActivityRings.standColor)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 430)
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    tile("figure.walk", tr("Langkah", "Steps"), (d.steps ?? 0).formatted(.number.precision(.fractionLength(0))), Theme.orange)
                    tile("bed.double.fill", tr("Tidur", "Sleep"), durationText((d.sleepMinutes ?? 0) * 60), Color(red: 0.55, green: 0.45, blue: 1))
                }
                waterTile
            }
        }
    }

    private func ringLabel(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            Text(value).font(.system(size: 19, weight: .bold).monospacedDigit()).foregroundStyle(color)
        }
    }

    private func tile(_ icon: String, _ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            Text(value).font(.system(size: 24, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if let u = health.data?.updatedDate {
                Text(tr("Diperbarui \(u.formatted("HHmm"))", "Updated \(u.formatted("HHmm"))"))
                    .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private var waterTile: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(tr("Air minum", "Water"), systemImage: "drop.fill").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("\(health.water) / \(health.waterGoal) \(tr("gelas", "glasses"))")
                    .font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
            }
            HStack(spacing: 4) {
                ForEach(0..<health.waterGoal, id: \.self) { i in
                    Image(systemName: i < health.water ? "drop.fill" : "drop")
                        .font(.system(size: 15))
                        .foregroundStyle(i < health.water ? Theme.accent : Theme.tertiary)
                }
            }
            Spacer()
            Button { health.addWater(-1) } label: { Image(systemName: "minus") }
                .buttonStyle(PillButtonStyle(fill: Theme.cardRaised, foreground: .white))
            Button { health.addWater() } label: { Text("+1  ⌃⌥W") }
                .buttonStyle(PillButtonStyle(fill: Theme.accent, foreground: .white, bold: true))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private var setupCard: some View {
        HStack(spacing: 12) {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(tr("Hubungkan Kesehatan iPhone", "Connect iPhone Health"), systemImage: "heart.text.square.fill")
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(ActivityRings.moveColor)
                    Text(tr("Mac tidak punya app Kesehatan, jadi iPhone mengirim ringkasan lewat iCloud Drive:",
                            "Macs have no Health app, so your iPhone sends a summary via iCloud Drive:"))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    step(1, tr("Di iPhone buka app Pintasan → Otomatisasi → Baru → Waktu (setiap jam).",
                               "On iPhone open Shortcuts → Automation → New → Time of Day (hourly)."))
                    step(2, tr("Ambil Langkah, Energi Aktif, Latihan, Berdiri, Tidur dari Kesehatan.",
                               "Get Steps, Active Energy, Exercise, Stand, Sleep from Health."))
                    step(3, tr("Simpan sebagai iCloud Drive/NotchHub/health.json.", "Save as iCloud Drive/NotchHub/health.json."))
                    HStack {
                        Button(tr("Lihat panduan lengkap", "Open full guide")) { health.openGuide() }
                            .buttonStyle(PillButtonStyle(fill: ActivityRings.moveColor, foreground: .white, bold: true))
                        Button(tr("Periksa lagi", "Check again")) { health.reload() }
                            .buttonStyle(PillButtonStyle(fill: Theme.cardRaised, foreground: .white))
                    }
                    .padding(.top, 2)
                }
            }
            VStack(spacing: 10) {
                waterTile
                Card(padding: 12) {
                    HStack(spacing: 12) {
                        ActivityRings(move: 0, exercise: 0, stand: 0, size: 56)
                        Text(tr("Cincin aktivitas tampil di sini setelah file pertama masuk.",
                                "Activity rings appear here after the first file arrives."))
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .frame(width: 430)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n)").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                .frame(width: 18, height: 18).background(Circle().fill(.white))
            Text(text).font(.system(size: 12)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
    }
}
