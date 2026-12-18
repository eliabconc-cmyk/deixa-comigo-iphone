import XCTest

final class PoliticaDeNavegacaoTests: XCTestCase {
    let politica = PoliticaDeNavegacao(painel: URL(string: "https://painel.example.com")!, api: URL(string: "https://api.example.com")!)

    func testLoginEForaDaContaNaoMudamAOrigem() {
        XCTAssertTrue(politica.ePainel(URL(string: "https://painel.example.com/ia?conversa=1")!))
        XCTAssertTrue(politica.ePainel(URL(string: "https://painel.example.com:443/")!))
        for valor in ["http://painel.example.com", "https://painel.example.com:444", "https://painel.example.com.evil.test", "https://outro.example.com"] {
            XCTAssertFalse(politica.ePainel(URL(string: valor)!), valor)
        }
    }

    func testOrigemComUsuarioERejeitada() {
        var url = URLComponents(string: "https://painel.example.com")!
        url.user = "fixture"
        XCTAssertFalse(politica.ePainel(url.url!))
        XCTAssertFalse(politica.podeAbrirFora(url.url!))
    }

    func testLinksNaoGanhamPonteNativa() {
        for valor in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,teste", "deixacomigo:comando", "intent://teste"] {
            let url = URL(string: valor)!
            XCTAssertFalse(politica.ePainel(url))
            XCTAssertFalse(politica.podeAbrirFora(url))
            XCTAssertFalse(politica.permiteSubframe(url))
        }
        XCTAssertTrue(politica.podeAbrirFora(URL(string: "https://apple.com")!))
        XCTAssertTrue(politica.podeAbrirFora(URL(string: "mailto:exemplo@example.com")!))
        XCTAssertFalse(politica.podeAbrirFora(URL(string: "tel:")!))
    }

    func testDownloadsSoDaInstalacao() {
        XCTAssertTrue(politica.podeBaixar(URL(string: "https://api.example.com/v1/midia/fixture")!))
        XCTAssertTrue(politica.podeBaixar(URL(string: "blob:https://painel.example.com/fixture")!))
        XCTAssertFalse(politica.podeBaixar(URL(string: "blob:https://outro.example.com/fixture")!))
        XCTAssertFalse(politica.podeBaixar(URL(string: "https://api.example.com.evil.test/arquivo")!))
        XCTAssertFalse(politica.podeBaixar(URL(string: "http://api.example.com/arquivo")!))
    }

    func testNomeDoDownloadNaoEscapaDaPastaTemporaria() {
        XCTAssertEqual(PoliticaDeNavegacao.nomeDeArquivo("../../arquivo.pdf"), "arquivo.pdf")
        XCTAssertEqual(PoliticaDeNavegacao.nomeDeArquivo(".."), "arquivo")
        XCTAssertEqual(PoliticaDeNavegacao.nomeDeArquivo(""), "arquivo")
        XCTAssertEqual(PoliticaDeNavegacao.nomeDeArquivo("a\nb.pdf"), "ab.pdf")
        XCTAssertEqual(PoliticaDeNavegacao.nomeDeArquivo(String(repeating: "a", count: 250)).count, 180)
    }
}
