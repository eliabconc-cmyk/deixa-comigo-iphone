import UIKit
import UserNotifications

/// A situação de uma demanda ou tarefa: vira a cor do anel em volta da foto (DC 4632, opção 1).
enum Situacao: String, CaseIterable {
    case precisa, ok, feita, erro, ia

    var cor: UIColor {
        switch self {
        case .precisa: return UIColor(red: 0.937, green: 0.294, blue: 0.294, alpha: 1)
        case .ok: return UIColor(red: 0.231, green: 0.510, blue: 0.965, alpha: 1)
        case .feita: return UIColor(red: 0.133, green: 0.647, blue: 0.353, alpha: 1)
        case .erro: return UIColor(red: 0.941, green: 0.541, blue: 0.141, alpha: 1)
        case .ia: return UIColor(red: 0.545, green: 0.361, blue: 0.965, alpha: 1)
        }
    }

    var rotulo: String {
        switch self {
        case .precisa: return "Precisa de você"
        case .ok: return "Falta só seu ok"
        case .feita: return "Concluída"
        case .erro: return "Parou com erro"
        case .ia: return "IA trabalhando"
        }
    }
}

/// O que o servidor manda no campo "dc" de cada aviso. Tudo é opcional: sem ele, o aviso aparece como sempre.
struct AvisoDC {
    struct Pessoa: Equatable {
        let id: String
        let nome: String
        let foto: URL?
    }

    struct Assinatura: Equatable {
        let alvo: String
        let e: Int
        let s: String
    }

    /// Um botão do aviso. O servidor diz o título, o que ele faz e se pede texto.
    struct Acao: Equatable {
        let id: String
        let titulo: String
        let acao: String
        let pedeTexto: Bool
        let abre: Bool
        let url: String?
        let assinatura: Assinatura?
    }

    struct Cartao: Equatable {
        let rotuloPede: String
        let pede: String
        let passo: Int?
        let passos: [String]
        let detalhes: [[String]]
        let resposta: String?
        let linhas: [[String]]
        let meta: String?
    }

    /// Aviso da IA na forma "Com a imagem" (DC 5101): a pergunta, o que ficou pronto e o texto do campo.
    struct Trabalho: Equatable {
        let projeto: String?
        let situacao: String
        let pergunta: String?
        let feito: String?
        let dica: String
    }

    let tipo: String
    let url: String?
    let anel: Situacao?
    let pessoa: Pessoa?
    let conversa: String?
    let midia: URL?
    let acoes: [Acao]
    let cartao: Cartao?
    let trabalho: Trabalho?
    /// Conversas que ele já leu em outro lugar: os avisos delas saem da tela (DC 5101).
    let limpar: [String]

    static let passosPadrao = ["Chegou", "IA preparou", "Você decide", "Resolvida"]

