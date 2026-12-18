import XCTest

final class AberturaTests: XCTestCase {
    func testAbreLoginSemSessaoNemCredencialEmbutida() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.webViews.buttons["Entrar"].firstMatch.waitForExistence(timeout: 45))
        // Apenas a tela pública de login; não acessa conversas nem envia mensagens.
    }

    func testNotificacaoLocalSaiDoAppSemSafari() {
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["Notificações"].tap()
        XCTAssertTrue(app.switches["avisos.som"].exists)
        XCTAssertTrue(app.switches["avisos.previa"].exists)
        let testar = app.buttons["avisos.testar"]
        XCTAssertTrue(testar.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: testar)
        waitForExpectations(timeout: 10)
        testar.tap()

        // Serviço real do iOS no simulador, sem servidor ou credencial de produção.
        let sistema = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let permitir = sistema.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Permitir"])).firstMatch
        if permitir.waitForExistence(timeout: 5) { permitir.tap() }
        let resultado = app.staticTexts["avisos.resultado"]
        XCTAssertTrue(resultado.waitForExistence(timeout: 10))
        XCTAssertTrue(resultado.label.hasPrefix("Teste agendado"), resultado.label)
        XCUIDevice.shared.press(.home)

        let texto = "Este é um teste de notificação do próprio aplicativo, sem Safari."
        let aviso = sistema.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", texto)).firstMatch
        XCTAssertTrue(aviso.waitForExistence(timeout: 15), "O iOS precisa mostrar o aviso fora do app")
        let tela = XCTAttachment(screenshot: sistema.screenshot())
        tela.name = "Notificação local no simulador, sem Safari"
        tela.lifetime = .keepAlways
        add(tela)
    }
}
