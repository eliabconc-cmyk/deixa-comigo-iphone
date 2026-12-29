import WidgetKit
import SwiftUI
import AppIntents

@main
struct WidgetsDoDeixaComigo: WidgetBundle {
    var body: some Widget {
        MeuDiaWidget()
        HabitosWidget()
        PrecisaDeVoceWidget()
        TrabalhandoWidget()
        HojeWidget()
        AtalhosWidget()
        TrabalhoNaIlha()
        PedirControle()
        NovaTarefaControle()
        PrecisaControle()
    }
}

private func abrir(_ caminho: String?) -> URL { EnderecoDC.abrir(caminho ?? "/") }

// MARK: - Precisa de você (tela inicial e bloqueada)

struct PrecisaDeVoceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "precisa", provider: ProvedorDC()) { e in PrecisaView(e: e) }
            .configurationDisplayName("Precisa de você")
            .description("Quem espera sua resposta e o que falta só o seu ok.")
            .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct PrecisaView: View {
    var e: EntradaDC
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        Group {
            switch familia {
            case .accessoryCircular: circular
            case .accessoryRectangular: retangular
            case .accessoryInline: Text(e.painel.map { $0.contador == 0 ? "Nada esperando você" : "\($0.contador) precisam de você" } ?? "Deixa Comigo")
            default: lista
            }
        }
        .widgetURL(abrir("/"))
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("\(e.painel?.contador ?? 0)").font(.system(size: 22, weight: .bold))
                Text("com você").font(.system(size: 8))
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    private var retangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(e.painel?.contador ?? 0) precisam de você").font(.headline).widgetAccentable()
            if let i = e.painel?.precisa.itens.first {
                Text(i.titulo).font(.caption).lineLimit(1)
                if let s = i.sub { Text(s).font(.caption2).lineLimit(1).foregroundColor(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
    }

    private var lista: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Circle().fill(CorDC.da("precisa")).frame(width: 7, height: 7)
                Text("PRECISA DE VOCÊ").font(.system(size: 11, weight: .bold))
                Spacer()
                Text("\(e.painel?.precisa.total ?? 0)").font(.system(size: 11, weight: .bold)).foregroundColor(.secondary)
            }
            if let p = e.painel {
                if p.precisa.itens.isEmpty {
                    Spacer()
                    Text("Nada esperando você agora 🎉").font(.subheadline).foregroundColor(.secondary)
                    Spacer()
                } else {
                    ForEach(Array(p.precisa.itens.prefix(familia == .systemLarge ? 6 : 3).enumerated()), id: \.offset) { _, i in
                        Link(destination: abrir(i.url)) {
                            HStack(spacing: 9) {
                                Rosto(foto: i.foto.flatMap { e.fotos[$0] }, nome: i.titulo, cor: CorDC.da(i.cor), lado: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(i.titulo).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    if let s = i.sub { Text(s).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(1) }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                SemDados(entrada: e)
            }
        }
        .fundoDC()
    }
}

// MARK: - Trabalhando

struct TrabalhandoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "trabalhando", provider: ProvedorDC()) { e in TrabalhandoView(e: e) }
            .configurationDisplayName("IA trabalhando")
            .description("O que a IA e o time estão fazendo agora, com o andamento.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TrabalhandoView: View {
    var e: EntradaDC
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(CorDC.roxo).frame(width: 7, height: 7)
                Text("TRABALHANDO").font(.system(size: 11, weight: .bold))
                Spacer()
                Text("\(e.painel?.trabalhando.total ?? 0)").font(.system(size: 11, weight: .bold)).foregroundColor(.secondary)
            }
            if let p = e.painel {
                if p.trabalhando.itens.isEmpty {
                    Spacer()
                    Text("A IA está livre agora").font(.subheadline).foregroundColor(.secondary)
                    Spacer()
                } else {
                    ForEach(Array(p.trabalhando.itens.prefix(familia == .systemSmall ? 2 : 3).enumerated()), id: \.offset) { _, t in
                        Link(destination: abrir(t.url)) {
                            HStack(spacing: 8) {
                                Rosto(foto: t.foto.flatMap { e.fotos[$0] }, nome: t.titulo, cor: nil, lado: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(t.titulo).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                                    BarraDC(feitos: t.etapas?.feitos ?? 0, total: t.etapas?.total ?? 0, cor: CorDC.roxo)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                SemDados(entrada: e)
            }
        }
        .fundoDC()
        .widgetURL(abrir("/ia"))
    }
}

struct BarraDC: View {
    var feitos: Int
    var total: Int
    var cor: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.13))
                Capsule().fill(cor).frame(width: total > 0 ? g.size.width * CGFloat(feitos) / CGFloat(total) : g.size.width * 0.12)
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Hoje

struct HojeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "hoje", provider: ProvedorDC()) { e in HojeView(e: e) }
            .configurationDisplayName("Seu dia")
            .description("Quanto foi resolvido, o que está com você e com a IA, e o próximo combinado.")
            .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

struct HojeView: View {
    var e: EntradaDC
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        if familia == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                if let prox = e.painel?.hoje.proximos.first {
                    Text(hora(prox.quando) + " " + prox.titulo).font(.headline).lineLimit(1).widgetAccentable()
                    if let s = prox.sub { Text(s).font(.caption).lineLimit(1) }
                } else {
                    Text("Hoje").font(.headline).widgetAccentable()
                    Text("\(e.painel?.hoje.feitas ?? 0) resolvidas · \(e.painel?.hoje.comVoce ?? 0) com você").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(abrir("/"))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("HOJE").font(.system(size: 11, weight: .bold)).foregroundColor(CorDC.da("feita"))
                if let h = e.painel?.hoje {
                    Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                        GridRow { numero(h.feitas, "feitas", "feita"); numero(h.comVoce, "com você", "precisa") }
                        GridRow { numero(h.naIa, "na IA", "ia"); numero(h.erro, "erro", "erro") }
                    }
                } else {
                    SemDados(entrada: e)
                }
                Spacer(minLength: 0)
            }
            .fundoDC()
            .widgetURL(abrir("/"))
        }
    }

    private func numero(_ n: Int, _ rotulo: String, _ cor: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.system(size: 20, weight: .bold)).foregroundColor(CorDC.da(cor))
            Text(rotulo).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
    }

    private func hora(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
        let s = DateFormatter()
        s.locale = Locale(identifier: "pt_BR")
        s.dateFormat = "HH:mm"
        return s.string(from: d)
    }
}

