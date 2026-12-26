import CoreBluetooth
import Foundation
import Observation

/// A power meter seen while scanning.
struct FoundMeter: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
}

/// Finds and connects to a Bluetooth power meter using the standard
/// Cycling Power profile (service 0x1818, measurement 0x2A63) — the same
/// thing Zwift pairs with. Works with the Stages meter on the SoulCycle bike.
@Observable
final class BluetoothManager: NSObject {
    enum State: Equatable {
        case off
        case idle
        case scanning
        case connecting(String)
        case connected(String)
        case reconnecting(String)
    }

    private(set) var state: State = .idle
    private(set) var found: [FoundMeter] = []
    /// Set when Bluetooth is off or not allowed; shown to the rider.
    private(set) var problem: String? = nil

    /// Called on the main thread with each power reading, in watts.
    @ObservationIgnored var onPower: ((Double) -> Void)?

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var seen: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var current: CBPeripheral?
    @ObservationIgnored private var wantConnected = false
    @ObservationIgnored private var scanWhenReady = false
    @ObservationIgnored private var autoConnectID: UUID?

    static let powerService = CBUUID(string: "1818")
    static let powerMeasurement = CBUUID(string: "2A63")
    private let lastMeterKey = "lastMeterID"

    override init() {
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

    /// Look for power meters. If `autoConnectLast` is true and the meter used
    /// last time shows up, connect to it without waiting for a tap.
    func startScan(autoConnectLast: Bool) {
        found = []
        autoConnectID = nil
        if autoConnectLast, let s = UserDefaults.standard.string(forKey: lastMeterKey) {
            autoConnectID = UUID(uuidString: s)
        }
        guard central.state == .poweredOn else {
            scanWhenReady = true
            return
        }
        state = .scanning
        central.scanForPeripherals(withServices: [Self.powerService], options: nil)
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
        UserDefaults.standard.set(id.uuidString, forKey: lastMeterKey)
    }

    func disconnect() {
        wantConnected = false
        if let p = current { central.cancelPeripheralConnection(p) }
        current = nil
        state = .idle
    }

    private func name(of p: CBPeripheral) -> String {
        p.name ?? "power meter"
    }
}

// MARK: - Central

extension BluetoothManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            problem = nil
            if state == .off { state = .idle }
            if scanWhenReady {
                scanWhenReady = false
                state = .scanning
                central.scanForPeripherals(withServices: [Self.powerService], options: nil)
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
        let meter = FoundMeter(id: peripheral.identifier,
                               name: peripheral.name ?? advertised ?? "Power meter",
                               rssi: RSSI.intValue)
        if let i = found.firstIndex(where: { $0.id == meter.id }) {
            found[i] = meter
        } else {
            found.append(meter)
        }
        if peripheral.identifier == autoConnectID {
            autoConnectID = nil
            connect(to: peripheral.identifier)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.powerService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        handleDrop(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        handleDrop(peripheral)
    }

    private func handleDrop(_ p: CBPeripheral) {
        guard wantConnected, p.identifier == current?.identifier else {
            if !isBusy || p.identifier == current?.identifier { state = .idle }
            return
        }
        // A CoreBluetooth connect request never times out, so this simply
        // waits until the meter wakes up (start pedaling) and reconnects.
        state = .reconnecting(name(of: p))
        central.connect(p, options: nil)
    }
}

// MARK: - Peripheral

extension BluetoothManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.powerService }) else { return }
        peripheral.discoverCharacteristics([Self.powerMeasurement], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let c = service.characteristics?.first(where: { $0.uuid == Self.powerMeasurement }) else { return }
        peripheral.setNotifyValue(true, for: c)
        state = .connected(name(of: peripheral))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        // Cycling Power Measurement: flags (UInt16), then instantaneous power (Int16, watts), little-endian.
        guard let data = characteristic.value, data.count >= 4 else { return }
        let bytes = [UInt8](data)
        let raw = Int16(bitPattern: UInt16(bytes[2]) | (UInt16(bytes[3]) << 8))
        onPower?(Double(max(0, raw)))
    }
}
