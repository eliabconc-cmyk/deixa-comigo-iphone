import UIKit
import Intents
import UserNotifications

/// Roda antes de cada aviso aparecer (com o app fechado também). Põe a foto de quem falou com o anel da
/// situação, no estilo de mensagem do iPhone (a foto grande e o selinho do app), e a foto que mandaram ao lado.
final class ServicoDeAvisos: UNNotificationServiceExtension {
    private var entregar: ((UNNotificationContent) -> Void)?
    private var reserva: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        entregar = contentHandler
        guard let conteudo = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        reserva = conteudo
        guard let dc = AvisoDC(userInfo: conteudo.userInfo) else {
            contentHandler(conteudo)
            return
        }
        Task {
            await LimpezaDeAvisos.tirar(dc.limpar)
            let pronto = await VestirAviso.vestir(conteudo, dc)
            self.terminar(pronto)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let reserva { terminar(reserva) }
    }

    private func terminar(_ conteudo: UNNotificationContent) {
        guard let entregar else { return }
        self.entregar = nil
        entregar(conteudo)
    }
}
