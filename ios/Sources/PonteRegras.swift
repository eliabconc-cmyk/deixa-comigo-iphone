import Foundation

/// Regras puras da ponte entre o painel e o app (DC 4695), sem UIKit, para os testes de unidade.
/// O painel fala com o app por `window.webkit.messageHandlers.dcApp.postMessage(obj)`;
/// o app responde por `window.__dcAppResposta(obj)` e, no ditado, por `window.__dcDitadoNativo(evento)`.
enum PonteDC {
    static let nomeDoCanal = "dcApp"
    static let recursos = ["vibrar", "avisos", "ditado", "boleto", "lugares", "busca", "tela"]

    static var versaoDoApp: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.0"
    }

    /// O final do "user agent": o painel reconhece que está dentro do app (e não no Safari).
    static func nomeNoUserAgent(versao: String = versaoDoApp) -> String {
        "Mobile/15E148 DeixaComigoApp/\(versao)"
    }

    /// Roda antes de qualquer script do painel, só no quadro principal e só na origem do painel.
    static func scriptDeInicio(origem: String, versao: String = versaoDoApp) -> String {
        let lista = recursos.map { "'\($0)'" }.joined(separator: ",")
        let origemJS = origem.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "")
        return """
        (function () {
          if (location.origin !== '\(origemJS)') return;
          window.__dcAppIphone = Object.freeze({ versao: '\(versao)', recursos: Object.freeze([\(lista)]) });
        })();
        """
    }

    /// Chamada de uma função global da página com um objeto JSON (sem montar texto com dados soltos).
    static func chamada(_ funcao: String, _ objeto: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(objeto),
              let dados = try? JSONSerialization.data(withJSONObject: objeto),
              let json = String(data: dados, encoding: .utf8) else { return nil }
        return "window.\(funcao) && window.\(funcao)(\(json));"
    }
}

/// O que a página pediu ao app.
enum MensagemDoPainel: Equatable {
    case vibrar(EstiloDeVibracao)
    case ajustesAvisos
    case estadoAvisos
    case ditado(acao: AcaoDoDitado, id: String, lingua: String)
    case lerBoleto
    case lugares
    /// Gravando ou ditando: a tela não escurece (DC 5192).
    case tela(acesa: Bool)

    enum AcaoDoDitado: String { case comecar, parar, abortar }

    init?(_ corpo: Any) {
        guard let d = corpo as? [String: Any], let tipo = d["tipo"] as? String else { return nil }
        switch tipo {
        case "vibrar": self = .vibrar(EstiloDeVibracao(rawValue: d["estilo"] as? String ?? "") ?? .leve)
        case "ajustesAvisos": self = .ajustesAvisos
        case "estadoAvisos": self = .estadoAvisos
        case "lerBoleto": self = .lerBoleto
        case "lugares": self = .lugares
        case "tela": self = .tela(acesa: d["acesa"] as? Bool ?? false)
        case "ditado":
            guard let acao = AcaoDoDitado(rawValue: d["acao"] as? String ?? "") else { return nil }
            let id: String
            if let texto = d["id"] as? String { id = texto } else if let n = d["id"] as? NSNumber { id = n.stringValue } else { return nil }
            guard !id.isEmpty, id.count <= 80 else { return nil }
            let lingua = (d["lang"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "pt-BR"
            self = .ditado(acao: acao, id: id, lingua: lingua)
        default: return nil
        }
    }
}

enum EstiloDeVibracao: String, CaseIterable {
    case leve, medio, forte, selecao, sucesso, aviso, erro
}

/// Boleto: acha nos números lidos pela câmera (código de barras ou texto) um código de boleto inteiro.
enum CodigoDeBoleto {
    /// 44 = código de barras; 47 = linha digitável de banco; 48 = conta de consumo (começa com 8).
    static func valido(_ numeros: String) -> Bool {
        guard numeros.allSatisfy(\.isNumber) else { return false }
        switch numeros.count {
        case 44, 47: return true
        case 48: return numeros.first == "8"
        default: return false
        }
    }

    /// Do texto reconhecido: junta os números de cada linha (a linha digitável vem com pontos e espaços)
    /// e devolve o primeiro que tem o tamanho de um boleto. Também aceita o texto inteiro de uma vez.
    static func candidato(de texto: String) -> String? {
        let soNumeros: (Substring) -> String = { String($0.filter { $0.isASCII && $0.isNumber }) }
        for linha in texto.split(whereSeparator: \.isNewline) {
            let n = soNumeros(linha)
            if valido(n) { return n }
        }
        let tudo = soNumeros(Substring(texto))
        return valido(tudo) ? tudo : nil
    }
}

/// Ordem dos trechos do ditado (DC 4695). A Apple pode entregar o texto final de um trecho depois de o
/// próximo já ter começado; a página precisa receber um trecho de cada vez, na ordem: o texto do trecho
/// aberto, depois o final dele, depois o próximo. Trechos sem nenhum texto fecham calados.
struct TrechosDoDitado {
    struct Saida: Equatable { var texto: String; var final: Bool }

    private var abertos: [Int] = []
    private var ultimo: [Int: Saida] = [:]
    private var mostrado: [Int: String] = [:]
    private var proximo = 0

    var trechoDaVez: Int? { abertos.first }
    var temAberto: Bool { !abertos.isEmpty }

    /// Abre um trecho novo e devolve o número dele.
    mutating func abrir() -> Int {
        let n = proximo
        proximo += 1
        abertos.append(n)
        return n
    }

    /// Resultado da Apple para um trecho. Devolve o que a página deve receber agora, na ordem.
    mutating func resultado(_ trecho: Int, texto: String, final: Bool) -> [Saida] {
        guard abertos.contains(trecho) else { return [] }
        ultimo[trecho] = Saida(texto: texto, final: final)
        return liberar()
    }

    /// O trecho acabou sem texto final (erro, silêncio ou prazo): fecha com o último texto que teve.
    mutating func fechar(_ trecho: Int) -> [Saida] {
        guard abertos.contains(trecho) else { return [] }
        var s = ultimo[trecho] ?? Saida(texto: "", final: true)
        s.final = true
        ultimo[trecho] = s
        return liberar()
    }

    /// Fecha tudo (parar): cada trecho aberto sai com o último texto, na ordem.
    mutating func fecharTodos() -> [Saida] {
        var saida: [Saida] = []
        for t in abertos { saida += fechar(t) }
        return saida
    }

    private mutating func liberar() -> [Saida] {
        var saida: [Saida] = []
        while let t = abertos.first, let s = ultimo[t] {
            let jaMostrado = mostrado[t]
            if s.final {
                // Fecha o trecho: só manda se houve algum texto (novo ou já mostrado).
                if !s.texto.isEmpty || (jaMostrado?.isEmpty == false) {
                    saida.append(Saida(texto: s.texto.isEmpty ? (jaMostrado ?? "") : s.texto, final: true))
                }
                abertos.removeFirst()
                ultimo[t] = nil
                mostrado[t] = nil
                continue
            }
            if s.texto != jaMostrado && !s.texto.isEmpty {
                saida.append(s)
                mostrado[t] = s.texto
            }
            break
        }
        return saida
    }
}
