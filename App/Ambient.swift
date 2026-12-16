import SwiftUI
import EventKit
import CoreLocation

/// Closed-island extras: the next meeting on the left, the weather on the right.
final class Ambient: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Ambient()

    @Published var showMeeting = UserDefaults.standard.object(forKey: "ambientMeeting") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showMeeting, forKey: "ambientMeeting") }
    }
    @Published var onlyCalls = UserDefaults.standard.bool(forKey: "ambientOnlyCalls") {
        didSet { UserDefaults.standard.set(onlyCalls, forKey: "ambientOnlyCalls") }
    }
    @Published var showWeather = UserDefaults.standard.object(forKey: "ambientWeather") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showWeather, forKey: "ambientWeather"); if showWeather { startWeather() } }
    }

    /// A city you typed (Settings): used instead of your location when set.
    @Published var city = UserDefaults.standard.string(forKey: "weatherCity") ?? "" {
        didSet { UserDefaults.standard.set(city, forKey: "weatherCity"); cityCoord = nil; weather = nil; fetch() }
    }
    @Published private(set) var cityStatus = ""
    private var cityCoord: CLLocationCoordinate2D?
    var locationDenied: Bool { loc.authorizationStatus == .denied || loc.authorizationStatus == .restricted }

    struct Weather: Equatable { var temp: Int; var symbol: String; var rainAt: Date? }
    @Published private(set) var weather: Weather?
    @Published private(set) var now = Date()

    private let loc = CLLocationManager()
    private var coord: CLLocationCoordinate2D?
    private var lastFetch = Date.distantPast

    private override init() {
        super.init()
        loc.delegate = self
        loc.desiredAccuracy = kCLLocationAccuracyKilometer
        Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.now = Date()
            if let self, self.showWeather, Date().timeIntervalSince(self.lastFetch) > 900 { self.fetch() }
        }
        if showWeather { startWeather() }
    }

    // MARK: Meeting

    /// The next timed event today that hasn't ended (calls only, if asked).
    var nextMeeting: EKEvent? {
        let cal = CalendarStore.shared
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(86400)
        return cal.events
            .filter { !$0.isAllDay && $0.endDate > now && $0.startDate < end && !cal.isDone($0) }
            // Long events that started a while ago aren't "next" anymore: don't keep saying "started 94m ago".
            .filter { $0.startDate > now.addingTimeInterval(-15 * 60) }
            .filter { !onlyCalls || CalendarStore.joinURL($0) != nil }
            .min { $0.startDate < $1.startDate }
    }

    static func until(_ d: Date, now: Date = Date()) -> String {
        let m = Int((d.timeIntervalSince(now) / 60).rounded(.up))
        if m <= 0 { let a = -m; return a == 0 ? "now" : "started \(a)m ago" }
        if m < 60 { return "in \(m)m" }
        return "at \(d.formatted(date: .omitted, time: .shortened))"
    }

    // MARK: Weather (Open-Meteo, no account needed)


    private func startWeather() {
        guard city.trimmingCharacters(in: .whitespaces).isEmpty else { fetch(); return }
        switch loc.authorizationStatus {
        case .notDetermined:
            // A menu-bar app has to be in front for macOS to show the permission prompt.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                NSApp.activate(ignoringOtherApps: true)
                self?.loc.requestWhenInUseAuthorization()
                self?.loc.startUpdatingLocation()
            }
        case .authorized, .authorizedAlways: loc.requestLocation()
        default: break
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if showWeather, m.authorizationStatus == .authorized || m.authorizationStatus == .authorizedAlways { m.requestLocation() }
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let c = l.last?.coordinate else { return }
        m.stopUpdatingLocation()
        // Round to ~1 km: the weather doesn't need more, and less precision leaves the Mac.
        coord = CLLocationCoordinate2D(latitude: (c.latitude * 100).rounded() / 100, longitude: (c.longitude * 100).rounded() / 100)
        fetch()
    }
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}

    private func fetch() {
        let typed = city.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty {
            if let c = cityCoord { fetch(at: c) } else { geocode(typed) }
            return
        }
        guard let c = coord else { startWeather(); return }
        fetch(at: c)
    }

    /// City name → coordinates (Open-Meteo's free geocoder).
    private func geocode(_ name: String) {
        var u = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        u.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1")]
        URLSession.shared.dataTask(with: u.url!) { [weak self] data, _, _ in
            let r = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["results"] as? [[String: Any]]
            DispatchQueue.main.async {
                guard let self else { return }
                guard let f = r?.first, let lat = (f["latitude"] as? NSNumber)?.doubleValue, let lon = (f["longitude"] as? NSNumber)?.doubleValue else {
                    self.cityStatus = "Couldn't find “\(name)”"; return
                }
                self.cityStatus = [f["name"] as? String, f["admin1"] as? String, f["country"] as? String].compactMap { $0 }.joined(separator: ", ")
                self.cityCoord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                self.fetch(at: self.cityCoord!)
            }
        }.resume()
    }

    private func fetch(at c: CLLocationCoordinate2D) {
        lastFetch = Date()
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(c.latitude)&longitude=\(c.longitude)&current=temperature_2m,weather_code,is_day&minutely_15=precipitation&forecast_minutely_15=6&timezone=auto")!
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cur = j["current"] as? [String: Any],
                  let t = (cur["temperature_2m"] as? NSNumber)?.doubleValue,
                  let code = (cur["weather_code"] as? NSNumber)?.intValue else { return }
            let day = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
            var rainAt: Date?
            if let m = j["minutely_15"] as? [String: Any], let times = m["time"] as? [String], let p = m["precipitation"] as? [NSNumber] {
                let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm"
                if let tz = j["timezone"] as? String { f.timeZone = TimeZone(identifier: tz) }
                let raining = code >= 51
                for (s, v) in zip(times, p) where v.doubleValue >= 0.1 && !raining {
                    if let d = f.date(from: s), d > Date(), d < Date().addingTimeInterval(3600) { rainAt = d; break }
                }
            }
            let w = Weather(temp: Int(t.rounded()), symbol: Self.symbol(code, day: day), rainAt: rainAt)
            DispatchQueue.main.async { self?.weather = w }
        }.resume()
    }

    /// WMO weather codes → SF Symbols.
    static func symbol(_ c: Int, day: Bool) -> String {
        switch c {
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
    static func color(_ symbol: String) -> Color {
        if symbol.hasPrefix("sun") { return .yellow }
        if symbol.contains("rain") || symbol.contains("drizzle") { return Color(red: 0.5, green: 0.75, blue: 1) }
        if symbol.contains("moon") { return Color(red: 0.8, green: 0.82, blue: 1) }
        return Color(white: 0.85)
    }
}

/// Left side of the closed island when it's otherwise idle.
struct AmbientMeeting: View {
    @ObservedObject var a = Ambient.shared
    @ObservedObject var cal = CalendarStore.shared
    var body: some View {
        if a.showMeeting, let e = a.nextMeeting {
            let mins = e.startDate.timeIntervalSince(a.now) / 60
            HStack(spacing: 6) {
                Circle().fill(Color(cgColor: e.calendar.cgColor)).frame(width: 6, height: 6)
                Text(e.title ?? "Event").foregroundStyle(Theme.ink).lineLimit(1)
                Text(Ambient.until(e.startDate, now: a.now)).foregroundStyle(mins <= 5 ? Theme.green : Theme.ink3).lineLimit(1).fixedSize()
            }
            .transition(.opacity)
        }
    }
}

extension Ambient {
    /// The call link, from 2 minutes before a meeting until 10 minutes in.
    var joinNow: URL? {
        guard showMeeting, let e = nextMeeting, let url = CalendarStore.joinURL(e),
              e.startDate.timeIntervalSince(now) <= 120, now.timeIntervalSince(e.startDate) <= 600 else { return nil }
        return url
    }
}

/// Right side: Join for a call about to start, else the weather (or a rain heads-up).
struct AmbientRight: View {
    @ObservedObject var a = Ambient.shared
    @State private var pulse = false
    var body: some View {
        if let url = a.joinNow {
            Button { NSWorkspace.shared.open(url) } label: {
                Text("Join").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color(red: 0, green: 0.17, blue: 0.05))
                    .padding(.horizontal, 9).frame(height: 18)
                    .background(Capsule().fill(Theme.green))
                    .shadow(color: Theme.green.opacity(pulse ? 0.7 : 0), radius: pulse ? 6 : 0)
            }
            .buttonStyle(.plain)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
        } else if a.showWeather, let w = a.weather {
            HStack(spacing: 4) {
                Image(systemName: w.rainAt != nil ? "cloud.rain.fill" : w.symbol).symbolRenderingMode(.multicolor)
                    .foregroundStyle(Ambient.color(w.rainAt != nil ? "rain" : w.symbol))
                if let r = w.rainAt { Text("Rain at \(r.formatted(date: .omitted, time: .shortened))").foregroundStyle(Theme.ink).lineLimit(1).fixedSize() }
                else { Text("\(w.temp)°").foregroundStyle(Theme.ink).monospacedDigit() }
            }
            .transition(.opacity)
        }
    }
}

