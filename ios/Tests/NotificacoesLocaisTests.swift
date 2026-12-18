import XCTest
import UserNotifications

@MainActor
private final class CentralSimulada: CentralDeAvisos {
    var estado: UNAuthorizationStatus = .authorized
    var concede = true
    var pedidosDePermissao = 0
    var pedidos: [UNNotificationRequest] = []
    var falhaAoPedir = false
    var falhaAoAgendar = false

    func autorizacao() async -> UNAuthorizationStatus { estado }
    func pedirPermissao() async throws -> Bool {
        pedidosDePermissao += 1
        if falhaAoPedir { throw NSError(domain: "fixture", code: 1) }
        return concede
    }
    func agendar(_ pedido: UNNotificationRequest) async throws {
        if falhaAoAgendar { throw NSError(domain: "fixture", code: 2) }
        pedidos.append(pedido)
    }
}

@MainActor
final class NotificacoesLocaisTests: XCTestCase {
    func testPedePermissaoSomenteNoPrimeiroUso() async throws {
        let central = CentralSimulada()
        central.estado = .notDetermined
        try await NotificacoesLocais(central: central).testar(preferencias: .init(som: true, previa: true))
        XCTAssertEqual(central.pedidosDePermissao, 1)
        XCTAssertEqual(central.pedidos.count, 1)
    }

    func testRecusaNaoAgendaNemInsisteNaPermissao() async {
        let central = CentralSimulada()
        central.estado = .denied
        do {
            try await NotificacoesLocais(central: central).testar(preferencias: .init(som: true, previa: true))
            XCTFail("Não pode agendar após recusa")
        } catch {
            XCTAssertEqual(error as? ErroDoAviso, .bloqueado)
        }
        XCTAssertEqual(central.pedidosDePermissao, 0)
        XCTAssertTrue(central.pedidos.isEmpty)
    }

    func testRecusaNaPrimeiraPerguntaNaoAgenda() async {
        let central = CentralSimulada()
        central.estado = .notDetermined
        central.concede = false
        do {
            try await NotificacoesLocais(central: central).testar(preferencias: .init(som: true, previa: true))
            XCTFail("Não pode agendar sem permissão")
        } catch { XCTAssertEqual(error as? ErroDoAviso, .bloqueado) }
        XCTAssertEqual(central.pedidosDePermissao, 1)
        XCTAssertTrue(central.pedidos.isEmpty)
    }

    func testPermitidoAgendaUmaVezComCincoSegundosESemRepetir() async throws {
        let central = CentralSimulada()
        try await NotificacoesLocais(central: central).testar(preferencias: .init(som: true, previa: true))
        XCTAssertEqual(central.pedidosDePermissao, 0)
        let pedido = try XCTUnwrap(central.pedidos.first)
        XCTAssertEqual(pedido.identifier, NotificacoesLocais.identificadorDoTeste)
        XCTAssertNotNil(pedido.content.sound)
        XCTAssertEqual(pedido.content.title, "Deixa Comigo")
        XCTAssertTrue(pedido.content.body.contains("sem Safari"))
        XCTAssertTrue(pedido.content.userInfo.isEmpty)
        XCTAssertNil(pedido.content.badge)
        let quando = try XCTUnwrap(pedido.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(quando.timeInterval, 5)
        XCTAssertFalse(quando.repeats)
    }

    func testPreferenciasSemSomESemPrevia() async throws {
        let central = CentralSimulada()
        try await NotificacoesLocais(central: central).testar(preferencias: .init(som: false, previa: false))
        let pedido = try XCTUnwrap(central.pedidos.first)
        XCTAssertNil(pedido.content.sound)
        XCTAssertEqual(pedido.content.body, "Você tem um aviso no Deixa Comigo.")
    }

    func testPermissaoProvisoriaNaoPedeDeNovo() async throws {
        let central = CentralSimulada()
        central.estado = .provisional
        try await NotificacoesLocais(central: central).testar(preferencias: .init(som: false, previa: true))
        XCTAssertEqual(central.pedidosDePermissao, 0)
        XCTAssertEqual(central.pedidos.count, 1)
    }

    func testErroAoAgendarNaoRetornaSucessoNemExibeErroInterno() async {
        let central = CentralSimulada()
        central.falhaAoAgendar = true
        do {
            try await NotificacoesLocais(central: central).testar(preferencias: .init(som: true, previa: true))
            XCTFail("Precisa informar falha")
        } catch {
            XCTAssertEqual(error as? ErroDoAviso, .indisponivel)
            XCTAssertFalse(error.localizedDescription.contains("fixture"))
        }
        XCTAssertTrue(central.pedidos.isEmpty)
    }

    func testErroAoPedirPermissaoNaoAgenda() async {
        let central = CentralSimulada()
        central.estado = .notDetermined
        central.falhaAoPedir = true
        do {
            try await NotificacoesLocais(central: central).testar(preferencias: .init(som: true, previa: true))
            XCTFail("Precisa informar falha")
        } catch { XCTAssertEqual(error as? ErroDoAviso, .indisponivel) }
        XCTAssertTrue(central.pedidos.isEmpty)
    }
}
