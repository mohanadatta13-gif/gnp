import SwiftUI
import WebKit

@main
struct GNPDashboardApp: App {
    var body: some Scene {
        WindowGroup {
            DashboardContainerView()
                .preferredColorScheme(.dark)
        }
    }
}

struct DashboardContainerView: View {
    @State private var isLoading: Bool = true
    @State private var reloadTrigger: Int = 0

    var body: some View {
        ZStack {
            Color(red: 11/255, green: 17/255, blue: 32/255)
                .ignoresSafeArea()

            DashboardWebView(isLoading: $isLoading, reloadTrigger: reloadTrigger)
                .ignoresSafeArea(.container, edges: .bottom)

            if isLoading {
                VStack(spacing: 14) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Color(red: 6/255, green: 182/255, blue: 212/255)))
                        .scaleEffect(1.4)
                    Text("Connecting to GNP Hospital Dashboard...")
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
