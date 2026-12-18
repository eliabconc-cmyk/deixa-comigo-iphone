import SwiftUI
import UserNotifications

@MainActor
private final class EstadoDosAvisos: ObservableObject {
    @Published var permissao: UNAuthorizationStatus = .notDetermined
    @Published var conferindo = true
    @Published var ocupado = false
    @Published var resultado: String?
    @Published var falhou = false
    private let avisos = NotificacoesLocais()

    func conferir() async {
        permissao = await avisos.autorizacao()
        conferindo = false
    }

    func testar(som: Bool, previa: Bool) async {
        guard !ocupado else { return }
        ocupado = true
        resultado = nil
        defer { ocupado = false }
        do {
            try await avisos.testar(preferencias: .init(som: som, previa: previa))
            falhou = false
            resultado = "Teste agendado para daqui a 5 segundos. Você pode sair do app ou bloquear a tela para conferir."
        } catch {
            falhou = true
            resultado = error.localizedDescription
        }
        await conferir()
    }
}

struct NotificacoesView: View {
    @Environment(\.scenePhase) private var fase
    @StateObject private var estado = EstadoDosAvisos()
    @AppStorage("dc.avisos.teste.som") private var som = true
    @AppStorage("dc.avisos.teste.previa") private var previa = true

    private var textoDaPermissao: String {
        if estado.conferindo { return "Conferindo permissão…" }
        switch estado.permissao {
        case .notDetermined: return "Ainda não ativadas neste app"
        case .denied: return "Desativadas nos Ajustes do iPhone"
        case .authorized: return "Permitidas pelo iPhone"
        case .provisional, .ephemeral: return "Permitidas com limitações pelo iPhone"
        @unknown default: return "Confira a permissão nos Ajustes"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Notificações do próprio aplicativo", systemImage: "bell.badge")
                    Text(textoDaPermissao)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("avisos.permissao")
                    Button("Abrir Ajustes do iPhone") {
                        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    }
                } header: { Text("Neste iPhone") }

                Section {
                    Toggle("Som no teste", isOn: $som)
                        .accessibilityIdentifier("avisos.som")
                    Toggle("Mostrar texto no aviso", isOn: $previa)
                        .accessibilityIdentifier("avisos.previa")
                    Button {
                        Task { await estado.testar(som: som, previa: previa) }
                    } label: {
                        Label(estado.ocupado ? "Agendando…" : "Enviar teste em 5 segundos", systemImage: "paperplane")
                    }
                    .accessibilityIdentifier("avisos.testar")
                    .disabled(estado.ocupado || estado.conferindo)
                    if let resultado = estado.resultado {
                        Text(resultado)
                            .foregroundStyle(estado.falhou ? Color.red : Color.secondary)
                            .accessibilityIdentifier("avisos.resultado")
                    }
                } header: { Text("Experimente") }
                  footer: { Text("Ao tocar, o iPhone pedirá permissão se necessário. O som e a exibição também seguem o modo Foco, o silencioso e os Ajustes do iPhone.") }

                Section {
                    Text("Este teste é criado aqui no aplicativo e não usa o Safari. Depois de agendado, pode aparecer mesmo que você saia do app.")
                    Text("Avisos novos de mensagens e tarefas com o app fechado ainda não estão disponíveis nesta versão.")
                } header: { Text("O que está disponível") }
            }
            .navigationTitle("Notificações")
        }
        .task { await estado.conferir() }
        .onChange(of: fase) { nova in
            if nova == .active { Task { await estado.conferir() } }
        }
    }
}
