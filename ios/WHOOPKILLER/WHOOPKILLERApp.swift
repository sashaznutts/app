import SwiftUI
import CoreBluetooth
import Security

private enum AppConfig {
    static let supabaseURL = URL(string: "https://xmjclgvpvmaswicclfcp.supabase.co")!
    static let publishableKey = "sb_publishable_pQPIv1vgt56ZJr_Fa1_Rzw_oJdLvM17"
}

private struct AuthUser: Codable {
    let id: UUID
    let email: String?
}

private struct AuthEnvelope: Decodable {
    let access_token: String?
    let refresh_token: String?
    let user: AuthUser?
}

private struct AuthSession: Codable {
    let accessToken: String
    let refreshToken: String
    let user: AuthUser
}

private struct Profile: Codable {
    let id: UUID
    var full_name: String?
    var age: Int?
    var weight_kg: Double?
    var height_cm: Double?
    var country: String?
    var region: String?
}

private struct HealthRecord: Decodable, Identifiable {
    let recorded_at: String
    let payload: [String: JSONValue]
    var id: String { recorded_at }
}

private enum JSONValue: Decodable {
    case number(Double), string(String), bool(Bool), object, null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else { self = .object }
    }

    var number: Double? {
        if case .number(let n) = self { return n }
        return nil
    }
    var text: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n.rounded() == n ? String(Int(n)) : String(format: "%.1f", n)
        default: return nil
        }
    }
}

private enum KeychainStore {
    static let service = "com.sashaznutts.whoopkiller.session"
    static func save(_ data: Data) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        SecItemAdd(item as CFDictionary, nil)
    }
    static func load() -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
    static func clear() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var session: AuthSession?
    @Published var profile: Profile?
    @Published var records: [HealthRecord] = []
    @Published var isLoading = false
    @Published var message: String?

    init() {
        if let data = KeychainStore.load(), let saved = try? JSONDecoder().decode(AuthSession.self, from: data) {
            session = saved
            Task { await reload() }
        }
    }

    func signIn(email: String, password: String) async {
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
            let auth: AuthEnvelope = try await request("auth/v1/token?grant_type=password", method: "POST", body: body)
            try install(auth)
            await reload()
        } catch { message = error.localizedDescription }
    }

    func signUp(name: String, email: String, password: String) async {
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: [
                "email": email, "password": password,
                "data": ["full_name": name]
            ])
            let auth: AuthEnvelope = try await request("auth/v1/signup", method: "POST", body: body)
            guard auth.access_token != nil, auth.refresh_token != nil, auth.user != nil else {
                message = "Account created. Check your email to confirm it, then sign in."
                return
            }
            try install(auth)
            await saveProfile(Profile(id: auth.user!.id, full_name: name, age: nil, weight_kg: nil, height_cm: nil, country: nil, region: nil))
            await reload()
        } catch { message = error.localizedDescription }
    }

    func signOut() {
        session = nil
        profile = nil
        records = []
        KeychainStore.clear()
    }

    func reload() async {
        guard let session else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let id = session.user.id.uuidString
            let profiles: [Profile] = try await request("rest/v1/profiles?id=eq.\(id)&select=*", token: session.accessToken)
            if let found = profiles.first { profile = found }
            else {
                let minimal = Profile(id: session.user.id, full_name: nil, age: nil, weight_kg: nil, height_cm: nil, country: nil, region: nil)
                await saveProfile(minimal)
            }
            records = try await request("rest/v1/health_records?user_id=eq.\(id)&select=recorded_at,payload&order=recorded_at.desc&limit=1000", token: session.accessToken)
        } catch {
            message = error.localizedDescription
            if error.localizedDescription.contains("401") { signOut() }
        }
    }

    private func install(_ auth: AuthEnvelope) throws {
        guard let access = auth.access_token, let refresh = auth.refresh_token, let user = auth.user else {
            throw NSError(domain: "WHOOP-KILLER", code: 1, userInfo: [NSLocalizedDescriptionKey: "Supabase did not return a session. Check your email confirmation settings."])
        }
        let value = AuthSession(accessToken: access, refreshToken: refresh, user: user)
        session = value
        if let data = try? JSONEncoder().encode(value) { KeychainStore.save(data) }
    }

    private func saveProfile(_ value: Profile) async {
        guard let token = session?.accessToken else { return }
        do {
            let data = try JSONEncoder().encode(value)
            let _: [Profile] = try await request("rest/v1/profiles?on_conflict=id", method: "POST", body: data, token: token, prefer: "resolution=merge-duplicates,return=representation")
            profile = value
        } catch { message = error.localizedDescription }
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil, token: String? = nil, prefer: String? = nil) async throws -> T {
        var request = URLRequest(url: URL(string: path, relativeTo: AppConfig.supabaseURL)!.absoluteURL)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(AppConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let prefer { request.setValue(prefer, forHTTPHeaderField: "Prefer") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? "Request failed"
            throw NSError(domain: "WHOOP-KILLER", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Supabase error (\(http.statusCode)): \(detail)"])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func value(_ key: String) -> String {
        guard let v = records.first(where: { $0.payload[key] != nil })?.payload[key] else { return "--" }
        return v.text ?? "--"
    }

    var latestDate: String {
        guard let raw = records.first?.recorded_at else { return "No health records yet" }
        return String(raw.prefix(10))
    }
}

@MainActor
final class BluetoothManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var status = "Bluetooth not connected"
    @Published var heartRate: Int?
    @Published var isConnected = false
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?

    override init() {
        super.init()
        central = CBCentralManager(delegate: nil, queue: .main)
        central.delegate = self
    }

    func connect() {
        guard central.state == .poweredOn else {
            status = "Turn on Bluetooth in iPhone Settings."
            return
        }
        status = "Searching for compatible devices…"
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self, self.central.isScanning, self.peripheral == nil else { return }
            self.central.stopScan()
            self.status = "No compatible device found. WHOOP-specific Bluetooth support may be required."
        }
    }

    func disconnect() {
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        isConnected = false
        heartRate = nil
        status = "Disconnected"
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { status = "Bluetooth ready" }
        else if central.state == .poweredOff { status = "Bluetooth is switched off" }
        else if central.state == .unauthorized { status = "Bluetooth permission is denied" }
        else { status = "Bluetooth is unavailable" }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard name.localizedCaseInsensitiveContains("WHOOP") || services.contains(CBUUID(string: "180D")) else { return }
        self.peripheral = peripheral
        central.stopScan()
        status = "Found \(name.isEmpty ? "sensor" : name). Connecting…"
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnected = true
        status = "Connected. Checking supported services…"
        peripheral.delegate = self
        peripheral.discoverServices([CBUUID(string: "180D")])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        status = error?.localizedDescription ?? "Connection failed"
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        heartRate = nil
        status = "Disconnected"
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: "180D") }) else {
            status = "Connected, but no standard heart-rate service was exposed."
            return
        }
        peripheral.discoverCharacteristics([CBUUID(string: "2A37")], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristic = service.characteristics?.first(where: { $0.uuid == CBUUID(string: "2A37") }) else {
            status = "No standard heart-rate measurement was exposed."
            return
        }
        peripheral.setNotifyValue(true, for: characteristic)
        status = "Connected. Waiting for heart rate…"
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let bytes = characteristic.value, bytes.count >= 2 else { return }
        let flags = bytes[0]
        let bpm = (flags & 0x01) == 0 ? Int(bytes[1]) : (bytes.count >= 3 ? Int(bytes[1]) | (Int(bytes[2]) << 8) : 0)
        if bpm > 0 {
            heartRate = bpm
            status = "Live heart rate received"
        }
    }
}

