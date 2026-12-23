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
            let pronto = await Self.vestir(conteudo, dc)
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

    static func vestir(_ conteudo: UNMutableNotificationContent, _ dc: AvisoDC) async -> UNNotificationContent {
        async let foto = Baixar.imagem(dc.pessoa?.foto)
        async let midia = Baixar.dados(dc.midia)
        if let dados = await midia, let anexo = anexar(dados) {
            conteudo.attachments = [anexo]
        }
        guard let pessoa = dc.pessoa else { return conteudo }
        let imagem = Avatar.desenhar(foto: await foto, nome: pessoa.nome, anel: dc.anel)
        guard let png = imagem.pngData() else { return conteudo }
        let remetente = INPerson(personHandle: INPersonHandle(value: pessoa.id, type: .unknown), nameComponents: nil,
                                 displayName: pessoa.nome, image: INImage(imageData: png), contactIdentifier: nil,
                                 customIdentifier: pessoa.id)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: conteudo.body,
                                         speakableGroupName: nil, conversationIdentifier: dc.conversa ?? conteudo.threadIdentifier,
                                         serviceName: nil, sender: remetente, attachments: nil)
        let interacao = INInteraction(intent: intent, response: nil)
        interacao.direction = .incoming
        try? await interacao.donate()
        return (try? conteudo.updating(from: intent)) ?? conteudo
    }

    private static func anexar(_ dados: Data) -> UNNotificationAttachment? {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)) != nil else { return nil }
        let arquivo = pasta.appendingPathComponent("foto.jpg")
        guard (try? dados.write(to: arquivo)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "foto", url: arquivo, options: nil)
    }
}
