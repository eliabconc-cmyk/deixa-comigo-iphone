import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

/// Busca do iPhone (DC 4695): puxar a tela de início, digitar "Rodrigo" e abrir a conversa direto no painel.
/// O app põe no índice do iPhone só o nome e o caminho de cada conversa, cliente e projeto (nada do conteúdo),
/// renova ao abrir (no máximo a cada 6 h) e apaga tudo quando sai da conta.
struct ItemDaBusca: Codable, Equatable {
    var id: String
    var tipo: String
    var titulo: String
    var subtitulo: String?
    var caminho: String
}

struct RespostaDaBusca: Codable { var itens: [ItemDaBusca] }

enum IndiceDaBusca {
    static let dominio = "br.deixacomigo.busca"
    private static let chave = "dc.busca.em"
    private static let intervalo: TimeInterval = 6 * 3600
    private static var rodando = false

    /// O item do índice: o caminho do painel é o identificador (é o que o toque abre).
    static func itemDoIndice(_ i: ItemDaBusca) -> CSSearchableItem? {
        guard i.caminho.hasPrefix("/"), !i.titulo.isEmpty else { return nil }
        let a = CSSearchableItemAttributeSet(contentType: UTType.content)
        a.title = i.titulo
        a.displayName = i.titulo
        a.contentDescription = i.subtitulo
        let rotulo: String
        switch i.tipo {
        case "conversa": rotulo = "WhatsApp"
        case "cliente": rotulo = "Cliente"
        case "projeto": rotulo = "Projeto"
        default: rotulo = "Deixa Comigo"
        }
        a.keywords = [rotulo, "Deixa Comigo"]
        let item = CSSearchableItem(uniqueIdentifier: i.caminho, domainIdentifier: dominio, attributeSet: a)
        item.expirationDate = Date().addingTimeInterval(30 * 86400)
        return item
    }

    /// Chamado ao abrir o app. `forcar` quando a conta muda.
    static func atualizarSePreciso(forcar: Bool = false) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let ultima = UserDefaults.standard.double(forKey: chave)
        guard forcar || Date().timeIntervalSince1970 - ultima > intervalo else { return }
        DispatchQueue.main.async {
            guard !rodando else { return }
            rodando = true
            Task {
                defer { DispatchQueue.main.async { rodando = false } }
                guard ApiDC.sessao() != nil,
                      let dados = try? await ApiDC.chamar("v1/app/iphone/busca", tempo: 30),
                      let resposta = try? JSONDecoder().decode(RespostaDaBusca.self, from: dados) else { return }
                let itens = resposta.itens.compactMap(itemDoIndice)
                let indice = CSSearchableIndex.default()
                do {
                    try await indice.deleteSearchableItems(withDomainIdentifiers: [dominio])
                    try await indice.indexSearchableItems(itens)
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: chave)
                } catch {
                    NSLog("[busca] o iPhone não aceitou o índice: %@", error.localizedDescription)
                }
            }
        }
    }

    /// Saiu da conta: nada do Deixa Comigo fica na busca do iPhone.
    static func apagarTudo() {
        UserDefaults.standard.removeObject(forKey: chave)
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [dominio]) { _ in }
    }
}
