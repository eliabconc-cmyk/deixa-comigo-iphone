import AppIntents
import Foundation

/// Pedir sem abrir o app (DC 4637): Siri, Botão de Ação, Atalhos e AirPods.
/// "E aí Siri, pedir ao Deixa Comigo" → a Siri pergunta o pedido → a IA começa a trabalhar.
struct PedirAoDeixaComigo: AppIntent {
    static var title: LocalizedStringResource = "Pedir ao Deixa Comigo"
    static var description = IntentDescription("Fale ou escreva um pedido e a IA começa a trabalhar, sem abrir o app.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Pedido", requestValueDialog: "O que você quer pedir?")
    var pedido: String

    static var parameterSummary: some ParameterSummary { Summary("Pedir \(\.$pedido) ao Deixa Comigo") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let texto = pedido.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty else { return .result(dialog: "Não ouvi o pedido. Tente de novo.") }
        do {
            try await ApiDC.criarPedido("[Pedido por voz no iPhone]\n\(texto)")
            return .result(dialog: "Mandei. A IA já começou.")
        } catch {
            return .result(dialog: IntentDialog(stringLiteral: (error as? LocalizedError)?.errorDescription ?? "Não consegui mandar agora."))
        }
    }
}

/// "E aí Siri, resumo do Deixa Comigo": o que precisa de você e o que a IA está fazendo, falado (bom no carro e no fone).
struct ResumoDoDeixaComigo: AppIntent {
    static var title: LocalizedStringResource = "Resumo do Deixa Comigo"
    static var description = IntentDescription("Ouça o que precisa de você e o que a IA está fazendo.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            let p = try await ApiDC.painel()
            return .result(dialog: IntentDialog(stringLiteral: p.fraseDoResumo))
        } catch {
            return .result(dialog: IntentDialog(stringLiteral: (error as? LocalizedError)?.errorDescription ?? "Não consegui ler o resumo agora."))
        }
    }

}

/// Abre direto o que precisa de você.
struct AbrirPrecisaDeMim: AppIntent {
    static var title: LocalizedStringResource = "O que precisa de mim"
    static var description = IntentDescription("Abre o Deixa Comigo no que está esperando você.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("/", forKey: "dc.atalho.caminho")
        NotificationCenter.default.post(name: .abrirCaminhoDoAtalho, object: "/")
        return .result()
    }
}

/// "E aí Siri, ler boleto no Deixa Comigo": abre a câmera que lê o boleto e lança em Finanças (DC 4695).
struct LerBoletoNoDeixaComigo: AppIntent {
    static var title: LocalizedStringResource = "Ler boleto"
    static var description = IntentDescription("Abre a câmera do Deixa Comigo para ler um boleto e lançar em Finanças.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        TelaNativa.pedir("boleto")
        return .result()
    }
}

/// Lembretes ao chegar num lugar (DC 4695).
struct LembretesDeLugarNoDeixaComigo: AppIntent {
    static var title: LocalizedStringResource = "Lembretes por lugar"
    static var description = IntentDescription("Abre os lembretes que avisam quando você chega a um lugar.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        TelaNativa.pedir("lugares")
        return .result()
    }
}

/// Os atalhos que aparecem sozinhos na Siri, no app Atalhos e na escolha do Botão de Ação.
struct AtalhosDoDeixaComigo: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PedirAoDeixaComigo(), phrases: [
            "Pedir ao \(.applicationName)",
            "Mandar pro \(.applicationName)",
            "\(.applicationName), anota um pedido",
            "Novo pedido no \(.applicationName)",
        ], shortTitle: "Pedir à IA", systemImageName: "mic.fill")
        AppShortcut(intent: ResumoDoDeixaComigo(), phrases: [
            "Resumo do \(.applicationName)",
            "O que tem no \(.applicationName)",
            "O que precisa de mim no \(.applicationName)",
        ], shortTitle: "Resumo falado", systemImageName: "text.bubble.fill")
        AppShortcut(intent: AbrirPrecisaDeMim(), phrases: [
            "Abrir o que precisa de mim no \(.applicationName)",
        ], shortTitle: "Precisa de mim", systemImageName: "exclamationmark.circle.fill")
        AppShortcut(intent: LerBoletoNoDeixaComigo(), phrases: [
            "Ler boleto no \(.applicationName)",
            "Pagar boleto com o \(.applicationName)",
        ], shortTitle: "Ler boleto", systemImageName: "barcode.viewfinder")
        AppShortcut(intent: LembretesDeLugarNoDeixaComigo(), phrases: [
            "Lembrete de lugar no \(.applicationName)",
            "Lembrar quando eu chegar com o \(.applicationName)",
        ], shortTitle: "Lembrete por lugar", systemImageName: "mappin.and.ellipse")
    }
}
