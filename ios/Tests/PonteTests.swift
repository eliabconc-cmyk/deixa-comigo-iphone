import XCTest

/// DC 4695: a ponte entre o painel e o app (o que a página pode pedir), o boleto lido pela câmera e a ordem do ditado.
final class PonteTests: XCTestCase {
    private let politica = PoliticaDeNavegacao(painel: URL(string: "https://deixa-comigo-eliab.vercel.app")!,
                                               api: URL(string: "https://api.exemplo.com")!)

    // MARK: - O painel saber que está no app

    func testUserAgentEScriptDizemQueEOApp() {
        XCTAssertEqual(PonteDC.nomeNoUserAgent(versao: "0.7.0"), "Mobile/15E148 DeixaComigoApp/0.7.0")
        let js = PonteDC.scriptDeInicio(origem: politica.origemDoPainel, versao: "0.7.0")
        XCTAssertTrue(js.contains("location.origin !== 'https://deixa-comigo-eliab.vercel.app'"))
        XCTAssertTrue(js.contains("window.__dcAppIphone"))
        XCTAssertTrue(js.contains("versao: '0.7.0'"))
        for r in ["vibrar", "avisos", "ditado", "boleto", "lugares", "busca", "tela"] { XCTAssertTrue(js.contains("'\(r)'"), r) }
    }

    func testSoOQuadroPrincipalDoPainelFalaComOApp() {
        XCTAssertEqual(politica.origemDoPainel, "https://deixa-comigo-eliab.vercel.app")
        XCTAssertTrue(politica.origemConfiavel(protocolo: "https", host: "deixa-comigo-eliab.vercel.app", porta: 0, quadroPrincipal: true))
        XCTAssertFalse(politica.origemConfiavel(protocolo: "https", host: "deixa-comigo-eliab.vercel.app", porta: 0, quadroPrincipal: false))
        XCTAssertFalse(politica.origemConfiavel(protocolo: "http", host: "deixa-comigo-eliab.vercel.app", porta: 0, quadroPrincipal: true))
        XCTAssertFalse(politica.origemConfiavel(protocolo: "https", host: "deixa-comigo-eliab.vercel.app.mal.com", porta: 0, quadroPrincipal: true))
        XCTAssertFalse(politica.origemConfiavel(protocolo: "https", host: "deixa-comigo-eliab.vercel.app", porta: 8443, quadroPrincipal: true))
    }

