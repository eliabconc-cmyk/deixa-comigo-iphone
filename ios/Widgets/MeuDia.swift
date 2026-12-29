import WidgetKit
import SwiftUI
import AppIntents

// Meu dia e Hábitos na tela de início (DC 5557): tarefas e hábitos de hoje que se marcam ali mesmo, sem abrir o app.
// A conta e a lista são as do painel (server/src/dia.mjs), então o número é igual ao do computador.

// MARK: - Marcar sem abrir o app

struct MarcarTarefa: AppIntent {
    static var title: LocalizedStringResource = "Concluir tarefa"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    @Parameter(title: "Tarefa") var tarefa: Int

    init() { tarefa = 0 }
    init(tarefa: Int) { self.tarefa = tarefa }

    func perform() async throws -> some IntentResult {
        _ = try await ApiDC.chamar("v1/tarefas/\(tarefa)", metodo: "PATCH", corpo: ["etapa": "feita"], tempo: 15)
        WidgetCenter.shared.reloadTimelines(ofKind: "meudia")
        return .result()
    }
}

struct MarcarHabito: AppIntent {
    static var title: LocalizedStringResource = "Marcar hábito"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    @Parameter(title: "Hábito") var habito: Int

    init() { habito = 0 }
    init(habito: Int) { self.habito = habito }

    func perform() async throws -> some IntentResult {
        // Sem valor: o servidor soma o passo do hábito (500 ml, 10 min) ou marca o dia.
        _ = try await ApiDC.chamar("v1/habitos/\(habito)/registro", metodo: "POST", corpo: [:], tempo: 15)
        for tipo in ["meudia", "habitosdia"] { WidgetCenter.shared.reloadTimelines(ofKind: tipo) }
        return .result()
    }
}

// MARK: - Peças

private enum Tinta {
    static let acento = Color(red: 0.663, green: 0.796, blue: 1)
    static let feito = Color(red: 0.435, green: 0.835, blue: 0.604)
    static let atraso = Color(red: 1, green: 0.616, blue: 0.58)
    static func daPrioridade(_ p: Int) -> Color {
        switch p {
        case 3: return Color(red: 0.898, green: 0.282, blue: 0.302)
        case 2: return Color(red: 0.933, green: 0.604, blue: 0.071)
        case 1: return Color(red: 0.231, green: 0.557, blue: 0.918)
        default: return Color.white.opacity(0.45)
        }
    }
    static func deHex(_ hex: String?) -> Color {
        guard let hex, hex.hasPrefix("#"), let n = UInt32(hex.dropFirst(), radix: 16) else { return acento }
        return Color(red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
    }
}

private struct Anel<Meio: View>: View {
    var parte: Double
    var cor: Color
    var traco: CGFloat
    @ViewBuilder var meio: Meio

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: traco)
            Circle().trim(from: 0, to: max(0, min(1, parte)))
                .stroke(cor, style: StrokeStyle(lineWidth: traco, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            meio
        }
        .padding(traco / 2)
    }
}

/// O círculo já aparece marcado no toque; a lista nova chega em seguida.
private struct EstiloMarca: ToggleStyle {
    var cor: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle().strokeBorder(cor, lineWidth: 1.8).opacity(configuration.isOn ? 0 : 1)
                Circle().fill(Tinta.feito).scaleEffect(configuration.isOn ? 1 : 0.3).opacity(configuration.isOn ? 1 : 0)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundColor(.black.opacity(0.8))
                    .opacity(configuration.isOn ? 1 : 0)
            }
            .frame(width: 19, height: 19)
            configuration.label
                .strikethrough(configuration.isOn)
                .opacity(configuration.isOn ? 0.5 : 1)
        }
        .contentShape(Rectangle())
    }
}

