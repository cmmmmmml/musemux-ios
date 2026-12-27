import SwiftUI
import WebKit

/// One-time Muse official login page. It only serves to obtain the signed-in muse.ai cookie set;
/// chat / sessions / spaces never use this web view and stay on the native protocol.
struct MuseWebLoginView: UIViewRepresentable {
    let onCookie: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookie: onCookie)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Fresh, isolated cookie jar per login so one account never leaks into another.
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.webView = webView
        context.coordinator.start()
        let url = URL(string: "https://muse.ai/")!
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onCookie = onCookie
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var onCookie: (String) -> Void
        weak var webView: WKWebView?
        private var timer: Timer?
        private var baselineHeader: String?
        private var lastReported = ""
        private var stopped = false

        init(onCookie: @escaping (String) -> Void) {
            self.onCookie = onCookie
        }

        func start() {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.checkCookies()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            checkCookies()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            checkCookies()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            checkCookies()
        }

        func checkCookies() {
            guard !stopped, let webView else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self else { return }
                let header = MuseREST.buildCookieHeader(from: cookies)
                DispatchQueue.main.async {
                    guard !self.stopped else { return }
                    if self.baselineHeader == nil {
                        self.baselineHeader = header
                    }
                    // Wait until the cookie set actually changes after the page opened
                    // (i.e. after the user finishes signing in), and require a session cookie.
                    guard header.contains("hatch_sess=") else { return }
                    guard header != self.baselineHeader else { return }
                    guard header != self.lastReported else { return }
                    self.lastReported = header
                    self.onCookie(header)
                }
            }
        }

        func stop() {
            stopped = true
            timer?.invalidate()
            timer = nil
        }

        deinit {
            timer?.invalidate()
        }
    }
}

struct MuseLoginSheet: View {
    let accountName: String
    let onSuccess: (_ cookie: String, _ vmId: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var verifying = false
    @State private var errorText = ""
    @State private var lastAttempted = ""
    @State private var retryCount = 0

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                MuseWebLoginView { cookie in
                    handleCookie(cookie)
                }
                .ignoresSafeArea(edges: .bottom)

                if verifying || !errorText.isEmpty {
                    VStack(spacing: 8) {
                        if verifying {
                            HStack(spacing: 9) {
                                ProgressView().tint(.white)
                                Text("已拿到登录 Cookie，正在调用 muse.ai 接口分配实例并验证…")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Capsule().fill(Color.black.opacity(0.82)))
                        }
                        if !errorText.isEmpty {
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(Color(red: 1.0, green: 0.75, blue: 0.75))
                                .multilineTextAlignment(.center)
                                .padding(10)
                                .frame(maxWidth: .infinity)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.84)))
                                .padding(.horizontal, 14)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .navigationTitle(accountName.isEmpty ? "登录 Muse 账号" : "登录 \(accountName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func handleCookie(_ cookie: String) {
        guard !verifying, cookie != lastAttempted else { return }
        lastAttempted = cookie
        verifying = true
        errorText = ""
        Task {
            do {
                let verified = try await MuseREST.validate(cookie: cookie)
                await MainActor.run {
                    verifying = false
                    onSuccess(verified.cookie, verified.vmId)
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    verifying = false
                    lastAttempted = ""
                    errorText = "验证未通过：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)。若仍在登录页，请完成登录；页面 Cookie 变化后会自动重试。"
                }
            }
        }
    }
}