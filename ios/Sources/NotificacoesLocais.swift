import Foundation
import UserNotifications

/// Sem APNs ou polling. Somente um teste local explicitamente solicitado pelo usuário.
@MainActor
protocol CentralDeAvisos {
    func autorizacao() async -> UNAuthorizationStatus
    func pedirPermissao() async throws -> Bool
    func agendar(_ pedido: UNNotificationRequest) async throws
}

@MainActor
final class CentralDeAvisosIOS: CentralDeAvisos {
    private let central = UNUserNotificationCenter.current()

    func autorizacao() async -> UNAuthorizationStatus {
        await central.notificationSettings().authorizationStatus
    }

    func pedirPermissao() async throws -> Bool {
        try await central.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func agendar(_ pedido: UNNotificationRequest) async throws {
        // Repetir o teste substitui o anterior ainda pendente, sem criar uma fila.
        try await central.add(pedido)
    }
}

struct PreferenciasDoTeste {
    var som: Bool
    var previa: Bool
}

enum ErroDoAviso: LocalizedError, Equatable {
    case bloqueado, indisponivel

    var errorDescription: String? {
        switch self {
        case .bloqueado:
            return "As notificações estão desativadas. Abra os Ajustes do iPhone para permitir."
        case .indisponivel:
            return "Não consegui agendar o teste. Tente novamente."
        }
    }
}

@MainActor
final class NotificacoesLocais {
    static let identificadorDoTeste = "deixacomigo.teste-local"
    private let central: CentralDeAvisos

    convenience init() { self.init(central: CentralDeAvisosIOS()) }

    init(central: CentralDeAvisos) {
        self.central = central
    }

    func autorizacao() async -> UNAuthorizationStatus { await central.autorizacao() }

    func testar(preferencias: PreferenciasDoTeste) async throws {
        let estado = await central.autorizacao()
        switch estado {
        case .notDetermined:
            do {
                guard try await central.pedirPermissao() else { throw ErroDoAviso.bloqueado }
            } catch let erro as ErroDoAviso { throw erro }
              catch { throw ErroDoAviso.indisponivel }
        case .authorized, .provisional, .ephemeral:
            break
        case .denied:
            throw ErroDoAviso.bloqueado
        @unknown default:
            throw ErroDoAviso.indisponivel
        }

        let conteudo = UNMutableNotificationContent()
        conteudo.title = "Deixa Comigo"
        conteudo.body = preferencias.previa
            ? "Este é um teste de notificação do próprio aplicativo, sem Safari."
            : "Você tem um aviso no Deixa Comigo."
        conteudo.sound = preferencias.som ? .default : nil
        conteudo.threadIdentifier = "deixacomigo.testes"
        let pedido = UNNotificationRequest(
            identifier: Self.identificadorDoTeste,
            content: conteudo,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        )
        do { try await central.agendar(pedido) }
        catch { throw ErroDoAviso.indisponivel }
    }
}
