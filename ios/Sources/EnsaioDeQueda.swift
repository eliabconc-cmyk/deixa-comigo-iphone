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
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { derrubar(web) }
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
    }
}
#endif
