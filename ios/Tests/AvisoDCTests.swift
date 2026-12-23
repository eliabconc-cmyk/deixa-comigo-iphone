import XCTest
import UserNotifications
import UIKit

/// DC 4632: avisos do app com a foto da pessoa, o anel da situação, o cartão e os botões que o servidor manda.
final class AvisoDCTests: XCTestCase {
    private let exemplo: [AnyHashable: Any] = [
        "aps": ["alert": ["title": "Ana Paula · Instituto", "body": "Pede: trocar a aula"]],
        "dc": [
            "tipo": "demanda", "url": "/demandas?demanda=7", "anel": "precisa", "conversa": "chat:1",
            "pessoa": ["id": "5581@s.whatsapp.net", "nome": "Ana Paula · Instituto", "foto": "https://api.exemplo/v1/notificacoes/foto/x?e=1&s=y"],
            "midia": "http://inseguro/foto.jpg",
            "a": ["alvo": "demanda:7", "e": 1_900_000_000, "s": "assinatura"],
            "acoes": [
                ["id": "DC_ENVIAR", "t": "Enviar a resposta pronta", "ac": "enviar", "a": ["alvo": "rascunho:3:abc", "e": 1_900_000_001, "s": "outra"]],
                ["id": "DC_RESPONDER", "t": "Responder", "ac": "responder", "in": true],
                ["id": "DC_DEIXA", "t": "Deixa comigo (a IA resolve)", "ac": "trabalhar"],
                ["id": "DC_ABRIR", "t": "Abrir no painel", "ab": true],
                ["id": "", "t": "sem id"]
            ],
            "cartao": ["rp": "O que ela pede", "pd": "Trocar a aula de sábado para 9h", "ps": 2,
                       "dt": [["Prioridade", "Urgente"], ["Empresa", "Instituto"], ["só um"]],
                       "rs": "Combinado, Ana", "mt": "Instituto · WhatsApp · 9:12"]
        ]
    ]

    func testLeOAvisoDoServidor() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: exemplo))
        XCTAssertEqual(dc.anel, .precisa)
        XCTAssertEqual(dc.pessoa?.nome, "Ana Paula · Instituto")
        XCTAssertNotNil(dc.pessoa?.foto)
        XCTAssertNil(dc.midia, "Só endereço https entra no aviso")
        XCTAssertEqual(dc.cartao?.passo, 2)
        XCTAssertEqual(dc.cartao?.passos.count, 4)
        XCTAssertEqual(dc.cartao?.detalhes.count, 2, "Detalhe sem par rótulo/valor fica de fora")
        XCTAssertEqual(dc.cartao?.resposta, "Combinado, Ana")
    }

    func testBotoesNaOrdemComTextoEAbrir() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: exemplo))
        let botoes = dc.botoes
        XCTAssertEqual(botoes.map(\.title), ["Enviar a resposta pronta", "Responder", "Deixa comigo (a IA resolve)", "Abrir no painel"])
        XCTAssertTrue(botoes[1] is UNTextInputNotificationAction)
        XCTAssertTrue(botoes[3].options.contains(.foreground))
        XCTAssertFalse(botoes[2].options.contains(.foreground), "Deixa comigo roda sem abrir o app")
    }

    func testCadaBotaoLevaASuaAssinatura() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: exemplo))
        XCTAssertEqual(dc.acao("DC_ENVIAR")?.assinatura?.alvo, "rascunho:3:abc")
        XCTAssertEqual(dc.acao("DC_RESPONDER")?.assinatura?.alvo, "demanda:7")
        XCTAssertEqual(dc.acao("DC_RESPONDER")?.pedeTexto, true)
    }

    func testAvisoSemCampoDcFicaComoSempre() {
        XCTAssertNil(AvisoDC(userInfo: ["aps": ["alert": "oi"]]))
    }

    func testAnelPassoInvalidoNaoQuebra() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: ["dc": ["anel": "roxo", "cartao": ["pd": "x", "ps": 9]]]))
        XCTAssertNil(dc.anel)
        XCTAssertNil(dc.cartao?.passo)
    }

    func testFotoComAnelEIniciais() {
        let com = Avatar.desenhar(foto: nil, nome: "Ana Paula · Instituto", anel: .precisa, lado: 96)
        XCTAssertEqual(com.size, CGSize(width: 96, height: 96))
        XCTAssertNotNil(com.pngData())
        XCTAssertEqual(Avatar.iniciais("Ana Paula · Instituto"), "AP")
        XCTAssertEqual(Avatar.iniciais("Designer (Duda)"), "DD")
        XCTAssertEqual(Avatar.iniciais("+55 81"), "58")
        XCTAssertEqual(Avatar.iniciais("···"), "DC")
    }

    func testCategoriasComCartaoEChat() {
        let nomes = Set(CategoriasDC.todas.map(\.identifier))
        XCTAssertTrue(nomes.isSuperset(of: ["DC_CHAT", "DC_DEMANDA", "DC_IA", "DC_AGENTE", "DC_RASCUNHO", "DC_GERAL"]))
        let chat = CategoriasDC.todas.first { $0.identifier == "DC_CHAT" }
        XCTAssertEqual(chat?.actions.map(\.identifier), ["DC_RESPONDER", "DC_LIDA", "DC_DEIXA", "DC_SILENCIAR", "DC_ABRIR"])
    }

    func testLimpezaTiraSoAvisoDeConversaLida() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: ["dc": ["tipo": "mensagem", "limpar": ["chat:1", ""]]]))
        XCTAssertEqual(dc.limpar, ["chat:1"])
        let aviso: (String, String) -> [AnyHashable: Any] = { tipo, conversa in ["dc": ["tipo": tipo, "conversa": conversa]] }
        XCTAssertTrue(LimpezaDeAvisos.sai(aviso("mensagem", "chat:1"), conversas: ["chat:1"]))
        XCTAssertFalse(LimpezaDeAvisos.sai(aviso("mensagem", "chat:2"), conversas: ["chat:1"]))
        XCTAssertFalse(LimpezaDeAvisos.sai(aviso("demanda", "chat:1"), conversas: ["chat:1"]), "a demanda fica até ser resolvida")
        XCTAssertFalse(LimpezaDeAvisos.sai([:], conversas: ["chat:1"]))
    }
}
