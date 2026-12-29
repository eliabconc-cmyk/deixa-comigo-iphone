import Foundation
import Security

/// Ligação com o painel usada pelo app, pela folha de Compartilhar, pelos widgets e pelos atalhos (DC 4637).
/// A sessão é a mesma do painel: o app guarda no Keychain e as extensões leem pelo mesmo grupo.
enum ApiDC {
    static var base: URL? {
        guard let texto = Bundle.main.object(forInfoDictionaryKey: "DCAPIURL") as? String else { return nil }
        return URL(string: texto)
    }

    static var painelURL: URL {
        let texto = Bundle.main.object(forInfoDictionaryKey: "DCPanelURL") as? String ?? "https://deixa-comigo-eliab.vercel.app"
        return URL(string: texto)!
    }

    enum Falha: LocalizedError {
        case semLogin, semInternet, servidor(String)
        var errorDescription: String? {
            switch self {
            case .semLogin: return "Abra o Deixa Comigo e entre na sua conta uma vez para isso funcionar."
            case .semInternet: return "Sem internet agora. Tente de novo em instantes."
            case .servidor(let frase): return frase
            }
        }
    }

    // MARK: - Sessão (só leitura: quem grava é o app, a cada página do painel)

    static func sessao() -> String? {
        var busca: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "br.deixacomigo.app.sessao",
            kSecAttrAccount as String: "painel",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var saida: AnyObject?
        var estado = SecItemCopyMatching(busca as CFDictionary, &saida)
        if estado != errSecSuccess, let grupo = grupoDoKeychain {
            busca[kSecAttrAccessGroup as String] = grupo
            estado = SecItemCopyMatching(busca as CFDictionary, &saida)
        }
        guard estado == errSecSuccess, let dados = saida as? Data else { return nil }
        let texto = String(data: dados, encoding: .utf8)
        return texto?.isEmpty == false ? texto : nil
    }

    /// O grupo do Keychain do app (EQUIPE.br.deixacomigo.app), lido das permissões assinadas.
    static var grupoDoKeychain: String? {
        guard let prefixo = Bundle.main.object(forInfoDictionaryKey: "DCAppIdentifierPrefix") as? String,
              !prefixo.isEmpty, !prefixo.hasPrefix("$") else { return nil }
        return prefixo + "br.deixacomigo.app"
    }

    // MARK: - Chamadas

