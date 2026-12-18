import UIKit
import Security
import UserNotifications

/// Liga este iPhone ao servidor para receber avisos com o app fechado.
/// A sessão é a mesma do painel (lida da página depois do login), guardada no Keychain deste app.
final class RegistroDeAvisos {
    static let shared = RegistroDeAvisos()

    private let api = URL(string: Bundle.main.object(forInfoDictionaryKey: "DCAPIURL") as! String)!
    private let fila = DispatchQueue(label: "deixacomigo.registro-avisos")
    private var enviado: String?
    /// Endereço que um toque no aviso pediu antes de o painel estar pronto.
    private(set) var pendente: String?

    private var aparelhoHex: String? {
        get { UserDefaults.standard.string(forKey: "dc.apns.token") }
        set { UserDefaults.standard.set(newValue, forKey: "dc.apns.token") }
    }

    func aparelho(_ token: Data) {
        aparelhoHex = token.map { String(format: "%02x", $0) }.joined()
        enviar()
    }

    func registrarFalha(_ erro: Error) {
        NSLog("[avisos] o iOS não deu o endereço de avisos: %@", erro.localizedDescription)
    }

    /// Chamado pelo painel a cada página carregada, com o login dele (ou nil, fora da conta).
    func sessao(_ token: String?) {
        let atual = Keychain.ler()
        let novo = token.flatMap { $0.isEmpty ? nil : $0 }
        if novo != atual {
            if let novo { Keychain.gravar(novo) } else { Keychain.apagar() }
            enviado = nil
            // Busca do iPhone (DC 4695): conta nova reindexa; saiu da conta, nada fica na busca.
            if novo == nil { IndiceDaBusca.apagarTudo() } else { IndiceDaBusca.atualizarSePreciso(forcar: true) }
        }
        enviar()
    }

    private func enviar() {
        fila.async { [self] in
            guard let aparelho = aparelhoHex, let sessao = Keychain.ler() else { return }
            let chave = aparelho + "|" + sessao
            guard enviado != chave else { return }
            enviado = chave
            var pedido = URLRequest(url: api.appendingPathComponent("v1/notificacoes/apns"))
            pedido.httpMethod = "POST"
            pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
            pedido.setValue("Bearer \(sessao)", forHTTPHeaderField: "Authorization")
            let versao = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            #if DEBUG
            let ambiente = "desenvolvimento"
            #else
            let ambiente = "producao"
            #endif
            pedido.httpBody = try? JSONSerialization.data(withJSONObject: [
                "token": aparelho, "nome": UIDevice.current.model, "versao": versao, "ambiente": ambiente
            ])
            URLSession.shared.dataTask(with: pedido) { [self] _, resposta, _ in
                if (resposta as? HTTPURLResponse)?.statusCode != 200 { fila.async { self.enviado = nil } }
            }.resume()
        }
    }

    // MARK: - O que o toque no aviso pede

    func abrir(_ endereco: String?) {
        DispatchQueue.main.async {
            self.pendente = endereco ?? "/"
            NotificationCenter.default.post(name: .abrirEnderecoDoAviso, object: nil)
        }
    }

    func consumirPendente() -> String? {
        defer { pendente = nil }
        return pendente
    }

    /// Faz o que o botão pede, sem abrir o app. Devolve a frase do erro, ou nil se deu certo.
    func fazer(_ acao: AvisoDC.Acao, texto: String?) async -> String? {
        guard let assinatura = acao.assinatura else { return "Este botão não tem mais validade." }
        var pedido = URLRequest(url: api.appendingPathComponent("v1/notificacoes/acao"), timeoutInterval: 25)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let sessao = Keychain.ler() { pedido.setValue("Bearer \(sessao)", forHTTPHeaderField: "Authorization") }
        var corpo: [String: Any] = ["alvo": assinatura.alvo, "e": assinatura.e, "s": assinatura.s, "acao": acao.acao]
        if let texto, !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { corpo["texto"] = texto }
        pedido.httpBody = try? JSONSerialization.data(withJSONObject: corpo)
        do {
            let (dados, resposta) = try await URLSession.shared.data(for: pedido)
            let codigo = (resposta as? HTTPURLResponse)?.statusCode ?? 0
            if codigo == 200 { return nil }
            let json = try? JSONSerialization.jsonObject(with: dados) as? [String: Any]
            let erro = (json?["error"] as? [String: Any])?["message"] as? String ?? json?["message"] as? String
            return erro ?? "Não deu certo agora. Abra o Deixa Comigo para resolver."
        } catch {
            return "Sem internet agora. Abra o Deixa Comigo para resolver."
        }
    }

    func avisarFalha(_ frase: String, titulo: String, url: String?) {
        let c = UNMutableNotificationContent()
        c.title = titulo.isEmpty ? "Deixa Comigo" : titulo
        c.body = frase
        c.categoryIdentifier = "DC_GERAL"
        c.userInfo = ["dc": ["tipo": "geral", "url": url ?? "/"]]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

/// O login do painel guardado só neste aparelho, para os botões funcionarem com o app fechado.
enum Keychain {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "br.deixacomigo.app.sessao",
        kSecAttrAccount as String: "painel"
    ]

    static func ler() -> String? {
        var busca = base
        busca[kSecReturnData as String] = true
        busca[kSecMatchLimit as String] = kSecMatchLimitOne
        var saida: AnyObject?
        guard SecItemCopyMatching(busca as CFDictionary, &saida) == errSecSuccess, let dados = saida as? Data else { return nil }
        return String(data: dados, encoding: .utf8)
    }

    static func gravar(_ valor: String) {
        apagar()
        var item = base
        item[kSecValueData as String] = Data(valor.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func apagar() {
        SecItemDelete(base as CFDictionary)
    }
}