/// Settings › Appearance: what shows on the closed island.
struct AmbientRow: View {
    @ObservedObject var a = Ambient.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.clock").frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Next meeting on the closed island").font(Theme.md(.semibold))
                    Text("With a Join button 2 minutes before a call").font(Theme.sm()).foregroundStyle(Theme.ink2)
                }
                Spacer()
                GlassSwitch(isOn: $a.showMeeting)
            }
            if a.showMeeting {
                HStack(spacing: 6) {
                    SelectPill(title: "All events", selected: !a.onlyCalls) { a.onlyCalls = false }
                    SelectPill(title: "Only video calls", selected: a.onlyCalls) { a.onlyCalls = true }
                }
                .padding(.leading, 30)
            }
            HStack(spacing: 10) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Weather on the closed island").font(Theme.md(.semibold))
                    Text("Temperature, and a heads-up when rain is due within the hour").font(Theme.sm()).foregroundStyle(Theme.ink2)
                }
                Spacer()
                GlassSwitch(isOn: $a.showWeather)
            }
            if a.showWeather { CityField().padding(.leading, 30) }
        }
    }
}

private struct CityField: View {
    @ObservedObject var a = Ambient.shared
    @State private var text = Ambient.shared.city
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mappin.and.ellipse").font(.system(size: 11)).foregroundStyle(Theme.ink3)
            TextField("Your city, e.g. Hyderabad", text: $text)
                .textFieldStyle(.plain).font(Theme.sm())
                .frame(width: 180)
                .padding(.horizontal, 8).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
                .onSubmit { a.city = text }
            Button("Set") { a.city = text }.buttonStyle(.plain).font(Theme.sm(.semibold)).foregroundStyle(Theme.ink)
            Text(a.city.isEmpty ? (a.locationDenied ? "Location is off: type a city" : "Uses your location") : a.cityStatus)
                .font(.system(size: 10)).foregroundStyle(Theme.ink3).lineLimit(1)
        }
    }
}
