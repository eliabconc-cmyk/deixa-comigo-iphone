import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Ao segurar o aviso. A conversa da IA abre com a imagem do que ela fez, a pergunta, as respostas de um toque e o campo
/// para escrever (opção "Com a imagem", DC 5101). Demanda, resposta pronta e conversa com o time seguem com o cartão de
/// antes (o que pede, a etapa, os detalhes) e ganham as mesmas respostas e o mesmo campo.
final class CartaoController: UIViewController, UNNotificationContentExtension {
    private let modelo = ModeloDoCartao()
    private lazy var hospedeiro = UIHostingController(rootView: CartaoView(modelo: modelo))
    private lazy var barra = BarraDeResposta { [weak self] texto in self?.responder(texto) }
    private var aviso: UNNotification?
    private var escrevendo = false
    private var tecladoVeio = false

    override var canBecomeFirstResponder: Bool { escrevendo }
    override var inputAccessoryView: UIView? { escrevendo ? barra : nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        hospedeiro.view.backgroundColor = .clear
        hospedeiro.safeAreaRegions = []
        addChild(hospedeiro)
        hospedeiro.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hospedeiro.view)
        NSLayoutConstraint.activate([
            hospedeiro.view.topAnchor.constraint(equalTo: view.topAnchor),
            hospedeiro.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hospedeiro.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hospedeiro.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hospedeiro.didMove(toParent: self)
        modelo.tocar = { [weak self] acao in self?.fazer(acao, texto: nil) }
        modelo.escrever = { [weak self] in self?.abrirTeclado() }
        modelo.abrir = { [weak self] in
            guard let self else { return }
            // Com o teclado aberto, o toque no cartão só fecha o teclado.
            if self.escrevendo { self.fecharTeclado() } else { self.extensionContext?.performNotificationDefaultAction() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(tecladoApareceu), name: UIResponder.keyboardWillShowNotification, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if view.bounds.width > 0, abs(modelo.largura - view.bounds.width) > 0.5 {
            modelo.largura = view.bounds.width
            ajustarAltura()
        }
    }

    func didReceive(_ notification: UNNotification) {
        aviso = notification
        let conteudo = notification.request.content
        let dc = AvisoDC(userInfo: conteudo.userInfo)
        modelo.titulo = conteudo.title
        modelo.corpo = conteudo.body
        modelo.aviso = dc
        modelo.estado = .livre
        modelo.imagem = Self.anexo(conteudo)
        // As respostas e o campo ficam dentro do cartão; embaixo dele, só "Abrir no painel".
        if let dc { extensionContext?.notificationActions = dc.botoesDeFora }
        ajustarAltura()
        Task { @MainActor in
            async let foto = Baixar.imagem(dc?.pessoa?.foto)
            if modelo.imagem == nil, dc?.trabalho != nil { modelo.imagem = await Baixar.imagem(dc?.midia) }
            modelo.foto = await foto
            ajustarAltura()
        }
    }

    private static func anexo(_ conteudo: UNNotificationContent) -> UIImage? {
        guard let url = conteudo.attachments.first?.url else { return nil }
        let abriu = url.startAccessingSecurityScopedResource()
        defer { if abriu { url.stopAccessingSecurityScopedResource() } }
        return (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
    }

    private func ajustarAltura() {
        let largura = view.bounds.width > 0 ? view.bounds.width : 360
        let medida = hospedeiro.sizeThatFits(in: CGSize(width: largura, height: .greatestFiniteMagnitude))
        preferredContentSize = CGSize(width: largura, height: ceil(medida.height))
    }

    // MARK: - Escrever a resposta

    @objc private func tecladoApareceu() { tecladoVeio = true }

    private func abrirTeclado() {
        guard let dc = modelo.aviso, dc.escrever != nil else { return }
        barra.dica = dc.trabalho?.dica ?? "Escreva a resposta"
        tecladoVeio = false
        escrevendo = true
        becomeFirstResponder()
        reloadInputViews()
        barra.focar()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.escrevendo, !self.tecladoVeio, !Self.simulador || !self.barra.focado else { return }
            // Se um iPhone não abrir o teclado aqui dentro, entra o botão Responder do próprio sistema.
            self.fecharTeclado()
            self.extensionContext?.notificationActions = dc.botoes
        }
    }

    private static var simulador: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    private func fecharTeclado() {
        barra.soltar()
        escrevendo = false
        resignFirstResponder()
        reloadInputViews()
    }

    private func responder(_ texto: String) {
        guard let acao = modelo.aviso?.escrever else { return }
        fecharTeclado()
        fazer(acao, texto: texto)
    }

    // MARK: - Mandar

    private func fazer(_ acao: AvisoDC.Acao, texto: String?) {
        if case .enviando = modelo.estado { return }
        modelo.estado = .enviando
        ajustarAltura()
        Task { @MainActor in
            let erro = await enviar(acao, texto: texto)
            if let erro {
                modelo.estado = .erro(erro)
                if let texto { barra.guardar(texto) }
                ajustarAltura()
                return
            }
            barra.limpar()
            modelo.estado = .feito(FraseDoFeito.de(acao, tipo: modelo.aviso?.tipo ?? "", texto: texto))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            ajustarAltura()
            if let id = aviso?.request.identifier { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id]) }
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            extensionContext?.dismissNotificationContentExtension()
        }
    }

    private func enviar(_ acao: AvisoDC.Acao, texto: String?) async -> String? {
        #if DEBUG
        if aviso?.request.content.userInfo["dcEnsaio"] != nil {
            try? await Task.sleep(nanoseconds: 500_000_000)
            return nil
        }
        #endif
        return await AcaoDoAviso.fazer(acao, texto: texto)
    }
}

final class ModeloDoCartao: ObservableObject {
    enum Estado: Equatable { case livre, enviando, feito(String), erro(String) }
    @Published var aviso: AvisoDC?
    @Published var titulo = ""
    @Published var corpo = ""
    @Published var foto: UIImage?
    @Published var imagem: UIImage?
    @Published var largura: CGFloat = 360
    @Published var estado = Estado.livre
    var tocar: (AvisoDC.Acao) -> Void = { _ in }
    var escrever: () -> Void = {}
    var abrir: () -> Void = {}
}

// MARK: - O campo em cima do teclado

/// O campo fica preso ao alto do teclado, como nas Mensagens. O microfone do próprio teclado dita.
final class BarraDeResposta: UIView, UITextViewDelegate {
    private let texto = UITextView()
    private let rotulo = UILabel()
    private let botao = UIButton(type: .system)
    private let caixa = UIView()
    private let aoEnviar: (String) -> Void
    private lazy var alturaDoTexto = texto.heightAnchor.constraint(equalToConstant: 38)