// MARK: - Atalhos

struct AtalhosWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "atalhos", provider: ProvedorDC()) { _ in AtalhosView() }
            .configurationDisplayName("Acesso rápido")
            .description("Pedir à IA, ver o que precisa de você, tarefas e WhatsApp.")
            .supportedFamilies([.systemSmall])
    }
}

struct AtalhosView: View {
    var body: some View {
        Grid(horizontalSpacing: 7, verticalSpacing: 7) {
            GridRow {
                botao("mic.fill", "Pedir", "/ia", destaque: true)
                botao("exclamationmark.circle", "Com você", "/")
            }
            GridRow {
                botao("checkmark", "Tarefas", "/tarefas")
                botao("bubble.left.fill", "WhatsApp", "/conversas")
            }
        }
        .fundoDC()
    }

    private func botao(_ icone: String, _ nome: String, _ caminho: String, destaque: Bool = false) -> some View {
        Link(destination: abrir(caminho)) {
            VStack(spacing: 4) {
                Image(systemName: icone).font(.system(size: 17, weight: .semibold))
                Text(nome).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).fill(destaque ? CorDC.roxo : Color.white.opacity(0.1)))
        }
    }
}

// MARK: - Central de Controle e botões da tela bloqueada (iOS 18)

struct PedirControle: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "br.deixacomigo.app.controle.pedir") {
            ControlWidgetButton(action: AbrirNoDeixaComigo(caminho: "/ia")) {
                Label("Pedir à IA", systemImage: "mic.fill")
            }
        }
        .displayName("Pedir à IA")
        .description("Abre o Deixa Comigo para fazer um pedido.")
    }
}

struct PrecisaControle: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "br.deixacomigo.app.controle.precisa") {
            ControlWidgetButton(action: AbrirNoDeixaComigo(caminho: "/")) {
                Label("Precisa de mim", systemImage: "exclamationmark.circle.fill")
            }
        }
        .displayName("Precisa de mim")
        .description("Abre o que está esperando você no Deixa Comigo.")
    }
}
