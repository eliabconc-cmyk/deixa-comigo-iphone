import UIKit
import SwiftUI
import UserNotifications
import BackgroundTasks
import WidgetKit
import LocalAuthentication
#if canImport(ActivityKit)
import ActivityKit
#endif

/// O app mantém atualizado o que aparece fora dele (DC 4637): o número no ícone (só o que depende de você),
/// os widgets e o trabalho da IA na Dynamic Island e na tela bloqueada.
@MainActor
final class ResumoDoApp {
    static let shared = ResumoDoApp()
    static let tarefaDeFundo = "br.deixacomigo.app.atualizar"
    private var relogio: Timer?
    private var ultimo: PainelIphone?

    /// Chamado ao abrir o app: registra a atualização em segundo plano (tem de ser antes de o app terminar de abrir).
    nonisolated static func registrarFundo() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: tarefaDeFundo, using: nil) { tarefa in
            guard let tarefa = tarefa as? BGAppRefreshTask else { return }
            let trabalho = Task { @MainActor in
                await ResumoDoApp.shared.atualizar()
                tarefa.setTaskCompleted(success: true)
            }
            tarefa.expirationHandler = { trabalho.cancel() }
            ResumoDoApp.agendarFundo()
        }
    }

    nonisolated static func agendarFundo() {
        let pedido = BGAppRefreshTaskRequest(identifier: tarefaDeFundo)
        pedido.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(pedido)
    }

    /// Com o app aberto, atualiza a cada minuto.
    func comecar() {
        relogio?.invalidate()
        relogio = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in await ResumoDoApp.shared.atualizar() }
        }
        Task { await atualizar() }
    }

    func parar() {
        relogio?.invalidate()
        relogio = nil
        Self.agendarFundo()
    }

    func atualizar() async {
        guard let p = try? await ApiDC.painel() else { return }
        let mudou = p != ultimo
        ultimo = p
        if #available(iOS 16.0, *) {
            try? await UNUserNotificationCenter.current().setBadgeCount(p.contador)
        }
        if mudou { WidgetCenter.shared.reloadAllTimelines() }
        if #available(iOS 16.2, *) { await atualizarIlha(p) }
    }

    // MARK: - Dynamic Island e tela bloqueada

    @available(iOS 16.2, *)
    private func atualizarIlha(_ p: PainelIphone) async {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let atuais = Activity<TrabalhoAtributos>.activities
        guard let t = p.trabalhando.itens.first else {
            // Terminou: fica verde alguns minutos e some sozinho.
            for a in atuais {
                var fim = a.content.state
                fim.situacao = "feita"
                fim.agora = "Pronto"
                if fim.total > 0 { fim.feitos = fim.total }
                await a.end(ActivityContent(state: fim, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(5 * 60)))
            }
            return
        }
        let precisaDaConversa = p.precisa.itens.contains { $0.url == t.url }
        let estado = TrabalhoAtributos.ContentState(
            titulo: t.titulo, quem: t.sub ?? "IA trabalhando",
            feitos: t.etapas?.feitos ?? 0, total: t.etapas?.total ?? 0, agora: t.etapas?.agora,
            situacao: precisaDaConversa ? "precisa" : "ia", maisTrabalhos: max(0, p.trabalhando.total - 1))
        let conteudo = ActivityContent(state: estado, staleDate: Date().addingTimeInterval(30 * 60))
        if let a = atuais.first(where: { $0.attributes.url == (t.url ?? "") }) {
            await a.update(conteudo)
            for outra in atuais where outra.id != a.id { await outra.end(nil, dismissalPolicy: .immediate) }
        } else {
            for a in atuais { await a.end(nil, dismissalPolicy: .immediate) }
            _ = try? Activity.request(attributes: TrabalhoAtributos(url: t.url ?? "/ia"), content: conteudo, pushType: nil)
        }
        #endif
    }
}

// MARK: - Face ID (Ajustes do iPhone › Deixa Comigo › Pedir Face ID)

@MainActor
final class Cadeado: ObservableObject {
    static let shared = Cadeado()
    @Published var trancado = false
    @Published var tentando = false
    private var saiuEm: Date?

    var ligado: Bool { UserDefaults.standard.bool(forKey: "dc_faceid") }

    func saiu() {
        guard ligado else { return }
        saiuEm = Date()
        trancado = true
    }

    func voltou() {
        guard ligado else { trancado = false; return }
        // Sai e volta em menos de 30 s (copiar um código, ver uma mensagem): não pede de novo.
        if let saiuEm, Date().timeIntervalSince(saiuEm) < 30, !trancadoDesdeAbertura { trancado = false; return }
        trancado = true
        destrancar()
    }

    private var trancadoDesdeAbertura = true

    func destrancar() {
        guard !tentando else { return }
        let contexto = LAContext()
        var erro: NSError?
        guard contexto.canEvaluatePolicy(.deviceOwnerAuthentication, error: &erro) else { trancado = false; return }
        tentando = true
        contexto.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Abrir o Deixa Comigo") { ok, _ in
            Task { @MainActor in
                self.tentando = false
                if ok { self.trancado = false; self.trancadoDesdeAbertura = false }
            }
        }
    }
}

struct TelaDoCadeado: View {
    @ObservedObject var cadeado: Cadeado
    var body: some View {
        if cadeado.trancado {
            ZStack {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                VStack(spacing: 14) {
                    Image(systemName: "faceid").font(.system(size: 56)).foregroundColor(Color(red: 0.545, green: 0.361, blue: 0.965))
                    Text("Deixa Comigo protegido").font(.headline)
                    Button("Desbloquear") { cadeado.destrancar() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.545, green: 0.361, blue: 0.965))
                }
            }
            .transition(.opacity)
        }
    }
}
