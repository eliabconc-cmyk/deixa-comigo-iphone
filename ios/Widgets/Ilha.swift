import WidgetKit
import SwiftUI
import ActivityKit

/// O trabalho da IA na Dynamic Island e na tela bloqueada (DC 4637).
/// Roxo = trabalhando, vermelho = precisa de você, verde = pronto, laranja = parou com erro.
struct TrabalhoNaIlha: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrabalhoAtributos.self) { contexto in
            TelaBloqueadaDoTrabalho(estado: contexto.state)
                .activityBackgroundTint(Color(red: 0.08, green: 0.08, blue: 0.1).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(EnderecoDC.abrir(contexto.attributes.url))
        } dynamicIsland: { contexto in
            let s = contexto.state
            let cor = CorDC.da(s.situacao)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: icone(s.situacao)).font(.title2).foregroundColor(cor).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(contador(s)).font(.headline).foregroundColor(cor).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(s.titulo).font(.headline).lineLimit(1)
                        Text(s.quem).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(frase(s)).font(.subheadline.weight(.semibold)).foregroundColor(s.situacao == "ia" ? .white : cor).lineLimit(1)
                        BarraDC(feitos: s.total > 0 ? s.feitos : (s.situacao == "feita" ? 1 : 0), total: max(s.total, s.situacao == "feita" ? 1 : 0), cor: cor)
                        if s.maisTrabalhos > 0 {
                            Text("e mais \(s.maisTrabalhos) trabalhando").font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: icone(s.situacao)).foregroundColor(cor)
            } compactTrailing: {
                Text(contador(s)).font(.caption.weight(.bold)).foregroundColor(cor)
            } minimal: {
                Image(systemName: icone(s.situacao)).foregroundColor(cor)
            }
            .widgetURL(EnderecoDC.abrir(contexto.attributes.url))
            .keylineTint(cor)
        }
    }
}

private func icone(_ situacao: String) -> String {
    switch situacao {
    case "precisa": return "hand.raised.fill"
    case "feita": return "checkmark.circle.fill"
    case "erro": return "exclamationmark.triangle.fill"
    default: return "sparkles"
    }
}

private func contador(_ s: TrabalhoAtributos.ContentState) -> String {
    if s.situacao == "feita" { return "Pronto" }
    return s.total > 0 ? "\(s.feitos)/\(s.total)" : "IA"
}

private func frase(_ s: TrabalhoAtributos.ContentState) -> String {
    switch s.situacao {
    case "precisa": return "Precisa de você"
    case "feita": return "Pronto"
    case "erro": return "Parou com erro"
    default: return s.agora ?? "Trabalhando…"
    }
}

struct TelaBloqueadaDoTrabalho: View {
    var estado: TrabalhoAtributos.ContentState
    var body: some View {
        let cor = CorDC.da(estado.situacao)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: icone(estado.situacao)).font(.title3).foregroundColor(cor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(estado.titulo).font(.headline).lineLimit(1)
                    Text(estado.quem).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Text(contador(estado)).font(.subheadline.weight(.bold)).foregroundColor(cor)
            }
            HStack(spacing: 6) {
                Circle().fill(cor).frame(width: 8, height: 8)
                Text(frase(estado)).font(.subheadline.weight(.semibold)).foregroundColor(estado.situacao == "ia" ? .white : cor).lineLimit(1)
            }
            BarraDC(feitos: estado.total > 0 ? estado.feitos : 0, total: estado.total, cor: cor)
        }
        .padding(14)
        .environment(\.colorScheme, .dark)
    }
}
