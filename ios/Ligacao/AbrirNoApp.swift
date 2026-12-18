import AppIntents
import Foundation

extension Notification.Name {
    /// Um atalho, widget ou botão da Central de Controle pediu para abrir uma tela do painel (DC 4637).
    static let abrirCaminhoDoAtalho = Notification.Name("deixacomigo.abrirCaminhoDoAtalho")
}

/// Abre o app numa tela do painel. Vale no app (Siri, Atalhos) e nos botões da Central de Controle.
struct AbrirNoDeixaComigo: AppIntent {
    static var title: LocalizedStringResource = "Abrir no Deixa Comigo"
    static var description = IntentDescription("Abre o Deixa Comigo direto numa tela.")
    static var openAppWhenRun: Bool = true
    static var isDiscoverable: Bool = false

    @Parameter(title: "Tela") var caminho: String

    init() { caminho = "/" }
    init(caminho: String) { self.caminho = caminho }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Guardado para o app frio (ainda abrindo) e avisado para o app já aberto.
        UserDefaults.standard.set(caminho, forKey: "dc.atalho.caminho")
        NotificationCenter.default.post(name: .abrirCaminhoDoAtalho, object: caminho)
        return .result()
    }
}