@main
struct WHOOPKillerApp: App {
    @StateObject private var store = AppStore()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        Group {
            if store.session == nil { SignInView() }
            else { MainTabView() }
        }
        .tint(Color(red: 0.20, green: 0.88, blue: 0.33))
    }
}

struct SignInView: View {
    @EnvironmentObject private var store: AppStore
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var creating = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("WHOOP-KILLER").font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(.green)
                    Text(creating ? "Create your account" : "Welcome back").font(.largeTitle.bold())
                    Text("Your personal performance dashboard").foregroundStyle(.secondary)
                    if creating { field("Full name", text: $name) }
                    field("Email", text: $email).textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled()
                    SecureField("Password", text: $password).padding().background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 14))
                    if let message = store.message { Text(message).font(.footnote).foregroundStyle(.orange) }
                    Button {
                        Task {
                            if creating { await store.signUp(name: name, email: email, password: password) }
                            else { await store.signIn(email: email, password: password) }
                        }
                    } label: {
                        HStack { Spacer(); if store.isLoading { ProgressView().tint(.black) }; Text(creating ? "Create account" : "Sign in").fontWeight(.bold); Spacer() }
                            .padding().foregroundStyle(.black).background(Color.green, in: RoundedRectangle(cornerRadius: 14))
                    }.disabled(store.isLoading || email.isEmpty || password.count < 6)
                    Button(creating ? "I already have an account · Sign in" : "Create a new account") {
                        creating.toggle()
                        store.message = nil
                    }.foregroundStyle(.green)
                }.padding(24).frame(maxWidth: 480).frame(maxWidth: .infinity, minHeight: 600, alignment: .center)
            }
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .padding().background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            TodayView().tabItem { Label("Today", systemImage: "square.grid.2x2.fill") }
            SleepView().tabItem { Label("Sleep", systemImage: "moon.zzz.fill") }
            RecoveryView().tabItem { Label("Recovery", systemImage: "heart.fill") }
            ProfileView().tabItem { Label("Profile", systemImage: "person.crop.circle.fill") }
        }
        .toolbarBackground(Color.black, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: AppStore
    private let columns = [GridItem(.flexible()), GridItem(.flexible())]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("WHOOP-KILLER").font(.caption.bold()).tracking(1.5).foregroundStyle(.green)
                        Text("Daily Overview").font(.largeTitle.bold())
                        Text(store.latestDate).font(.subheadline).foregroundStyle(.secondary)
                    }
                    MetricCard(title: "RECOVERY", value: store.value("recovery"), unit: "%", icon: "heart.fill", color: .green, prominent: true)
                    LazyVGrid(columns: columns, spacing: 12) {
                        MetricCard(title: "STRAIN", value: store.value("strain"), unit: "/ 21", icon: "flame.fill", color: .orange)
                        MetricCard(title: "SLEEP", value: store.value("sleepHours"), unit: "hours", icon: "moon.fill", color: .cyan)
                        MetricCard(title: "HRV", value: store.value("hrv"), unit: "ms", icon: "waveform.path.ecg", color: .green)
                        MetricCard(title: "RESTING HR", value: store.value("rhr"), unit: "bpm", icon: "heart", color: .red)
                        MetricCard(title: "CALORIES", value: store.value("calories"), unit: "kcal", icon: "bolt.fill", color: .orange)
                        MetricCard(title: "STEPS", value: store.value("steps"), unit: "", icon: "figure.walk", color: .cyan)
                        MetricCard(title: "SPO₂", value: store.value("spo2"), unit: "%", icon: "lungs.fill", color: .cyan)
                        MetricCard(title: "RESPIRATORY RATE", value: store.value("respiratoryRate"), unit: "rpm", icon: "wind", color: .cyan)
                        MetricCard(title: "SKIN TEMP. DEVIATION", value: store.value("skinTempDeviation"), unit: "°C", icon: "thermometer.medium", color: .orange)
                    }
                    if store.records.isEmpty {
                        Text("No health records yet. Import your WHOOP or NOOP export through your existing account, then refresh here. No metrics are fabricated.")
                            .font(.footnote).foregroundStyle(.secondary).padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 16))
                    }
                }.padding()
            }
            .background(Color.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { Task { await store.reload() } } label: { Image(systemName: "arrow.clockwise") }
                }
            }
        }
    }
}

