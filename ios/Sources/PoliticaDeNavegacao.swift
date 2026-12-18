import Foundation

/// Compara a origem completa: não confia em sufixos, credenciais ou portas diferentes.
struct PoliticaDeNavegacao {
    let painel: URL
    let api: URL

    static func mesmaOrigem(_ url: URL, _ origem: URL) -> Bool {
        url.scheme?.lowercased() == "https" &&
        origem.scheme?.lowercased() == "https" &&
        url.host?.lowercased() == origem.host?.lowercased() &&
        (url.port ?? 443) == (origem.port ?? 443) &&
        url.user == nil && url.password == nil
    }

    func ePainel(_ url: URL) -> Bool { Self.mesmaOrigem(url, painel) }

    /// "https://host" do painel, como o navegador escreve em location.origin (DC 4695).
    var origemDoPainel: String {
        let esquema = painel.scheme?.lowercased() ?? "https"
        let host = painel.host?.lowercased() ?? ""
        if let porta = painel.port, porta != 443 { return "\(esquema)://\(host):\(porta)" }
        return "\(esquema)://\(host)"
    }

    /// A ponte do app só atende o quadro principal do painel, em HTTPS (nunca um sistema dentro de um quadro).
    func origemConfiavel(protocolo: String, host: String, porta: Int, quadroPrincipal: Bool) -> Bool {
        quadroPrincipal && protocolo.lowercased() == "https" && host.lowercased() == painel.host?.lowercased() &&
            (porta == 0 || porta == (painel.port ?? 443))
    }

    func podeBaixar(_ url: URL) -> Bool {
        ePainel(url) || Self.mesmaOrigem(url, api) ||
        (url.scheme == "blob" && URL(string: String(url.absoluteString.dropFirst(5))).map(ePainel) == true)
    }

    func podeAbrirFora(_ url: URL) -> Bool {
        guard url.user == nil, url.password == nil else { return false }
        switch url.scheme?.lowercased() {
        case "https", "http": return url.host != nil
        case "mailto", "tel": return !url.absoluteString.dropFirst((url.scheme?.count ?? 0) + 1).isEmpty
        default: return false
        }
    }

    func permiteSubframe(_ url: URL) -> Bool {
        // Sistemas integrados continuam em iframe, sem receber uma ponte nativa.
        (url.scheme == "https" && url.user == nil && url.password == nil) ||
        url.absoluteString == "about:blank" || (url.scheme == "blob" && podeBaixar(url))
    }

    static func nomeDeArquivo(_ sugerido: String) -> String {
        let nome = (sugerido as NSString).lastPathComponent
            .components(separatedBy: .controlCharacters).joined()
            .replacingOccurrences(of: ":", with: "_")
        return nome.isEmpty || nome == "." || nome == ".." ? "arquivo" : String(nome.prefix(180))
    }
}
