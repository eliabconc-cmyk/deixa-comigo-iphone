import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// "Compartilhar → Deixa Comigo" (DC 4637): qualquer link, foto, print, PDF, vídeo curto ou texto vira um pedido para a IA,
/// com o que fazer, o projeto e uma instrução escrita ou ditada pelo microfone do teclado.
final class ShareViewController: UIViewController {
    private let modelo = FolhaModelo()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        modelo.fechar = { [weak self] enviado in
            if enviado {
                self?.extensionContext?.completeRequest(returningItems: nil)
            } else {
                self?.extensionContext?.cancelRequest(withError: NSError(domain: "br.deixacomigo", code: 0))
            }
        }
        let host = UIHostingController(rootView: FolhaView(modelo: modelo))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
        let itens = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await modelo.carregar(itens) }
    }
}

// MARK: - O que foi compartilhado

struct Conteudo: Identifiable {
    enum Tipo { case link, texto, imagem, arquivo }
    let id = UUID()
    var tipo: Tipo
    var nome: String
    var texto: String?
    var dados: Data?
    var previa: UIImage?
}

enum Acao: String, CaseIterable, Identifiable {
    case concorrente, referencia, demanda, conversa, pesquisa, depois
    var id: String { rawValue }
    var nome: String {
        switch self {
        case .concorrente: return "Analisar concorrente"
        case .referencia: return "Usar como referência"
        case .demanda: return "Criar demanda"
        case .conversa: return "Continuar conversa"
        case .pesquisa: return "Pesquisar a fundo"
        case .depois: return "Guardar para depois"
        }
    }
    var icone: String {
        switch self {
        case .concorrente: return "magnifyingglass"
        case .referencia: return "star"
        case .demanda: return "checkmark"
        case .conversa: return "bubble.left"
        case .pesquisa: return "books.vertical"
        case .depois: return "clock"
        }
    }
    var cor: Color {
        switch self {
        case .concorrente: return Color(red: 0.86, green: 0.15, blue: 0.47)
        case .referencia: return Color(red: 0.15, green: 0.39, blue: 0.92)
        case .demanda: return Color(red: 0.02, green: 0.59, blue: 0.41)
        case .conversa: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .pesquisa: return Color(red: 0.01, green: 0.52, blue: 0.78)
        case .depois: return Color(red: 0.42, green: 0.42, blue: 0.45)
        }
    }
    /// O começo do pedido para a IA (a instrução dele vem depois).
    var instrucao: String {
        switch self {
        case .concorrente: return "Analise este concorrente: o que oferecem, preço, promessa, prova, página e anúncio. Diga o que fazem melhor que a gente e o que dá para aproveitar."
        case .referencia: return "Guarde isto como referência e diga, em poucas linhas, o que dá para aproveitar no projeto."
        case .demanda: return ""
        case .conversa: return ""
        case .pesquisa: return "Pesquise a fundo sobre isto, com fontes, e me traga a conclusão primeiro."
        case .depois: return "Guardei isto para ver depois."
        }
    }
}

@MainActor
final class FolhaModelo: ObservableObject {
    @Published var conteudos: [Conteudo] = []
    @Published var carregando = true
    @Published var acao: Acao = .demanda
    @Published var projetos: [PainelIphone.Projeto] = []
    @Published var projeto: String? = nil
    @Published var conversas: [ConversaCurta] = []
    @Published var conversa: Int? = nil
    @Published var instrucao = ""
    @Published var enviando = false
    @Published var progresso = ""
    @Published var erro: String?
    @Published var pronto = false
    var fechar: (Bool) -> Void = { _ in }

    var semLogin: Bool { ApiDC.sessao() == nil }

