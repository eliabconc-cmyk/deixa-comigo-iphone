import WidgetKit
import SwiftUI
import UIKit

/// Uma leitura do painel para os widgets, com as fotos já baixadas (o widget não baixa imagem sozinho).
struct EntradaDC: TimelineEntry {
    var date: Date
    var painel: PainelIphone?
    var fotos: [String: UIImage]
    var semLogin: Bool
    var erro: String?

    static let exemplo = EntradaDC(date: Date(), painel: .exemplo, fotos: [:], semLogin: false, erro: nil)
}

struct ProvedorDC: TimelineProvider {
    func placeholder(in context: Context) -> EntradaDC { .exemplo }

    func getSnapshot(in context: Context, completion: @escaping (EntradaDC) -> Void) {
        if context.isPreview { completion(.exemplo); return }
        Task { completion(await Self.ler()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaDC>) -> Void) {
        Task {
            let entrada = await Self.ler()
            // O app pede para recarregar quando muda; sozinho, o widget confere a cada 15 minutos.
            completion(Timeline(entries: [entrada], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }

    static func ler() async -> EntradaDC {
        do {
            let p = try await ApiDC.painel()
            var fotos: [String: UIImage] = [:]
            let enderecos = Array(Set((p.precisa.itens.compactMap(\.foto) + p.trabalhando.itens.compactMap(\.foto)))).prefix(8)
            await withTaskGroup(of: (String, UIImage?).self) { grupo in
                for e in enderecos {
                    grupo.addTask { (e, await baixar(e)) }
                }
                for await (e, img) in grupo { if let img { fotos[e] = img } }
            }
            return EntradaDC(date: Date(), painel: p, fotos: fotos, semLogin: false, erro: nil)
        } catch ApiDC.Falha.semLogin {
            return EntradaDC(date: Date(), painel: nil, fotos: [:], semLogin: true, erro: nil)
        } catch {
            return EntradaDC(date: Date(), painel: nil, fotos: [:], semLogin: false,
                             erro: (error as? LocalizedError)?.errorDescription ?? "Sem conexão agora")
        }
    }

    private static func baixar(_ endereco: String) async -> UIImage? {
        guard let base = ApiDC.base, let url = URL(string: endereco, relativeTo: base)?.absoluteURL else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 6)
        if url.host == base.host, let s = ApiDC.sessao() { r.setValue("Bearer \(s)", forHTTPHeaderField: "Authorization") }
        guard let (dados, _) = try? await URLSession.shared.data(for: r), let img = UIImage(data: dados) else { return nil }
        // Pequena, para caber no limite de memória do widget.
        let lado: CGFloat = 96
        let formato = UIGraphicsImageRendererFormat.default()
        formato.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado), format: formato).image { _ in
            let escala = max(lado / img.size.width, lado / img.size.height)
            let t = CGSize(width: img.size.width * escala, height: img.size.height * escala)
            img.draw(in: CGRect(x: (lado - t.width) / 2, y: (lado - t.height) / 2, width: t.width, height: t.height))
        }
    }
}

// MARK: - Cores e peças comuns

enum CorDC {
    static let roxo = Color(red: 0.545, green: 0.361, blue: 0.965)
    static func da(_ situacao: String?) -> Color {
        switch situacao {
        case "precisa": return Color(red: 0.937, green: 0.294, blue: 0.294)
        case "ok": return Color(red: 0.231, green: 0.510, blue: 0.965)
        case "feita": return Color(red: 0.133, green: 0.647, blue: 0.353)
        case "erro": return Color(red: 0.941, green: 0.541, blue: 0.141)
        default: return roxo
        }
    }
}

struct Rosto: View {
    var foto: UIImage?
    var nome: String
    var cor: Color?
    var lado: CGFloat = 30

    var body: some View {
        ZStack {
            if let foto {
                Image(uiImage: foto).resizable().scaledToFill()
            } else {
                Circle().fill(Color.gray.opacity(0.35))
                Text(String(nome.prefix(1)).uppercased()).font(.system(size: lado * 0.42, weight: .semibold)).foregroundColor(.white)
            }
        }
        .frame(width: lado, height: lado)
        .clipShape(Circle())
        .padding(cor == nil ? 0 : 2.5)
        .overlay(Circle().stroke(cor ?? .clear, lineWidth: 2.2))
    }
}

struct SemDados: View {
    var entrada: EntradaDC
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: entrada.semLogin ? "person.crop.circle.badge.exclamationmark" : "wifi.exclamationmark")
                .foregroundColor(.secondary)
            Text(entrada.semLogin ? "Abra o Deixa Comigo e entre na sua conta" : (entrada.erro ?? "Sem conexão agora"))
                .font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

extension View {
    func fundoDC() -> some View {
        environment(\.colorScheme, .dark).containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.11, green: 0.11, blue: 0.14), Color(red: 0.07, green: 0.07, blue: 0.09)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}
