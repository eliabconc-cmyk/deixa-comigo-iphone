import SwiftUI
import CoreSpotlight

@main
struct DeixaComigoApp: App {
    @UIApplicationDelegateAdaptor(AvisosAppDelegate.self) private var delegado
    @Environment(\.scenePhase) private var fase
    @StateObject private var cadeado = Cadeado.shared

    init() {
        // Atualização em segundo plano do número do ícone, dos widgets e da ilha (DC 4637).
        ResumoDoApp.registrarFundo()
        // Ilha ao vivo: o servidor começa e muda a Dynamic Island com o app fechado (etapa 2, DC 4637).
        ResumoDoApp.ligarIlhaPorPush()
    }

    var body: some Scene {
        WindowGroup {
            // Só o painel, de ponta a ponta: o menu de baixo é o do próprio Deixa Comigo
            // (IA, WhatsApp, +, Agentes, Mais), que já respeita a borda do iPhone.
            // A barra nativa "Painel | Notificações" saiu (DC 4632). O teclado continua
            // empurrando o painel como antes, porque só a área do contêiner é ignorada.
            ZStack {
                Painel().ignoresSafeArea(.container)
                TelaDoCadeado(cadeado: cadeado)
            }
            // Widgets e botões abrem uma tela do painel por deixacomigo://abrir?url=/caminho (DC 4637).
            .onOpenURL { url in
                if let caminho = EnderecoDC.caminho(de: url) { RegistroDeAvisos.shared.abrir(caminho) }
            }
            // Busca do iPhone (DC 4695): tocar numa conversa, cliente ou projeto abre no painel.
            .onContinueUserActivity(CSSearchableItemActionType) { atividade in
                if let caminho = atividade.userInfo?[CSSearchableItemActivityIdentifier] as? String, caminho.hasPrefix("/") {
                    RegistroDeAvisos.shared.abrir(caminho)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .abrirCaminhoDoAtalho)) { aviso in
                UserDefaults.standard.removeObject(forKey: "dc.atalho.caminho")
                RegistroDeAvisos.shared.abrir(aviso.object as? String ?? "/")
            }
        }
        .onChange(of: fase) { nova in
            switch nova {
            case .active:
                if let caminho = UserDefaults.standard.string(forKey: "dc.atalho.caminho") {
                    UserDefaults.standard.removeObject(forKey: "dc.atalho.caminho")
                    RegistroDeAvisos.shared.abrir(caminho)
                }
                cadeado.voltou()
                ResumoDoApp.shared.comecar()
                IndiceDaBusca.atualizarSePreciso()
            case .background:
                cadeado.saiu()
                ResumoDoApp.shared.parar()
            default: break
            }
        }
    }
}

private struct Painel: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PainelController {
        PainelController()
    }

    func updateUIViewController(_ controller: PainelController, context: Context) {}
}
