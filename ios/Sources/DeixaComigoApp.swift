import SwiftUI

@main
struct DeixaComigoApp: App {
    @UIApplicationDelegateAdaptor(AvisosAppDelegate.self) private var delegado
    @State private var aba = 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $aba) {
                Painel().ignoresSafeArea(.container, edges: .top)
                    .tabItem { Label("Painel", systemImage: "bubble.left.and.bubble.right") }
                    .tag(0)
                NotificacoesView()
                    .tabItem { Label("Notificações", systemImage: "bell") }
                    .tag(1)
            }
            .onReceive(NotificationCenter.default.publisher(for: .abrirPainelPeloAviso)) { _ in
                aba = 0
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
