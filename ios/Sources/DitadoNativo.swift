import AVFoundation
import Speech
import UIKit

/// Ditado com o reconhecimento de voz do próprio iPhone (DC 4695), no lugar do ditado pelo servidor.
/// A página pede por {tipo:'ditado', acao:'comecar'|'parar'|'abortar', id}; o app responde com
/// window.__dcDitadoNativo({id, evento:'inicio'|'fala'|'resultado'|'erro'|'fim', texto?, final?, erro?}).
/// - O motor de áudio fica ligado do começo ao fim; os trechos de reconhecimento se renovam sozinhos
///   (pausa na fala, limite de ~1 min da Apple ou erro passageiro) sem cortar o que a pessoa fala.
/// - Fone Bluetooth entra como microfone; trocar de fone no meio reinstala a captura sem perder o texto.
@MainActor
final class DitadoNativo {
    typealias Enviar = (_ evento: [String: Any]) -> Void

    private let enviar: Enviar
    private let motor = AVAudioEngine()
    /// O pedido de reconhecimento que recebe o áudio, lido direto da captura (fora da fila principal, na ordem).
    private let caixa = CaixaDoPedido()
    /// Cada ditado tem a sua geração: resposta atrasada de um ditado anterior não mexe no atual.
    private var geracao = 0
    private var usarNoAparelho = true
    private var reconhecedor: SFSpeechRecognizer?
    private var id: String?
    private var pedido: SFSpeechAudioBufferRecognitionRequest?
    private var tarefas: [Int: SFSpeechRecognitionTask] = [:]
    private var trechos = TrechosDoDitado()
    private var trechoAtual: Int?
    private var ultimoTextoEm = Date.distantPast
    private var textoDoTrecho = ""
    private var relogio: Timer?
    private var falando = false
    private var silencioDesde = Date()
    private var falhasSeguidas = 0
    private var parando = false
    private var observadores: [NSObjectProtocol] = []

    /// Pausa na fala que fecha o trecho (o texto daquele pedaço fica final e o próximo começa limpo).
    private let pausaFecha: TimeInterval = 1.6
    /// Trecho muito longo sem pausa: fecha antes do limite de ~1 min do reconhecimento pela internet.
    private let trechoMaximo: TimeInterval = 50
    private var trechoComecouEm = Date()

    init(enviar: @escaping Enviar) { self.enviar = enviar }

    var ativo: Bool { id != nil }
    var idAtual: String? { id }

    // MARK: - Pedidos da página

    func comecar(id novo: String, lingua: String) {
        if id != nil { abortar(id: id!) }
        id = novo
        geracao += 1
        parando = false
        falhasSeguidas = 0
        Task { await prepararEComecar(lingua: lingua, id: novo) }
    }

