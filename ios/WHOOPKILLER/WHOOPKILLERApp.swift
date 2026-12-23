import SwiftUI
import WebKit
import CoreBluetooth

@main
struct WHOOPKillerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    var body: some View {
        NativeDashboard().ignoresSafeArea()
    }
}

struct NativeDashboard: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "whoopBluetooth")
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        context.coordinator.webView = webView
        if let url = URL(string: "https://sashaznutts.github.io/app/?native=1") {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler, CBCentralManagerDelegate, CBPeripheralDelegate {
        weak var webView: WKWebView?
        private var central: CBCentralManager!
        private var peripheral: CBPeripheral?
        private var heartRateCharacteristic: CBCharacteristic?
        private let savedPeripheralKey = "whoopKiller.lastPeripheralUUID"
        private var scanTimeout: DispatchWorkItem?

        override init() {
            super.init()
            let options: [String: Any] = [
                CBCentralManagerOptionRestoreIdentifierKey: "com.sashaznutts.whoopkiller.bluetooth"
            ]
            central = CBCentralManager(delegate: self, queue: .main, options: options)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "whoopBluetooth" else { return }
            if let action = (message.body as? [String: Any])?["action"] as? String, action == "disconnect" {
                if let peripheral { central.cancelPeripheralConnection(peripheral) }
                return
            }
            startScan()
        }

        private func startScan() {
            guard central.state == .poweredOn else {
                status("Turn on Bluetooth and allow WHOOP-KILLER to use it.")
                return
            }
            if let peripheral, peripheral.state == .connected {
                status("Already connected to \(peripheral.name ?? "wearable").", connected: true)
                return
            }
            scanTimeout?.cancel()
            peripheral = nil
            heartRateCharacteristic = nil
            status("Searching for nearby WHOOP devices…")
            // Scan broadly in the foreground because the WHOOP service UUID is not yet confirmed.
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            let timeout = DispatchWorkItem { [weak self] in
                guard let self, self.central.isScanning, self.peripheral == nil else { return }
                self.central.stopScan()
                self.status("No WHOOP-named Bluetooth device was found. The band may use a private advertisement or require its own protocol.")
            }
            scanTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: timeout)
        }

        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            switch central.state {
            case .poweredOn:
                status("Bluetooth ready. Tap Connect WHOOP to scan.")
            case .poweredOff:
                status("Bluetooth is switched off.")
            case .unauthorized:
                status("Bluetooth permission is denied. Allow it in iPhone Settings.")
            case .unsupported:
                status("This iPhone does not support Bluetooth Low Energy.")
            case .resetting:
                status("Bluetooth is resetting…")
            case .unknown:
                status("Waiting for Bluetooth…")
            @unknown default:
                status("Bluetooth state unavailable.")
            }
        }

        func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
            let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
            guard name.localizedCaseInsensitiveContains("WHOOP") else { return }
            scanTimeout?.cancel()
            self.peripheral = peripheral
            central.stopScan()
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: savedPeripheralKey)
            status("WHOOP found. Connecting…")
            central.connect(peripheral, options: [
                CBConnectPeripheralOptionNotifyOnConnectionKey: true,
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true,
                CBConnectPeripheralOptionNotifyOnNotificationKey: true
            ])
        }

        func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
            status("Connected to \(peripheral.name ?? "WHOOP"). Checking available Bluetooth services…", connected: true)
            peripheral.delegate = self
            // Discover services to identify what this particular band exposes.
            peripheral.discoverServices(nil)
        }

        func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
            self.peripheral = nil
            status("Connection failed: \(error?.localizedDescription ?? "unknown error")", connected: false)
        }

        func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
            self.peripheral = nil
            heartRateCharacteristic = nil
            status("WHOOP disconnected.", connected: false)
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
            guard error == nil else {
                status("Connected, but service discovery failed: \(error!.localizedDescription)")
                return
            }
            let services = peripheral.services ?? []
            let serviceIDs = services.map { $0.uuid.uuidString }
            send("whoopNativeServices", detail: ["services": serviceIDs])
            if let heartRate = services.first(where: { $0.uuid == CBUUID(string: "180D") }) {
                peripheral.discoverCharacteristics([CBUUID(string: "2A37")], for: heartRate)
            } else {
                status("Connected, but this band does not expose the standard heart-rate service. WHOOP-specific protocol support is still needed.", connected: true)
            }
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
            guard error == nil else {
                status("Could not inspect heart-rate characteristics.", connected: true)
                return
            }
            guard let characteristic = service.characteristics?.first(where: { $0.uuid == CBUUID(string: "2A37") }) else {
                status("Standard heart-rate characteristic not found.", connected: true)
                return
            }
            heartRateCharacteristic = characteristic
            peripheral.setNotifyValue(true, for: characteristic)
            status("Connected. Waiting for supported heart-rate measurements…", connected: true)
        }

        func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
            guard error == nil, characteristic.uuid == CBUUID(string: "2A37"),
                  let bytes = characteristic.value, bytes.count >= 2 else { return }
            let flags = bytes[0]
            let bpm = (flags & 0x01) == 0 ? Int(bytes[1]) : (bytes.count >= 3 ? Int(bytes[1]) | (Int(bytes[2]) << 8) : 0)
            guard bpm > 0 else { return }
            send("whoopNativeHeartRate", detail: ["bpm": bpm, "timestamp": Date().timeIntervalSince1970])
            status("Connected · \(bpm) bpm", connected: true)
        }

        func centralManager(_ central: CBCentralManager, willRestoreState dict: [String : Any]) {
            if let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
               let savedID = UserDefaults.standard.string(forKey: savedPeripheralKey),
               let match = restored.first(where: { $0.identifier.uuidString == savedID }) {
                peripheral = match
                match.delegate = self
                if match.state == .connected {
                    status("Restored Bluetooth connection. Checking services…", connected: true)
                    match.discoverServices(nil)
                } else {
                    status("Restored WHOOP device. Reconnecting…")
                    central.connect(match, options: nil)
                }
            }
        }

        private func status(_ message: String, connected: Bool? = nil) {
            var detail: [String: Any] = ["message": message]
            if let connected { detail["connected"] = connected }
            send("whoopNativeStatus", detail: detail)
        }

        private func send(_ event: String, detail: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: detail),
                  let json = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { [weak self] in
                self?.webView?.evaluateJavaScript("window.dispatchEvent(new CustomEvent('\(event)', { detail: \(json) }));")
            }
        }
    }
}
