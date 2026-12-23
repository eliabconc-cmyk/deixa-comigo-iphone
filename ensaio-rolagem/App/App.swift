import UIKit
import WebKit
import AVFoundation

/// Ensaio da rolagem e da gravação numa WKWebView igual à do app. Textos inventados; o resultado fica num arquivo.
@main
final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = Tela()
        window?.makeKeyAndVisible()
        return true
    }
}

final class Tela: UIViewController, WKScriptMessageHandler, WKUIDelegate {
    private var web: WKWebView!
    override func viewDidLoad() {
        super.viewDidLoad()
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.userContentController.add(self, name: "ensaio")
        let modo = ProcessInfo.processInfo.environment["MODO"] ?? "normal"
        c.userContentController.addUserScript(WKUserScript(source: "window.MODO='\(modo)'", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: view.bounds, configuration: c)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.uiDelegate = self
        view.addSubview(web)
        let html = try! String(contentsOf: Bundle.main.url(forResource: "pagina", withExtension: "html")!, encoding: .utf8)
        web.loadHTMLString(html, baseURL: URL(string: "https://ensaio.exemplo.com")!)
    }
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.grant) }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let t = m.body as? String else { return }
        if t == "tela" {
            web.evaluateJavaScript("window.telaPresa(\(UIApplication.shared.isIdleTimerDisabled))")
            return
        }
        let modo = ProcessInfo.processInfo.environment["MODO"] ?? "normal"
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("\(modo).json")
        try? t.write(to: u, atomically: true, encoding: .utf8)
    }
}
