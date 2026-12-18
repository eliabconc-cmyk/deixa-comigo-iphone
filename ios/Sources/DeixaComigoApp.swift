import SwiftUI

@main
struct DeixaComigoApp: App {
    @UIApplicationDelegateAdaptor(AvisosAppDelegate.self) private var delegado

    var body: some Scene {
        WindowGroup {
            // Só o painel, de ponta a ponta: o menu de baixo é o do próprio Deixa Comigo
            // (IA, WhatsApp, +, Agentes, Mais), que já respeita a borda do iPhone.
            // A barra nativa "Painel | Notificações" saiu (DC 4632). O teclado continua
            // empurrando o painel como antes, porque só a área do contêiner é ignorada.
            Painel().ignoresSafeArea(.container)
        }
    }
}

private struct Painel: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PainelController {
        PainelController()
    }

    func updateUIViewController(_ controller: PainelController, context: Context) {}
}
