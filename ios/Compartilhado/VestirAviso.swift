import UIKit
import Intents
import UserNotifications

/// Veste o aviso antes de ele aparecer: a foto (ou o ícone do projeto) com o anel da situação, no estilo de mensagem do
/// iPhone, e a miniatura ao lado. Usado pela extensão de avisos e pelo ensaio no simulador.
enum VestirAviso {
    static func vestir(_ conteudo: UNMutableNotificationContent, _ dc: AvisoDC) async -> UNNotificationContent {
        async let foto = Baixar.imagem(dc.pessoa?.foto)
        async let midia = Baixar.dados(dc.midia)
        let anexos = await midia.flatMap { anexar($0) }.map { [$0] } ?? conteudo.attachments
        if !anexos.isEmpty, CategoriasDC.comCartao.contains(conteudo.categoryIdentifier) {
            let categoria = CategoriasDC.daImagem(dc)
            await CategoriasDC.registrar(categoria)
            conteudo.categoryIdentifier = categoria.identifier
        }
        guard let pessoa = dc.pessoa, let png = Avatar.desenhar(foto: await foto, nome: pessoa.nome, anel: dc.anel).pngData() else {
            conteudo.attachments = anexos
            return conteudo
        }
        let remetente = INPerson(personHandle: INPersonHandle(value: pessoa.id, type: .unknown), nameComponents: nil,
                                 displayName: pessoa.nome, image: INImage(imageData: png), contactIdentifier: nil,
                                 customIdentifier: pessoa.id)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: conteudo.body,
                                         speakableGroupName: nil, conversationIdentifier: dc.conversa ?? conteudo.threadIdentifier,
                                         serviceName: nil, sender: remetente, attachments: nil)
        let interacao = INInteraction(intent: intent, response: nil)
        interacao.direction = .incoming
        try? await interacao.donate()
        // A miniatura entra depois do estilo de mensagem: antes dele, o iPhone a descartava (visto no ensaio, DC 5101).
        conteudo.attachments = []
        guard let vestido = try? conteudo.updating(from: intent), let pronto = vestido.mutableCopy() as? UNMutableNotificationContent else {
            conteudo.attachments = anexos
            return conteudo
        }
        pronto.attachments = anexos
        return pronto
    }

    /// O iPhone só aceita JPEG, PNG ou GIF como miniatura: WebP e outros viram JPEG aqui (DC 5101).
    static func anexar(_ dados: Data) -> UNNotificationAttachment? {
        guard let imagem = UIImage(data: dados), imagem.size.width > 1, imagem.size.height > 1,
              let jpeg = imagem.jpegData(compressionQuality: 0.85) else { return nil }
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)) != nil else { return nil }
        let arquivo = pasta.appendingPathComponent("foto.jpg")
        guard (try? jpeg.write(to: arquivo)) != nil else { return nil }
        // Página comprida: a miniatura mostra o alto dela, e não o meio.
        let proporcao = imagem.size.width / imagem.size.height
        let recorte = proporcao < 1 ? CGRect(x: 0, y: 0, width: 1, height: proporcao) : CGRect(x: (1 - 1 / proporcao) / 2, y: 0, width: 1 / proporcao, height: 1)
        return try? UNNotificationAttachment(identifier: "foto", url: arquivo,
                                             options: [UNNotificationAttachmentOptionsThumbnailClippingRectKey: recorte.dictionaryRepresentation])
    }
}
