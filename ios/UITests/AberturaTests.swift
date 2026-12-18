import XCTest

final class AberturaTests: XCTestCase {
    func testAbreLoginSemSessaoNemCredencialEmbutida() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.webViews.buttons["Entrar"].firstMatch.waitForExistence(timeout: 45))
        // Apenas a tela pública de login; não acessa conversas nem envia mensagens.
    }

    /// DC 4632: o app mostrava a barra nativa "Painel | Notificações" embaixo do menu do
    /// painel. Só o menu do Deixa Comigo fica, e o painel vai até a borda de baixo da tela.
    func testSoOMenuDoPainelSemBarraNativaEmbaixo() {
        let app = XCUIApplication()
        app.launch()
        let painel = app.webViews.firstMatch
        XCTAssertTrue(painel.waitForExistence(timeout: 15))
        XCTAssertEqual(app.tabBars.count, 0, "Não pode haver barra nativa de abas")
        XCTAssertFalse(app.buttons["Notificações"].exists)
        let janela = app.windows.firstMatch.frame
        XCTAssertEqual(painel.frame.maxY, janela.maxY, accuracy: 1, "O painel precisa ir até o fim da tela")
        XCTAssertEqual(painel.frame.minY, janela.minY, accuracy: 1, "O painel precisa começar no alto da tela")
    }
}