    init?(userInfo: [AnyHashable: Any]) {
        guard let dc = userInfo["dc"] as? [String: Any] else { return nil }
        tipo = dc["tipo"] as? String ?? "geral"
        url = dc["url"] as? String
        anel = (dc["anel"] as? String).flatMap(Situacao.init(rawValue:))
        conversa = dc["conversa"] as? String
        midia = AvisoDC.endereco(dc["midia"])
        if let p = dc["pessoa"] as? [String: Any], let nome = p["nome"] as? String, !nome.isEmpty {
            pessoa = Pessoa(id: p["id"] as? String ?? nome, nome: nome, foto: AvisoDC.endereco(p["foto"]))
        } else {
            pessoa = nil
        }
        limpar = (dc["limpar"] as? [String] ?? []).filter { !$0.isEmpty }
        let geral = AvisoDC.assinatura(dc["a"])
        acoes = (dc["acoes"] as? [[String: Any]] ?? []).compactMap { a in
            guard let id = a["id"] as? String, !id.isEmpty, let titulo = a["t"] as? String, !titulo.isEmpty else { return nil }
            return Acao(id: id, titulo: titulo, acao: a["ac"] as? String ?? "", pedeTexto: a["in"] as? Bool ?? false,
                        abre: a["ab"] as? Bool ?? false, url: a["url"] as? String,
                        assinatura: AvisoDC.assinatura(a["a"]) ?? geral)
        }
        if let c = dc["cartao"] as? [String: Any], let pede = c["pd"] as? String, !pede.isEmpty {
            let passos = (c["pn"] as? [String]).flatMap { $0.count == 4 ? $0 : nil } ?? AvisoDC.passosPadrao
            let passo = (c["ps"] as? Int).flatMap { (0..<passos.count).contains($0) ? $0 : nil }
            cartao = Cartao(rotuloPede: c["rp"] as? String ?? "O que pede", pede: pede, passo: passo, passos: passos,
                            detalhes: (c["dt"] as? [[String]] ?? []).filter { $0.count == 2 }.prefix(4).map { $0 },
                            resposta: (c["rs"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                            linhas: (c["ln"] as? [[String]] ?? []).filter { $0.count == 2 }.prefix(4).map { $0 },
                            meta: c["mt"] as? String)
        } else {
            cartao = nil
        }
        let situacaoDoAnel = anel?.rotulo ?? ""
        if let i = dc["ia"] as? [String: Any] {
            trabalho = Trabalho(projeto: AvisoDC.texto(i["p"]), situacao: AvisoDC.texto(i["st"]) ?? situacaoDoAnel,
                                pergunta: AvisoDC.texto(i["q"]), feito: AvisoDC.texto(i["f"]),
                                dica: AvisoDC.texto(i["pl"]) ?? "Escreva para a IA")
        } else {
            trabalho = nil
        }
    }

    private static func texto(_ valor: Any?) -> String? {
        guard let t = valor as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return t
    }

    private static func endereco(_ valor: Any?) -> URL? {
        guard let texto = valor as? String, let url = URL(string: texto), url.scheme == "https" else { return nil }
        return url
    }

    private static func assinatura(_ valor: Any?) -> Assinatura? {
        guard let a = valor as? [String: Any], let alvo = a["alvo"] as? String, let s = a["s"] as? String else { return nil }
        guard let e = (a["e"] as? Int) ?? (a["e"] as? NSNumber)?.intValue else { return nil }
        return Assinatura(alvo: alvo, e: e, s: s)
    }

    /// Os botões que aparecem ao segurar o aviso, na ordem do servidor.
    var botoes: [UNNotificationAction] {
        let temOk = acoes.contains { $0.acao == "concluir" }
        return acoes.prefix(6).map { a in
            let icone = Self.icone(a).map(UNNotificationActionIcon.init(systemImageName:))
            if a.pedeTexto {
                // Com "Está ok" ao lado, escrever é pedir um ajuste.
                return UNTextInputNotificationAction(identifier: a.id, title: temOk ? "Pedir ajuste" : a.titulo, options: [], icon: icone,
                                                     textInputButtonTitle: "Enviar", textInputPlaceholder: trabalho?.dica ?? "Escreva aqui")
            }
            return UNNotificationAction(identifier: a.id, title: a.titulo, options: a.abre ? [.foreground] : [], icon: icone)
        }
    }

    private static func icone(_ a: Acao) -> String? {
        if a.abre { return "arrow.up.forward.app" }
        switch a.acao {
        case "responder": return "arrowshape.turn.up.left"
        case "concluir", "resolvida": return "checkmark"
        case "enviar": return "paperplane"
        case "trabalhar": return "sparkles"
        case "repetir": return "arrow.clockwise"
        case "lida": return "envelope.open"
        case "silenciar": return "bell.slash"
        default: return nil
        }
    }

    func acao(_ id: String) -> Acao? { acoes.first { $0.id == id } }

    /// Dentro do cartão: as respostas de um toque e o campo de escrever (DC 5101). Embaixo dele, só "Abrir no painel".
    var respostas: [Acao] { Array(acoes.filter { !$0.pedeTexto && !$0.abre && $0.assinatura != nil }.prefix(4)) }
    var escrever: Acao? { acoes.first { $0.pedeTexto && $0.assinatura != nil } }
    var botoesDeFora: [UNNotificationAction] { botoes.filter { $0.options.contains(.foreground) } }
}

/// As categorias fixas. Nas que têm cartão, os botões de cada aviso vêm do próprio aviso (CartaoController).
enum CategoriasDC {
    static let comCartao = ["DC_DEMANDA", "DC_IA", "DC_AGENTE", "DC_RASCUNHO"]

    /// Aviso com imagem: o iPhone só mostra a miniatura quando o aviso não tem cartão próprio (visto no ensaio, DC 5101). Ele vai
    /// então no formato do sistema, com a foto grande ao segurar e os botões daquele aviso, guardados numa categoria só dele.
    static let comImagem = "DC_IMG_"

    static func daImagem(_ dc: AvisoDC) -> UNNotificationCategory {
        var soma: UInt64 = 5381
        for c in dc.botoes.map({ "\($0.identifier)|\($0.title)" }).joined(separator: "\n").utf8 { soma = soma &* 33 &+ UInt64(c) }
        return UNNotificationCategory(identifier: comImagem + String(soma, radix: 36), actions: dc.botoes, intentIdentifiers: [], options: [])
    }

    /// Registra sem perder as categorias de avisos já recebidos ou a caminho (senão eles ficariam sem botões).
    static func registrar(_ nova: UNNotificationCategory? = nil) async {
        let centro = UNUserNotificationCenter.current()
        var guardadas = await centro.notificationCategories().filter { $0.identifier.hasPrefix(comImagem) && $0.identifier != nova?.identifier }
        if guardadas.count > 40 {
            let naTela = Set(await centro.deliveredNotifications().map(\.request.content.categoryIdentifier))
            guardadas = guardadas.filter { naTela.contains($0.identifier) }
        }
        centro.setNotificationCategories(todas.union(guardadas).union(nova.map { [$0] } ?? []))
        // Ler de volta garante que o iPhone já gravou antes de o aviso aparecer.
        _ = await centro.notificationCategories()
    }

    static var todas: Set<UNNotificationCategory> {
        let responder = UNTextInputNotificationAction(identifier: "DC_RESPONDER", title: "Responder", options: [],
                                                      textInputButtonTitle: "Enviar", textInputPlaceholder: "Escreva aqui")
        let deixa = UNNotificationAction(identifier: "DC_DEIXA", title: "Deixa comigo (a IA resolve)", options: [])
        let abrir = UNNotificationAction(identifier: "DC_ABRIR", title: "Abrir no painel", options: [.foreground])
        // Marcar como lida e silenciar sem abrir o app (DC 5101). A ordem é a mesma que o servidor manda.
        let lida = UNNotificationAction(identifier: "DC_LIDA", title: "Marcar como lida", options: [])
        let silenciar = UNNotificationAction(identifier: "DC_SILENCIAR", title: "Silenciar por 8 horas", options: [])
        let chat = UNNotificationCategory(identifier: "DC_CHAT", actions: [responder, lida, deixa, silenciar, abrir], intentIdentifiers: [], options: [])
        let resto = (comCartao + ["DC_GERAL"]).map {
            UNNotificationCategory(identifier: $0, actions: [abrir], intentIdentifiers: [], options: [])
        }
        return Set([chat] + resto)
    }
}

/// Tira da Central de Notificações os avisos das conversas já lidas no computador ou no próprio WhatsApp (DC 5101).
/// Só mensagem, ligação e aviso de grupo: a demanda e o pedido da IA continuam até serem resolvidos.
enum LimpezaDeAvisos {
    static let tipos: Set<String> = ["mensagem", "chamada", "grupo"]
    /// Conversa da IA respondida ou resolvida em outro lugar: o servidor pede pelo nome dela ("ia:12", "agente:designer").
    static let daIa: Set<String> = ["ia", "agente"]

    static func sai(_ userInfo: [AnyHashable: Any], conversas: Set<String>) -> Bool {
        guard let dc = AvisoDC(userInfo: userInfo), let conversa = dc.conversa, conversas.contains(conversa) else { return false }
        return tipos.contains(dc.tipo) || daIa.contains(dc.tipo) && (conversa.hasPrefix("ia:") || conversa.hasPrefix("agente:"))
    }

    static func tirar(_ conversas: [String]) async {
        guard !conversas.isEmpty else { return }
        let centro = UNUserNotificationCenter.current()
        let alvo = Set(conversas)
        let ids = await centro.deliveredNotifications()
            .filter { sai($0.request.content.userInfo, conversas: alvo) }
            .map(\.request.identifier)
        if !ids.isEmpty { centro.removeDeliveredNotifications(withIdentifiers: ids) }
    }
}

/// A foto da pessoa (ou a carinha do agente) com o anel colorido da situação.
/// Sem foto, as iniciais num círculo, como o painel faz.
enum Avatar {
    static func desenhar(foto: UIImage?, nome: String, anel: Situacao?, lado: CGFloat = 192) -> UIImage {
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        formato.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado), format: formato).image { ctx in
            let todo = CGRect(x: 0, y: 0, width: lado, height: lado)
            var dentro = todo
            if let anel {
                let grossura = lado * 0.06
                let aro = todo.insetBy(dx: grossura / 2, dy: grossura / 2)
                anel.cor.setStroke()
                let caminho = UIBezierPath(ovalIn: aro)
                caminho.lineWidth = grossura
                caminho.stroke()
                dentro = todo.insetBy(dx: lado * 0.13, dy: lado * 0.13)
            }
            ctx.cgContext.saveGState()
            UIBezierPath(ovalIn: dentro).addClip()
            if let foto {
                let escala = max(dentro.width / foto.size.width, dentro.height / foto.size.height)
                let tamanho = CGSize(width: foto.size.width * escala, height: foto.size.height * escala)
                foto.draw(in: CGRect(x: dentro.midX - tamanho.width / 2, y: dentro.midY - tamanho.height / 2,
                                     width: tamanho.width, height: tamanho.height))
            } else {
                corDoNome(nome).setFill()
                UIRectFill(dentro)
                let texto = iniciais(nome) as NSString
                let fonte = UIFont.systemFont(ofSize: dentro.width * 0.38, weight: .semibold)
                let atributos: [NSAttributedString.Key: Any] = [.font: fonte, .foregroundColor: UIColor.white]
                let medida = texto.size(withAttributes: atributos)
                texto.draw(at: CGPoint(x: dentro.midX - medida.width / 2, y: dentro.midY - medida.height / 2), withAttributes: atributos)
            }
            ctx.cgContext.restoreGState()
        }
    }

