import SwiftUI
import WatchKit
import UserNotifications
import AVFoundation

struct ReferralCase: Identifiable {
    let id: Int
    let patientName: String
    let specialty: String
    let status: String
    let diagnosis: String
    let ageSex: String
    let summaryText: String
    let originalPdf: String
    let stampedPdf: String
    let doctorName: String
    let createdAt: String
}

final class WatchStore: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = WatchStore()

    private let baseURL = "https://gnp.77-216-173-85.sslip.io"
    private let watchToken = "wt1_1799166545_9c9e913f50fbc5b99ffc457e30807888"

    @Published var todayCases: [ReferralCase] = []
    @Published var doctors: [String] = []
    @Published var isLoading: Bool = false
    @Published var botConnected: Bool = true
    @Published var soundEnabled: Bool = true
    @Published var voiceEnabled: Bool = true
    @Published var statusBanner: String = ""

    private var seenPendingIds: Set<Int> = []
    private var initialLoadDone: Bool = false
    private var timer: Timer?
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        startPolling()
    }

    func startPolling() {
        fetchCases()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { [weak self] _ in
            self?.fetchCases()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    private func todayRiyadhPrefix() -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "Asia/Riyadh")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }

    func fetchCases() {
        guard let url = URL(string: "\(baseURL)/api/cases?wt=\(watchToken)&t=\(Int(Date().timeIntervalSince1970))") else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue(watchToken, forHTTPHeaderField: "X-Watch-Token")

        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

            let rawCases = (root["cases"] as? [[String: Any]]) ?? []
            let rawDocs = (root["doctors"] as? [String]) ?? []
            let todayPrefix = self.todayRiyadhPrefix()

            var parsed: [ReferralCase] = []
            for item in rawCases {
                let cid = (item["id"] as? Int) ?? Int("\(item["id"] ?? "0")") ?? 0
                let created = (item["created_at"] as? String) ?? (item["updated_at"] as? String) ?? ""
                if !created.hasPrefix(todayPrefix) {
                    continue
                }
                let pName = (item["patient_name"] as? String) ?? "Case #\(cid)"
                let spec = (item["specialty"] as? String) ?? "General"
                let st = ((item["status"] as? String) ?? "PENDING").uppercased()
                let diag = (item["diagnosis"] as? String) ?? (item["reason"] as? String) ?? ""
                let age = (item["age_sex"] as? String) ?? ""
                let sum = (item["summary_text"] as? String) ?? ""
                let origPdf = (item["original_pdf_filename"] as? String) ?? (item["pdf_filename"] as? String) ?? ""
                let stampPdf = (item["stamped_pdf_filename"] as? String) ?? ""
                let doc = (item["doctor_name"] as? String) ?? ""

                parsed.append(ReferralCase(
                    id: cid,
                    patientName: pName,
                    specialty: spec,
                    status: st,
                    diagnosis: diag,
                    ageSex: age,
                    summaryText: sum,
                    originalPdf: origPdf,
                    stampedPdf: stampPdf,
                    doctorName: doc,
                    createdAt: created
                ))
            }

            DispatchQueue.main.async {
                self.todayCases = parsed
                self.doctors = rawDocs
                let currentPending = parsed.filter { $0.status == "PENDING" }
                if !self.initialLoadDone {
                    for c in currentPending {
                        self.seenPendingIds.insert(c.id)
                    }
                    self.initialLoadDone = true
                } else {
                    var newestCase: ReferralCase?
                    for c in currentPending {
                        if !self.seenPendingIds.contains(c.id) {
                            self.seenPendingIds.insert(c.id)
                            newestCase = c
                        }
                    }
                    if let alertCase = newestCase {
                        self.triggerWatchAlert(for: alertCase)
                    }
                }
            }
        }.resume()
    }

    func triggerWatchAlert(for c: ReferralCase) {
        if soundEnabled {
            WKInterfaceDevice.current().play(.notification)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                WKInterfaceDevice.current().play(.directionUp)
            }
        }
        let content = UNMutableNotificationContent()
        content.title = "🚨 Case #\(c.id) • \(c.specialty)"
        content.body = "\(c.patientName) — \(c.diagnosis)"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "gnp_case_\(c.id)_\(Int(Date().timeIntervalSince1970))", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)

        if voiceEnabled {
            let text = "New GNP referral case number \(c.id). Specialty: \(c.specialty). Patient: \(c.patientName)."
            let utt = AVSpeechUtterance(string: text)
            utt.voice = AVSpeechSynthesisVoice(language: "en-US")
            utt.rate = 0.48
            synth.speak(utt)
        }
    }

    func testSoundAndHaptic() {
        WKInterfaceDevice.current().play(.notification)
        let utt = AVSpeechUtterance(string: "GNP Hospital Watch Alert Active. New referral case ready.")
        utt.voice = AVSpeechSynthesisVoice(language: "en-US")
        utt.rate = 0.48
        synth.speak(utt)
    }

    func submitDecision(caseItem: ReferralCase, mode: String, doctorOrReason: String, completion: @escaping (Bool, String) -> Void) {
        guard let stampURL = URL(string: "\(baseURL)/api/stamp?wt=\(watchToken)") else {
            completion(false, "Invalid URL")
            return
        }
        var req = URLRequest(url: stampURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(watchToken, forHTTPHeaderField: "X-Watch-Token")
        let bodyObj: [String: Any] = [
            "id": caseItem.id,
            "mode": mode,
            "doctor_name": doctorOrReason
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let res = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (res["ok"] as? Bool) == true else {
                DispatchQueue.main.async {
                    WKInterfaceDevice.current().play(.failure)
                    completion(false, "Stamp failed")
                }
                return
            }

            guard let sendURL = URL(string: "\(self.baseURL)/api/send-whatsapp?wt=\(self.watchToken)") else {
                DispatchQueue.main.async { completion(true, "Stamped") }
                return
            }
            var sendReq = URLRequest(url: sendURL)
            sendReq.httpMethod = "POST"
            sendReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            sendReq.setValue(self.watchToken, forHTTPHeaderField: "X-Watch-Token")
            let sendObj: [String: Any] = [
                "id": caseItem.id,
                "mode": mode,
                "doctor_name": doctorOrReason,
                "target": "HOSPITAL"
            ]
            sendReq.httpBody = try? JSONSerialization.data(withJSONObject: sendObj)

            URLSession.shared.dataTask(with: sendReq) { _, _, _ in
                DispatchQueue.main.async {
                    WKInterfaceDevice.current().play(.success)
                    self.fetchCases()
                    completion(true, "Stamped & Sent!")
                }
            }.resume()
        }.resume()
    }

    func pdfPageImageURL(file: String, page: Int) -> URL? {
        guard let encoded = file.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "\(baseURL)/api/pdf-page-img?file=\(encoded)&page=\(page)&dpi=150&wt=\(watchToken)")
    }
}

