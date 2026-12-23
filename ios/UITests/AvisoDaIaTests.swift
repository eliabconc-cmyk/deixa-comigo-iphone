import XCTest

/// DC 5101: o aviso da IA na tela do iPhone, segurar, escolher uma resposta e escrever outra sem abrir o app.
/// Os textos são inventados e nada sai do simulador: a versão de teste finge a entrega.
final class AvisoDaIaTests: XCTestCase {
    private let tela = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let site = "https://deixa-comigo-eliab.vercel.app"

    override func setUp() { continueAfterFailure = false }

    private func aviso(_ titulo: String, _ corpo: String, id: Int, anel: String, icone: String, imagem: Bool, ia: [String: Any], acoes: [[String: Any]], em: Double) -> [String: Any] {
        let dc: [String: Any] = [
            "tipo": "ia", "url": "/ia?tarefa=\(id)", "anel": anel, "conversa": "ia:\(id)",
            "pessoa": ["id": "ia:\(id)", "nome": titulo, "foto": "\(site)/notificacao/projeto/\(icone).png"],
            "a": ["alvo": "ia:\(id):1", "e": 1_900_000_000, "s": "ensaio"], "acoes": acoes, "ia": ia
        ]
        return ["titulo": titulo, "corpo": corpo, "fio": "ia:\(id)", "dc": dc, "em": em, "imagem": imagem]
    }

    private let abrir: [String: Any] = ["id": "DC_ABRIR", "t": "Abrir no painel", "ab": true]
    private func escrever() -> [String: Any] { ["id": "DC_RESPONDER", "t": "Responder à IA", "ac": "responder", "in": true] }

    private func comecar(_ avisos: [[String: Any]]) throws {
        let app = XCUIApplication()
        app.launchEnvironment["ENSAIO_AVISOS"] = String(data: try JSONSerialization.data(withJSONObject: avisos), encoding: .utf8)
        app.launch()
        let permitir = tela.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow', 'Permitir'}")).firstMatch
        if permitir.waitForExistence(timeout: 12) { permitir.tap() }
        XCUIDevice.shared.press(.home)
    }

    private func foto(_ nome: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = nome
        a.lifetime = .keepAlways
        add(a)
    }

    private func achar(_ texto: String, _ tempo: TimeInterval = 40) -> XCUIElement {
        let e = tela.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'NotificationShortLookView' AND label CONTAINS %@", texto)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: tempo), "O aviso não apareceu: \(texto)")
        return e
    }

    private func item(_ id: String) -> XCUIElement { tela.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testSegurarEscreverEEntregar() throws {
        try comecar([aviso("Site da clínica", "O botão da capa fica branco ou verde?", id: 1, anel: "precisa", icone: "clinica", imagem: true,
                           ia: ["p": "Clínica Aurora", "st": "Precisa de você", "q": "O botão da capa fica branco ou verde?", "f": "A capa nova está montada e a lista de espera funciona.", "pl": "Escreva para a IA"],
                           acoes: [["id": "DC_OP0", "t": "Branco", "ac": "opcao:Branco"], ["id": "DC_OP1", "t": "Verde", "ac": "opcao:Verde"], escrever(), abrir], em: 5)])
        let a = achar("clínica")
        foto("1-aviso-fechado")
        a.press(forDuration: 1.3)
        let campo = item("campo-da-resposta")
        XCTAssertTrue(campo.waitForExistence(timeout: 12), "O cartão não abriu com o campo de resposta")
        Thread.sleep(forTimeInterval: 1.2)
        foto("2-ao-segurar")
        XCTAssertTrue(item("resposta-DC_OP1").exists, "As respostas de um toque precisam estar no cartão")
        campo.tap()
        let escrito = item("resposta-escrita")
        XCTAssertTrue(escrito.waitForExistence(timeout: 8), "O campo não abriu em cima do teclado")
        Thread.sleep(forTimeInterval: 1)
        foto("3-escrevendo")
        escrito.typeText("Verde, igual ao da marca")
        foto("4-escrito")
        item("enviar-resposta").tap()
        let entregue = tela.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Você respondeu'")).firstMatch
        XCTAssertTrue(entregue.waitForExistence(timeout: 8), "O cartão não confirmou a entrega")
        foto("5-entregue")
    }

    func testRespostaDeUmToqueSemImagem() throws {
        try comecar([aviso("Planilha de novembro", "42 lançamentos conferidos. O saldo bateu.", id: 2, anel: "ok", icone: "financas", imagem: false,
                           ia: ["p": "Finanças", "st": "Falta só seu ok", "f": "42 lançamentos conferidos. O saldo bateu.", "pl": "Diga o que mudar"],
                           acoes: [["id": "DC_OP0", "t": "Está ok", "ac": "concluir"], escrever(), abrir], em: 5)])
        let a = achar("Planilha")
        a.press(forDuration: 1.3)
        let ok = item("resposta-DC_OP0")
        XCTAssertTrue(ok.waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 1.2)
        foto("6-sem-imagem")
        ok.tap()
        let feito = tela.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Concluída'")).firstMatch
        XCTAssertTrue(feito.waitForExistence(timeout: 8), "O toque na resposta não confirmou")
        foto("7-concluida")
    }

    func testTresAvisosNaCentral() throws {
        let ac: [[String: Any]] = [["id": "DC_OP0", "t": "Está ok", "ac": "concluir"], escrever(), abrir]
        try comecar([
            aviso("Planilha de novembro", "42 lançamentos conferidos. O saldo bateu.", id: 3, anel: "feita", icone: "financas", imagem: false, ia: ["st": "Concluída", "f": "Pronto"], acoes: ac, em: 3),
            aviso("Página de vendas", "Página no ar, com os planos e o botão de compra.", id: 4, anel: "ok", icone: "vendas", imagem: true, ia: ["st": "Falta só seu ok", "f": "Página no ar"], acoes: ac, em: 4),
            aviso("Site da clínica", "O botão da capa fica branco ou verde?", id: 5, anel: "precisa", icone: "clinica", imagem: true, ia: ["st": "Precisa de você", "q": "O botão da capa fica branco ou verde?"], acoes: ac, em: 5)
        ])
        _ = achar("clínica")
        Thread.sleep(forTimeInterval: 7)
        let alto = tela.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.003))
        alto.press(forDuration: 0.05, thenDragTo: tela.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)))
        Thread.sleep(forTimeInterval: 2)
        foto("8-tela-bloqueada")
    }
}
