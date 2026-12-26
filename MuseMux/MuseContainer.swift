import Foundation
import WebKit
import Combine

private final class ScriptProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

struct MuseSnapshot {
    var ready: Bool = false
    var busy: Bool = false
    var transcript: String = ""
    var host: String = ""
    var url: String = ""
    var auth: String = "unknown"
}

final class MuseContainer: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let accountId: String
    let museURL: URL
    let webView: WKWebView

    @Published var authState: String = "unknown"
    @Published var botState: String = "idle"
    @Published var quotaUsed: Int? = nil
    @Published var quotaRemaining: Int? = nil
    @Published var quotaUpdatedAt: Double? = nil
    @Published var loading: Bool = false
    @Published var pageTitle: String = ""
    @Published var currentHost: String = ""
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var lastError: String = ""

    /// (authState, botState, quotaUsed, quotaRemaining, quotaUpdatedAt)
    var onStatus: ((String, String, Int?, Int?, Double) -> Void)?

    private var proxy: ScriptProxy?
    private var didInitialLoad = false
    private var lastNotifiedAuth = ""

    init(accountId: String, museURL: URL, settings: AppSettings) {
        self.accountId = accountId
        self.museURL = museURL

        let cfg = WKWebViewConfiguration()
        let uuid = UUID(uuidString: accountId) ?? UUID()
        if #available(iOS 17.0, *) {
            cfg.websiteDataStore = WKWebsiteDataStore(forIdentifier: uuid)
        } else {
            cfg.websiteDataStore = .nonPersistent()
        }
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        let sp = ScriptProxy()
        ucc.add(sp, name: "muse")
        self.proxy = sp

        let flags = """
        window.__museAutoApproveEnabled = \(settings.autoApprove ? "true" : "false");
        window.__museAutoApprovePreferAlways = \(settings.preferAlways ? "true" : "false");
        window.__museAutoApproveAllTools = \(settings.allowAllTools ? "true" : "false");
        window.MuseAndroidBridge = { postMessage: function(s){ try { window.webkit.messageHandlers.muse.postMessage(String(s)); } catch(e){} } };
        """
        ucc.addUserScript(WKUserScript(source: flags, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        let helper = MuseContainer.helperJS
        ucc.addUserScript(WKUserScript(source: helper, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        if let bridgePath = Bundle.main.url(forResource: "muse_bridge", withExtension: "js"),
           let bridgeSrc = try? String(contentsOf: bridgePath, encoding: .utf8) {
            let wrapped = "(function(){\n" + bridgeSrc + "\n})();\n" + helper
            ucc.addUserScript(WKUserScript(source: wrapped, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }

        cfg.userContentController = ucc
        self.webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        sp.target = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        webView.load(URLRequest(url: museURL))
        didInitialLoad = true
    }

    static let helperJS = """
    (function(){
      try {
        if (window.__museIosHelperInstalled) return;
        window.__museIosHelperInstalled = true;
        window.__museIosSnapshot = function(){
          try {
            var stop = document.querySelector('button[aria-label*="Stop" i], button[aria-label*="停止"], [data-testid*="stop" i]');
            var busy = false;
            if (stop) { var r = stop.getBoundingClientRect(); busy = r.width > 0 && r.height > 0; }
            var t = '';
            try { if (typeof window.__museExtractTranscript === 'function') t = window.__museExtractTranscript() || ''; } catch(e){}
            if (!t) { var m = document.querySelector('main') || document.body; t = ((m && m.innerText) || '').slice(-3600); }
            return JSON.stringify({
              ready: typeof window.__museFillComposer === 'function',
              busy: busy,
              transcript: t,
              host: (location.hostname || ''),
              url: (location.href || '')
            });
          } catch(e){ return JSON.stringify({ready:false,busy:false,transcript:'',host:'',url:'',error:String(e)}); }
        };
        window.__museIosScanQuota = function(){
          try {
            var bodyText = (document.body && document.body.innerText ? document.body.innerText : '').slice(0, 8000);
            var pct = bodyText.match(/(?:已使用|used)[^\\d%]{0,16}(\\d{1,3})\\s*%/i);
            var rem = bodyText.match(/(?:剩余|remaining)[^\\d%]{0,16}(\\d{1,3})\\s*%/i);
            if (!pct && !rem) return '{}';
            var used = pct ? Math.min(100, Math.max(0, Number(pct[1]))) : Math.max(0, 100 - Number(rem[1]));
            var remaining = rem ? Math.min(100, Math.max(0, Number(rem[1]))) : Math.max(0, 100 - used);
            var obj = { usedPercent: used, remainingPercent: remaining, updatedAtMs: Date.now() };
            try { window.MuseAndroidBridge.postMessage(JSON.stringify({ type: 'quota', quotaJson: JSON.stringify(obj) })); } catch(e){}
            return JSON.stringify(obj);
          } catch(e){ return '{}'; }
        };
      } catch(e){}
    })();
    """

    // MARK: - Flags / controls

    func applyFlags(settings: AppSettings) {
        let js = """
        window.__museAutoApproveEnabled = \(settings.autoApprove ? "true" : "false");
        window.__museAutoApprovePreferAlways = \(settings.preferAlways ? "true" : "false");
        window.__museAutoApproveAllTools = \(settings.allowAllTools ? "true" : "false");
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func loadHome() { webView.load(URLRequest(url: museURL)) }
    func reload() { webView.reload() }
    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func loadCurrentURLIfNeeded() { if webView.url == nil { loadHome() } }

    func scanQuota() {
        webView.evaluateJavaScript("(function(){ try { return window.__museIosScanQuota ? window.__museIosScanQuota() : '{}'; } catch(e){ return '{}'; } })()") { [weak self] res, _ in
            guard let self = self, let s = res as? String, let data = s.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            self.applyQuota(obj)
        }
    }

    func extractTranscript(completion: @escaping (String) -> Void) {
        let js = "(function(){ try { return (typeof window.__museExtractTranscript === 'function') ? window.__museExtractTranscript() : ''; } catch(e){ return ''; } })()"
        webView.evaluateJavaScript(js) { res, _ in
            let text = (res as? String) ?? ""
            DispatchQueue.main.async { completion(text) }
        }
    }

    private func applyQuota(_ obj: [String: Any]) {
        guard let used = numberToInt(obj["usedPercent"] ?? obj["used_percent"]) else { return }
        let rem = numberToInt(obj["remainingPercent"] ?? obj["remaining_percent"]) ?? max(0, 100 - used)
        let ts = (obj["updatedAtMs"] as? NSNumber)?.doubleValue ?? (Date().timeIntervalSince1970 * 1000)
        DispatchQueue.main.async {
            self.quotaUsed = used
            self.quotaRemaining = rem
            self.quotaUpdatedAt = ts / 1000.0
            self.onStatus?(self.authState, self.botState, used, rem, ts / 1000.0)
            self.objectWillChange.send()
        }
    }

    private func numberToInt(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String, let d = Double(s) { return Int(d) }
        return nil
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let s = message.body as? String,
              let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        if type == "status" {
            let auth = obj["authState"] as? String ?? "unknown"
            let bot = obj["botState"] as? String ?? "idle"
            DispatchQueue.main.async {
                let changed = auth != self.authState || bot != self.botState
                self.authState = auth
                self.botState = bot
                if changed || self.lastNotifiedAuth != auth {
                    self.lastNotifiedAuth = auth
                    self.onStatus?(auth, bot, self.quotaUsed, self.quotaRemaining, self.quotaUpdatedAt ?? 0)
                    self.objectWillChange.send()
                }
            }
        } else if type == "quota" {
            guard let qs = obj["quotaJson"] as? String,
                  let qd = qs.data(using: .utf8),
                  let q = try? JSONSerialization.jsonObject(with: qd) as? [String: Any] else { return }
            applyQuota(q)
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        DispatchQueue.main.async { self.loading = true; self.lastError = "" }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.loading = false
            self.pageTitle = webView.title ?? ""
            self.currentHost = webView.url?.host ?? ""
            self.canGoBack = webView.canGoBack
            self.canGoForward = webView.canGoForward
        }
        scanQuota()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async { self.loading = false; self.lastError = error.localizedDescription }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async { self.loading = false; self.lastError = error.localizedDescription }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    // MARK: - JS evaluation helpers

    private func eval(_ js: String) async -> Any? {
        await withCheckedContinuation { (cont: CheckedContinuation<Any?, Never>) in
            DispatchQueue.main.async {
                self.webView.evaluateJavaScript(js) { res, _ in
                    cont.resume(returning: res)
                }
            }
        }
    }

    func snapshot() async -> MuseSnapshot {
        let js = "(function(){ try { return (typeof window.__museIosSnapshot === 'function') ? window.__museIosSnapshot() : ''; } catch(e){ return ''; } })()"
        let raw = await eval(js) as? String ?? ""
        var snap = MuseSnapshot()
        snap.auth = authState
        if let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            snap.ready = (obj["ready"] as? Bool) ?? ((obj["ready"] as? NSNumber)?.boolValue ?? false)
            snap.busy = (obj["busy"] as? Bool) ?? ((obj["busy"] as? NSNumber)?.boolValue ?? false)
            snap.transcript = obj["transcript"] as? String ?? ""
            snap.host = obj["host"] as? String ?? ""
            snap.url = obj["url"] as? String ?? ""
        }
        return snap
    }

    // MARK: - Prompt dispatch (DOM channel)

    private func sendJS(prompt: String) -> String {
        let encoded = MuseContainer.jsString(prompt)
        return """
        (function(){
          try {
            var ta = Array.from(document.querySelectorAll('textarea')).find(function(e){ return !e.disabled && e.getBoundingClientRect().width > 12; });
            if (ta) {
              ta.focus();
              var d = Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype, 'value');
              if (d && d.set) { d.set.call(ta, ''); } else { ta.value = ''; }
              ta.dispatchEvent(new Event('input', { bubbles: true }));
            }
            var ce = Array.from(document.querySelectorAll('[contenteditable="true"]')).find(function(e){ return e.getBoundingClientRect().width > 12; });
            if (ce && !ta) {
              ce.focus(); ce.innerText = '';
              ce.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'deleteContentBackward' }));
            }
            var ok = (typeof window.__museFillComposer === 'function') ? window.__museFillComposer(\(encoded)) : false;
            if (!ok) return 'no-composer';
            setTimeout(function(){
              try {
                if (typeof window.__museClickSend === 'function') { window.__museClickSend(); }
                else {
                  var b = document.querySelector('button[aria-label*="Send" i], button[type="submit"]');
                  if (b && !b.disabled) b.click();
                }
              } catch(e){}
            }, 350);
            return 'sent';
          } catch(e){ return 'err:' + e; }
        })()
        """
    }

    static func jsString(_ s: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [s]),
           let str = String(data: data, encoding: .utf8),
           str.count >= 2 {
            // drop surrounding [ ]
            return String(str.dropFirst().dropLast())
        }
        let escaped = s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        return "\"\(escaped)\""
    }

    private func extractDelta(baseline: String, current: String, prompt: String) -> String {
        if current == baseline { return "" }
        var delta = ""
        if !baseline.isEmpty && current.hasPrefix(baseline) {
            delta = String(current.dropFirst(baseline.count))
        } else {
            let a = Array(baseline)
            let b = Array(current)
            var i = 0
            while i < a.count && i < b.count && a[i] == b[i] { i += 1 }
            delta = String(b[min(i, b.count)...])
        }
        delta = delta.trimmingCharacters(in: .whitespacesAndNewlines)
        if !prompt.isEmpty && delta.hasPrefix(prompt) {
            delta = String(delta.dropFirst(prompt.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        delta = delta.replacingOccurrences(of: "---\n\n---", with: "\n")
        return delta.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sends a prompt into this account's Muse page and waits for a reply via the DOM channel.
    func dispatchPrompt(_ prompt: String, timeout: TimeInterval = 150) async throws -> String {
        if webView.url == nil { loadHome() }

        let readyDeadline = Date().addingTimeInterval(35)
        var snap = await snapshot()
        while Date() < readyDeadline {
            snap = await snapshot()
            if authState == "logged_out" && !snap.ready {
                throw StoreError("该账号尚未登录 Muse，请先打开账号完成登录")
            }
            if snap.ready { break }
            try? await Task.sleep(nanoseconds: 450_000_000)
        }
        if !snap.ready {
            if authState == "logged_out" {
                throw StoreError("该账号登录已过期，请打开账号重新登录")
            }
            throw StoreError("页面还没准备好（未找到输入框），请先打开该账号确认已登录并进入对话页")
        }
        if authState == "logged_out" {
            throw StoreError("该账号登录已过期，请打开账号重新登录")
        }

        let baseline = snap.transcript
        let result = await eval(sendJS(prompt: prompt)) as? String ?? "unknown"
        if result != "sent" {
            throw StoreError("发送失败：\(result)")
        }

        let start = Date()
        var sawBusy = false
        var lastTranscript = baseline
        var stable = 0
        while Date().timeIntervalSince(start) < timeout {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let s = await snapshot()
            if authState == "logged_out" { throw StoreError("登录已过期，请打开账号重新登录") }
            if s.busy {
                sawBusy = true
                stable = 0
                lastTranscript = s.transcript
                continue
            }
            if s.transcript != baseline {
                if s.transcript == lastTranscript { stable += 1 } else { lastTranscript = s.transcript; stable = 1 }
                if stable >= 2 || (Date().timeIntervalSince(start) > 8 && !sawBusy) {
                    let delta = extractDelta(baseline: baseline, current: s.transcript, prompt: prompt)
                    if !delta.isEmpty { return delta }
                }
            }
            if Date().timeIntervalSince(start) > 22 && !sawBusy && s.transcript == baseline {
                throw StoreError("已发送但没检测到回复，请打开该账号页面确认")
            }
        }
        let delta = extractDelta(baseline: baseline, current: lastTranscript, prompt: prompt)
        if !delta.isEmpty { return delta }
        throw StoreError("等待回复超时，请打开该账号查看")
    }
}