@main
struct GNPWatchApp: App {
    @StateObject private var store = WatchStore.shared

    var body: some Scene {
        WindowGroup {
            TabView {
                CaseListView(store: store, pendingOnly: true)
                CaseListView(store: store, pendingOnly: false)
                WatchSettingsView(store: store)
            }
        }
    }
}

struct CaseListView: View {
    @ObservedObject var store: WatchStore
    let pendingOnly: Bool

    var filteredCases: [ReferralCase] {
        if pendingOnly {
            return store.todayCases.filter { $0.status == "PENDING" }
        }
        return store.todayCases
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text(pendingOnly ? "⏳ Pending (\(filteredCases.count))" : "📋 Today (\(filteredCases.count))")
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundColor(.white)
                        Spacer()
                        Button(action: {
                            WKInterfaceDevice.current().play(.click)
                            store.fetchCases()
                        }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.cyan)
                    }
                    .padding(.bottom, 2)

                    if filteredCases.isEmpty {
                        VStack(spacing: 6) {
                            Text(pendingOnly ? "✅ All Clear" : "📭 No Cases Today")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.green)
                            Text("Waiting for new referrals...")
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                    } else {
                        ForEach(filteredCases) { item in
                            NavigationLink(destination: CaseDetailView(store: store, caseItem: item)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("#\(item.id)")
                                            .font(.system(size: 13, weight: .black))
                                            .foregroundColor(.cyan)
                                        Spacer()
                                        Text(item.status)
                                            .font(.system(size: 10, weight: .heavy))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(statusColor(item.status).opacity(0.25))
                                            .foregroundColor(statusColor(item.status))
                                            .cornerRadius(6)
                                    }
                                    Text(item.patientName)
                                        .font(.system(size: 15, weight: .heavy))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                    Text("🏥 \(item.specialty)")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.cyan)
                                        .lineLimit(1)
                                    if !item.diagnosis.isEmpty {
                                        Text(item.diagnosis)
                                            .font(.system(size: 12))
                                            .foregroundColor(.gray)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                                .cornerRadius(12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("GNP Watch")
        }
    }

    private func statusColor(_ status: String) -> Color {
        if status.contains("REJECT") { return .red }
        if status.contains("OPD") { return .blue }
        if status.contains("ACCEPT") || status.contains("ADMISSION") { return .green }
        return .orange
    }
}

struct CaseDetailView: View {
    @ObservedObject var store: WatchStore
    let caseItem: ReferralCase

