import SwiftUI
import UIKit
import VisionKit
import AVFoundation

/// Ler boleto pela câmera (DC 4695): a câmera acha o código de barras ou a linha digitável, o servidor confere
/// os números e mostra valor e vencimento; "Lançar" põe em Finanças e copia a linha para colar no app do banco.
struct BoletoLido: Codable, Equatable {
    var tipo: String
    var linha: String
    var linhaFormatada: String?
    var valor: Double?
    var vencimento: String?
    var banco: String?
    var descricao: String?
}

private struct RespostaDoBoleto: Codable {
    struct Lancamento: Codable { var id: String; var valor: Double?; var data: String? }
    var boleto: BoletoLido
    var lancamento: Lancamento?
    var repetido: Bool?
}

enum ApiBoleto {
    static func ler(_ codigo: String) async throws -> BoletoLido {
        let dados = try await ApiDC.chamar("v1/financas/boleto", metodo: "POST", corpo: ["codigo": codigo], tempo: 20)
        return try JSONDecoder().decode(RespostaDoBoleto.self, from: dados).boleto
    }

    /// Devolve se o boleto já estava em Finanças (lançado antes).
    static func lancar(_ codigo: String, valor: String?) async throws -> Bool {
        var corpo: [String: Any] = ["codigo": codigo, "lancar": true]
        if let valor, !valor.isEmpty { corpo["valor"] = valor }
        let dados = try await ApiDC.chamar("v1/financas/boleto", metodo: "POST", corpo: corpo, tempo: 25)
        return try JSONDecoder().decode(RespostaDoBoleto.self, from: dados).repetido ?? false
    }
}

struct TelaDoBoleto: View {
    let aoTerminar: (_ lancou: Bool) -> Void

    init(aoTerminar: @escaping (_ lancou: Bool) -> Void) { self.aoTerminar = aoTerminar }

    private enum Fase: Equatable { case lendo, conferindo, pronto(repetido: Bool) }
    @State private var fase: Fase = .lendo
    @State private var codigo = ""
    @State private var boleto: BoletoLido?
    @State private var valorDigitado = ""
    @State private var digitado = ""
    @State private var erro: String?
    @State private var ocupado = false
    @State private var cameraLiberada: Bool?

    private static let cor = Color(red: 0.545, green: 0.361, blue: 0.965)
    private var podeUsarCamera: Bool {
        cameraLiberada == true && DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        NavigationStack {
            Group {
                switch fase {
                case .lendo: lendo
                case .conferindo: conferindo
                case .pronto(let repetido): pronto(repetido)
                }
            }
            .navigationTitle("Ler boleto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { aoTerminar(false) } } }
        }
        .task {
            // A câmera pede licença uma vez; sem ela, a tela fica só com digitar ou colar a linha.
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: cameraLiberada = true
            case .notDetermined: cameraLiberada = await AVCaptureDevice.requestAccess(for: .video)
            default: cameraLiberada = false
            }
        }
    }

    // MARK: - Ler

