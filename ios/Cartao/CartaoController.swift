import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Ao segurar o aviso: o cartão com o que a pessoa pede, a etapa, os detalhes e a resposta pronta.
/// Os botões de baixo vêm do próprio aviso (o servidor diz quais fazem sentido para aquele item).
final class CartaoController: UIViewController, UNNotificationContentExtension {
    private let modelo = ModeloDoCartao()
    private lazy var hospedeiro = UIHostingController(rootView: CartaoView(modelo: modelo))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        hospedeiro.view.backgroundColor = .clear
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
    }

    func didReceive(_ notification: UNNotification) {
        let conteudo = notification.request.content
        let dc = AvisoDC(userInfo: conteudo.userInfo)
        modelo.titulo = conteudo.title
        modelo.corpo = conteudo.body
        modelo.aviso = dc
        if let dc {
            extensionContext?.notificationActions = dc.botoes
        }
        ajustarAltura()
        Task { @MainActor in
            modelo.foto = await Baixar.imagem(dc?.pessoa?.foto)
            ajustarAltura()
        }
    }

    private func ajustarAltura() {
        let largura = view.bounds.width > 0 ? view.bounds.width : 360
        let medida = hospedeiro.sizeThatFits(in: CGSize(width: largura, height: .greatestFiniteMagnitude))
        preferredContentSize = CGSize(width: largura, height: ceil(medida.height))
    }
}

final class ModeloDoCartao: ObservableObject {
    @Published var aviso: AvisoDC?
    @Published var titulo = ""
    @Published var corpo = ""
    @Published var foto: UIImage?
}

struct CartaoView: View {
    @ObservedObject var modelo: ModeloDoCartao

    var body: some View {
        let dc = modelo.aviso
        let cor = dc?.anel.map { Color($0.cor) } ?? Color.accentColor
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(uiImage: Avatar.desenhar(foto: modelo.foto, nome: dc?.pessoa?.nome ?? modelo.titulo, anel: dc?.anel, lado: 132))
                    .resizable().frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dc?.pessoa?.nome ?? modelo.titulo).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let meta = dc?.cartao?.meta ?? dc?.anel?.rotulo {
                        Text(meta).font(.system(size: 12.5)).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            if let c = dc?.cartao {
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.rotuloPede.uppercased()).font(.system(size: 11.5, weight: .semibold)).tracking(0.6).foregroundColor(.secondary)
                    Text(c.pede).font(.system(size: 18, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                }
                if let passo = c.passo {
                    VStack(spacing: 5) {
                        HStack(spacing: 4) {
                            ForEach(0..<c.passos.count, id: \.self) { i in
                                Capsule().fill(i < passo ? Color.primary.opacity(0.5) : i == passo ? cor : Color.primary.opacity(0.14))
                                    .frame(height: 4)
                            }
                        }
                        HStack(spacing: 0) {
                            ForEach(0..<c.passos.count, id: \.self) { i in
                                Text(c.passos[i]).font(.system(size: 11, weight: i == passo ? .semibold : .regular))
                                    .foregroundColor(i == passo ? cor : .secondary).lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, alignment: i == 0 ? .leading : i == c.passos.count - 1 ? .trailing : .center)
                            }
                        }
                    }
                }
                if !c.detalhes.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(0..<c.detalhes.count, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.detalhes[i][0]).font(.system(size: 11)).foregroundColor(.secondary)
                                Text(c.detalhes[i][1]).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.07)))
                        }
                    }
                }
                ForEach(0..<c.linhas.count, id: \.self) { i in
                    (Text(c.linhas[i][0] + ": ").font(.system(size: 13.5, weight: .semibold)) + Text(c.linhas[i][1]).font(.system(size: 13.5)))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let resposta = c.resposta {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Resposta pronta da IA").font(.system(size: 11)).foregroundColor(.secondary)
                        Text(resposta).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(RoundedCanto().fill(Color.primary.opacity(0.08)))
                }
            } else {
                Text(modelo.corpo).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Balão com o canto de baixo à esquerda menor, como uma mensagem recebida.
struct RoundedCanto: Shape {
    func path(in r: CGRect) -> Path {
        let grande: CGFloat = 14, pequeno: CGFloat = 4
        var p = Path()
        p.move(to: CGPoint(x: r.minX + grande, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - grande, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + grande), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - grande))
        p.addQuadCurve(to: CGPoint(x: r.maxX - grande, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + pequeno, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - pequeno), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + grande))
        p.addQuadCurve(to: CGPoint(x: r.minX + grande, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}
