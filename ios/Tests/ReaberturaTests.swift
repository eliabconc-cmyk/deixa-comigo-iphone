import XCTest

/// DC 5473: voltar ao app mostrava "Não consegui abrir o Deixa Comigo. Confira a internet" com a internet boa.
final class ReaberturaTests: XCTestCase {
    private func rede(_ codigo: Int) -> NSError { NSError(domain: NSURLErrorDomain, code: codigo) }

    func testPaginaFechadaEmSegundoPlanoReabreAoVoltarSemAviso() {
        var r = Reabertura()
        for _ in 0..<10 {
            XCTAssertEqual(r.caiu(naTela: false), .aoVoltar)
            XCTAssertTrue(r.voltou(comAviso: false))
            r.abriu()
        }
        XCTAssertFalse(r.voltou(comAviso: false), "Página de pé não recarrega ao voltar")
    }

    func testQuedaComOAppAbertoReabreNaHoraMasNaoInsisteParaSempre() {
        var r = Reabertura()
        let t = Date()
        for i in 0..<3 {
            XCTAssertEqual(r.caiu(naTela: true, agora: t.addingTimeInterval(Double(i))), .reabrir(depois: 0))
            r.abriu()
        }
        XCTAssertEqual(r.caiu(naTela: true, agora: t.addingTimeInterval(4)), .avisar(Reabertura.caiuDemais))
        XCTAssertEqual(r.caiu(naTela: true, agora: t.addingTimeInterval(120)), .reabrir(depois: 0))
    }

    func testOscilacaoDaRedeTentaSozinhoEDepoisDizOMotivo() {
        var r = Reabertura()
        XCTAssertEqual(r.falhou(rede(NSURLErrorNetworkConnectionLost), naTela: true), .reabrir(depois: 1))
        XCTAssertEqual(r.falhou(rede(NSURLErrorNetworkConnectionLost), naTela: true), .reabrir(depois: 3))
        XCTAssertEqual(r.falhou(rede(NSURLErrorNotConnectedToInternet), naTela: true), .avisar(Reabertura.semInternet))
        XCTAssertEqual(r.falhou(rede(NSURLErrorTimedOut), naTela: true), .avisar(Reabertura.semResposta))
        XCTAssertTrue(r.voltou(comAviso: true), "Com o aviso na tela, voltar ao app tenta de novo")
        XCTAssertEqual(r.falhou(rede(NSURLErrorTimedOut), naTela: true), .reabrir(depois: 1))
        XCTAssertEqual(r.falhou(rede(NSURLErrorNetworkConnectionLost), naTela: false), .aoVoltar)
    }

    func testTrocaDePaginaEDownloadNaoSaoErro() {
        var r = Reabertura()
        XCTAssertEqual(r.falhou(rede(NSURLErrorCancelled), naTela: true), .nada)
        XCTAssertEqual(r.falhou(NSError(domain: "WebKitErrorDomain", code: 102), naTela: true), .nada)
    }

    func testTocarNumAvisoNaoReabreAPaginaAnterior() {
        var r = Reabertura()
        XCTAssertEqual(r.caiu(naTela: false), .aoVoltar)
        r.pediuOutra()
        XCTAssertFalse(r.voltou(comAviso: false))
    }
}
