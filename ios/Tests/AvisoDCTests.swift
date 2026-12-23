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

    // MARK: - DC 5101: "Com a imagem" e responder pelo aviso

    private var daIa: [AnyHashable: Any] {
        ["dc": ["tipo": "ia", "anel": "precisa", "conversa": "ia:9", "a": ["alvo": "ia:9:2", "e": 1_900_000_000, "s": "x"],
                "acoes": [["id": "DC_OP0", "t": "Verde", "ac": "opcao:Verde"], ["id": "DC_RESPONDER", "t": "Responder à IA", "ac": "responder", "in": true], ["id": "DC_ABRIR", "t": "Abrir no painel", "ab": true]],
                "ia": ["p": "Clínica Aurora", "st": "Precisa de você", "q": "Branco ou verde?", "f": "  ", "pl": "Escreva para a IA"]]]
    }

    func testCartaoDaIaTemPerguntaRespostasECampo() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: daIa))
        XCTAssertEqual(dc.trabalho?.pergunta, "Branco ou verde?")
        XCTAssertNil(dc.trabalho?.feito, "Texto vazio não vira linha em branco")
        XCTAssertEqual(dc.respostas.map(\.titulo), ["Verde"])
        XCTAssertEqual(dc.escrever?.acao, "responder")
        XCTAssertEqual(dc.botoesDeFora.map(\.title), ["Abrir no painel"], "Embaixo do cartão só fica abrir")
        XCTAssertNil(try XCTUnwrap(AvisoDC(userInfo: exemplo)).trabalho)
    }

    func testAvisoDaIaResolvidoSaiDaTela() {
        XCTAssertTrue(LimpezaDeAvisos.sai(daIa, conversas: ["ia:9"]))
        XCTAssertFalse(LimpezaDeAvisos.sai(daIa, conversas: ["ia:8", "chat:1"]))
        XCTAssertFalse(LimpezaDeAvisos.sai(exemplo, conversas: ["chat:1"]), "A demanda fica até ser resolvida, mesmo com a conversa lida")
    }

    func testRespostaVaiComAssinaturaELogin() throws {
        XCTAssertNil(AcaoDoAviso.pedido(alvo: "a", e: 1, s: "s", acao: "x", texto: nil, sessao: nil)?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(FraseDoFeito.de(try XCTUnwrap(AvisoDC(userInfo: daIa)?.escrever), tipo: "ia", texto: "Verde"), "Você respondeu “Verde”. A IA já voltou a trabalhar")
        XCTAssertEqual(FraseDoFeito.de(try XCTUnwrap(AvisoDC(userInfo: exemplo)?.acao("DC_ENVIAR")), tipo: "demanda", texto: nil), "Resposta enviada")
    }

    func testMiniaturaAceitaImagemEMostraOAltoDaPaginaComprida() throws {
        let formato = UIGraphicsImageRendererFormat(); formato.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 90), format: formato).pngData { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 40, height: 90)) }
        let anexo = try XCTUnwrap(VestirAviso.anexar(png))
        XCTAssertEqual(anexo.type, "public.jpeg")
        XCTAssertNil(VestirAviso.anexar(Data("isto não é imagem".utf8)))
    }

    func testComImagemUsaOFormatoDoIphoneComOsBotoesDoAviso() throws {
        let dc = try XCTUnwrap(AvisoDC(userInfo: daIa))
        let c = CategoriasDC.daImagem(dc)
        XCTAssertTrue(c.identifier.hasPrefix(CategoriasDC.comImagem))
        XCTAssertEqual(c.actions.map(\.title), ["Verde", "Responder à IA", "Abrir no painel"])
        XCTAssertTrue(c.actions[1] is UNTextInputNotificationAction)
        XCTAssertEqual(CategoriasDC.daImagem(dc).identifier, c.identifier, "Os mesmos botões, a mesma categoria")
        XCTAssertFalse(CategoriasDC.comCartao.contains(c.identifier), "Com cartão próprio o iPhone esconderia a miniatura")
    }
}
