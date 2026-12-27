import CoreBluetooth
import Foundation
import Observation

/// What kind of Bluetooth sensor to look for, and how to read it.
/// Both kinds are standard Bluetooth profiles, so any brand that follows them works.
struct SensorKind {
    let service: CBUUID
    let characteristic: CBUUID
    let defaultsKey: String       // remembers the last device used
    let fallbackName: String
    let parse: (Data) -> Double?

    /// Cycling Power (0x1818 / 0x2A63): the Stages meter on the SoulCycle bike,
    /// and any other Bluetooth power meter or smart bike.
    static let power = SensorKind(
        service: CBUUID(string: "1818"),
        characteristic: CBUUID(string: "2A63"),
        defaultsKey: "lastMeterID",
        fallbackName: "power meter",
        parse: { data in
            // Flags (UInt16), then instantaneous power (Int16, watts), little-endian.
            let b = [UInt8](data)
            guard b.count >= 4 else { return nil }
            let watts = Int16(bitPattern: UInt16(b[2]) | (UInt16(b[3]) << 8))
            return Double(max(0, watts))
        })

    /// Heart Rate (0x180D / 0x2A37): Garmin watches set to broadcast heart rate,
    /// chest straps (Garmin, Polar, Wahoo…), arm bands and most other heart-rate sensors.
    static let heartRate = SensorKind(
        service: CBUUID(string: "180D"),
        characteristic: CBUUID(string: "2A37"),
        defaultsKey: "lastHeartID",
        fallbackName: "heart rate monitor",
        parse: { data in
            // Flags (UInt8); bit 0 says whether the value is UInt8 or UInt16.
            let b = [UInt8](data)
            guard b.count >= 2 else { return nil }
            let bpm: Int
            if b[0] & 0x01 == 1 {
                guard b.count >= 3 else { return nil }
                bpm = Int(UInt16(b[1]) | (UInt16(b[2]) << 8))
            } else {
                bpm = Int(b[1])
            }
            return bpm > 0 ? Double(bpm) : nil   // 0 = watch not reading yet
        })
}

/// A device seen while scanning.
struct FoundDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
}

/// Finds, connects to and reads one Bluetooth sensor of a given kind.
/// Reconnects by itself if the sensor drops out.
@Observable
final class SensorLink: NSObject {
    enum State: Equatable {
        case off
        case idle
        case scanning
        case connecting(String)
        case connected(String)
        case reconnecting(String)
    }

    let kind: SensorKind
    private(set) var state: State = .idle
    private(set) var found: [FoundDevice] = []
    /// Set when Bluetooth is off or not allowed; shown to the rider.
    private(set) var problem: String? = nil

    /// Called on the main thread with each reading (watts or beats per minute).
    @ObservationIgnored var onValue: ((Double) -> Void)?

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var seen: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var current: CBPeripheral?
    @ObservationIgnored private var wantConnected = false
    @ObservationIgnored private var scanWhenReady = false
    @ObservationIgnored private var autoConnectID: UUID?

    init(kind: SensorKind) {
        self.kind = kind
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    /// True while connected or trying to (re)connect.
    var isBusy: Bool {
        switch state {
        case .connecting, .connected, .reconnecting: return true
        default: return false
        }
    }

    /// Name of the connected (or connecting) device.
    var deviceName: String? {
        switch state {
        case .connecting(let n), .connected(let n), .reconnecting(let n): return n
        default: return nil
        }
    }

    /// Look for sensors. If `autoConnectLast` is true and the device used
    /// last time shows up, connect to it without waiting for a tap.
    func startScan(autoConnectLast: Bool) {
        found = []
        autoConnectID = nil
        if autoConnectLast, let s = UserDefaults.standard.string(forKey: kind.defaultsKey) {
            autoConnectID = UUID(uuidString: s)
        }
        guard central.state == .poweredOn else {
            scanWhenReady = true
            return
        }
        state = .scanning
        central.scanForPeripherals(withServices: [kind.service], options: nil)
    }

    func stopScan() {
        scanWhenReady = false
        if central.isScanning { central.stopScan() }
        if state == .scanning { state = .idle }
    }

    func connect(to id: UUID) {
        guard let p = seen[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        if central.isScanning { central.stopScan() }
        wantConnected = true
        current = p
        p.delegate = self
        state = .connecting(name(of: p))
        central.connect(p, options: nil)
        UserDefaults.standard.set(id.uuidString, forKey: kind.defaultsKey)
    }

    func disconnect() {
        wantConnected = false
        if let p = current { central.cancelPeripheralConnection(p) }
        current = nil
        state = .idle
    }

    private func name(of p: CBPeripheral) -> String {
        p.name ?? kind.fallbackName
    }
}

// MARK: - Central

extension SensorLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            problem = nil
            if state == .off { state = .idle }
            if scanWhenReady {
                scanWhenReady = false
                state = .scanning
                central.scanForPeripherals(withServices: [kind.service], options: nil)
            }
        case .poweredOff:
            state = .off
            problem = "Bluetooth is off. Turn it on in Control Center."
        case .unauthorized:
            state = .off
            problem = "Bluetooth isn't allowed. Go to Settings → Bike Stats and turn on Bluetooth."
        case .unsupported:
            state = .off
            problem = "This device doesn't support Bluetooth LE."
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        seen[peripheral.identifier] = peripheral
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let device = FoundDevice(id: peripheral.identifier,
                                 name: peripheral.name ?? advertised ?? kind.fallbackName.capitalized,
                                 rssi: RSSI.intValue)
        if let i = found.firstIndex(where: { $0.id == device.id }) {
            found[i] = device
        } else {
            found.append(device)
        }
        if peripheral.identifier == autoConnectID {
            autoConnectID = nil
            connect(to: peripheral.identifier)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([kind.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        handleDrop(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        handleDrop(peripheral)
    }

    private func handleDrop(_ p: CBPeripheral) {
        guard wantConnected, p.identifier == current?.identifier else { return }
        // A CoreBluetooth connect request never times out, so this simply
        // waits until the device is back in range or awake, then reconnects.
        state = .reconnecting(name(of: p))
        central.connect(p, options: nil)
    }
}

// MARK: - Peripheral

extension SensorLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == kind.service }) else { return }
        peripheral.discoverCharacteristics([kind.characteristic], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let c = service.characteristics?.first(where: { $0.uuid == kind.characteristic }) else { return }
        peripheral.setNotifyValue(true, for: c)
        state = .connected(name(of: peripheral))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, let value = kind.parse(data) else { return }
        onValue?(value)
    }
}
