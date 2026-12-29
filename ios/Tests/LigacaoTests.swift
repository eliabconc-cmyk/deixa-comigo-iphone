import XCTest

/// DC 4637: endereços dos widgets, leitura do painel do iPhone e o resumo falado pela Siri.
final class LigacaoTests: XCTestCase {
    func testEnderecoDoWidgetVoltaAoMesmoCaminho() {
        let url = EnderecoDC.abrir("/ia?tarefa=12")
        XCTAssertEqual(url.scheme, "deixacomigo")
        XCTAssertEqual(EnderecoDC.caminho(de: url), "/ia?tarefa=12")
    }

    func testEnderecoDeForaNaoAbreNada() {
        XCTAssertNil(EnderecoDC.caminho(de: URL(string: "https://exemplo.com/?url=/ia")!))
        XCTAssertEqual(EnderecoDC.caminho(de: URL(string: "deixacomigo://abrir?url=https://mal.com")!), "/")
    }

    func testLeORetratoDoServidor() throws {
        let json = """
        {"em":"2026-12-18T10:00:00.000Z","contador":2,
         "precisa":{"total":2,"itens":[{"tipo":"conversa","cor":"precisa","titulo":"Ana Paula","sub":"Oi","foto":null,"url":"/conversas/1","desde":null},
                                       {"tipo":"ia","cor":"erro","titulo":"Avisos do app","sub":"parou com erro","foto":"/v1/x.png","url":"/ia?tarefa=3","desde":"2026"}]},
         "trabalhando":{"total":1,"itens":[{"titulo":"Página","sub":"Designer (Duda)","foto":null,"url":"/ia?tarefa=1","etapas":{"feitos":4,"total":7,"agora":"Montando"},"desde":"x","naFila":false}]},
         "hoje":{"feitas":9,"comVoce":2,"naIa":1,"erro":1,"proximos":[{"quando":"2026-12-18T17:00:00.000Z","titulo":"Reunião","sub":"Combinado","url":"/"}]},
         "projetos":[{"pasta":"/root/x","nome":"X"}]}
        """
        let p = try JSONDecoder().decode(PainelIphone.self, from: Data(json.utf8))
        XCTAssertEqual(p.contador, 2)
        XCTAssertEqual(p.trabalhando.itens.first?.etapas?.total, 7)
        XCTAssertEqual(p.precisa.itens[1].cor, "erro")
        XCTAssertTrue(p.fraseDoResumo.contains("2 coisas precisam de você"))
        XCTAssertTrue(p.fraseDoResumo.contains("A IA está trabalhando em Página"))
        XCTAssertTrue(p.fraseDoResumo.contains("Uma parou com erro"))
    }

    func testSemNadaEsperandoAFraseDizIsso() {
        var p = PainelIphone.exemplo
        p.precisa = .init(total: 0, itens: [])
        p.trabalhando = .init(total: 0, itens: [])
        p.hoje.feitas = 0
        p.hoje.erro = 0
        XCTAssertEqual(p.fraseDoResumo, "Nada esperando por você agora.")
    }

    /// Meu dia (DC 5557): o bloco novo entra, e o painel de um servidor sem ele continua abrindo os outros widgets.
    func testMeuDiaEntraESemEleOsOutrosWidgetsContinuam() throws {
        let base = "\"em\":\"\",\"contador\":0,\"precisa\":{\"total\":0,\"itens\":[]},\"trabalhando\":{\"total\":0,\"itens\":[]},\"hoje\":{\"feitas\":0,\"comVoce\":0,\"naIa\":0,\"erro\":0,\"proximos\":[]},\"projetos\":[]"
        let antigo = try JSONDecoder().decode(PainelIphone.self, from: Data("{\(base)}".utf8))
        XCTAssertNil(antigo.dia)
        let dia = "\"dia\":{\"conta\":{\"total\":3,\"feitos\":1,\"atrasadas\":1},\"tarefas\":[{\"id\":7,\"titulo\":\"Ligar\",\"hora\":null,\"atrasada\":true,\"prioridade\":2}],\"habitos\":[{\"id\":3,\"nome\":\"Agua\",\"emoji\":null,\"cor\":\"#2f6bff\",\"feito\":false,\"parte\":0.5,\"texto\":\"1,5 de 3 L\",\"sequencia\":2}],\"foco\":null}"
        let novo = try JSONDecoder().decode(PainelIphone.self, from: Data("{\(base),\(dia)}".utf8))
        XCTAssertEqual(novo.dia?.conta.total, 3)
        XCTAssertEqual(novo.dia?.tarefas.first?.titulo, "Ligar")
        XCTAssertEqual(novo.dia?.habitos.first?.parte, 0.5)
    }
}