    static func pedido(_ caminho: String, metodo: String = "GET", corpo: [String: Any]? = nil,
                       tempo: TimeInterval = 25) throws -> URLRequest {
        guard let base, let sessao = sessao() else { throw Falha.semLogin }
        var r = URLRequest(url: URL(string: caminho, relativeTo: base)!.absoluteURL, timeoutInterval: tempo)
        r.httpMethod = metodo
        r.setValue("Bearer \(sessao)", forHTTPHeaderField: "Authorization")
        if let corpo {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: corpo)
        }
        return r
    }

    static func chamar(_ caminho: String, metodo: String = "GET", corpo: [String: Any]? = nil,
                       tempo: TimeInterval = 25) async throws -> Data {
        let r = try pedido(caminho, metodo: metodo, corpo: corpo, tempo: tempo)
        let par: (Data, URLResponse)
        do { par = try await URLSession.shared.data(for: r) } catch { throw Falha.semInternet }
        let (dados, resposta) = par
        let codigo = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        if codigo == 401 { throw Falha.semLogin }
        guard (200..<300).contains(codigo) else {
            let json = try? JSONSerialization.jsonObject(with: dados) as? [String: Any]
            let frase = (json?["error"] as? [String: Any])?["message"] as? String ?? json?["message"] as? String
            throw Falha.servidor(frase ?? "O Deixa Comigo não respondeu agora (\(codigo)).")
        }
        return dados
    }

    // MARK: - O que o app mostra fora dele

    static func painel() async throws -> PainelIphone {
        let dados = try await chamar("v1/app/iphone/painel", tempo: 20)
        return try JSONDecoder().decode(PainelIphone.self, from: dados)
    }

    /// Cria uma conversa da IA com o pedido (e os anexos já enviados). Devolve o número da conversa.
    @discardableResult
    static func criarPedido(_ texto: String, anexos: [String] = [], projeto: String? = nil, rodar: Bool = true) async throws -> Int {
        var corpo: [String: Any] = [
            "selecaoModelo": "automatica", "pedido": texto, "modo": "editar", "anexos": anexos,
            "rodar": rodar, "idEnvio": "ios-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(24)),
        ]
        if let projeto { corpo["projeto"] = projeto; corpo["pastaEscolhida"] = true }
        let dados = try await chamar("v1/ia/tarefas", metodo: "POST", corpo: corpo, tempo: 40)
        let json = try JSONSerialization.jsonObject(with: dados) as? [String: Any]
        return (json?["tarefa"] as? [String: Any])?["id"] as? Int ?? 0
    }

    /// Manda mais uma mensagem numa conversa da IA que já existe.
    static func continuar(_ tarefa: Int, texto: String, anexos: [String] = []) async throws {
        _ = try await chamar("v1/ia/tarefas/\(tarefa)/mensagem", metodo: "POST",
                             corpo: ["texto": texto, "pedido": texto, "anexos": anexos], tempo: 40)
    }

    /// Imagem (até ~4 MB depois de reduzida) ou arquivo (PDF, vídeo curto, documento). Devolve o id do anexo.
    static func enviarAnexo(_ dados: Data, nome: String, imagem: Bool) async throws -> String {
        let caminho = imagem ? "v1/ia/anexos" : "v1/ia/arquivos"
        let resposta = try await chamar(caminho, metodo: "POST",
                                        corpo: ["dados": dados.base64EncodedString(), "nome": nome], tempo: 120)
        let json = try JSONSerialization.jsonObject(with: resposta) as? [String: Any]
        guard let id = (json?["anexo"] as? [String: Any])?["id"] as? String else {
            throw Falha.servidor("O arquivo não foi aceito pelo Deixa Comigo.")
        }
        return id
    }

    /// As conversas da IA mais recentes, para "Continuar conversa".
    static func conversasRecentes() async throws -> [ConversaCurta] {
        let dados = try await chamar("v1/ia/tarefas", tempo: 20)
        let lista = try JSONDecoder().decode(ListaDeConversas.self, from: dados)
        return Array(lista.tarefas.sorted { ($0.atualizadaEm ?? "") > ($1.atualizadaEm ?? "") }.prefix(12))
    }
}

// MARK: - Modelos do painel do iPhone (GET /v1/app/iphone/painel)

struct PainelIphone: Codable, Hashable {
    struct Item: Codable, Hashable {
        var tipo: String?
        var cor: String?
        var titulo: String
        var sub: String?
        var foto: String?
        var url: String?
        var desde: String?
    }
    struct Etapas: Codable, Hashable { var feitos: Int; var total: Int; var agora: String? }
    struct Trabalho: Codable, Hashable {
        var titulo: String
        var sub: String?
        var foto: String?
        var url: String?
        var etapas: Etapas?
        var desde: String?
        var naFila: Bool?
    }
    struct Proximo: Codable, Hashable { var quando: String; var titulo: String; var sub: String?; var url: String? }
    struct Hoje: Codable, Hashable { var feitas: Int; var comVoce: Int; var naIa: Int; var erro: Int; var proximos: [Proximo] }
    struct Lista<T: Codable & Hashable>: Codable, Hashable { var total: Int; var itens: [T] }
    struct Projeto: Codable, Hashable { var pasta: String; var nome: String }
    /// Meu dia (DC 5557): tarefas dele e hábitos de hoje. Opcional: servidor antigo não manda e os outros widgets seguem.
    struct Dia: Codable, Hashable {
        struct Conta: Codable, Hashable { var total: Int; var feitos: Int }
        struct Tarefa: Codable, Hashable { var id: Int; var titulo: String; var hora: String?; var atrasada: Bool; var prioridade: Int }
        struct Habito: Codable, Hashable { var id: Int; var nome: String; var emoji: String?; var cor: String?; var feito: Bool; var parte: Double; var texto: String }
        var conta: Conta
        var tarefas: [Tarefa]
        var habitos: [Habito]
    }

    var em: String
    var contador: Int
    var precisa: Lista<Item>
    var trabalhando: Lista<Trabalho>
    var hoje: Hoje
    var projetos: [Projeto]
    var dia: Dia? = nil

