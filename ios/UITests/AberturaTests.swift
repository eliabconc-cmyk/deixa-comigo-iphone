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

    // MARK: - DC 5473: "Não consegui abrir o Deixa Comigo" toda vez que voltava ao app, com a internet boa

    private func abrirComQueda(_ quando: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["ENSAIO_QUEDA"] = quando
        app.launch()
        XCTAssertTrue(app.webViews.buttons["Entrar"].firstMatch.waitForExistence(timeout: 45))
        return app
    }

    private func conferirQueVoltou(_ app: XCUIApplication, _ nome: String) {
        Thread.sleep(forTimeInterval: 8)
        let foto = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        foto.name = nome
        foto.lifetime = .keepAlways
        add(foto)
        XCTAssertFalse(app.buttons["Tentar de novo"].exists, "O app culpou a internet em vez de reabrir a página")
        XCTAssertTrue(app.webViews.buttons["Entrar"].firstMatch.waitForExistence(timeout: 30), "O painel não voltou sozinho")
    }

    func testVoltarAoAppDepoisQueOIphoneFechouAPagina() {
        let app = abrirComQueda("fundo")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        conferirQueVoltou(app, "voltou-ao-app")
    }

    func testPaginaQueCaiComOAppAbertoVoltaSozinha() {
        conferirQueVoltou(abrirComQueda("aberto"), "caiu-aberto")
    }
}
