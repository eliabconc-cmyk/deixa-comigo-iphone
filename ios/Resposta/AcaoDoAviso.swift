import Foundation

/// Faz o que um botão ou a resposta escrita no aviso pede, sem abrir o app (DC 4632). Usado pelo app (botões do iPhone) e
/// pelo cartão que abre ao segurar (DC 5101). Devolve a frase do erro, ou nil se deu certo.
enum AcaoDoAviso {
    static func pedido(alvo: String, e: Int, s: String, acao: String, texto: String?, sessao: String?) -> URLRequest? {
        guard let base = ApiDC.base else { return nil }
        var r = URLRequest(url: base.appendingPathComponent("v1/notificacoes/acao"), timeoutInterval: 25)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let sessao { r.setValue("Bearer \(sessao)", forHTTPHeaderField: "Authorization") }
        var corpo: [String: Any] = ["alvo": alvo, "e": e, "s": s, "acao": acao]
        if let texto, !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { corpo["texto"] = texto }
        r.httpBody = try? JSONSerialization.data(withJSONObject: corpo)
        return r
    }

    static func fazer(_ acao: AvisoDC.Acao, texto: String?) async -> String? {
        guard let a = acao.assinatura else { return "Este botão não tem mais validade." }
        guard let pedido = pedido(alvo: a.alvo, e: a.e, s: a.s, acao: acao.acao, texto: texto, sessao: ApiDC.sessao()) else {
            return "Não deu certo agora. Abra o Deixa Comigo para resolver."
        }
        do {
            let (dados, resposta) = try await URLSession.shared.data(for: pedido)
            if (resposta as? HTTPURLResponse)?.statusCode == 200 { return nil }
            let json = try? JSONSerialization.jsonObject(with: dados) as? [String: Any]
            let erro = (json?["error"] as? [String: Any])?["message"] as? String ?? json?["message"] as? String
            return erro ?? "Não deu certo agora. Abra o Deixa Comigo para resolver."
        } catch {
            return "Sem internet agora. Abra o Deixa Comigo para resolver."
        }
    }
}

/// O que o cartão diz depois que a resposta saiu.
enum FraseDoFeito {
    static func de(_ acao: AvisoDC.Acao, tipo: String, texto: String?) -> String {
        let daIa = tipo == "ia" || tipo == "agente"
        switch acao.acao {
        case "concluir": return "Concluída"
        case "repetir": return "A IA está tentando de novo"
        case "trabalhar": return "A IA já está resolvendo"
        case "resolvida": return "Marcada como feita"
        case "segurar": return "Segurada. Nada foi enviado"
        case "enviar": return "Resposta enviada"
        case "responder" where !daIa: return "Resposta enviada"
        default:
            let dito = (texto ?? acao.titulo).trimmingCharacters(in: .whitespacesAndNewlines)
            let curto = dito.count > 90 ? String(dito.prefix(88)).trimmingCharacters(in: .whitespaces) + "…" : dito
            return "Você respondeu “\(curto)”. A IA já voltou a trabalhar"
        }
    }
}
