import SwiftUI
import WebKit
import UserNotifications
import LocalAuthentication

final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .phone {
            return .portrait
        }
        return .all
    }
}

@main
struct GNPReferralApp: App {
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var appDelegate
    init() {
        let clinicalBg = UIColor(red: 238/255, green: 242/255, blue: 246/255, alpha: 1.0)
        UIWindow.appearance().backgroundColor = clinicalBg
        UIScrollView.appearance().backgroundColor = clinicalBg
        NotificationManager.shared.startMonitoring()
    }

    var body: some Scene {
        WindowGroup {
            DashboardContainerView()
                .preferredColorScheme(.light)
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
    @Environment(\.scenePhase) private var scenePhase
    @State private var isLoading: Bool = true
    @State private var isUnlocked: Bool = false
    @State private var authError: String = ""
    @State private var reloadTrigger: Int = 0

    var body: some View {
        ZStack {
            Color(red: 238/255, green: 242/255, blue: 246/255)
                .ignoresSafeArea(.all)

            DashboardWebView(isLoading: $isLoading, reloadTrigger: reloadTrigger)
                .ignoresSafeArea(.all)
                .opacity(isLoading ? 0.0 : 1.0)
                .animation(.easeOut(duration: 0.18), value: isLoading)
                .blur(radius: isUnlocked ? 0 : 18)

            if isLoading && isUnlocked {
                VStack(spacing: 14) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Color(red: 0/255, green: 114/255, blue: 206/255)))
                        .scaleEffect(1.25)
                    Text("GNP Referral Management System")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color(red: 15/255, green: 35/255, blue: 66/255))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 238/255, green: 242/255, blue: 246/255))
                .ignoresSafeArea(.all)
            }

            if !isUnlocked {
                VStack(spacing: 18) {
                    Image(systemName: "faceid")
                        .font(.system(size: 52, weight: .regular))
                        .foregroundColor(Color(red: 0/255, green: 82/255, blue: 155/255))
                    Text("GNPReferral Locked")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Color(red: 11/255, green: 37/255, blue: 69/255))
                    Text("Authenticate with Face ID to view live referrals")
                        .font(.system(size: 13))
                        .foregroundColor(Color(red: 71/255, green: 85/255, blue: 105/255))
                        .multilineTextAlignment(.center)
                    if !authError.isEmpty {
                        Text(authError)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.red)
                    }
                    Button(action: authenticateWithFaceID) {
                        HStack(spacing: 8) {
                            Image(systemName: "faceid")
                            Text("Unlock with Face ID")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0/255, green: 114/255, blue: 206/255), Color(red: 0/255, green: 82/255, blue: 155/255)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                }
                .padding(28)
                .frame(maxWidth: 340)
                .background(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color(red: 203/255, green: 213/255, blue: 225/255), lineWidth: 1.5)
                )
                .cornerRadius(16)
                .shadow(color: Color.black.opacity(0.14), radius: 22, x: 0, y: 8)
            }
        }
        .ignoresSafeArea(.all)
        .onAppear {
            if !isUnlocked {
                authenticateWithFaceID()
            }
        }
    }

    private func authenticateWithFaceID() {
        let context = LAContext()
        var error: NSError?
        let reason = "Unlock GNPReferral Dashboard"
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, evalError in
                DispatchQueue.main.async {
                    if success {
                        self.authError = ""
                        self.isUnlocked = true
                    } else {
                        self.authError = evalError?.localizedDescription ?? "Authentication canceled"
                    }
                }
            }
        } else {
            // Device without Face ID / Passcode configured
            self.isUnlocked = true
        }
    }
}

struct DashboardWebView: UIViewRepresentable {
    @Binding var isLoading: Bool
    var reloadTrigger: Int

    private let entryURL = URL(string: "https://gnp.77-216-173-85.sslip.io/?wt=wt1_1799166545_9c9e913f50fbc5b99ffc457e30807888")!

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.userContentController.add(context.coordinator, name: "gnpFaceID")
        let bootLightJs = "try { if (document.documentElement && (!document.documentElement.getAttribute('data-theme') || document.documentElement.getAttribute('data-theme') === 'gnp_clinical')) { document.documentElement.style.backgroundColor = '#eef2f6'; } } catch(_e) {}"
        let bootScript = WKUserScript(source: bootLightJs, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(bootScript)

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.webView = webView
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        let clinicalBg = UIColor(red: 238/255, green: 242/255, blue: 246/255, alpha: 1.0)
        webView.isOpaque = false
        webView.backgroundColor = clinicalBg
        webView.scrollView.backgroundColor = clinicalBg
        if #available(iOS 15.0, *) {
            webView.underPageBackgroundColor = clinicalBg
        }
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = true

        let refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(red: 0/255, green: 114/255, blue: 206/255, alpha: 1.0)
        refreshControl.addTarget(context.coordinator, action: #selector(Coordinator.handlePullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        webView.load(URLRequest(url: entryURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: DashboardWebView
        weak var webView: WKWebView?

        init(_ parent: DashboardWebView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "gnpFaceID" else { return }
            let context = LAContext()
            var error: NSError?
            if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
                context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Sign in to GNPReferral Dashboard") { success, _ in
                    if success {
                        DispatchQueue.main.async {
                            let js = "const inp = document.getElementById('lg-inp'); if (inp) { inp.value = 'Mohanad123@'; document.querySelector('form.card').submit(); }"
                            self.webView?.evaluateJavaScript(js, completionHandler: nil)
                        }
                    }
                }
            }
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

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.parent.isLoading = false
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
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
