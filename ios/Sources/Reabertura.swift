import Foundation

/// O que fazer quando a página do painel cai ou não abre (DC 5473).
/// O iPhone fecha a página de um app em segundo plano para liberar memória: é normal, e o app só precisa abri-la de novo.
/// Antes, isso mostrava "Confira a internet" toda vez que ele voltava ao app.
struct Reabertura {
    enum Passo: Equatable {
        case nada
        /// O app não está na tela: abre de novo quando ele voltar.
        case aoVoltar
        case reabrir(depois: TimeInterval)
        case avisar(String)
    }

    /// Oscilação curta da rede (Wi-Fi acordando, troca para o 5G): tenta sozinho antes de incomodar.
    static let esperas: [TimeInterval] = [1, 3]
    /// Quedas seguidas com o app aberto, em um minuto, antes de parar de insistir.
    static let quedasPermitidas = 3

    static let semInternet = "O iPhone está sem internet. Quando ela voltar, toque em Tentar de novo."
    static let semResposta = "O Deixa Comigo não respondeu agora. Espere um instante e toque em Tentar de novo."
    static let caiuDemais = "A página do Deixa Comigo fechou várias vezes seguidas. Não é a sua internet. Toque em Tentar de novo."

    private var falhas = 0
    private var quedas: [Date] = []
    private(set) var pendente = false

    /// O iPhone encerrou o processo da página.
    mutating func caiu(naTela: Bool, agora: Date = Date()) -> Passo {
        guard naTela else { pendente = true; return .aoVoltar }
        quedas = quedas.filter { agora.timeIntervalSince($0) < 60 } + [agora]
        return quedas.count <= Self.quedasPermitidas ? .reabrir(depois: 0) : .avisar(Self.caiuDemais)
    }

    /// A página não carregou.
    mutating func falhou(_ erro: NSError, naTela: Bool) -> Passo {
        if Self.naoEFalha(erro) { return .nada }
        guard naTela else { pendente = true; return .aoVoltar }
        falhas += 1
        if falhas <= Self.esperas.count { return .reabrir(depois: Self.esperas[falhas - 1]) }
        return .avisar(Self.motivo(erro))
    }

    /// Página aberta: as próximas falhas contam do zero.
    mutating func abriu() {
        falhas = 0
        pendente = false
    }

    /// Outra página já foi pedida (tocou num aviso): não precisa reabrir a anterior.
    mutating func pediuOutra() { pendente = false }

    /// Ele tocou em "Tentar de novo".
    mutating func recomecar() { self = Reabertura() }

    /// Voltou ao app: diz se é preciso abrir a página de novo.
    mutating func voltou(comAviso: Bool) -> Bool {
        guard pendente || comAviso else { return false }
        recomecar()
        return true
    }

    /// Navegação trocada por outra, ou página que virou download: nada deu errado.
    static func naoEFalha(_ erro: NSError) -> Bool {
        (erro.domain == NSURLErrorDomain && erro.code == NSURLErrorCancelled) ||
        (erro.domain == "WebKitErrorDomain" && erro.code == 102)
    }

    static func motivo(_ erro: NSError) -> String {
        let semRede = [NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff]
        return erro.domain == NSURLErrorDomain && semRede.contains(erro.code) ? semInternet : semResposta
    }
}
