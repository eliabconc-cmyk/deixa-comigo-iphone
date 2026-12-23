import UIKit
import SwiftUI
import WebKit
import UserNotifications
import ObjectiveC

extension Notification.Name {
    /// Um atalho (Siri, Botão de Ação, app Atalhos) pediu uma tela do próprio app: "boleto" ou "lugares" (DC 4695).
    static let abrirTelaNativa = Notification.Name("deixacomigo.abrirTelaNativa")
}

/// Telas do próprio app pedidas de fora (atalho com o app fechado fica guardado até ele abrir).
enum TelaNativa {
    static let chave = "dc.atalho.tela"

    @MainActor
    static func pedir(_ nome: String) {
        UserDefaults.standard.set(nome, forKey: chave)
        NotificationCenter.default.post(name: .abrirTelaNativa, object: nome)
    }
}

/// Segura o controlador sem prendê-lo (o WKUserContentController guarda o tratador com força).
final class PonteFraca: NSObject, WKScriptMessageHandler {
    private weak var alvo: PainelController?
    init(_ alvo: PainelController) { self.alvo = alvo }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // O WebKit entrega na fila principal.
        MainActor.assumeIsolated { alvo?.recebeu(message) }
    }
}

extension PainelController {
    /// Pedido da página: só do quadro principal, na origem do painel, e só o que está na lista.
    func recebeu(_ mensagem: WKScriptMessage) {
        let o = mensagem.frameInfo.securityOrigin
        guard politica.origemConfiavel(protocolo: o.protocol, host: o.host, porta: o.port, quadroPrincipal: mensagem.frameInfo.isMainFrame),
              let pedido = MensagemDoPainel(mensagem.body) else { return }
        switch pedido {
        case .vibrar(let estilo):
            Vibrador.vibrar(estilo)
        case .ajustesAvisos:
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        case .estadoAvisos:
            UNUserNotificationCenter.current().getNotificationSettings { ajustes in
                let estado: String
                switch ajustes.authorizationStatus {
                case .authorized, .ephemeral: estado = "ligado"
                case .provisional: estado = "provisorio"
                case .denied: estado = "negado"
                default: estado = "desligado"
                }
                Task { @MainActor in self.chamarNaPagina("__dcAppResposta", ["tipo": "estadoAvisos", "estado": estado]) }
            }
        case .ditado(let acao, let id, let lingua):
            switch acao {
            case .comecar: ditado.comecar(id: id, lingua: lingua)
            case .parar: ditado.parar(id: id)
            case .abortar: ditado.abortar(id: id)
            }
        case .lerBoleto:
            abrirTelaNativa("boleto")
        case .lugares:
            abrirTelaNativa("lugares")
        case .tela(let acesa):
            UIApplication.shared.isIdleTimerDisabled = acesa
        }
    }

    /// Chama uma função global da página com um objeto JSON (ex.: __dcDitadoNativo, __dcAppResposta).
    func chamarNaPagina(_ funcao: String, _ objeto: [String: Any]) {
        guard isViewLoaded, web.url.map(politica.ePainel) == true, let js = PonteDC.chamada(funcao, objeto) else { return }
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Tela pedida por um atalho com o app fechado ou aberto.
    @objc func abrirTelaNativaPedida() {
        guard let nome = UserDefaults.standard.string(forKey: TelaNativa.chave), view.window != nil else { return }
        UserDefaults.standard.removeObject(forKey: TelaNativa.chave)
        abrirTelaNativa(nome)
    }

    func abrirTelaNativa(_ nome: String) {
        let tela: UIViewController
        switch nome {
        case "boleto":
            tela = UIHostingController(rootView: TelaDoBoleto { [weak self] lancou in
                self?.dismiss(animated: true)
                if lancou { self?.chamarNaPagina("__dcAppResposta", ["tipo": "boleto", "ok": true]) }
            })
        case "lugares":
            tela = UIHostingController(rootView: TelaDosLugares { [weak self] in self?.dismiss(animated: true) })
        default: return
        }
        let mostrar: () -> Void = { [weak self] in self?.present(tela, animated: true) }
        if let aberta = presentedViewController {
            aberta.dismiss(animated: false, completion: mostrar)
        } else {
            mostrar()
        }
    }
}

/// Vibração de verdade (DC 4695): o iPhone ignora navigator.vibrate da página; o painel pede ao app.
@MainActor
enum Vibrador {
    private static let leve = UIImpactFeedbackGenerator(style: .light)
    private static let medio = UIImpactFeedbackGenerator(style: .medium)
    private static let forte = UIImpactFeedbackGenerator(style: .heavy)
    private static let selecao = UISelectionFeedbackGenerator()
    private static let aviso = UINotificationFeedbackGenerator()

    static func vibrar(_ estilo: EstiloDeVibracao) {
        switch estilo {
        case .leve: leve.impactOccurred(); leve.prepare()
        case .medio: medio.impactOccurred(); medio.prepare()
        case .forte: forte.impactOccurred(); forte.prepare()
        case .selecao: selecao.selectionChanged(); selecao.prepare()
        case .sucesso: aviso.notificationOccurred(.success); aviso.prepare()
        case .aviso: aviso.notificationOccurred(.warning); aviso.prepare()
        case .erro: aviso.notificationOccurred(.error); aviso.prepare()
        }
    }
}

extension WKWebView {
    /// Tira a barra de setas e "OK" que o iPhone põe em cima do teclado dentro do app (DC 4695).
    /// A parte da página que recebe o teclado ganha, só neste app, uma versão sem essa barra.
    func esconderBarraDoTeclado() {
        guard let conteudo = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }) else { return }
        let classe: AnyClass = type(of: conteudo)
        let original = NSStringFromClass(classe)
        guard !original.hasSuffix("_SemBarraDC") else { return }
        let nome = original + "_SemBarraDC"
        var semBarra: AnyClass? = NSClassFromString(nome)
        if semBarra == nil, let nova = objc_allocateClassPair(classe, nome, 0) {
            let seletor = #selector(getter: UIResponder.inputAccessoryView)
            let bloco: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            if let metodo = class_getInstanceMethod(UIResponder.self, seletor) {
                class_addMethod(nova, seletor, imp_implementationWithBlock(bloco), method_getTypeEncoding(metodo))
            }
            objc_registerClassPair(nova)
            semBarra = nova
        }
        if let semBarra { object_setClass(conteudo, semBarra) }
    }
}