    func testRespostaVaiComoJSONSemMontarTexto() {
        let js = PonteDC.chamada("__dcDitadoNativo", ["id": "a'b", "evento": "resultado", "texto": "oi\"); alert(1); (\"", "final": true])
        XCTAssertNotNil(js)
        XCTAssertTrue(js!.hasPrefix("window.__dcDitadoNativo && window.__dcDitadoNativo({"))
        XCTAssertTrue(js!.contains(#"\"); alert(1); (\""#), "aspas escapadas pelo JSON")
    }

    // MARK: - O que a página pode pedir

    func testLeOsPedidosDaPagina() {
        XCTAssertEqual(MensagemDoPainel(["tipo": "vibrar", "estilo": "sucesso"]), .vibrar(.sucesso))
        XCTAssertEqual(MensagemDoPainel(["tipo": "vibrar"]), .vibrar(.leve))
        XCTAssertEqual(MensagemDoPainel(["tipo": "vibrar", "estilo": "inventado"]), .vibrar(.leve))
        XCTAssertEqual(MensagemDoPainel(["tipo": "ajustesAvisos"]), .ajustesAvisos)
        XCTAssertEqual(MensagemDoPainel(["tipo": "estadoAvisos"]), .estadoAvisos)
        XCTAssertEqual(MensagemDoPainel(["tipo": "lerBoleto"]), .lerBoleto)
        XCTAssertEqual(MensagemDoPainel(["tipo": "lugares"]), .lugares)
        XCTAssertEqual(MensagemDoPainel(["tipo": "tela", "acesa": true]), .tela(acesa: true))
        XCTAssertEqual(MensagemDoPainel(["tipo": "tela"]), .tela(acesa: false))
        XCTAssertEqual(MensagemDoPainel(["tipo": "ditado", "acao": "comecar", "id": "d1", "lang": "pt-BR"]),
                       .ditado(acao: .comecar, id: "d1", lingua: "pt-BR"))
        XCTAssertEqual(MensagemDoPainel(["tipo": "ditado", "acao": "parar", "id": 7]), .ditado(acao: .parar, id: "7", lingua: "pt-BR"))
        XCTAssertEqual(MensagemDoPainel(["tipo": "ditado", "acao": "abortar", "id": "d1"]), .ditado(acao: .abortar, id: "d1", lingua: "pt-BR"))
    }

    func testRecusaPedidoForaDaLista() {
        XCTAssertNil(MensagemDoPainel("texto solto"))
        XCTAssertNil(MensagemDoPainel(["tipo": "executar", "comando": "rm"]))
        XCTAssertNil(MensagemDoPainel(["tipo": "ditado", "acao": "gravar", "id": "d1"]))
        XCTAssertNil(MensagemDoPainel(["tipo": "ditado", "acao": "comecar"]))
        XCTAssertNil(MensagemDoPainel(["tipo": "ditado", "acao": "comecar", "id": String(repeating: "x", count: 81)]))
    }

    // MARK: - Boleto

    func testAchaOBoletoNoQueACameraLeu() {
        let linha = "00190500954014481606906809350314337370000000100"
        XCTAssertEqual(CodigoDeBoleto.candidato(de: "00190.50095 40144.816069 06809.350314 3 37370000000100"), linha)
        XCTAssertEqual(CodigoDeBoleto.candidato(de: "00193373700000001000500940144816060680935031"), "00193373700000001000500940144816060680935031")
        XCTAssertEqual(CodigoDeBoleto.candidato(de: "83620000000-0 66780048100-0 18097565731-3 00158963608-1"),
                       "836200000000667800481000180975657313001589636081")
        XCTAssertEqual(CodigoDeBoleto.candidato(de: "Pagável em qualquer banco\n00190.50095 40144.816069 06809.350314 3 37370000000100\nVencimento"), linha)
        XCTAssertNil(CodigoDeBoleto.candidato(de: "R$ 1.234,56 vence 10/01/2027"))
        XCTAssertNil(CodigoDeBoleto.candidato(de: "1234567890"))
        XCTAssertFalse(CodigoDeBoleto.valido(String(repeating: "1", count: 48)), "48 números só se começar com 8")
    }

    // MARK: - Ordem do ditado

    func testTrechoSeguinteSoAparecePorDepoisDoFinalDoAnterior() {
        var t = TrechosDoDitado()
        let a = t.abrir()
        XCTAssertEqual(t.resultado(a, texto: "bom dia", final: false), [.init(texto: "bom dia", final: false)])
        let b = t.abrir()
        // O trecho novo fala antes de o anterior fechar: espera.
        XCTAssertEqual(t.resultado(b, texto: "preciso", final: false), [])
        XCTAssertEqual(t.resultado(b, texto: "preciso do contrato", final: false), [])
        // O anterior fecha: sai o final dele e, logo depois, o que o novo já tinha.
        XCTAssertEqual(t.resultado(a, texto: "Bom dia.", final: true),
                       [.init(texto: "Bom dia.", final: true), .init(texto: "preciso do contrato", final: false)])
        XCTAssertEqual(t.resultado(b, texto: "preciso do contrato hoje", final: false), [.init(texto: "preciso do contrato hoje", final: false)])
        XCTAssertEqual(t.fecharTodos(), [.init(texto: "preciso do contrato hoje", final: true)])
        XCTAssertFalse(t.temAberto)
    }

    func testTrechoSemTextoFechaCaladoEPrazoFechaComOUltimoTexto() {
        var t = TrechosDoDitado()
        let a = t.abrir()
        let b = t.abrir()
        XCTAssertEqual(t.resultado(b, texto: "oi", final: false), [])
        // O primeiro não teve fala nenhuma: fecha sem mandar nada e libera o segundo.
        XCTAssertEqual(t.fechar(a), [.init(texto: "oi", final: false)])
        // A Apple não mandou o final no prazo: fecha com o último texto.
        XCTAssertEqual(t.fechar(b), [.init(texto: "oi", final: true)])
        // Resultado atrasado de trecho já fechado é ignorado.
        XCTAssertEqual(t.resultado(b, texto: "oi tudo bem", final: true), [])
    }

    func testMesmoTextoRepetidoNaoReenvia() {
        var t = TrechosDoDitado()
        let a = t.abrir()
        XCTAssertEqual(t.resultado(a, texto: "um", final: false).count, 1)
        XCTAssertEqual(t.resultado(a, texto: "um", final: false).count, 0)
        XCTAssertEqual(t.resultado(a, texto: "", final: true), [.init(texto: "um", final: true)], "final vazio mantém o texto mostrado")
    }
}
