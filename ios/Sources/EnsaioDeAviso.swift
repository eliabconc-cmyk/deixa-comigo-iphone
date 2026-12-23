#if DEBUG
import UIKit
import UserNotifications

/// Só na versão de teste (nunca vai no TestFlight): mostra no simulador os avisos que o servidor manda, com textos inventados,
/// para o teste de tela segurar, responder e fotografar (DC 5101). O teste passa os avisos em ENSAIO_AVISOS.
enum EnsaioDeAviso {
    /// Uma página inventada, só para o aviso ter o que mostrar.
    private static func pagina() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 900, height: 560)).pngData { c in
            UIColor(red: 0.07, green: 0.10, blue: 0.12, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 900, height: 560))
            UIColor(red: 0.16, green: 0.42, blue: 0.38, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 560, y: 60, width: 420, height: 420)).fill()
            let grande: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 62, weight: .bold), .foregroundColor: UIColor.white]
            ("Sua consulta\ncomeça aqui" as NSString).draw(at: CGPoint(x: 52, y: 120), withAttributes: grande)
            ("Agenda aberta, com horário hoje." as NSString).draw(at: CGPoint(x: 54, y: 300), withAttributes: [.font: UIFont.systemFont(ofSize: 28), .foregroundColor: UIColor(white: 1, alpha: 0.75)])
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 54, y: 380, width: 260, height: 74), cornerRadius: 37).fill()
            ("Agendar" as NSString).draw(at: CGPoint(x: 120, y: 399), withAttributes: [.font: UIFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: UIColor.black])
        }
    }

    static func comecar() {
        guard let texto = ProcessInfo.processInfo.environment["ENSAIO_AVISOS"], let dados = texto.data(using: .utf8),
              let avisos = try? JSONSerialization.jsonObject(with: dados) as? [[String: Any]] else { return }
        Task {
            let centro = UNUserNotificationCenter.current()
            centro.removeAllDeliveredNotifications()
            for (i, a) in avisos.enumerated() {
                let c = UNMutableNotificationContent()
                c.title = a["titulo"] as? String ?? ""
                c.body = a["corpo"] as? String ?? ""
                c.categoryIdentifier = a["categoria"] as? String ?? "DC_IA"
                c.threadIdentifier = a["fio"] as? String ?? "ensaio-\(i)"
                c.userInfo = ["dc": a["dc"] ?? [:], "dcEnsaio": true]
                guard let dc = AvisoDC(userInfo: c.userInfo) else { continue }
                // Jeitos de levar a miniatura: A como sai hoje; B põe depois de vestir; C sem recorte; D sem o estilo de mensagem;
                // E depois de vestir e sem recorte; F vestido sem doar a conversa ao iPhone.
                let v = a["variante"] as? String ?? "A"
                let anexo = a["imagem"] as? Bool == true ? VestirAviso.anexar(pagina(), recortar: !["C", "E"].contains(v)) : nil
                if let anexo, !["B", "E"].contains(v) { c.attachments = [anexo] }
                var pronto: UNNotificationContent = v == "D" ? c : await VestirAviso.vestir(c, dc, doar: v != "F")
                if let anexo, ["B", "E"].contains(v), let m = pronto.mutableCopy() as? UNMutableNotificationContent { m.attachments = [anexo]; pronto = m }
                if a["variante"] != nil, let m = pronto.mutableCopy() as? UNMutableNotificationContent {
                    m.body = "anexo \(anexo == nil ? "não" : "sim"), no aviso \(pronto.attachments.count)"
                    pronto = m
                }
                let quando = UNTimeIntervalNotificationTrigger(timeInterval: a["em"] as? Double ?? Double(4 + i), repeats: false)
                try? await centro.add(UNNotificationRequest(identifier: "ensaio-\(i)", content: pronto, trigger: quando))
            }
        }
    }
}
#endif
