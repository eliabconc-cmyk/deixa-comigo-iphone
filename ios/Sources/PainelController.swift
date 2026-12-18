import UIKit
import WebKit
import SafariServices

/// Aplicativo pessoal: reaproveita o painel HTTPS e seu login. Não injeta credenciais
/// nem expõe comandos nativos ao JavaScript. Push/APNs é uma etapa posterior.
final class PainelController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private let politica = PoliticaDeNavegacao(
        painel: URL(string: Bundle.main.object(forInfoDictionaryKey: "DCPanelURL") as! String)!,
        api: URL(string: Bundle.main.object(forInfoDictionaryKey: "DCAPIURL") as! String)!
    )
    private var web: WKWebView!
    private let carregando = UIActivityIndicatorView(style: .large)
    private let erro = UIStackView()
    private var downloads: [ObjectIdentifier: URL] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Conserva a exigência de um toque para iniciar áudio/vídeo.
        config.mediaTypesRequiringUserActionForPlayback = .all
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        carregando.hidesWhenStopped = true
        carregando.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(carregando)
        NSLayoutConstraint.activate([
            carregando.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            carregando.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        let texto = UILabel()
        texto.text = "Não consegui abrir o Deixa Comigo. Confira a internet e tente de novo."
        texto.numberOfLines = 0
        texto.textAlignment = .center
        let tentar = UIButton(type: .system)
        tentar.setTitle("Tentar de novo", for: .normal)
        tentar.addTarget(self, action: #selector(recarregar), for: .touchUpInside)
        erro.axis = .vertical
        erro.spacing = 16
        erro.addArrangedSubview(texto)
        erro.addArrangedSubview(tentar)
        erro.translatesAutoresizingMaskIntoConstraints = false
        erro.isHidden = true
        view.addSubview(erro)
        NSLayoutConstraint.activate([
            erro.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            erro.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            erro.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28)
        ])
        recarregar()
    }

    @objc private func recarregar() {
        erro.isHidden = true
        web.isHidden = false
        carregando.startAnimating()
        let destino = web.url.flatMap { politica.ePainel($0) ? $0 : nil } ?? politica.painel
        web.load(URLRequest(url: destino))
    }

    private func mostrarErro() {
        carregando.stopAnimating()
        web.isHidden = true
        erro.isHidden = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        carregando.stopAnimating()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { mostrarErro() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { mostrarErro() }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { mostrarErro() }

    private func abrirFora(_ url: URL) {
        guard politica.podeAbrirFora(url), presentedViewController == nil else { return }
        if url.scheme == "https" || url.scheme == "http" {
            present(SFSafariViewController(url: url), animated: true)
        } else {
            UIApplication.shared.open(url)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.targetFrame?.isMainFrame == false {
            decisionHandler(politica.permiteSubframe(url) ? .allow : .cancel)
        } else if action.shouldPerformDownload && politica.podeBaixar(url) {
            decisionHandler(.download)
        } else if politica.ePainel(url) {
            if action.targetFrame == nil {
                webView.load(action.request)
                decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        } else if politica.podeBaixar(url) {
            decisionHandler(.download)
        } else {
            decisionHandler(.cancel)
            // Não abre apps/sites como efeito de redirects silenciosos.
            let janelaDoPainel = action.targetFrame == nil && action.sourceFrame.isMainFrame &&
                action.sourceFrame.request.url.map(politica.ePainel) == true
            if action.navigationType == .linkActivated || janelaDoPainel { abrirFora(url) }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let anexo = (response.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        if response.isForMainFrame && (!response.canShowMIMEType || anexo) {
            decisionHandler(response.response.url.map(politica.podeBaixar) == true ? .download : .cancel)
        } else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let confiavel = origin.protocol == "https" && origin.host == politica.painel.host &&
            (origin.port == 0 || origin.port == 443) && frame.isMainFrame
        decisionHandler(confiavel ? .prompt : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard frame.isMainFrame, frame.request.url.map(politica.ePainel) == true,
              presentedViewController == nil else { completionHandler(); return }
        let aviso = UIAlertController(title: "Deixa Comigo", message: message, preferredStyle: .alert)
        aviso.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(aviso, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard frame.isMainFrame, frame.request.url.map(politica.ePainel) == true,
              presentedViewController == nil else { completionHandler(false); return }
        let aviso = UIAlertController(title: "Deixa Comigo", message: message, preferredStyle: .alert)
        aviso.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        aviso.addAction(UIAlertAction(title: "Confirmar", style: .default) { _ in completionHandler(true) })
        present(aviso, animated: true)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard response.url.map(politica.podeBaixar) == true else { completionHandler(nil); return }
        do {
            let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete])
            let arquivo = pasta.appendingPathComponent(PoliticaDeNavegacao.nomeDeArquivo(suggestedFilename))
            downloads[ObjectIdentifier(download)] = arquivo
            completionHandler(arquivo)
        } catch { completionHandler(nil) }
    }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(request.url.map(politica.podeBaixar) == true ? .allow : .cancel)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let arquivo = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        carregando.stopAnimating()
        let limpar: () -> Void = { try? FileManager.default.removeItem(at: arquivo.deletingLastPathComponent()) }
        guard presentedViewController == nil else { limpar(); return }
        let compartilhar = UIActivityViewController(activityItems: [arquivo], applicationActivities: nil)
        compartilhar.popoverPresentationController?.sourceView = view
        compartilhar.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        compartilhar.completionWithItemsHandler = { _, _, _, _ in limpar() }
        present(compartilhar, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let arquivo = downloads.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: arquivo.deletingLastPathComponent())
        }
        carregando.stopAnimating()
        guard presentedViewController == nil else { return }
        let aviso = UIAlertController(title: "Não consegui baixar", message: "Confira a internet e tente de novo.", preferredStyle: .alert)
        aviso.addAction(UIAlertAction(title: "OK", style: .default))
        present(aviso, animated: true)
    }
}