    @State private var selectedDoctor: String = ""
    @State private var rejectReason: String = "No Specialist Available"
    @State private var isSubmitting: Bool = false
    @State private var statusMsg: String = ""
    @State private var showPdfPages: Bool = false

    private let rejectOptions = [
        "No Specialist Available",
        "No ICU Bed Available",
        "No Ward Bed Available",
        "Out of Scope / Service Unavailable",
        "Equipment / Cath Lab Maintenance"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("#\(caseItem.id) • \(caseItem.patientName)")
                    .font(.system(size: 15, weight: .black))
                    .foregroundColor(.white)

                Text("🏥 \(caseItem.specialty)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.cyan)

                if !caseItem.diagnosis.isEmpty {
                    Text("🩺 \(caseItem.diagnosis)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.yellow)
                }

                if !statusMsg.isEmpty {
                    Text(statusMsg)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.green)
                        .padding(6)
                        .frame(maxWidth: .infinity)
                        .background(Color.green.opacity(0.2))
                        .cornerRadius(8)
                }

                Divider()

                Button(action: {
                    WKInterfaceDevice.current().play(.click)
                    isSubmitting = true
                    statusMsg = "⏳ Stamping Admission..."
                    store.submitDecision(caseItem: caseItem, mode: "Admission", doctorOrReason: selectedDoctor) { _, msg in
                        isSubmitting = false
                        statusMsg = "✅ \(msg)"
                    }
                }) {
                    Text("✅ Accept Admit")
                        .font(.system(size: 14, weight: .black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.green)
                        .foregroundColor(.black)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)

                Button(action: {
                    WKInterfaceDevice.current().play(.click)
                    isSubmitting = true
                    statusMsg = "⏳ Stamping OPD..."
                    store.submitDecision(caseItem: caseItem, mode: "OPD", doctorOrReason: selectedDoctor) { _, msg in
                        isSubmitting = false
                        statusMsg = "🏥 \(msg)"
                    }
                }) {
                    Text("🏥 Accept OPD")
                        .font(.system(size: 14, weight: .black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)

                Button(action: {
                    WKInterfaceDevice.current().play(.click)
                    isSubmitting = true
                    statusMsg = "⏳ Stamping Reject..."
                    store.submitDecision(caseItem: caseItem, mode: "REJECTED", doctorOrReason: rejectReason) { _, msg in
                        isSubmitting = false
                        statusMsg = "❌ \(msg)"
                    }
                }) {
                    Text("❌ Reject Case")
                        .font(.system(size: 14, weight: .black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)

                if !caseItem.originalPdf.isEmpty || !caseItem.stampedPdf.isEmpty {
                    Button(action: {
                        showPdfPages = true
                    }) {
                        Text("📄 View Referral PDF")
                            .font(.system(size: 13, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color(red: 30/255, green: 41/255, blue: 59/255))
                            .foregroundColor(.cyan)
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showPdfPages) {
                        PdfPagesWatchView(
                            store: store,
                            filename: !caseItem.stampedPdf.isEmpty ? caseItem.stampedPdf : caseItem.originalPdf
                        )
                    }
                }

                if !caseItem.summaryText.isEmpty {
                    Divider()
                    Text("📋 AI Clinical Summary")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.cyan)
                    Text(caseItem.summaryText)
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Case #\(caseItem.id)")
    }
}

struct PdfPagesWatchView: View {
    @ObservedObject var store: WatchStore
    let filename: String
    @State private var pageIndex: Int = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Button("◀ Prev") {
                        if pageIndex > 0 { pageIndex -= 1 }
                    }
                    .disabled(pageIndex == 0)
                    Text("P.\(pageIndex + 1)")
                        .font(.system(size: 12, weight: .bold))
                    Button("Next ▶") {
                        pageIndex += 1
                    }
                }
                if let url = store.pdfPageImageURL(file: filename, page: pageIndex) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty:
                            ProgressView("Loading Page \(pageIndex + 1)...")
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .cornerRadius(6)
                        case .failure:
                            Text("End of PDF / Unable to load page")
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                        @unknown default:
                            EmptyView()
                        }
                    }
                }
            }
        }
    }
}

struct WatchSettingsView: View {
    @ObservedObject var store: WatchStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("🔊 Watch Alerts")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundColor(.cyan)

                Toggle("Wrist Chime", isOn: $store.soundEnabled)
                    .font(.system(size: 13, weight: .bold))

                Toggle("Voice Readout", isOn: $store.voiceEnabled)
                    .font(.system(size: 13, weight: .bold))

                Button(action: {
                    store.testSoundAndHaptic()
                }) {
                    Text("🔊 Test Sound & Voice")
                        .font(.system(size: 13, weight: .black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.purple)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Settings")
    }
}