private struct LinhaDaTarefa: View {
    var t: PainelIphone.Dia.Tarefa
    var body: some View {
        HStack(spacing: 6) {
            Toggle(isOn: false, intent: MarcarTarefa(tarefa: t.id)) {
                Text(t.titulo).font(.system(size: 14, weight: .medium)).lineLimit(1)
            }
            .toggleStyle(EstiloMarca(cor: Tinta.daPrioridade(t.prioridade)))
            Spacer(minLength: 0)
            if t.atrasada {
                Text("atrasada").font(.system(size: 11)).foregroundColor(Tinta.atraso)
            } else if let h = t.hora {
                Text(h).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundColor(.secondary)
            }
        }
    }
}

private struct BotaoDoHabito: View {
    var h: PainelIphone.Dia.Habito
    var lado: CGFloat
    var comNome = false

    var body: some View {
        Button(intent: MarcarHabito(habito: h.id)) {
            VStack(spacing: 5) {
                Anel(parte: h.feito ? 1 : h.parte, cor: Tinta.deHex(h.cor), traco: lado > 40 ? 4.5 : 3) {
                    if h.feito {
                        Circle().fill(Tinta.deHex(h.cor)).padding(lado > 40 ? 4 : 3)
                        Image(systemName: "checkmark").font(.system(size: lado * 0.36, weight: .bold)).foregroundColor(.white)
                    } else {
                        Text(h.emoji ?? String(h.nome.prefix(1))).font(.system(size: lado * 0.44))
                    }
                }
                .frame(width: lado, height: lado)
                .invalidatableContent()
                if comNome {
                    Text(h.nome).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(h.texto.isEmpty ? " " : h.texto).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(h.feito ? "\(h.nome), feito" : "Marcar \(h.nome)")
    }
}

// MARK: - Meu dia

struct MeuDiaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "meudia", provider: ProvedorDC()) { e in MeuDiaView(e: e) }
            .configurationDisplayName("Meu dia")
            .description("Tarefas e hábitos de hoje. Toque no círculo para marcar sem abrir o app.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct MeuDiaView: View {
    var e: EntradaDC
    /// Só o teste que fotografa os tamanhos escolhe; no iPhone vale o do widget.
    var fixa: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var daTela
    private var familia: WidgetFamily { fixa ?? daTela }

    private var dia: PainelIphone.Dia? { e.painel?.dia }
    private var faltam: Int { max(0, (dia?.conta.total ?? 0) - (dia?.conta.feitos ?? 0)) }
    private var parte: Double { guard let c = dia?.conta, c.total > 0 else { return 0 }; return Double(c.feitos) / Double(c.total) }
    private var fechou: Bool { (dia?.conta.total ?? 0) > 0 && faltam == 0 }
    private var frase: String {
        guard let c = dia?.conta else { return "Meu dia" }
        if c.total == 0 { return "Dia livre" }
        return fechou ? "Tudo feito" : (faltam == 1 ? "Falta 1" : "Faltam \(faltam)")
    }

    var body: some View {
        Group {
            switch familia {
            case .accessoryCircular:
                Anel(parte: parte, cor: .white, traco: 5) {
                    if fechou { Image(systemName: "checkmark").font(.system(size: 18, weight: .bold)) } else { Text("\(faltam)").font(.system(size: 20, weight: .bold)) }
                }
                .containerBackground(for: .widget) { Color.clear }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(frase).font(.headline).widgetAccentable()
                    ForEach((dia?.tarefas ?? []).prefix(2), id: \.id) { t in Text(([t.hora, t.titulo].compactMap { $0 }).joined(separator: " ")).font(.caption).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerBackground(for: .widget) { Color.clear }
            case .accessoryInline:
                Text(dia?.tarefas.first.map { "\(faltam) · \($0.titulo)" } ?? frase)
            case .systemSmall: pequeno.fundoDC()
            default: lista.fundoDC()
            }
        }
        .widgetURL(EnderecoDC.abrir("/tarefas?v=dia"))
    }

    @ViewBuilder private var pequeno: some View {
        if dia == nil { SemDados(entrada: e) } else {
            VStack(spacing: 9) {
                Anel(parte: parte, cor: fechou ? Tinta.feito : Tinta.acento, traco: 9) {
                    if fechou {
                        Image(systemName: "checkmark").font(.system(size: 30, weight: .bold)).foregroundColor(Tinta.feito)
                    } else {
                        VStack(spacing: 0) {
                            Text("\(faltam)").font(.system(size: 32, weight: .bold)).contentTransition(.numericText())
                            Text(faltam == 1 ? "falta" : "faltam").font(.system(size: 11)).foregroundColor(.secondary)
                        }
                    }
                }
                .frame(width: 92, height: 92)
                Text(fechou ? "Tudo feito" : "Meu dia").font(.system(size: 14, weight: .semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var lista: some View {
        if let d = dia {
            let grande = familia == .systemLarge
            let cabem = grande ? (d.habitos.isEmpty ? 8 : 6) : (d.habitos.isEmpty ? 4 : 2)
            VStack(alignment: .leading, spacing: grande ? 11 : 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Meu dia").font(.system(size: 16, weight: .bold))
                    Spacer()
                    Text("\(d.conta.feitos) de \(d.conta.total)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .foregroundColor(fechou ? Tinta.feito : .secondary).contentTransition(.numericText())
                }
                if d.tarefas.isEmpty {
                    Text(d.conta.total == 0 ? "Nada marcado para hoje." : fechou ? "Tudo feito por hoje." : "Tarefas em dia. Faltam os hábitos.")
                        .font(.system(size: 14)).foregroundColor(.secondary)
                } else {
                    ForEach(d.tarefas.prefix(cabem), id: \.id) { LinhaDaTarefa(t: $0) }
                }
                Spacer(minLength: 0)
                if !d.habitos.isEmpty {
                    HStack(spacing: 11) {
                        ForEach(d.habitos.prefix(6), id: \.id) { BotaoDoHabito(h: $0, lado: grande ? 40 : 32) }
                        Spacer(minLength: 0)
                        Link(destination: EnderecoDC.abrir("/tarefas?v=dia&campo=1")) {
                            Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundColor(.black.opacity(0.85))
                                .frame(width: grande ? 40 : 32, height: grande ? 40 : 32)
                                .background(Circle().fill(Tinta.acento))
                        }
                    }
                }
            }
        } else {
            SemDados(entrada: e)
        }
    }
}

// MARK: - Hábitos

struct HabitosWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "habitosdia", provider: ProvedorDC()) { e in HabitosView(e: e) }
            .configurationDisplayName("Hábitos")
            .description("Os hábitos de hoje em anéis. Cada toque soma ou marca.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HabitosView: View {
    var e: EntradaDC
    /// Só o teste que fotografa os tamanhos escolhe; no iPhone vale o do widget.
    var fixa: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var daTela
    private var familia: WidgetFamily { fixa ?? daTela }

    var body: some View {
        Group {
            if let hs = e.painel?.dia?.habitos {
                if hs.isEmpty {
                    Text("Nenhum hábito para hoje.").font(.system(size: 14)).foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if familia == .systemSmall {
                    // O pequeno mostra um por vez: o próximo que falta.
                    BotaoDoHabito(h: hs.first { !$0.feito } ?? hs[0], lado: 82, comNome: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Hábitos").font(.system(size: 16, weight: .bold))
                            Spacer()
                            Text("\(hs.filter(\.feito).count) de \(hs.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundColor(.secondary)
                        }
                        HStack(spacing: 6) {
                            ForEach(hs.prefix(5), id: \.id) { BotaoDoHabito(h: $0, lado: 50, comNome: true).frame(maxWidth: .infinity) }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            } else {
                SemDados(entrada: e)
            }
        }
        .fundoDC()
        .widgetURL(EnderecoDC.abrir("/tarefas?v=habitos"))
    }
}

struct NovaTarefaControle: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "br.deixacomigo.app.controle.novatarefa") {
            ControlWidgetButton(action: AbrirNoDeixaComigo(caminho: "/tarefas?v=dia&campo=1")) {
                Label("Nova tarefa", systemImage: "checkmark.circle.badge.plus")
            }
        }
        .displayName("Nova tarefa")
        .description("Abre o Meu dia com o campo pronto para escrever.")
    }
}
