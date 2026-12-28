import UIKit
import WebKit
import SafariServices

/// Aplicativo pessoal: reaproveita o painel HTTPS e seu login. Não injeta credenciais.
/// Desde a 0.7.0 (DC 4695) o painel sabe que está no app e pede ao iPhone só o que é dele: vibrar, ditado,
/// ajustes de avisos, ler boleto e lembretes por lugar (Ponte.swift). Nada além disso passa pela ponte.
final class PainelController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, UIScrollViewDelegate {
    let politica = PoliticaDeNavegacao(
        painel: URL(string: Bundle.main.object(forInfoDictionaryKey: "DCPanelURL") as! String)!,
        api: URL(string: Bundle.main.object(forInfoDictionaryKey: "DCAPIURL") as! String)!
    )
    var web: WKWebView!
    lazy var ditado = DitadoNativo { [weak self] evento in self?.chamarNaPagina("__dcDitadoNativo", evento) }
    private let carregando = UIActivityIndicatorView(style: .large)
    private let erro = UIStackView()
    private let textoDoErro = UILabel()
    /// O iPhone fecha a página em segundo plano para liberar memória: o app a abre de novo sozinho (DC 5473).
    private var reabertura = Reabertura()
    private var proximaTentativa: DispatchWorkItem?
    /// A página pedida que ainda não terminou de abrir e a última que esteve aberta, para voltar no mesmo lugar.
    private var destino: URL?
    private var ultima: URL?
    private var vigiaDoEndereco: NSKeyValueObservation?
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
        // O painel sabe que está no app (DC 4695): some o convite do Safari e os avisos vão para os ajustes do iPhone.
        config.applicationNameForUserAgent = PonteDC.nomeNoUserAgent()
        config.userContentController.addUserScript(WKUserScript(
            source: PonteDC.scriptDeInicio(origem: politica.origemDoPainel), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(PonteFraca(self), name: PonteDC.nomeDoCanal)
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        // O painel do celular faz o próprio voltar por gesto; o do sistema arrastava a página inteira (DC 4695).
        web.allowsBackForwardNavigationGestures = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        // A página não sai de lado: a rolagem da própria janela só anda na vertical (o teclado usa o y).
        web.scrollView.alwaysBounceHorizontal = false
        web.scrollView.showsHorizontalScrollIndicator = false
        web.scrollView.isDirectionalLockEnabled = true
        web.scrollView.delegate = self
        // Sem a barra de setas e "OK" em cima do teclado: mais espaço para ver o que se escreve.
        web.esconderBarraDoTeclado()
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        vigiaDoEndereco = web.observe(\.url, options: [.new]) { [weak self] pagina, _ in
            guard let self, let url = pagina.url, self.politica.ePainel(url) else { return }
            self.ultima = url
        }
        #if DEBUG
        EnsaioDeQueda.preparar(web)
        #endif

        carregando.hidesWhenStopped = true
        carregando.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(carregando)
        NSLayoutConstraint.activate([
            carregando.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            carregando.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        textoDoErro.numberOfLines = 0
        textoDoErro.textAlignment = .center
        let tentar = UIButton(type: .system)
        tentar.setTitle("Tentar de novo", for: .normal)
        tentar.addTarget(self, action: #selector(tentarDeNovo), for: .touchUpInside)
        erro.axis = .vertical
        erro.spacing = 16
        erro.addArrangedSubview(textoDoErro)
        erro.addArrangedSubview(tentar)
        erro.translatesAutoresizingMaskIntoConstraints = false
        erro.isHidden = true
        view.addSubview(erro)
        NSLayoutConstraint.activate([
            erro.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            erro.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            erro.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(abrirDoAviso),
                                               name: .abrirEnderecoDoAviso, object: nil)
        // Atalho da Siri ou do app Atalhos pediu uma tela do próprio app (ler boleto, lembretes por lugar).
        NotificationCenter.default.addObserver(self, selector: #selector(abrirTelaNativaPedida),
                                               name: .abrirTelaNativa, object: nil)
        // O login pode acontecer dentro do painel sem trocar de página: confere de novo ao voltar ao app.
        NotificationCenter.default.addObserver(self, selector: #selector(voltouAoApp),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        // Reabre já na volta, sem esperar o Face ID ou um pedido de permissão sair da frente (DC 5473).
        NotificationCenter.default.addObserver(self, selector: #selector(voltandoAoApp),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        if let caminho = RegistroDeAvisos.shared.consumirPendente(), let url = enderecoDoAviso(caminho) {
            carregando.startAnimating()
            abrir(url)
        } else {
            recarregar()
        }
    }

    private func abrir(_ url: URL) {
        proximaTentativa?.cancel()
        proximaTentativa = nil
        erro.isHidden = true
        web.isHidden = false
        destino = url
        web.load(URLRequest(url: url))
    }

    /// Abre de novo a tela em que ele estava (ou a que tinha acabado de pedir).
    private func recarregar() {
        carregando.startAnimating()
        abrir(destino ?? ultima ?? politica.painel)
    }

    @objc private func tentarDeNovo() {
        reabertura.recomecar()
        recarregar()
    }

    private func seguir(_ passo: Reabertura.Passo) {
        if passo == .nada {
            // Trocada por outra página, que segue carregando: não mexe nela.
            if !web.isLoading { carregando.stopAnimating() }
            return
        }
        proximaTentativa?.cancel()
        proximaTentativa = nil
        switch passo {
        case .nada, .aoVoltar: break
        case .reabrir(let espera):
            guard espera > 0 else { recarregar(); return }
            carregando.startAnimating()
            let tentativa = DispatchWorkItem { [weak self] in self?.recarregar() }
            proximaTentativa = tentativa
            DispatchQueue.main.asyncAfter(deadline: .now() + espera, execute: tentativa)
        case .avisar(let motivo):
            // Se é esta tela que derruba a página, "Tentar de novo" começa pelo início do painel.
            if motivo == Reabertura.caiuDemais { destino = nil; ultima = nil }
            mostrarErro(motivo)
        }
    }

    /// Com um pedido de permissão, o Face ID ou a Central de Controle na frente, o app fica "inativo" mas continua à vista.
    private var naTela: Bool { UIApplication.shared.applicationState != .background }

    /// Tocar num aviso abre o item dele no painel (a conversa, a demanda, a tarefa).
    @objc private func abrirDoAviso() {
        guard isViewLoaded, let caminho = RegistroDeAvisos.shared.consumirPendente(),
              let url = enderecoDoAviso(caminho) else { return }
        reabertura.pediuOutra()
        abrir(url)
    }

    /// Só endereços do próprio painel: um caminho ("/ia?tarefa=1") ou um endereço completo dele.
    func enderecoDoAviso(_ caminho: String) -> URL? {
        if caminho.hasPrefix("/"), let url = URL(string: caminho, relativeTo: politica.painel)?.absoluteURL {
            return politica.ePainel(url) ? url : nil
        }
        guard let url = URL(string: caminho), politica.ePainel(url) else { return nil }
        return url
    }

    @objc private func voltandoAoApp() {
        if reabertura.voltou(comAviso: !erro.isHidden) { recarregar() }
    }

    @objc private func voltouAoApp() {
        if reabertura.voltou(comAviso: !erro.isHidden) { recarregar() } else { lerSessao() }
        abrirTelaNativaPedida()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        abrirTelaNativaPedida()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.contentOffset.x != 0 { scrollView.contentOffset.x = 0 }
    }

    /// O login do painel, para os avisos chegarem a este iPhone e os botões funcionarem com o app fechado.
    private func lerSessao() {
        guard web.url.map(politica.ePainel) == true else { return }
        web.evaluateJavaScript("localStorage.getItem('dc_token')") { valor, erro in
            guard erro == nil else { return }
            RegistroDeAvisos.shared.sessao(valor as? String)
        }
    }

    private func mostrarErro(_ motivo: String) {
        textoDoErro.text = motivo
        carregando.stopAnimating()
        web.isHidden = true
        erro.isHidden = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        carregando.stopAnimating()
        destino = nil
        reabertura.abriu()
        // Página nova: quem estava gravando na anterior não segura mais a tela acesa (DC 5192).
        UIApplication.shared.isIdleTimerDisabled = false
        lerSessao()
        web.esconderBarraDoTeclado()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        seguir(reabertura.falhou(error as NSError, naTela: naTela))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        seguir(reabertura.falhou(error as NSError, naTela: naTela))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if ditado.ativo, let id = ditado.idAtual { ditado.abortar(id: id) }
        UIApplication.shared.isIdleTimerDisabled = false
        seguir(reabertura.caiu(naTela: naTela))
    }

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
        // O iPhone já perguntou uma vez (permissão do app); o painel não pergunta de novo a cada uso (DC 4695).
        decisionHandler(confiavel ? .grant : .deny)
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
