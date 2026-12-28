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
        return app
    }

    private func conferirQueVoltou(_ app: XCUIApplication, _ nome: String) {
        _ = app.staticTexts["ensaio-queda"].waitForExistence(timeout: 60)
        Thread.sleep(forTimeInterval: 8)
        let foto = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        foto.name = nome
        foto.lifetime = .keepAlways
        add(foto)
        XCTAssertTrue(app.staticTexts["ensaio-queda"].exists, "A página não chegou a ser derrubada")
        XCTAssertFalse(app.buttons["Tentar de novo"].exists, "O app culpou a internet em vez de reabrir a página")
        XCTAssertTrue(app.webViews.buttons["Entrar"].firstMatch.waitForExistence(timeout: 30), "O painel não voltou sozinho")
    }

    func testVoltarAoAppDepoisQueOIphoneFechouAPagina() {
        let app = abrirComQueda("fundo")
        XCTAssertTrue(app.webViews.buttons["Entrar"].firstMatch.waitForExistence(timeout: 60))
        // Com o pedido de permissão na frente, o botão de início só fecha o pedido e o app não sai da tela.
        let permitir = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
            .matching(NSPredicate(format: "label IN {'Allow', 'Permitir'}")).firstMatch
        if permitir.waitForExistence(timeout: 6) { permitir.tap() }
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended, "O app não saiu da tela")
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        conferirQueVoltou(app, "voltou-ao-app")
    }

    func testPaginaQueCaiComOAppAbertoVoltaSozinha() {
        conferirQueVoltou(abrirComQueda("aberto"), "caiu-aberto")
    }
}