struct SleepView: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Sleep").font(.largeTitle.bold())
                    Text("Sleep data from your private WHOOP-KILLER account").foregroundStyle(.secondary)
                    MetricCard(title: "SLEEP DURATION", value: store.value("sleepHours"), unit: "hours", icon: "moon.zzz.fill", color: .cyan, prominent: true)
                    MetricCard(title: "SLEEP PERFORMANCE", value: store.value("sleepScore"), unit: "%", icon: "chart.bar.fill", color: .green)
                    Text("Sleep stages are displayed only when supplied by your source data.").font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }.background(Color.black)
        }
    }
}

struct RecoveryView: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Recovery").font(.largeTitle.bold())
                    MetricCard(title: "RECOVERY SCORE", value: store.value("recovery"), unit: "%", icon: "heart.fill", color: .green, prominent: true)
                    MetricCard(title: "HRV", value: store.value("hrv"), unit: "ms", icon: "waveform.path.ecg", color: .green)
                    MetricCard(title: "RESTING HEART RATE", value: store.value("rhr"), unit: "bpm", icon: "heart", color: .red)
                    MetricCard(title: "PHYSIOLOGICAL STRESS", value: store.value("stressScore"), unit: "", icon: "waveform.path", color: .orange)
                    Text("Recovery and stress are never estimated from a short heart-rate sample.").font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }.background(Color.black)
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var bluetooth = BluetoothManager()
    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Name", value: store.profile?.full_name ?? "WHOOP-KILLER user")
                    LabeledContent("Email", value: store.session?.user.email ?? "")
                    LabeledContent("Cloud records", value: String(store.records.count))
                    Button("Refresh health data") { Task { await store.reload() } }
                    Button("Sign out", role: .destructive) { store.signOut() }
                }
                Section("Bluetooth") {
                    HStack {
                        Image(systemName: bluetooth.isConnected ? "bluetooth.connected" : "bluetooth")
                            .foregroundStyle(bluetooth.isConnected ? .green : .secondary)
                        Text(bluetooth.status).font(.subheadline)
                    }
                    if let bpm = bluetooth.heartRate {
                        LabeledContent("Live heart rate", value: "\(bpm) bpm")
                    }
                    Button(bluetooth.isConnected ? "Disconnect" : "Connect compatible sensor") {
                        if bluetooth.isConnected { bluetooth.disconnect() } else { bluetooth.connect() }
                    }
                    Text("This currently supports the standard Bluetooth Heart Rate Service. WHOOP may require a separate proprietary integration; pairing success is not guaranteed.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let message = store.message {
                    Section("Status") { Text(message).foregroundStyle(.orange) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("Profile")
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let unit: String
    let icon: String
    let color: Color
    var prominent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon).foregroundStyle(color)
                Spacer()
                Text(title).font(.caption2.bold()).tracking(0.7).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.system(size: prominent ? 46 : 30, weight: .bold, design: .rounded)).monospacedDigit()
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(white: 0.16), lineWidth: 1))
    }
}