    private var lendo: some View {
        VStack(spacing: 14) {
            if podeUsarCamera {
                LeitorDeBoleto { achado in Task { await conferir(achado) } }
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(alignment: .bottom) {
                        Text(ocupado ? "Conferindo…" : "Aponte para o código de barras ou para a linha de números")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 14)
                    }
                    .frame(maxHeight: .infinity)
            } else if cameraLiberada == nil {
                ProgressView().frame(maxHeight: .infinity)
            } else {
                Text("A câmera não está liberada para o Deixa Comigo. Digite ou cole a linha digitável abaixo, ou libere a câmera nos Ajustes do iPhone.")
                    .font(.callout).foregroundStyle(.secondary).padding(.top, 20)
            }
            if let erro { Text(erro).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center) }
            VStack(spacing: 10) {
                TextField("Ou digite a linha digitável", text: $digitado, axis: .vertical)
                    .keyboardType(.numberPad)
                    .font(.system(.body, design: .monospaced))
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                HStack(spacing: 10) {
                    Button {
                        if let texto = UIPasteboard.general.string { digitado = texto }
                    } label: { Label("Colar", systemImage: "doc.on.clipboard").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.bordered)
                    Button { Task { await conferir(digitado) } } label: {
                        Text("Conferir").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).tint(Self.cor)
                    .disabled(digitado.filter(\.isNumber).count < 44 || ocupado)
                }
            }
        }
        .padding(16)
    }

    private func conferir(_ texto: String) async {
        guard !ocupado else { return }
        let numeros = CodigoDeBoleto.candidato(de: texto) ?? texto.filter { $0.isASCII && $0.isNumber }
        guard CodigoDeBoleto.valido(numeros) else {
            erro = "Faltam números. O boleto tem 44, 47 ou 48 números."
            return
        }
        ocupado = true
        defer { ocupado = false }
        do {
            let b = try await ApiBoleto.ler(numeros)
            Vibrador.vibrar(.sucesso)
            codigo = numeros
            boleto = b
            erro = nil
            fase = .conferindo
        } catch {
            Vibrador.vibrar(.erro)
            erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui conferir agora."
        }
    }

    // MARK: - Conferir

    private var conferindo: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let b = boleto {
                    Text(b.descricao ?? b.banco ?? "Boleto").font(.headline)
                    if let v = b.valor {
                        Text(Self.reais(v)).font(.system(size: 40, weight: .bold, design: .rounded))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Este boleto não traz o valor no código.").font(.callout).foregroundStyle(.secondary)
                            TextField("Valor (ex.: 89,90)", text: $valorDigitado)
                                .keyboardType(.decimalPad)
                                .font(.title2.weight(.semibold))
                                .padding(12)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    Label(b.vencimento.map { "Vence em \(Self.data($0))" } ?? "Sem data de vencimento no código",
                          systemImage: "calendar").font(.callout)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Linha digitável").font(.caption).foregroundStyle(.secondary)
                        Text(b.linhaFormatada ?? b.linha).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    }
                    if let erro { Text(erro).font(.callout).foregroundStyle(.red) }
                    Button { Task { await lancar() } } label: {
                        Label(ocupado ? "Lançando…" : "Lançar em Finanças e copiar a linha", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent).tint(Self.cor)
                    .disabled(ocupado || (b.valor == nil && valorDigitado.isEmpty))
                    Button {
                        UIPasteboard.general.string = b.linha
                        Vibrador.vibrar(.sucesso)
                        erro = nil
                    } label: { Label("Só copiar a linha", systemImage: "doc.on.doc").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.bordered)
                    Button("Ler outro boleto") { boleto = nil; codigo = ""; digitado = ""; erro = nil; fase = .lendo }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(20)
        }
    }

    private func lancar() async {
        guard let b = boleto, !ocupado else { return }
        ocupado = true
        defer { ocupado = false }
        do {
            let repetido = try await ApiBoleto.lancar(codigo, valor: b.valor == nil ? valorDigitado : nil)
            UIPasteboard.general.string = b.linha
            Vibrador.vibrar(.sucesso)
            erro = nil
            fase = .pronto(repetido: repetido)
        } catch {
            Vibrador.vibrar(.erro)
            erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui lançar agora."
        }
    }

    // MARK: - Pronto

    private func pronto(_ repetido: Bool) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(.green)
            Text(repetido ? "Esse boleto já estava em Finanças" : "Lançado em Finanças").font(.title2.weight(.bold))
            Text("A linha digitável foi copiada. Cole no app do banco para pagar.")
                .font(.body).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Spacer()
            Button { aoTerminar(true) } label: { Text("Pronto").frame(maxWidth: .infinity, minHeight: 50) }
                .buttonStyle(.borderedProminent).tint(Self.cor)
        }
        .padding(24)
    }

    // MARK: - Formatos

    static func reais(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "pt_BR")
        return f.string(from: NSNumber(value: v)) ?? String(format: "R$ %.2f", v)
    }

    static func data(_ iso: String) -> String {
        let p = iso.split(separator: "-")
        return p.count == 3 ? "\(p[2])/\(p[1])/\(p[0])" : iso
    }
}

/// A câmera do VisionKit procurando código de barras de boleto (intercalado 2 de 5) e a linha de números.
struct LeitorDeBoleto: UIViewControllerRepresentable {
    let achou: (String) -> Void

    func makeCoordinator() -> Coordenador { Coordenador(achou: achou) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let leitor = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.i2of5, .itf14]), .text(languages: ["pt-BR"])],
            qualityLevel: .accurate, recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true, isGuidanceEnabled: true, isHighlightingEnabled: true)
        leitor.delegate = context.coordinator
        context.coordinator.leitor = leitor
        Task { @MainActor in try? leitor.startScanning() }
        return leitor
    }

    func updateUIViewController(_ leitor: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ leitor: DataScannerViewController, coordinator: Coordenador) {
        leitor.stopScanning()
    }

    final class Coordenador: NSObject, DataScannerViewControllerDelegate {
        let achou: (String) -> Void
        weak var leitor: DataScannerViewController?
        private var ultimo: String?

        init(achou: @escaping (String) -> Void) { self.achou = achou }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            olhar(allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            olhar(allItems)
        }

        private func olhar(_ itens: [RecognizedItem]) {
            for item in itens {
                let texto: String?
                switch item {
                case .barcode(let b): texto = b.payloadStringValue
                case .text(let t): texto = t.transcript
                @unknown default: texto = nil
                }
                guard let texto, let codigo = CodigoDeBoleto.candidato(de: texto), codigo != ultimo else { continue }
                ultimo = codigo
                achou(codigo)
                return
            }
        }
    }
}