    var dica: String { get { rotulo.text ?? "" } set { rotulo.text = newValue; texto.accessibilityLabel = newValue } }
    var focado: Bool { texto.isFirstResponder }

    init(aoEnviar: @escaping (String) -> Void) {
        self.aoEnviar = aoEnviar
        super.init(frame: CGRect(x: 0, y: 0, width: 360, height: 58))
        autoresizingMask = .flexibleHeight
        let fundo = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        caixa.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        caixa.layer.cornerRadius = 21
        caixa.layer.cornerCurve = .continuous
        texto.backgroundColor = .clear
        texto.font = .preferredFont(forTextStyle: .body)
        texto.textContainerInset = UIEdgeInsets(top: 9, left: 11, bottom: 8, right: 4)
        texto.isScrollEnabled = false
        texto.delegate = self
        texto.accessibilityIdentifier = "resposta-escrita"
        rotulo.font = texto.font
        rotulo.textColor = .placeholderText
        rotulo.isAccessibilityElement = false
        botao.setImage(UIImage(systemName: "arrow.up.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 29, weight: .semibold)), for: .normal)
        botao.tintColor = .systemBlue
        botao.accessibilityLabel = "Enviar"
        botao.accessibilityIdentifier = "enviar-resposta"
        botao.isEnabled = false
        botao.addAction(UIAction { [weak self] _ in self?.enviar() }, for: .touchUpInside)
        for v in [fundo, caixa, texto, rotulo, botao] { v.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(fundo)
        addSubview(caixa)
        caixa.addSubview(texto)
        caixa.addSubview(rotulo)
        caixa.addSubview(botao)
        NSLayoutConstraint.activate([
            fundo.topAnchor.constraint(equalTo: topAnchor), fundo.bottomAnchor.constraint(equalTo: bottomAnchor),
            fundo.leadingAnchor.constraint(equalTo: leadingAnchor), fundo.trailingAnchor.constraint(equalTo: trailingAnchor),
            caixa.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            caixa.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -8),
            caixa.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), caixa.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            texto.topAnchor.constraint(equalTo: caixa.topAnchor, constant: 2), texto.bottomAnchor.constraint(equalTo: caixa.bottomAnchor, constant: -2),
            texto.leadingAnchor.constraint(equalTo: caixa.leadingAnchor), texto.trailingAnchor.constraint(equalTo: botao.leadingAnchor),
            alturaDoTexto,
            rotulo.leadingAnchor.constraint(equalTo: texto.leadingAnchor, constant: 16), rotulo.topAnchor.constraint(equalTo: texto.topAnchor, constant: 9),
            botao.widthAnchor.constraint(equalToConstant: 44), botao.heightAnchor.constraint(equalToConstant: 42),
            botao.trailingAnchor.constraint(equalTo: caixa.trailingAnchor), botao.bottomAnchor.constraint(equalTo: caixa.bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: alturaDoTexto.constant + 20) }

    func focar() { texto.becomeFirstResponder() }
    func soltar() { texto.resignFirstResponder() }
    func limpar() { texto.text = ""; mudou() }
    /// Não saiu: o que ele escreveu continua no campo.
    func guardar(_ t: String) { texto.text = t; mudou() }

    func textViewDidChange(_ textView: UITextView) { mudou() }

    private func mudou() {
        let limpo = texto.text.trimmingCharacters(in: .whitespacesAndNewlines)
        rotulo.isHidden = !texto.text.isEmpty
        botao.isEnabled = !limpo.isEmpty
        let cabe = texto.sizeThatFits(CGSize(width: max(texto.bounds.width, 200), height: .greatestFiniteMagnitude)).height
        let altura = min(max(38, ceil(cabe)), 128)
        texto.isScrollEnabled = cabe > 128
        if altura != alturaDoTexto.constant {
            alturaDoTexto.constant = altura
            invalidateIntrinsicContentSize()
        }
    }

    private func enviar() {
        let limpo = texto.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !limpo.isEmpty { aoEnviar(limpo) }
    }
}
