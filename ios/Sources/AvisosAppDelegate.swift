import UIKit
import UserNotifications

extension Notification.Name {
    static let abrirPainelPeloAviso = Notification.Name("deixacomigo.abrirPainelPeloAviso")
    static let abrirEnderecoDoAviso = Notification.Name("deixacomigo.abrirEnderecoDoAviso")
}

/// Avisos do próprio app (DC 4632): pede a permissão, registra o iPhone no servidor, mostra os avisos com o app
/// aberto e faz o que os botões pedem (responder, deixa comigo, enviar a resposta pronta, abrir no painel).
final class AvisosAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let centro = UNUserNotificationCenter.current()
        centro.delegate = self
        centro.setNotificationCategories(CategoriasDC.todas)
        centro.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async { application.registerForRemoteNotifications() }
            #if DEBUG
            EnsaioDeAviso.comecar()
            #endif
        }
        // Lembretes por lugar (DC 4695): o iPhone acorda o app ao chegar; o vigia tem de existir desde a abertura.
        _ = Lugares.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        RegistroDeAvisos.shared.aparelho(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        RegistroDeAvisos.shared.registrarFalha(error)
    }

    /// Aviso sem som nem texto: tira da tela o que ele já leu em outro lugar e acerta o número do ícone (DC 5101).
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        guard let dc = userInfo["dc"] as? [String: Any], dc["tipo"] as? String == "limpar" else { completionHandler(.noData); return }
        let conversas = dc["limpar"] as? [String] ?? []
        let contador = dc["contador"] as? Int
        Task {
            await LimpezaDeAvisos.tirar(conversas)
            if let contador { try? await UNUserNotificationCenter.current().setBadgeCount(max(0, contador)) }
            completionHandler(.newData)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        var opcoes: UNNotificationPresentationOptions = [.banner, .list]
        if notification.request.content.sound != nil { opcoes.insert(.sound) }
        completionHandler(opcoes)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let conteudo = response.notification.request.content
        if conteudo.userInfo["dc"] == nil {
            // Teste local antigo: tocar volta ao painel.
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier &&
                response.notification.request.identifier == NotificacoesLocais.identificadorDoTeste {
                DispatchQueue.main.async { NotificationCenter.default.post(name: .abrirPainelPeloAviso, object: nil) }
            }
            completionHandler()
            return
        }
        let dc = AvisoDC(userInfo: conteudo.userInfo)
        let id = response.actionIdentifier
        if id == UNNotificationDismissActionIdentifier { completionHandler(); return }
        guard let dc, id != UNNotificationDefaultActionIdentifier, let acao = dc.acao(id), !acao.abre else {
            let destino = dc?.acao(id)?.url ?? dc?.url
            RegistroDeAvisos.shared.abrir(destino)
            completionHandler()
            return
        }
        let texto = (response as? UNTextInputNotificationResponse)?.userText
        let tarefa = UIApplication.shared.beginBackgroundTask(withName: "acao-do-aviso")
        Task {
            let erro = await RegistroDeAvisos.shared.fazer(acao, texto: texto)
            if let erro { RegistroDeAvisos.shared.avisarFalha(erro, titulo: conteudo.title, url: dc.url) }
            completionHandler()
            UIApplication.shared.endBackgroundTask(tarefa)
        }
    }
}