    static let exemplo = PainelIphone(
        em: "", contador: 3,
        precisa: Lista(total: 3, itens: [
            Item(tipo: "conversa", cor: "precisa", titulo: "Ana Paula", sub: "Trocar a aula de sábado", foto: nil, url: "/"),
            Item(tipo: "ia", cor: "ok", titulo: "Página de vendas", sub: "Falta só seu ok", foto: nil, url: "/ia"),
            Item(tipo: "demanda", cor: "precisa", titulo: "Contrato até amanhã", sub: "Marina", foto: nil, url: "/demandas"),
        ]),
        trabalhando: Lista(total: 2, itens: [
            Trabalho(titulo: "Página de vendas", sub: "Designer (Duda)", foto: nil, url: "/ia", etapas: Etapas(feitos: 4, total: 7, agora: "Montando a página")),
            Trabalho(titulo: "Pesquisa de concorrentes", sub: "Pesquisador (Pedro)", foto: nil, url: "/ia", etapas: Etapas(feitos: 2, total: 5, agora: nil)),
        ]),
        hoje: Hoje(feitas: 9, comVoce: 3, naIa: 2, erro: 0, proximos: [
            Proximo(quando: "", titulo: "Reunião com o Instituto", sub: "Ana Paula", url: "/"),
        ]),
        projetos: [],
        dia: Dia(conta: Dia.Conta(total: 7, feitos: 2), tarefas: [
            Dia.Tarefa(id: 1, titulo: "Ligar para o contador", hora: "15:00", atrasada: false, prioridade: 3),
            Dia.Tarefa(id: 2, titulo: "Revisar a proposta", hora: nil, atrasada: false, prioridade: 0),
            Dia.Tarefa(id: 3, titulo: "Comprar o presente", hora: nil, atrasada: false, prioridade: 1),
        ], habitos: [
            Dia.Habito(id: 1, nome: "Água", emoji: "💧", cor: "#2f6bff", feito: false, parte: 0.5, texto: "1,5 de 3 L"),
            Dia.Habito(id: 2, nome: "Treino", emoji: "🏋️", cor: "#f4582e", feito: true, parte: 1, texto: "6 dias"),
            Dia.Habito(id: 3, nome: "Ler", emoji: "📖", cor: "#7c5cf0", feito: false, parte: 0, texto: "0 de 20 min"),
        ]))
}

struct ConversaCurta: Codable, Hashable, Identifiable {
    var id: Int
    var titulo: String
    var atualizadaEm: String?
}

struct ListaDeConversas: Codable { var tarefas: [ConversaCurta] }

/// Endereços do app (deixacomigo://abrir?url=/ia) que os widgets e botões usam para abrir uma tela do painel.
enum EnderecoDC {
    static func abrir(_ caminho: String) -> URL {
        var c = URLComponents()
        c.scheme = "deixacomigo"
        c.host = "abrir"
        c.queryItems = [URLQueryItem(name: "url", value: caminho)]
        return c.url!
    }

    /// O caminho do painel pedido por um endereço deixacomigo://, ou nil se não for nosso.
    static func caminho(de url: URL) -> String? {
        guard url.scheme == "deixacomigo" else { return nil }
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let valor = c?.queryItems?.first { $0.name == "url" }?.value ?? "/"
        return valor.hasPrefix("/") ? valor : "/"
    }
}

extension PainelIphone {
    /// O resumo falado pela Siri ("Resumo do Deixa Comigo").
    var fraseDoResumo: String {
        let p = self
        var partes: [String] = []
        switch p.precisa.total {
        case 0: partes.append("Nada esperando por você agora.")
        case 1: partes.append("Uma coisa precisa de você: \(p.precisa.itens.first?.titulo ?? "").")
        default:
            let nomes = p.precisa.itens.prefix(3).map(\.titulo).joined(separator: ", ")
            partes.append("\(p.precisa.total) coisas precisam de você. As primeiras: \(nomes).")
        }
        switch p.trabalhando.total {
        case 0: break
        case 1: partes.append("A IA está trabalhando em \(p.trabalhando.itens.first?.titulo ?? "um pedido").")
        default: partes.append("A IA está trabalhando em \(p.trabalhando.total) pedidos.")
        }
        if p.hoje.feitas > 0 { partes.append("Hoje já foram resolvidas \(p.hoje.feitas).") }
        if p.hoje.erro > 0 { partes.append(p.hoje.erro == 1 ? "Uma parou com erro." : "\(p.hoje.erro) pararam com erro.") }
        return partes.joined(separator: " ")
    }
}
