#if DEBUG
import UIKit
import WebKit

/// Só na versão de teste (nunca vai no TestFlight): derruba de verdade o processo da página, como o iPhone faz para
/// liberar memória, para o teste de tela conferir que o painel volta sozinho (DC 5473).
/// ENSAIO_QUEDA=fundo derruba depois de sair do app; ENSAIO_QUEDA=aberto derruba uma vez com o app na tela.
enum EnsaioDeQueda {
    private static var vigias: [Any] = []
    private static var feito = false

    static func preparar(_ web: WKWebView) {
        switch ProcessInfo.processInfo.environment["ENSAIO_QUEDA"] {
        case "fundo":
            vigias.append(NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak web] _ in
                // Segura o app acordado o bastante para a queda acontecer mesmo com ele fora da tela.
                var folga = UIBackgroundTaskIdentifier.invalid
                folga = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(folga) }
                derrubar(web)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { UIApplication.shared.endBackgroundTask(folga) }
            })
        case "aberto":
            vigias.append(web.observe(\.isLoading, options: [.new]) { [weak web] pagina, _ in
                guard !feito, !pagina.isLoading, pagina.url != nil else { return }
                feito = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { derrubar(web) }
            })
        default: break
        }
    }

    private static func derrubar(_ web: WKWebView?) {
        let acao = NSSelectorFromString("_killWebContentProcess")
        guard let web, web.responds(to: acao) else { fatalError("O ensaio não conseguiu derrubar a página") }
        web.perform(acao)
        // Marca para o teste saber que a queda aconteceu: sem ela, passar não prova nada.
        let marca = UILabel(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        marca.text = "derrubada"
        marca.accessibilityIdentifier = "ensaio-queda"
        web.superview?.addSubview(marca)
    }
}
#endif