    static func iniciais(_ nome: String) -> String {
        let partes = nome.split(separator: "·").first.map(String.init) ?? nome
        let palavras = partes.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { !$0.isEmpty }
        let letras = palavras.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letras.isEmpty ? "DC" : letras.joined()
    }

    private static func corDoNome(_ nome: String) -> UIColor {
        let paleta: [UIColor] = [
            UIColor(red: 0.35, green: 0.40, blue: 0.55, alpha: 1), UIColor(red: 0.45, green: 0.36, blue: 0.55, alpha: 1),
            UIColor(red: 0.30, green: 0.48, blue: 0.47, alpha: 1), UIColor(red: 0.55, green: 0.42, blue: 0.32, alpha: 1),
        ]
        let soma = nome.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return paleta[soma % paleta.count]
    }
}

/// Baixa uma imagem curta para o aviso (foto, carinha, foto que mandaram). Sem sessão: só endereços assinados.
enum Baixar {
    static func dados(_ url: URL?, limite: TimeInterval = 8) async -> Data? {
        guard let url else { return nil }
        var pedido = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: limite)
        pedido.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (dados, resposta) = try? await URLSession.shared.data(for: pedido),
              (resposta as? HTTPURLResponse)?.statusCode == 200, dados.count < 8_000_000 else { return nil }
        return dados
    }

    static func imagem(_ url: URL?) async -> UIImage? {
        await dados(url).flatMap(UIImage.init(data:))
    }
}
