import Foundation
import Observation

/// One saved (or in-progress) ride.
struct Ride: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var start = Date()
    var elapsed: TimeInterval = 0
    var distanceM: Double = 0
    var energyJ: Double = 0
    var maxW: Double = 0
    var best60W: Double = 0
    // Heart rate (optional, so rides saved before heart rate was added still load)
    var hrTotal: Double? = nil      // sum of bpm × seconds
    var hrTime: Double? = nil       // seconds with a heart-rate reading
    var maxHR: Double? = nil

    var avgHR: Double? {
        guard let total = hrTotal, let time = hrTime, time > 0 else { return nil }
        return total / time
    }
    var miles: Double { distanceM / Physics.metersPerMile }
    var avgW: Double { elapsed > 0 ? energyJ / elapsed : 0 }
    var avgMph: Double { elapsed > 0 ? miles / (elapsed / 3600) : 0 }
}

/// Turns power readings into the numbers on screen, and keeps rides.
@Observable
final class RideEngine {
    let bike = SensorLink(kind: .power)
    let heart = SensorLink(kind: .heartRate)

    // Live numbers
    private(set) var power: Double? = nil    // nil = no reading in the last few seconds
    private(set) var avg60: Double? = nil    // nil = not connected yet
    private(set) var heartRate: Double? = nil // nil = no reading in the last few seconds
    private(set) var distanceM: Double = 0
    private(set) var speedMps: Double = 0

    // Rides
    private(set) var ride: Ride? = nil       // nil = free ride, nothing saved
    private(set) var rides: [Ride] = []      // saved rides, oldest first

    var riderLb: Double {
        didSet { UserDefaults.standard.set(riderLb, forKey: "riderLb") }
    }

    @ObservationIgnored private var lastPower: Double = 0
    @ObservationIgnored private var lastReading: Date = .distantPast
    @ObservationIgnored private var lastHR: Double = 0
    @ObservationIgnored private var lastHRReading: Date = .distantPast
    @ObservationIgnored private var samples: [(t: Date, p: Double)] = []
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var lastAutosave = Date()
    @ObservationIgnored private var timer: Timer?

    private let tickInterval: TimeInterval = 0.25
    private let window: TimeInterval = 60        // rolling-average window
    private let staleAfter: TimeInterval = 3     // no reading this long → power counts as 0
    private let hrStaleAfter: TimeInterval = 5   // no reading this long → heart rate shows --

    init() {
        let savedWeight = UserDefaults.standard.double(forKey: "riderLb")
        riderLb = savedWeight > 0 ? savedWeight : 185
        rides = Store.loadRides()
        ride = Store.loadActiveRide()            // resumes a ride if the app was closed mid-ride
        distanceM = ride?.distanceM ?? 0

        bike.onValue = { [weak self] watts in
            self?.lastPower = watts
            self?.lastReading = Date()
        }
        heart.onValue = { [weak self] bpm in
            self?.lastHR = bpm
            self?.lastHRReading = Date()
        }

        let t = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Rides

    func startRide(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = Ride(name: trimmed.isEmpty ? "Ride" : trimmed)
        ride = r
        resetLive()
        Store.saveActiveRide(r)
    }

    /// Ends the current ride. Returns the saved ride, or nil if discarded.
    @discardableResult
    func endRide(save: Bool) -> Ride? {
        guard var r = ride else { return nil }
        r.distanceM = distanceM
        if save {
            rides.append(r)
            Store.saveRides(rides)
        }
        ride = nil
        Store.saveActiveRide(nil)
        resetLive()
        return save ? r : nil
    }

    func delete(_ r: Ride) {
        rides.removeAll { $0.id == r.id }
        Store.saveRides(rides)
    }

    /// Call when the app goes to the background.
    func saveProgress() {
        if let r = ride { Store.saveActiveRide(r) }
    }

    private func resetLive() {
        distanceM = 0
        samples = []
    }

    // MARK: Update loop

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 1)   // cap so time in the background doesn't add a jump
        lastTick = now

        let live = now.timeIntervalSince(lastReading) < staleAfter
        let p = live ? lastPower : 0

        speedMps = Physics.speed(watts: p, riderLb: riderLb)
        distanceM += speedMps * dt

        let hr: Double? = heart.isBusy && now.timeIntervalSince(lastHRReading) < hrStaleAfter ? lastHR : nil

        if bike.isBusy {
            samples.append((t: now, p: p))
            samples.removeAll { now.timeIntervalSince($0.t) > window }
        }
        let avg: Double? = samples.isEmpty ? nil : samples.reduce(0.0) { $0 + $1.p } / Double(samples.count)

        if var r = ride {
            r.elapsed += dt
            r.energyJ += p * dt
            r.distanceM = distanceM
            r.maxW = max(r.maxW, p)
            // Best 60 s only counts once a full minute of data is in the window.
            if let avg, let first = samples.first, now.timeIntervalSince(first.t) >= window - tickInterval * 2 {
                r.best60W = max(r.best60W, avg)
            }
            if let hr {
                r.hrTotal = (r.hrTotal ?? 0) + hr * dt
                r.hrTime = (r.hrTime ?? 0) + dt
                r.maxHR = max(r.maxHR ?? 0, hr)
            }
            ride = r
            if now.timeIntervalSince(lastAutosave) > 5 {
                Store.saveActiveRide(r)
                lastAutosave = now
            }
        }

        power = live ? p : nil
        avg60 = avg
        heartRate = hr
    }
}

/// Speed from power: a rider of the given weight on a road bike, flat road, no wind
/// (the same idea Zwift uses). Solves P = (Crr·m·g + ½·ρ·CdA·v²)·v for v.
enum Physics {
    static let metersPerMile = 1609.344
    static let mpsToMph = 2.236936

    static func speed(watts p: Double, riderLb: Double) -> Double {
        guard p > 0 else { return 0 }
        let mass = riderLb * 0.45359237 + 9          // rider + 9 kg bike
        let a = 0.5 * 1.225 * 0.32                    // ½ · air density · CdA
        let b = 0.005 * mass * 9.81                   // rolling resistance · weight
        var v = cbrt(p / a)
        for _ in 0..<20 {
            let f = a * v * v * v + b * v - p
            let next = v - f / (3 * a * v * v + b)
            if abs(next - v) < 1e-6 { v = next; break }
            v = next
        }
        return max(0, v)
    }
}

/// Saves rides as JSON files in the app's Documents folder.
enum Store {
    private static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private static var ridesURL: URL { folder.appendingPathComponent("rides.json") }
    private static var activeURL: URL { folder.appendingPathComponent("active-ride.json") }

    static func loadRides() -> [Ride] { load([Ride].self, from: ridesURL) ?? [] }
    static func saveRides(_ rides: [Ride]) { save(rides, to: ridesURL) }

    static func loadActiveRide() -> Ride? { load(Ride.self, from: activeURL) }
    static func saveActiveRide(_ ride: Ride?) {
        if let ride {
            save(ride, to: activeURL)
        } else {
            try? FileManager.default.removeItem(at: activeURL)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func save<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

enum Fmt {
    static func time(_ seconds: TimeInterval) -> String {
        let t = Int(seconds)
        let h = t / 3600, m = t % 3600 / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func whole(_ value: Double) -> String { String(Int(value.rounded())) }
}
