import SwiftUI
import CoreBluetooth

@main
struct WHOOPKILLERApp: App {
    var body: some Scene {
        WindowGroup { BluetoothDashboardView() }
    }
}

struct BluetoothDashboardView: View {
    @StateObject private var bluetooth = BluetoothManager()

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.025, green: 0.035, blue: 0.03).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("WHOOP-KILLER")
                                .font(.system(size: 27, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.55, green: 1, blue: 0.25))
                            Text("LIVE DEVICE CONNECTION")
                                .font(.caption.weight(.semibold))
                                .tracking(1.5)
                                .foregroundStyle(.gray)
                        }
                        connectionCard
                        HStack {
                            Text("NEARBY DEVICES").font(.caption.weight(.bold)).tracking(1.2)
                            Spacer()
                            if bluetooth.isScanning { ProgressView().tint(.green) }
                        }.foregroundStyle(.gray)
                        if bluetooth.devices.isEmpty {
                            Text(bluetooth.status)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(18)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                        }
                        ForEach(bluetooth.devices) { device in
                            Button { bluetooth.connect(to: device.peripheral) } label: {
                                HStack {
                                    Image(systemName: "wave.3.right").foregroundStyle(.green)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(device.name).foregroundStyle(.white).fontWeight(.semibold)
                                        Text(device.identifier).font(.caption2).foregroundStyle(.gray)
                                    }
                                    Spacer()
                                    Text(bluetooth.connectedID == device.id ? "CONNECTED" : "CONNECT")
                                        .font(.caption2.bold()).foregroundStyle(.green)
                                }
                                .padding(16)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                            }.buttonStyle(.plain)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("DEVICE DATA").font(.caption.weight(.bold)).tracking(1.2).foregroundStyle(.gray)
                            Text(bluetooth.readings.isEmpty ? "No sensor measurements received." : bluetooth.readings.joined(separator: "\n"))
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        }
                        Text("This is the native Bluetooth foundation. WHOOP-specific sensor decoding is not enabled until the device protocol and supported characteristics are verified. No health values are simulated.")
                            .font(.caption)
                            .foregroundStyle(.gray)
                    }.padding(20)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(bluetooth.isConnected ? .green : .orange).frame(width: 9, height: 9)
                Text(bluetooth.isConnected ? "Bluetooth connected" : "Not connected")
                    .font(.headline).foregroundStyle(.white)
            }
            Text(bluetooth.status).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            Button {
                bluetooth.isScanning ? bluetooth.stopScan() : bluetooth.startScan()
            } label: {
                Text(bluetooth.isScanning ? "STOP SCANNING" : "SCAN FOR DEVICES")
                    .font(.caption.bold()).tracking(1)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Color(red: 0.42, green: 0.9, blue: 0.2), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.black)
            }
            .disabled(!bluetooth.bluetoothReady)
            .opacity(bluetooth.bluetoothReady ? 1 : 0.45)
        }
        .padding(18)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct NearbyDevice: Identifiable {
    let peripheral: CBPeripheral
    var id: UUID { peripheral.identifier }
    var name: String { peripheral.name ?? "Unnamed Bluetooth device" }
    var identifier: String { peripheral.identifier.uuidString }
}

final class BluetoothManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var devices: [NearbyDevice] = []
    @Published var readings: [String] = []
    @Published var status = "Checking Bluetooth availability…"
    @Published var isScanning = false
    @Published var isConnected = false
    @Published var connectedID: UUID?
    @Published var bluetoothReady = false

    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            bluetoothReady = true
            status = "Bluetooth is ready. Scan to find nearby devices."
        case .poweredOff:
            bluetoothReady = false
            status = "Turn on Bluetooth in iPhone Settings."
        case .unauthorized:
            bluetoothReady = false
            status = "Bluetooth permission is not available."
        case .unsupported:
            bluetoothReady = false
            status = "Bluetooth Low Energy is not supported."
        case .resetting:
            bluetoothReady = false
            status = "Bluetooth is resetting…"
        case .unknown:
            bluetoothReady = false
            status = "Waiting for Bluetooth…"
        @unknown default:
            bluetoothReady = false
            status = "Bluetooth state unavailable."
        }
    }

    func startScan() {
        guard central.state == .poweredOn else { return }
        devices = []
        readings = []
        status = "Scanning for nearby Bluetooth devices…"
        isScanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        central.stopScan()
        isScanning = false
        status = isConnected ? "Connected. Discovering available services." : "Scan stopped."
    }

    func connect(to peripheral: CBPeripheral) {
        central.stopScan()
        isScanning = false
        status = "Connecting…"
        connectedPeripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        if !devices.contains(where: { $0.id == peripheral.identifier }) {
            devices.append(NearbyDevice(peripheral: peripheral))
            devices.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedPeripheral = peripheral
        connectedID = peripheral.identifier
        isConnected = true
        status = "Connected. Discovering services and characteristics…"
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        connectedID = nil
        status = error?.localizedDescription ?? "Connection failed."
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        connectedID = nil
        status = "Device disconnected."
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { status = "Could not read device services."; return }
        for service in peripheral.services ?? [] {
            readings.append("Service: \(service.uuid.uuidString)")
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { return }
        for characteristic in service.characteristics ?? [] {
            readings.append("Characteristic: \(characteristic.uuid.uuidString)")
            if characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            if characteristic.properties.contains(.notify) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }
        let hex = value.map { String(format: "%02x", $0) }.joined(separator: " ")
        readings.append("\(characteristic.uuid.uuidString): \(hex)")
    }
}
