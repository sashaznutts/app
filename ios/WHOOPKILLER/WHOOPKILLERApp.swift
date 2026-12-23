import SwiftUI
import WebKit
import CoreBluetooth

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
        if let url = URL(string: "https://sashaznutts.github.io/app/") {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
        return webView
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler, CBCentralManagerDelegate, CBPeripheralDelegate {
        weak var webView: WKWebView?
        private var central: CBCentralManager!
        private var peripheral: CBPeripheral?

        override init() {
            super.init()
            central = CBCentralManager(delegate: self, queue: .main)
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "whoopBluetooth" else { return }
            guard central.state == .poweredOn else {
                status("Turn on Bluetooth and allow WHOOP-KILLER to use it.")
                return
            }
            peripheral = nil
            status("Searching for WHOOP…")
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, self.peripheral == nil, self.central.isScanning else { return }
                self.central.stopScan()
                self.status("WHOOP not found. Make sure the band is awake and nearby.")
            }
        }
        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            if central.state != .poweredOn { status("Bluetooth is unavailable or switched off.") }
        }
        func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
            let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
            guard name.localizedCaseInsensitiveContains("WHOOP") else { return }
            self.peripheral = peripheral
            central.stopScan()
            status("WHOOP found. Connecting…")
            central.connect(peripheral, options: nil)
        }
        func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
            status("Connected. Checking standard heart-rate support…")
            peripheral.delegate = self
            peripheral.discoverServices([CBUUID(string: "180D")])
        }
        func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
            self.peripheral = nil
            status("Could not connect: \(error?.localizedDescription ?? "unknown error")", connected: false)
        }
        func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
            self.peripheral = nil
            status("WHOOP disconnected.", connected: false)
        }
        func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
            guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: "180D") }) else {
                status("Connected, but no standard heart-rate service was exposed.")
                return
            }
            peripheral.discoverCharacteristics([CBUUID(string: "2A37")], for: service)
        }
        func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
            guard error == nil, let characteristic = service.characteristics?.first(where: { $0.uuid == CBUUID(string: "2A37") }) else {
                status("No standard heart-rate measurement characteristic found.")
                return
            }
            peripheral.setNotifyValue(true, for: characteristic)
            status("Connected. Waiting for heart-rate measurements…", connected: true)
        }
        func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
            guard error == nil, characteristic.uuid == CBUUID(string: "2A37"), let bytes = characteristic.value, bytes.count >= 2 else { return }
            let flags = bytes[0]
            let bpm = (flags & 0x01) == 0 ? Int(bytes[1]) : (bytes.count >= 3 ? Int(bytes[1]) | (Int(bytes[2]) << 8) : 0)
            guard bpm > 0 else { return }
            send("whoopNativeHeartRate", detail: ["bpm": bpm])
            status("Connected · \(bpm) bpm", connected: true)
        }
        private func status(_ message: String, connected: Bool? = nil) {
            var detail: [String: Any] = ["message": message]
            if let connected { detail["connected"] = connected }
            send("whoopNativeStatus", detail: detail)
        }
        private func send(_ event: String, detail: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: detail),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView?.evaluateJavaScript("window.dispatchEvent(new CustomEvent('\(event)', { detail: \(json) }));")
        }
    }
}
