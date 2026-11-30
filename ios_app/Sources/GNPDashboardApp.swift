import SwiftUI
import WebKit
import UserNotifications

@main
struct GNPReferralApp: App {
    init() {
        NotificationManager.shared.startMonitoring()
    }

    var body: some Scene {
        WindowGroup {
            DashboardContainerView()
                .preferredColorScheme(.dark)
        }
    }
}

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    private var timer: Timer?
    private var lastEventId: String = UserDefaults.standard.string(forKey: "gnp_last_ntfy_id") ?? ""

    func startMonitoring() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }

        DispatchQueue.main.async {
            self.pollNtfy()
            self.timer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { _ in
                self.pollNtfy()
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    private func pollNtfy() {
        guard let url = URL(string: "https://ntfy.sh/gnp_referral_alerts_dr_mohanad_2026/json?poll=1&since=15m") else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 7)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data, let text = String(data: data, encoding: .utf8) else { return }
            let lines = text.split(separator: "\n")
            for line in lines {
                guard let lineData = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                      let evId = obj["id"] as? String,
                      let eventType = obj["event"] as? String,
                      eventType == "message" else { continue }
                if self.lastEventId.isEmpty {
                    self.lastEventId = evId
                    UserDefaults.standard.set(evId, forKey: "gnp_last_ntfy_id")
                    continue
                }
                if evId != self.lastEventId {
                    self.lastEventId = evId
                    UserDefaults.standard.set(evId, forKey: "gnp_last_ntfy_id")
                    let title = (obj["title"] as? String) ?? "GNPReferral • Case Alert"
                    let message = (obj["message"] as? String) ?? "New referral activity on GNP Dashboard"
                    self.fireLocalNotification(title: title, body: message)
                }
            }
        }.resume()
    }

    private func fireLocalNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}

struct DashboardContainerView: View {
    @State private var isLoading: Bool = true
    @State private var reloadTrigger: Int = 0

    var body: some View {
        ZStack {
            Color(red: 11/255, green: 17/255, blue: 32/255)
                .ignoresSafeArea(.all)

            DashboardWebView(isLoading: $isLoading, reloadTrigger: reloadTrigger)
                .ignoresSafeArea(.all)

            if isLoading {
                VStack(spacing: 14) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Color(red: 6/255, green: 182/255, blue: 212/255)))
                        .scaleEffect(1.4)
                    Text("Connecting to GNPReferral...")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                    Text("Live Referral Hub • Dr. Mohanad Atta")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                }
                .padding(28)
                .background(Color(red: 17/255, green: 24/255, blue: 39/255).opacity(0.95))
                .cornerRadius(16)
                .shadow(radius: 20)
            }
        }
        .ignoresSafeArea(.all)
    }
}

struct DashboardWebView: UIViewRepresentable {
    @Binding var isLoading: Bool
    var reloadTrigger: Int

    private let entryURL = URL(string: "https://mohanadatta13-gif.github.io/gnp/?key=gnp2026")!

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 11/255, green: 17/255, blue: 32/255, alpha: 1.0)
        webView.scrollView.backgroundColor = UIColor(red: 11/255, green: 17/255, blue: 32/255, alpha: 1.0)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = true

        let refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(red: 56/255, green: 189/255, blue: 248/255, alpha: 1.0)
        refreshControl.addTarget(context.coordinator, action: #selector(Coordinator.handlePullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        webView.load(URLRequest(url: entryURL, cachePolicy: .reloadIgnoringLocalCacheData))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: DashboardWebView

        init(_ parent: DashboardWebView) {
            self.parent = parent
        }

        @objc func handlePullToRefresh(_ sender: UIRefreshControl) {
            if let wv = sender.superview?.superview as? WKWebView {
                if wv.url != nil {
                    wv.reload()
                } else {
                    wv.load(URLRequest(url: parent.entryURL))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                sender.endRefreshing()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let host = webView.url?.host, !host.contains("github.io") {
                DispatchQueue.main.async {
                    self.parent.isLoading = false
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                    self.parent.isLoading = false
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
            }
        }

        // Handle target="_blank" links (such as opening Original / Stamped PDFs)
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            return nil
        }
    }
}