    func parar(id pedido: String) {
        guard id == pedido, !parando else { return }
        parando = true
        pararCaptura()
        self.pedido?.endAudio()
        // Espera um pouco o texto final do último trecho; depois fecha o que sobrou.
        let esperando = id
        let g = geracao
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard let self, self.id == esperando, self.geracao == g else { return }
            self.terminar()
        }
        if !trechos.temAberto { terminar() }
    }

    func abortar(id pedido: String) {
        guard id == pedido else { return }
        let atual = id
        limpar()
        if let atual { enviar(["id": atual, "evento": "fim"]) }
    }

    // MARK: - Começo

    private func prepararEComecar(lingua: String, id esperado: String) async {
        let fala = await Self.permissaoDeFala()
        guard id == esperado else { return }
        guard fala == .authorized else { return falhar("negado") }
        guard await Self.permissaoDoMicrofone() else { return falhar("negado") }
        guard id == esperado else { return }
        let r = SFSpeechRecognizer(locale: Locale(identifier: lingua)) ?? SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
        guard let r, r.isAvailable else { return falhar("indisponivel") }
        reconhecedor = r
        usarNoAparelho = r.supportsOnDeviceRecognition
        do {
            let sessao = AVAudioSession.sharedInstance()
            try sessao.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker, .duckOthers])
            try sessao.setActive(true, options: [])
            try instalarCaptura()
            motor.prepare()
            try motor.start()
        } catch {
            return falhar("audio")
        }
        observar()
        novoTrecho()
        enviar(["id": esperado, "evento": "inicio"])
        relogio?.invalidate()
        relogio = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.conferirPausa() }
        }
    }

    private func instalarCaptura() throws {
        let entrada = motor.inputNode
        entrada.removeTap(onBus: 0)
        let formato = entrada.outputFormat(forBus: 0)
        guard formato.sampleRate > 0, formato.channelCount > 0 else { throw NSError(domain: "dc.ditado", code: 1) }
        let caixa = self.caixa
        entrada.installTap(onBus: 0, bufferSize: 1024, format: formato) { [weak self] buffer, _ in
            caixa.pedido?.append(buffer)
            let nivel = DitadoNativo.nivel(buffer)
            Task { @MainActor in self?.ouviu(nivel) }
        }
    }

    // MARK: - Trechos

    private func novoTrecho() {
        guard let reconhecedor, id != nil else { return }
        let p = SFSpeechAudioBufferRecognitionRequest()
        p.shouldReportPartialResults = true
        p.taskHint = .dictation
        if usarNoAparelho && reconhecedor.supportsOnDeviceRecognition { p.requiresOnDeviceRecognition = true }
        p.addsPunctuation = true
        let n = trechos.abrir()
        pedido = p
        caixa.pedido = p
        let g = geracao
        trechoAtual = n
        textoDoTrecho = ""
        trechoComecouEm = Date()
        tarefas[n] = reconhecedor.recognitionTask(with: p) { [weak self] resultado, erro in
            let texto = resultado?.bestTranscription.formattedString
            let final = resultado?.isFinal ?? false
            let codigo = (erro as NSError?)?.code
            Task { @MainActor in
                guard let self, self.geracao == g else { return }
                self.chegou(trecho: n, texto: texto, final: final, erro: erro != nil, codigo: codigo)
            }
        }
    }

    /// Fecha o trecho atual e abre outro, com o áudio seguindo para o novo sem pausa.
    private func virarTrecho() {
        guard let atual = trechoAtual, let p = pedido else { return }
        novoTrecho()
        p.endAudio()
        // Se a Apple não mandar o final em 2 s, fecha com o último texto que mostrou.
        let g = geracao
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, self.geracao == g, self.id != nil else { return }
            self.mandar(self.trechos.fechar(atual))
            self.tarefas[atual]?.cancel()
            self.tarefas[atual] = nil
        }
    }

    private func chegou(trecho n: Int, texto: String?, final: Bool, erro: Bool, codigo: Int?) {
        guard id != nil else { return }
        if let texto, !texto.isEmpty {
            falhasSeguidas = 0
            if n == trechoAtual { textoDoTrecho = texto; ultimoTextoEm = Date() }
            mandar(trechos.resultado(n, texto: texto, final: final))
        }
        if final || erro {
            mandar(trechos.fechar(n))
            tarefas[n] = nil
            if parando {
                if !trechos.temAberto { terminar() }
                return
            }
            if n == trechoAtual {
                // A tarefa da Apple acabou sozinha (limite, silêncio longo ou erro): segue num trecho novo.
                if erro && (texto ?? "").isEmpty && !DitadoNativo.erroDeSilencio(codigo) {
                    // Reconhecimento no aparelho sem o idioma baixado: segue pela Apple, sem contar como falha.
                    if usarNoAparelho { usarNoAparelho = false } else { falhasSeguidas += 1 }
                }
                if falhasSeguidas >= 4 { return falhar("rede") }
                novoTrecho()
            }
        }
    }

    private func mandar(_ saidas: [TrechosDoDitado.Saida]) {
        guard let id else { return }
        for s in saidas { enviar(["id": id, "evento": "resultado", "texto": s.texto, "final": s.final]) }
    }

    // MARK: - Fala e pausa

    private func ouviu(_ nivel: Float) {
        let voz = nivel > 0.012
        if voz {
            if !falando, Date().timeIntervalSince(silencioDesde) > 0.6, let id { enviar(["id": id, "evento": "fala"]) }
            falando = true
        } else if falando {
            falando = false
            silencioDesde = Date()
        }
    }

    private func conferirPausa() {
        guard id != nil, !parando, trechoAtual != nil else { return }
        let pausa = !falando && Date().timeIntervalSince(silencioDesde) > pausaFecha && Date().timeIntervalSince(ultimoTextoEm) > pausaFecha
        let longo = Date().timeIntervalSince(trechoComecouEm) > trechoMaximo
        if !textoDoTrecho.isEmpty && (pausa || longo) { virarTrecho() }
    }

    // MARK: - Fim

    private func terminar() {
        guard let atual = id else { return }
        mandar(trechos.fecharTodos())
        limpar()
        enviar(["id": atual, "evento": "fim"])
    }

    private func falhar(_ motivo: String) {
        guard let atual = id else { return }
        mandar(trechos.fecharTodos())
        limpar()
        enviar(["id": atual, "evento": "erro", "erro": motivo])
        enviar(["id": atual, "evento": "fim"])
    }

    private func pararCaptura() {
        relogio?.invalidate()
        relogio = nil
        if motor.isRunning { motor.stop() }
        motor.inputNode.removeTap(onBus: 0)
    }

    private func limpar() {
        pararCaptura()
        for t in tarefas.values { t.cancel() }
        tarefas = [:]
        pedido?.endAudio()
        pedido = nil
        caixa.pedido = nil
        geracao += 1
        trechoAtual = nil
        trechos = TrechosDoDitado()
        textoDoTrecho = ""
        falando = false
        id = nil
        parando = false
        for o in observadores { NotificationCenter.default.removeObserver(o) }
        observadores = []
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func observar() {
        let centro = NotificationCenter.default
        for o in observadores { centro.removeObserver(o) }
        observadores = [
            // Ligação ou outro app pegou o microfone: entrega o que foi dito e termina.
            centro.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] aviso in
                let tipo = (aviso.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                guard tipo == .began else { return }
                Task { @MainActor in if let self, let id = self.id { self.parar(id: id) } }
            },
            // Fone entrou ou saiu: a captura muda de formato; reinstala sem perder o texto.
            centro.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] aviso in
                let motivo = (aviso.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                guard motivo == .newDeviceAvailable || motivo == .oldDeviceUnavailable else { return }
                Task { @MainActor in self?.trocouDeMicrofone() }
            },
            centro.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in if let self, let id = self.id { self.parar(id: id) } }
            },
        ]
    }

    private func trocouDeMicrofone() {
        guard id != nil, !parando else { return }
        do {
            if motor.isRunning { motor.stop() }
            try instalarCaptura()
            motor.prepare()
            try motor.start()
        } catch {
            falhar("audio")
        }
    }

    // MARK: - Ajudantes

    /// Silêncio longo ou cancelamento normal da Apple não contam como falha.
    nonisolated static func erroDeSilencio(_ codigo: Int?) -> Bool {
        guard let codigo else { return true }
        return [1110, 216, 301, 203, 1107].contains(codigo)
    }

    nonisolated static func nivel(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let canal = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let n = Int(buffer.frameLength)
        var soma: Float = 0
        for i in stride(from: 0, to: n, by: 4) { soma += canal[i] * canal[i] }
        return (soma / Float(max(1, n / 4))).squareRoot()
    }

    static func permissaoDeFala() async -> SFSpeechRecognizerAuthorizationStatus {
        let atual = SFSpeechRecognizer.authorizationStatus()
        if atual != .notDetermined { return atual }
        return await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
    }

    static func permissaoDoMicrofone() async -> Bool {
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return true
            case .denied: return false
            default: return await AVAudioApplication.requestRecordPermission()
            }
        }
        let sessao = AVAudioSession.sharedInstance()
        switch sessao.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await withCheckedContinuation { c in sessao.requestRecordPermission { c.resume(returning: $0) } }
        }
    }
}

/// O pedido de reconhecimento atual, guardado com trava: a captura de áudio roda fora da fila principal.
final class CaixaDoPedido: @unchecked Sendable {
    private let trava = NSLock()
    private var _pedido: SFSpeechAudioBufferRecognitionRequest?
    var pedido: SFSpeechAudioBufferRecognitionRequest? {
        get { trava.lock(); defer { trava.unlock() }; return _pedido }
        set { trava.lock(); _pedido = newValue; trava.unlock() }
    }
}
