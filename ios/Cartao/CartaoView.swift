import SwiftUI
import UIKit

struct CartaoView: View {
    @ObservedObject var modelo: ModeloDoCartao

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let dc = modelo.aviso, let t = dc.trabalho {
                TrabalhoView(modelo: modelo, dc: dc, trabalho: t)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    CartaoDeAntes(modelo: modelo).contentShape(Rectangle()).onTapGesture { modelo.abrir() }
                    if let dc = modelo.aviso { RespostasView(modelo: modelo, dc: dc, dica: "Escreva a resposta") }
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

// MARK: - A conversa da IA, com a imagem

struct TrabalhoView: View {
    @ObservedObject var modelo: ModeloDoCartao
    let dc: AvisoDC
    let trabalho: AvisoDC.Trabalho

    private var cor: Color { dc.anel.map { Color($0.cor) } ?? .accentColor }
    private var tarefa: String { dc.pessoa?.nome ?? modelo.titulo }
    private var principal: String { trabalho.pergunta ?? trabalho.feito ?? modelo.corpo }
    private var avatar: some View {
        Image(uiImage: Avatar.desenhar(foto: modelo.foto, nome: tarefa, anel: dc.anel, lado: 132)).resizable()
    }
    private var alturaDaImagem: CGFloat {
        guard let i = modelo.imagem, i.size.width > 0 else { return 0 }
        return min(max(modelo.largura * i.size.height / i.size.width, 110), 248)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let imagem = modelo.imagem {
                    Color.clear.frame(height: alturaDaImagem)
                        .overlay(alignment: .top) { Image(uiImage: imagem).resizable().scaledToFill() }
                        .clipped()
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 0.6) }
                        .accessibilityLabel("Imagem do que a IA fez")
                        .accessibilityIdentifier("imagem-do-trabalho")
                    VStack(alignment: .leading, spacing: 7) {
                        Text(principal).font(.system(size: 19, weight: .semibold)).lineLimit(7).fixedSize(horizontal: false, vertical: true)
                        HStack(alignment: .center, spacing: 8) {
                            avatar.frame(width: 26, height: 26)
                            linhaDaTarefa.font(.system(size: 14.5)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        contexto
                    }
                    .padding(.horizontal, 16).padding(.top, 14)
                } else {
                    HStack(spacing: 12) {
                        avatar.frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tarefa).font(.system(size: 16, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            (Text(trabalho.projeto.map { "\($0) · " } ?? "").foregroundColor(.secondary) + Text(trabalho.situacao).foregroundColor(cor).fontWeight(.semibold))
                                .font(.system(size: 13.5)).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 16)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(principal).font(.system(size: 19, weight: .semibold)).lineLimit(8).fixedSize(horizontal: false, vertical: true)
                        contexto
                    }
                    .padding(.horizontal, 16).padding(.top, 14)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { modelo.abrir() }
            RespostasView(modelo: modelo, dc: dc, dica: trabalho.dica)
                .padding(.horizontal, 16).padding(.top, 15).padding(.bottom, 16)
        }
    }

    private var linhaDaTarefa: Text {
        Text(tarefa).foregroundColor(.secondary) + Text(" · ").foregroundColor(.secondary) + Text(trabalho.situacao).foregroundColor(cor).fontWeight(.semibold)
    }

    /// Com uma pergunta na frente, o que já ficou pronto vai embaixo, menor.
    @ViewBuilder private var contexto: some View {
        if trabalho.pergunta != nil, let feito = trabalho.feito {
            Text(feito).font(.system(size: 14.5)).foregroundColor(.secondary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Respostas de um toque e o campo

struct RespostasView: View {
    @ObservedObject var modelo: ModeloDoCartao
    let dc: AvisoDC
    let dica: String

    var body: some View {
        switch modelo.estado {
        case .feito(let frase):
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "checkmark.circle.fill").foregroundColor(Color(Situacao.feita.cor))
                Text(frase).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 15, weight: .medium)).frame(minHeight: 44, alignment: .center)
            .accessibilityIdentifier("resposta-entregue")
        case .enviando:
            HStack(spacing: 9) { ProgressView(); Text("Entregando") }
                .font(.system(size: 15)).foregroundColor(.secondary).frame(minHeight: 44)
        case .livre, .erro:
            VStack(alignment: .leading, spacing: 10) {
                if case .erro(let frase) = modelo.estado {
                    Text(frase).font(.system(size: 14, weight: .medium)).foregroundColor(Color(Situacao.erro.cor)).fixedSize(horizontal: false, vertical: true)
                }
                if !dc.respostas.isEmpty {
                    Fileira(espaco: 8) {
                        ForEach(dc.respostas, id: \.id) { a in
                            Button { modelo.tocar(a) } label: { Text(a.titulo).modifier(Pilula()) }
                                .buttonStyle(Aperta()).accessibilityIdentifier("resposta-\(a.id)")
                        }
                        if dc.escrever != nil, dc.respostas.contains(where: { $0.acao == "concluir" }) {
                            Button { modelo.escrever() } label: { Text("Pedir ajuste").modifier(Pilula()) }.buttonStyle(Aperta())
                        }
                    }
                }
                if dc.escrever != nil {
                    Button { modelo.escrever() } label: {
                        HStack {
                            Text(dica).foregroundColor(.secondary).lineLimit(1)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 27)).foregroundColor(Color.primary.opacity(0.28))
                        }
                        .font(.system(size: 16)).padding(.leading, 16).padding(.trailing, 9).frame(minHeight: 46)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(Aperta()).accessibilityLabel(dica).accessibilityIdentifier("campo-da-resposta")
                }
            }
        }
    }
}

struct Pilula: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 15, weight: .semibold)).foregroundColor(.primary).multilineTextAlignment(.center)
            .padding(.horizontal, 17).padding(.vertical, 8).frame(minHeight: 44)
            .background(Capsule().fill(Color.primary.opacity(0.11)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
            .contentShape(Capsule())
    }
}

struct Aperta: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1).animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// Botões em fileira que quebram para a linha de baixo quando não cabem.
struct Fileira: Layout {
    var espaco: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let l = proposal.width ?? 340
        let q = arrumar(l, subviews)
        return CGSize(width: l, height: q.last.map { $0.maxY } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, q) in zip(subviews, arrumar(bounds.width, subviews)) {
            v.place(at: CGPoint(x: bounds.minX + q.minX, y: bounds.minY + q.minY), proposal: ProposedViewSize(q.size))
        }
    }

    private func arrumar(_ largura: CGFloat, _ vistas: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, linha: CGFloat = 0
        return vistas.map { v in
            var t = v.sizeThatFits(.unspecified)
            if t.width > largura { t = v.sizeThatFits(ProposedViewSize(width: largura, height: nil)) }
            if x > 0, x + t.width > largura { x = 0; y += linha + espaco; linha = 0 }
            defer { x += t.width + espaco; linha = max(linha, t.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: t)
        }
    }
}

// MARK: - O cartão de demanda, resposta pronta e conversa com o time

struct CartaoDeAntes: View {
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
