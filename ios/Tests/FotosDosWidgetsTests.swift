import XCTest
import SwiftUI
import WidgetKit

/// Fotografa os widgets Meu dia e Hábitos (DC 5557) com dados de exemplo, para conferir o desenho sem um iPhone na mão.
@MainActor
final class FotosDosWidgetsTests: XCTestCase {
    private func foto<V: View>(_ nome: String, _ lado: CGSize, _ v: V) throws {
        let tela = v.padding(16).frame(width: lado.width, height: lado.height)
            .background(Color(red: 0.09, green: 0.09, blue: 0.115)).clipShape(RoundedRectangle(cornerRadius: 22))
            .environment(\.colorScheme, .dark).foregroundColor(.white)
        let r = ImageRenderer(content: tela)
        r.scale = 3
        let img = try XCTUnwrap(r.uiImage)
        XCTAssertGreaterThan(img.size.width, 100)
        let a = XCTAttachment(data: try XCTUnwrap(img.pngData()), uniformTypeIdentifier: "public.png")
        a.name = nome
        a.lifetime = .keepAlways
        add(a)
        if let pasta = ProcessInfo.processInfo.environment["FOTOS_DOS_WIDGETS"] {
            try? img.pngData()?.write(to: URL(fileURLWithPath: pasta).appendingPathComponent("\(nome).png"))
        }
    }

    func testFotografaTodosOsTamanhos() throws {
        let p = CGSize(width: 170, height: 170), m = CGSize(width: 364, height: 170), g = CGSize(width: 364, height: 382)
        let e = EntradaDC.exemplo
        try foto("meudia-p", p, MeuDiaView(e: e, fixa: .systemSmall))
        try foto("meudia-m", m, MeuDiaView(e: e, fixa: .systemMedium))
        try foto("meudia-g", g, MeuDiaView(e: e, fixa: .systemLarge))
        try foto("habitos-p", p, HabitosView(e: e, fixa: .systemSmall))
        try foto("habitos-m", m, HabitosView(e: e, fixa: .systemMedium))
        var pronto = e
        pronto.painel?.dia = .init(conta: .init(total: 4, feitos: 4), tarefas: [], habitos: (e.painel?.dia?.habitos ?? []).map { h in var x = h; x.feito = true; x.parte = 1; return x })
        try foto("meudia-pronto-m", m, MeuDiaView(e: pronto, fixa: .systemMedium))
        try foto("meudia-pronto-p", p, MeuDiaView(e: pronto, fixa: .systemSmall))
    }
}
