import XCTest

final class Testes: XCTestCase {
    private func abrir(_ modo: String, _ id: String = "br.deixacomigo.ensaio.comaudio") -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: id)
        app.launchEnvironment["MODO"] = modo
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 3)
        return app
    }
    private func embalo(_ modo: String) {
        let app = abrir(modo)
        let de = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)), ate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        de.press(forDuration: 0.02, thenDragTo: ate, withVelocity: 2600, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 6)
    }
    private func dedo(_ modo: String) {
        let app = abrir(modo)
        let de = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)), ate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        de.press(forDuration: 0.02, thenDragTo: ate, withVelocity: 220, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 5)
    }
    func testEmbaloNormal() { embalo("normal") }
    func testEmbaloInvertida() { embalo("inv") }
    func testDedoNormal() { dedo("normal-dedo") }
    func testDedoInvertida() { dedo("inv-dedo") }
    private func gravar(_ modo: String, _ id: String) {
        let app = abrir(modo, id)
        app.webViews.buttons["Gravar"].firstMatch.tap()
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = sb.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow', 'OK', 'Permitir'}")).firstMatch
        if ok.waitForExistence(timeout: 5) { ok.tap() }
        Thread.sleep(forTimeInterval: 5)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 15)
        app.activate()
        Thread.sleep(forTimeInterval: 4)
    }
    func testGravarComAudio() { gravar("gravar-com", "br.deixacomigo.ensaio.comaudio") }
    func testGravarSemAudio() { gravar("gravar-sem", "br.deixacomigo.ensaio.semaudio") }
}
