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
        await ResumoDoApp.mandarEnderecosDaIlha()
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
            if let nova = try? Activity.request(attributes: TrabalhoAtributos(url: t.url ?? "/ia"), content: conteudo, pushType: .token) {
                ResumoDoApp.observar(nova)
            }
        }
        #endif
    }

    // MARK: - Ilha ao vivo pelo servidor (etapa 2, DC 4637)

    /// Liga ao abrir o app (também quando o iOS o acorda em segundo plano): manda ao servidor o endereço para
    /// começar a ilha sozinho (iOS 17.2+) e o de cada ilha aberta, para ela mudar com o app fechado.
    nonisolated static func ligarIlhaPorPush() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        if #available(iOS 17.2, *) {
            Task {
                for await dados in Activity<TrabalhoAtributos>.pushToStartTokenUpdates {
                    guardarEndereco(tipo: "inicio", token: dados, url: nil)
                }
            }
        }
        Task {
            for a in Activity<TrabalhoAtributos>.activities { observar(a) }
            for await a in Activity<TrabalhoAtributos>.activityUpdates { observar(a) }
        }
        #endif
    }

    #if canImport(ActivityKit)
    @available(iOS 16.2, *)
    nonisolated static func observar(_ a: Activity<TrabalhoAtributos>) {
        Task {
            for await dados in a.pushTokenUpdates {
                guardarEndereco(tipo: "atividade", token: dados, url: a.attributes.url)
            }
        }
    }
    #endif

    private nonisolated static let chaveDosEnderecos = "dc.ilha.enderecos"

    nonisolated static func guardarEndereco(tipo: String, token: Data, url: String?) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        var lista = UserDefaults.standard.array(forKey: chaveDosEnderecos) as? [[String: String]] ?? []
        lista.removeAll { $0["token"] == hex || ($0["tipo"] == "inicio" && tipo == "inicio") }
        var item = ["tipo": tipo, "token": hex]
        if let url { item["url"] = url }
        lista.append(item)
        UserDefaults.standard.set(Array(lista.suffix(10)), forKey: chaveDosEnderecos)
        Task { await mandarEnderecosDaIlha() }
    }

    /// Manda os endereços que ainda não chegaram ao servidor (sem login ou sem internet, tenta de novo depois).
    nonisolated static func mandarEnderecosDaIlha() async {
        let lista = UserDefaults.standard.array(forKey: chaveDosEnderecos) as? [[String: String]] ?? []
        guard !lista.isEmpty else { return }
        #if DEBUG
        let ambiente = "desenvolvimento"
        #else
        let ambiente = "producao"
        #endif
        var sobram: [[String: String]] = []
        for item in lista {
            var corpo: [String: Any] = ["tipo": item["tipo"] ?? "", "token": item["token"] ?? "", "ambiente": ambiente]
            if let url = item["url"] { corpo["url"] = url }
            do { _ = try await ApiDC.chamar("v1/app/iphone/ilha", metodo: "POST", corpo: corpo, tempo: 15) }
            catch ApiDC.Falha.servidor(_) { /* recusado: não insiste */ }
            catch { sobram.append(item) }
        }
        let atual = UserDefaults.standard.array(forKey: chaveDosEnderecos) as? [[String: String]] ?? []
        let enviados = Set(lista.compactMap { $0["token"] }).subtracting(sobram.compactMap { $0["token"] })
        UserDefaults.standard.set(atual.filter { !enviados.contains($0["token"] ?? "") }, forKey: chaveDosEnderecos)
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
