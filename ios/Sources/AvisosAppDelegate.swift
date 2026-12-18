import UIKit
import UserNotifications

extension Notification.Name {
    static let abrirPainelPeloAviso = Notification.Name("deixacomigo.abrirPainelPeloAviso")
}

final class AvisosAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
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
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier &&
            response.notification.request.identifier == NotificacoesLocais.identificadorDoTeste {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .abrirPainelPeloAviso, object: nil)
            }
        }
        completionHandler()
    }
}
