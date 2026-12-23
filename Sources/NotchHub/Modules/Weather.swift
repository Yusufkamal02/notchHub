import CoreLocation
import SwiftUI

struct HourForecast: Identifiable {
    let id: Int
    let time: Date
    let temp: Double
    let code: Int
    let isDay: Bool
    let rain: Int
}

struct WeatherNow {
    var place = ""
    var fromLocation = false
    var temp: Double = 0
    var feels: Double = 0
    var humidity: Int = 0
    var code: Int = 0
    var isDay = true
    var high: Double = 0
    var low: Double = 0
    var uv: Double = 0
    var rainChance: Int = 0
    var hours: [HourForecast] = []
    var updated = Date()
}

/// Weather from Open-Meteo (free, no key). Location: CoreLocation if allowed, else the
/// city set in Pengaturan (geocoded by Open-Meteo).
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    @Published var now: WeatherNow?
    @Published var error: String?
    @Published var loading = false

    private let location = CLLocationManager()
    private var timer: Timer?
    private var lastFetch = Date.distantPast
    private var coordinate: CLLocationCoordinate2D?
    private var placeName: String?

    private override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh(force: true) }
    }

    func start() { refresh(force: false) }

    /// Called when the Cuaca module is opened: asks for location once.
    func moduleOpened() {
        if location.authorizationStatus == .notDetermined && !EventKitService.forceGranted {
            location.requestWhenInUseAuthorization()
        }
        refresh(force: false)
    }

    func refresh(force: Bool) {
        guard force || Date().timeIntervalSince(lastFetch) > 25 * 60 || now == nil else { return }
        let status = location.authorizationStatus
        if status == .authorizedAlways || status == .authorized {
            location.requestLocation()
        } else {
            Task { await fetchByCity() }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        if s == .authorizedAlways || s == .authorized { manager.requestLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        coordinate = loc.coordinate
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            let name = marks?.first?.locality ?? marks?.first?.subAdministrativeArea
            Task { await self?.fetch(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, place: name ?? tr("Lokasi saya", "My location"), fromLocation: true) }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { await fetchByCity() }
    }

    private func fetchByCity() async {
        let city = AppSettings.shared.weatherCity.trimmingCharacters(in: .whitespaces)
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [URLQueryItem(name: "name", value: city.isEmpty ? "Jakarta" : city),
                        URLQueryItem(name: "count", value: "1"),
                        URLQueryItem(name: "language", value: AppSettings.shared.language.rawValue)]
        guard let obj = await getJSON(c.url!) as? [String: Any],
              let first = (obj["results"] as? [[String: Any]])?.first,
              let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else {
            await MainActor.run { self.error = tr("Kota tidak ditemukan", "City not found") }
            return
        }
        await fetch(lat: lat, lon: lon, place: first["name"] as? String ?? city)
    }

    private func fetch(lat: Double, lon: Double, place: String, fromLocation: Bool = false) async {
        await MainActor.run { self.loading = true }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lon)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,uv_index"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day,precipitation_probability"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "2"),
        ]
        guard let obj = await getJSON(c.url!) as? [String: Any],
              let cur = obj["current"] as? [String: Any] else {
            await MainActor.run { self.loading = false; self.error = tr("Gagal memuat cuaca", "Couldn't load weather") }
            return
        }
        var w = WeatherNow()
        w.place = place
        w.fromLocation = fromLocation
        w.temp = cur["temperature_2m"] as? Double ?? 0
        w.feels = cur["apparent_temperature"] as? Double ?? w.temp
        w.humidity = cur["relative_humidity_2m"] as? Int ?? Int(cur["relative_humidity_2m"] as? Double ?? 0)
        w.code = cur["weather_code"] as? Int ?? 0
        w.isDay = (cur["is_day"] as? Int ?? 1) == 1
        w.uv = cur["uv_index"] as? Double ?? 0
        if let d = obj["daily"] as? [String: Any] {
            w.high = (d["temperature_2m_max"] as? [Double])?.first ?? w.temp
            w.low = (d["temperature_2m_min"] as? [Double])?.first ?? w.temp
            w.rainChance = (d["precipitation_probability_max"] as? [Int])?.first ?? 0
            if w.uv == 0 { w.uv = (d["uv_index_max"] as? [Double])?.first ?? 0 }
        }
        if let h = obj["hourly"] as? [String: Any], let times = h["time"] as? [String] {
            let temps = h["temperature_2m"] as? [Double] ?? []
            let codes = h["weather_code"] as? [Int] ?? []
            let days = h["is_day"] as? [Int] ?? []
            let rain = h["precipitation_probability"] as? [Int] ?? []
            let tzOffset = obj["utc_offset_seconds"] as? Int ?? 0
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd'T'HH:mm"
            f.timeZone = TimeZone(secondsFromGMT: tzOffset)
            let nowHour = Date().addingTimeInterval(-3600)
            var out: [HourForecast] = []
            for (i, t) in times.enumerated() {
                guard let date = f.date(from: t), date > nowHour, i < temps.count, i < codes.count else { continue }
                out.append(HourForecast(id: i, time: date, temp: temps[i], code: codes[i],
                                        isDay: (i < days.count ? days[i] : 1) == 1, rain: i < rain.count ? rain[i] : 0))
                if out.count == 10 { break }
            }
            w.hours = out
        }
        lastFetch = Date()
        let result = w
        await MainActor.run {
            self.now = result
            self.error = nil
            self.loading = false
        }
    }

    private func getJSON(_ url: URL) async -> Any? {
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: WMO weather codes

    static func symbol(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func text(_ code: Int) -> String {
        switch code {
        case 0: return tr("Cerah", "Clear")
        case 1: return tr("Cerah berawan", "Mostly clear")
        case 2: return tr("Berawan sebagian", "Partly cloudy")
        case 3: return tr("Berawan", "Cloudy")
        case 45, 48: return tr("Berkabut", "Fog")
        case 51...57: return tr("Gerimis", "Drizzle")
        case 61, 80: return tr("Hujan ringan", "Light rain")
        case 63, 81: return tr("Hujan", "Rain")
        case 65, 82: return tr("Hujan lebat", "Heavy rain")
        case 66, 67: return tr("Hujan es", "Freezing rain")
        case 71...77, 85, 86: return tr("Salju", "Snow")
        case 95...99: return tr("Badai petir", "Thunderstorm")
        default: return tr("Berawan", "Cloudy")
        }
    }

    static func gradient(_ code: Int, day: Bool) -> LinearGradient {
        let colors: [Color]
        if !day {
            colors = [Color(red: 0.05, green: 0.08, blue: 0.22), Color(red: 0.16, green: 0.2, blue: 0.4)]
        } else {
            switch code {
            case 0, 1: colors = [Color(red: 0.16, green: 0.48, blue: 0.9), Color(red: 0.4, green: 0.7, blue: 0.98)]
            case 2, 3, 45, 48: colors = [Color(red: 0.36, green: 0.45, blue: 0.56), Color(red: 0.58, green: 0.66, blue: 0.75)]
            case 95...99: colors = [Color(red: 0.2, green: 0.22, blue: 0.3), Color(red: 0.38, green: 0.4, blue: 0.5)]
            default: colors = [Color(red: 0.27, green: 0.37, blue: 0.5), Color(red: 0.45, green: 0.55, blue: 0.66)]
            }
        }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

struct WeatherView: View {
    @ObservedObject var weather = WeatherService.shared

    var body: some View {
        Group {
            if let w = weather.now {
                HStack(spacing: 12) {
                    mainCard(w).frame(width: 330)
                    VStack(spacing: 10) {
                        hourly(w)
                        HStack(spacing: 10) {
                            tile("humidity.fill", tr("Kelembapan", "Humidity"), "\(w.humidity)%",
                                 w.humidity > 75 ? tr("Udara terasa lembap", "Feels humid") : tr("Udara nyaman", "Comfortable air"))
                            tile("umbrella.fill", tr("Peluang hujan", "Rain chance"), "\(w.rainChance)%",
                                 w.rainChance >= 50 ? tr("Bawa payung hari ini", "Bring an umbrella") : tr("Kemungkinan kering", "Likely dry"))
                            tile("sun.max.trianglebadge.exclamationmark", "UV", uvText(w.uv),
                                 w.uv >= 6 ? tr("Pakai tabir surya", "Wear sunscreen") : tr("Aman di luar", "Safe outside"))
                            tile("thermometer.medium", tr("Terasa seperti", "Feels like"), "\(Int(w.feels.rounded()))°",
                                 tr("Suhu asli \(Int(w.temp.rounded()))°", "Actual \(Int(w.temp.rounded()))°"))
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    if let e = weather.error {
                        Image(systemName: "cloud.slash").font(.system(size: 28)).foregroundStyle(Theme.tertiary)
                        Text(e).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Text(tr("Ubah kota di Pengaturan", "Change the city in Settings"))
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    } else {
                        ProgressView().controlSize(.small)
                        Text(tr("Memuat cuaca…", "Loading weather…")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { weather.moduleOpened() }
    }

    private func mainCard(_ w: WeatherNow) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18).fill(WeatherService.gradient(w.code, day: w.isDay))
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(w.place).font(.system(size: 17, weight: .semibold))
                        if w.fromLocation { Image(systemName: "location.fill").font(.system(size: 10)) }
                    }
                    Text("\(Int(w.temp.rounded()))°").font(.system(size: 64, weight: .thin))
                    Text(WeatherService.text(w.code)).font(.system(size: 14, weight: .semibold))
                    Text("H:\(Int(w.high.rounded()))°  L:\(Int(w.low.rounded()))°")
                        .font(.system(size: 13, weight: .medium))
                }
                Spacer()
                Image(systemName: WeatherService.symbol(w.code, day: w.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 44))
                    .padding(.top, 8)
            }
            .foregroundStyle(.white)
            .padding(16)
        }
    }

    private func hourly(_ w: WeatherNow) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(w.hours.enumerated()), id: \.element.id) { i, h in
                VStack(spacing: 6) {
                    Text(i == 0 ? tr("Kini", "Now") : h.time.formatted("HH"))
                        .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                    Image(systemName: WeatherService.symbol(h.code, day: h.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 17))
                        .frame(height: 20)
                    Text("\(Int(h.temp.rounded()))°").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }

    private func tile(_ icon: String, _ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.secondary)
                .lineLimit(1)
            Text(value).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text(detail).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private func uvText(_ uv: Double) -> String {
        let v = Int(uv.rounded())
        let level: String
        switch v {
        case ..<3: level = tr("Rendah", "Low")
        case 3..<6: level = tr("Sedang", "Moderate")
        case 6..<8: level = tr("Tinggi", "High")
        default: level = tr("Sangat tinggi", "Very high")
        }
        return "\(v) \(level)"
    }
}
