import UIKit
import Intents
import UserNotifications

/// Veste o aviso antes de ele aparecer: a foto (ou o ícone do projeto) com o anel da situação, no estilo de mensagem do
/// iPhone, e a miniatura ao lado. Usado pela extensão de avisos e pelo ensaio no simulador.
enum VestirAviso {
    static func vestir(_ conteudo: UNMutableNotificationContent, _ dc: AvisoDC, doar: Bool = true) async -> UNNotificationContent {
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
        if doar { try? await interacao.donate() }
        return (try? conteudo.updating(from: intent)) ?? conteudo
    }

    /// O iPhone só aceita JPEG, PNG ou GIF como miniatura: WebP e outros viram JPEG aqui (DC 5101).
    static func anexar(_ dados: Data, recortar: Bool = true) -> UNNotificationAttachment? {
        guard let imagem = UIImage(data: dados), imagem.size.width > 1, imagem.size.height > 1,
              let jpeg = imagem.jpegData(compressionQuality: 0.85) else { return nil }
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)) != nil else { return nil }
        let arquivo = pasta.appendingPathComponent("foto.jpg")
        guard (try? jpeg.write(to: arquivo)) != nil else { return nil }
        // Página comprida: a miniatura mostra o alto dela, e não o meio.
        let proporcao = imagem.size.width / imagem.size.height
        let recorte = proporcao < 1 ? CGRect(x: 0, y: 0, width: 1, height: proporcao) : CGRect(x: (1 - 1 / proporcao) / 2, y: 0, width: 1 / proporcao, height: 1)
        return try? UNNotificationAttachment(identifier: "foto", url: arquivo, options: !recortar ? nil : [
            UNNotificationAttachmentOptionsThumbnailClippingRectKey: recorte.dictionaryRepresentation
        ])
    }
}