    func carregar(_ itens: [NSExtensionItem]) async {
        var lista: [Conteudo] = []
        for item in itens {
            if let texto = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines), !texto.isEmpty {
                lista.append(Conteudo(tipo: .texto, nome: "Texto", texto: texto))
            }
            for provedor in item.attachments ?? [] {
                if let c = await Self.ler(provedor) { lista.append(c) }
            }
        }
        // O mesmo link pode vir duas vezes (no texto e como link).
        var vistos = Set<String>()
        conteudos = lista.filter { c in
            guard let t = c.texto else { return true }
            return vistos.insert(t).inserted
        }
        carregando = false
        if !semLogin {
            async let p = try? ApiDC.painel()
            async let c = try? ApiDC.conversasRecentes()
            projetos = (await p)?.projetos ?? []
            conversas = (await c) ?? []
        }
    }

    private static func ler(_ p: NSItemProvider) async -> Conteudo? {
        func tem(_ t: UTType) -> Bool { p.hasItemConformingToTypeIdentifier(t.identifier) }
        if tem(.image) {
            if let dados = await carregarDados(p, .image), let img = UIImage(data: dados) {
                let reduzida = reduzir(img, maximo: 2048)
                return Conteudo(tipo: .imagem, nome: p.suggestedName.map { $0 + ".jpg" } ?? "imagem.jpg",
                                dados: reduzida.jpegData(compressionQuality: 0.82), previa: reduzida)
            }
        }
        if tem(.pdf) || tem(.movie) || tem(.spreadsheet) || tem(.presentation) || tem(.text) && !tem(.plainText) || tem(.data) && !tem(.url) && !tem(.plainText) {
            let tipo: UTType = tem(.pdf) ? .pdf : tem(.movie) ? .movie : .data
            if let (dados, nome) = await carregarArquivo(p, tipo) {
                return Conteudo(tipo: .arquivo, nome: nome, dados: dados)
            }
        }
        if tem(.url), let url = await carregarItem(p, .url) as? URL {
            if url.isFileURL, let dados = try? Data(contentsOf: url) {
                return Conteudo(tipo: .arquivo, nome: url.lastPathComponent, dados: dados)
            }
            return Conteudo(tipo: .link, nome: url.host ?? "Link", texto: url.absoluteString)
        }
        if tem(.plainText), let texto = await carregarItem(p, .plainText) as? String {
            return Conteudo(tipo: .texto, nome: "Texto", texto: texto)
        }
        return nil
    }

    private static func carregarItem(_ p: NSItemProvider, _ t: UTType) async -> NSSecureCoding? {
        await withCheckedContinuation { c in
            p.loadItem(forTypeIdentifier: t.identifier, options: nil) { item, _ in c.resume(returning: item) }
        }
    }

    private static func carregarDados(_ p: NSItemProvider, _ t: UTType) async -> Data? {
        await withCheckedContinuation { c in
            _ = p.loadDataRepresentation(forTypeIdentifier: t.identifier) { dados, _ in c.resume(returning: dados) }
        }
    }

    private static func carregarArquivo(_ p: NSItemProvider, _ t: UTType) async -> (Data, String)? {
        await withCheckedContinuation { c in
            _ = p.loadFileRepresentation(forTypeIdentifier: t.identifier) { url, _ in
                guard let url, let dados = try? Data(contentsOf: url) else { c.resume(returning: nil); return }
                c.resume(returning: (dados, p.suggestedName.flatMap { n in url.pathExtension.isEmpty ? n : "\(n).\(url.pathExtension)" } ?? url.lastPathComponent))
            }
        }
    }

    private static func reduzir(_ img: UIImage, maximo: CGFloat) -> UIImage {
        let lado = max(img.size.width, img.size.height)
        guard lado > maximo else { return img }
        let escala = maximo / lado
        let tamanho = CGSize(width: img.size.width * escala, height: img.size.height * escala)
        let formato = UIGraphicsImageRendererFormat.default()
        formato.scale = 1
        return UIGraphicsImageRenderer(size: tamanho, format: formato).image { _ in img.draw(in: CGRect(origin: .zero, size: tamanho)) }
    }

    /// O texto que vai para a IA: o que fazer, a instrução dele e os links ou textos compartilhados.
    func textoDoPedido() -> String {
        var partes: [String] = []
        if !acao.instrucao.isEmpty { partes.append(acao.instrucao) }
        let minha = instrucao.trimmingCharacters(in: .whitespacesAndNewlines)
        if !minha.isEmpty { partes.append(minha) }
        let textos = conteudos.compactMap { c -> String? in
            switch c.tipo {
            case .link: return c.texto.map { "Link: \($0)" }
            case .texto: return c.texto.map { "Texto compartilhado:\n\($0)" }
            default: return nil
            }
        }
        partes.append(contentsOf: textos)
        if partes.isEmpty { partes.append("Veja o que eu compartilhei.") }
        return "[Compartilhado do iPhone]\n" + partes.joined(separator: "\n\n")
    }

    func enviar() async {
        guard !enviando else { return }
        erro = nil
        enviando = true
        defer { enviando = false }
        do {
            var anexos: [String] = []
            let arquivos = conteudos.filter { $0.dados != nil }
            for (i, c) in arquivos.enumerated() {
                progresso = arquivos.count > 1 ? "Enviando \(i + 1) de \(arquivos.count)…" : "Enviando…"
                guard let dados = c.dados else { continue }
                if c.tipo == .arquivo && dados.count > 25_000_000 {
                    throw ApiDC.Falha.servidor("\(c.nome) passa de 25 MB. Mande um trecho menor ou pelo painel.")
                }
                anexos.append(try await ApiDC.enviarAnexo(dados, nome: c.nome, imagem: c.tipo == .imagem))
            }
            progresso = "Mandando para a IA…"
            if acao == .conversa, let conversa {
                try await ApiDC.continuar(conversa, texto: textoDoPedido(), anexos: anexos)
            } else {
                try await ApiDC.criarPedido(textoDoPedido(), anexos: anexos, projeto: projeto, rodar: acao != .depois)
            }
            pronto = true
            try? await Task.sleep(nanoseconds: 900_000_000)
            fechar(true)
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - A folha

struct FolhaView: View {
    @ObservedObject var modelo: FolhaModelo
    @FocusState private var focado: Bool
    private let roxo = Color(red: 0.545, green: 0.361, blue: 0.965)

    var body: some View {
        NavigationView {
            Group {
                if modelo.pronto {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundColor(roxo)
                        Text(modelo.acao == .depois ? "Guardado no Deixa Comigo" : "Enviado. A IA já começou.").font(.headline)
                    }
                } else if modelo.semLogin {
                    VStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.exclamationmark").font(.system(size: 44)).foregroundColor(.secondary)
                        Text(ApiDC.Falha.semLogin.errorDescription ?? "").multilineTextAlignment(.center).padding(.horizontal, 28)
                    }
                } else {
                    formulario
                }
            }
            .navigationTitle("Deixa Comigo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { modelo.fechar(false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if !modelo.semLogin && !modelo.pronto {
                        Button("Enviar") { Task { await modelo.enviar() } }
                            .font(.body.weight(.semibold))
                            .disabled(modelo.enviando || modelo.carregando || (modelo.acao == .conversa && modelo.conversa == nil))
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .tint(roxo)
    }

    private var formulario: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                previa
                rotulo("O que fazer")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Acao.allCases) { a in botaoAcao(a) }
                }
                if modelo.acao == .conversa {
                    rotulo("Qual conversa")
                    if modelo.conversas.isEmpty {
                        Text("Carregando suas conversas…").font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(modelo.conversas) { c in
                        Button { modelo.conversa = c.id } label: {
                            HStack {
                                Text(c.titulo).lineLimit(1).foregroundColor(.primary)
                                Spacer()
                                if modelo.conversa == c.id { Image(systemName: "checkmark").foregroundColor(roxo) }
                            }
                            .padding(.vertical, 10).padding(.horizontal, 12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                        }
                    }
                } else {
                    rotulo("Projeto")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            chip("A IA escolhe", selecionado: modelo.projeto == nil) { modelo.projeto = nil }
                            ForEach(modelo.projetos, id: \.pasta) { p in
                                chip(p.nome, selecionado: modelo.projeto == p.pasta) { modelo.projeto = p.pasta }
                            }
                        }
                    }
                }
                rotulo("Sua instrução (opcional)")
                ZStack(alignment: .topLeading) {
                    if modelo.instrucao.isEmpty {
                        Text("Escreva ou toque no microfone do teclado para falar").foregroundColor(.secondary)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                    }
                    TextEditor(text: $modelo.instrucao)
                        .focused($focado)
                        .frame(minHeight: 84)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .scrollContentBackgroundOculto()
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                if let erro = modelo.erro {
                    Label(erro, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundColor(.orange)
                }
                Button { focado = false; Task { await modelo.enviar() } } label: {
                    HStack(spacing: 8) {
                        if modelo.enviando { ProgressView().tint(.white) }
                        Text(modelo.enviando ? modelo.progresso : modelo.acao == .depois ? "Guardar" : "Mandar para a IA")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 16).fill(roxo))
                    .foregroundColor(.white)
                }
                .disabled(modelo.enviando || modelo.carregando || (modelo.acao == .conversa && modelo.conversa == nil))
                .accessibilityIdentifier("mandar")
            }
            .padding(16)
        }
    }

    @ViewBuilder private var previa: some View {
        if modelo.carregando {
            HStack { ProgressView(); Text("Lendo o que você compartilhou…").foregroundColor(.secondary) }
        } else if modelo.conteudos.isEmpty {
            Text("Nada para mandar aqui. Escreva a instrução abaixo.").font(.footnote).foregroundColor(.secondary)
        } else {
            ForEach(modelo.conteudos.prefix(4)) { c in
                HStack(spacing: 10) {
                    if let img = c.previa {
                        Image(uiImage: img).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        Image(systemName: c.tipo == .link ? "link" : c.tipo == .texto ? "text.alignleft" : "doc")
                            .font(.title3).frame(width: 52, height: 52)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color(.tertiarySystemBackground)))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.nome).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let t = c.texto { Text(t).font(.caption).foregroundColor(.secondary).lineLimit(2) }
                        else if let d = c.dados { Text(ByteCountFormatter.string(fromByteCount: Int64(d.count), countStyle: .file)).font(.caption).foregroundColor(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
            }
            if modelo.conteudos.count > 4 {
                Text("e mais \(modelo.conteudos.count - 4)").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func rotulo(_ t: String) -> some View {
        Text(t.uppercased()).font(.caption.weight(.semibold)).foregroundColor(.secondary).padding(.top, 2)
    }

    private func botaoAcao(_ a: Acao) -> some View {
        Button { modelo.acao = a } label: {
            HStack(spacing: 8) {
                Image(systemName: a.icone).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    .frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 8).fill(a.cor))
                Text(a.nome).font(.subheadline.weight(.semibold)).foregroundColor(.primary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 13).fill(modelo.acao == a ? roxo.opacity(0.16) : Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(modelo.acao == a ? roxo : .clear, lineWidth: 1.5))
        }
        .accessibilityIdentifier("acao-\(a.rawValue)")
    }

    private func chip(_ t: String, selecionado: Bool, _ toque: @escaping () -> Void) -> some View {
        Button(action: toque) {
            Text(t).font(.subheadline.weight(selecionado ? .semibold : .regular))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(selecionado ? roxo : Color(.secondarySystemBackground)))
                .foregroundColor(selecionado ? .white : .primary)
        }
    }
}

private extension View {
    @ViewBuilder func scrollContentBackgroundOculto() -> some View {
        if #available(iOS 16.0, *) { self.scrollContentBackground(.hidden) } else { self }
    }
}
