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
        if permitir.waitForExistence(timeout: 8) { permitir.tap() }
        Thread.sleep(forTimeInterval: 6) // os avisos são agendados com o app aberto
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

    /// O aviso que aparece no alto fica poucos segundos: segura pelo lugar, sem procurar de novo.
    private func segurar(_ texto: String) {
        _ = achar(texto, 75)
        tela.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09)).press(forDuration: 1.4)
    }

    private func item(_ id: String) -> XCUIElement { tela.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Sem imagem, o aviso abre o cartão nosso: escreve e entrega ali mesmo.
    func testEscreverNoCartao() throws {
        try comecar([aviso("Contrato da reforma", "Mando a proposta com prazo de 30 ou 45 dias?", id: 1, anel: "precisa", icone: "clientes", imagem: false,
                           ia: ["p": "Clientes", "st": "Precisa de você", "q": "Mando a proposta com prazo de 30 ou 45 dias?", "f": "A proposta está pronta, com o valor conferido.", "pl": "Escreva para a IA"],
                           acoes: [["id": "DC_OP0", "t": "30 dias", "ac": "opcao:30 dias"], ["id": "DC_OP1", "t": "45 dias", "ac": "opcao:45 dias"], escrever(), abrir], em: 26)])
        segurar("Contrato")
        let campo = item("campo-da-resposta")
        XCTAssertTrue(campo.waitForExistence(timeout: 12), "O cartão não abriu com o campo de resposta")
        Thread.sleep(forTimeInterval: 1.2)
        foto("1-cartao")
        XCTAssertTrue(item("resposta-DC_OP1").exists, "As respostas de um toque precisam estar no cartão")
        campo.tap()
        let escrito = item("resposta-escrita")
        XCTAssertTrue(escrito.waitForExistence(timeout: 8), "O campo não abriu em cima do teclado")
        Thread.sleep(forTimeInterval: 1)
        escrito.typeText("45, com visita na sexta")
        foto("2-escrevendo")
        item("enviar-resposta").tap()
        let entregue = tela.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Você respondeu'")).firstMatch
        XCTAssertTrue(entregue.waitForExistence(timeout: 8), "O cartão não confirmou a entrega")
        foto("3-entregue")
    }

    /// Com imagem: miniatura fechada, foto grande ao segurar, os botões daquele aviso e a resposta escrita.
    func testComImagemResponder() throws {
        try comecar([aviso("Site da clínica", "O botão da capa fica branco ou verde?", id: 6, anel: "precisa", icone: "clinica", imagem: true,
                           ia: ["p": "Clínica Aurora", "st": "Precisa de você", "q": "O botão da capa fica branco ou verde?", "pl": "Escreva para a IA"],
                           acoes: [["id": "DC_OP0", "t": "Branco", "ac": "opcao:Branco"], ["id": "DC_OP1", "t": "Verde", "ac": "opcao:Verde"], escrever(), abrir], em: 26)])
        segurar("clínica")
        let verde = tela.buttons["Verde"].firstMatch
        XCTAssertTrue(verde.waitForExistence(timeout: 12), "Os botões daquele aviso não apareceram")
        Thread.sleep(forTimeInterval: 1.2)
        foto("4-com-imagem")
        tela.buttons["Responder à IA"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        foto("5-responder")
        XCTAssertTrue(tela.textFields.firstMatch.exists || tela.textViews.firstMatch.exists, "O campo do iPhone não abriu")
    }

    func testRespostaDeUmToqueSemImagem() throws {
        try comecar([aviso("Planilha de novembro", "42 lançamentos conferidos. O saldo bateu.", id: 2, anel: "ok", icone: "financas", imagem: false,
                           ia: ["p": "Finanças", "st": "Falta só seu ok", "f": "42 lançamentos conferidos. O saldo bateu.", "pl": "Diga o que mudar"],
                           acoes: [["id": "DC_OP0", "t": "Está ok", "ac": "concluir"], escrever(), abrir], em: 26)])
        segurar("Planilha")
        let ok = item("resposta-DC_OP0")
        XCTAssertTrue(ok.waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 1.2)
        foto("6-sem-imagem")
        ok.tap()
        let feito = tela.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Concluída'")).firstMatch
        XCTAssertTrue(feito.waitForExistence(timeout: 8), "O toque na resposta não confirmou")
        foto("7-concluida")
    }

    func testAvisosFechados() throws {
        let ac: [[String: Any]] = [["id": "DC_OP0", "t": "Está ok", "ac": "concluir"], escrever(), abrir]
        try comecar([
            aviso("Planilha de novembro", "42 lançamentos conferidos. O saldo bateu.", id: 3, anel: "feita", icone: "financas", imagem: false, ia: ["st": "Concluída", "f": "Pronto"], acoes: ac, em: 28),
            aviso("Página de vendas", "Página no ar, com os planos e o botão de compra.", id: 4, anel: "ok", icone: "vendas", imagem: true, ia: ["st": "Falta só seu ok", "f": "Página no ar"], acoes: ac, em: 29),
            aviso("Site da clínica", "O botão da capa fica branco ou verde?", id: 5, anel: "precisa", icone: "clinica", imagem: true, ia: ["st": "Precisa de você", "q": "O botão da capa fica branco ou verde?"], acoes: ac, em: 30)
        ].map { var a = $0; a["fio"] = "um-so"; return a })
        _ = achar("clínica", 80)
        Thread.sleep(forTimeInterval: 7)
        tela.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.003))
            .press(forDuration: 0.05, thenDragTo: tela.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)))
        Thread.sleep(forTimeInterval: 2)
        let pilha = tela.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'Notification' AND label CONTAINS 'clínica'")).firstMatch
        if pilha.waitForExistence(timeout: 10) { pilha.tap() }
        Thread.sleep(forTimeInterval: 2)
        foto("8-fechados")
    }

    /// Diagnóstico da miniatura, com o aviso já parado na Central: G simples; J simples com PNG pequeno; S com o estilo de mensagem;
    /// A como sai no app.
    func testMiniatura() throws {
        let ac: [[String: Any]] = [["id": "DC_OP0", "t": "Está ok", "ac": "concluir"], escrever(), abrir]
        try comecar(["A", "S", "J", "G"].enumerated().map { i, v in
            var a = aviso("Jeito \(v)", "Com miniatura", id: 10 + i, anel: "ok", icone: "vendas", imagem: true, ia: ["st": "Falta só seu ok", "f": "Pronto"], acoes: ac, em: 26 + Double(i))
            a["variante"] = v
            return a
        })
        _ = achar("Jeito G", 80)
        Thread.sleep(forTimeInterval: 3)
        foto("9-no-alto")
        Thread.sleep(forTimeInterval: 7)
        tela.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.003))
            .press(forDuration: 0.05, thenDragTo: tela.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)))
        Thread.sleep(forTimeInterval: 4)
        foto("9-pilha")
        let pilha = tela.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'Notification' AND label CONTAINS 'Jeito'")).firstMatch
        if pilha.waitForExistence(timeout: 10) { pilha.tap() }
        Thread.sleep(forTimeInterval: 4)
        foto("9-todos")
    }
}
