import SwiftUI
import CoreLocation
import MapKit
import UserNotifications

/// Lembrete ao chegar num lugar (DC 4695): "quando eu chegar no escritório, me lembra de…".
/// Guardado só neste iPhone. O iPhone vigia a região (até 20) e o app avisa ao entrar, mesmo fechado.
struct LembreteDeLugar: Codable, Identifiable, Equatable {
    var id = UUID()
    var texto: String
    var lugar: String
    var latitude: Double
    var longitude: Double
    var raio: Double
    var repetir: Bool
    var criadoEm = Date()
}

final class Lugares: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Lugares()
    private static let chave = "dc.lugares"
    static let maximo = 20

    @Published private(set) var lembretes: [LembreteDeLugar] = []
    @Published private(set) var permissao: CLAuthorizationStatus = .notDetermined
    private let gestor = CLLocationManager()
    private var esperandoPosicao: [(CLLocation?) -> Void] = []

    override init() {
        super.init()
        permissao = gestor.authorizationStatus
        gestor.delegate = self
        gestor.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if let dados = UserDefaults.standard.data(forKey: Self.chave),
           let lista = try? JSONDecoder().decode([LembreteDeLugar].self, from: dados) {
            lembretes = lista
        }
        sincronizar()
    }

    var vigiaComAppFechado: Bool { permissao == .authorizedAlways }

    func adicionar(_ l: LembreteDeLugar) {
        guard lembretes.count < Self.maximo else { return }
        lembretes.append(l)
        guardar()
        // "Sempre" só é pedido quando há o primeiro lembrete (o iPhone explica e a pessoa escolhe).
        if permissao == .notDetermined || permissao == .authorizedWhenInUse { gestor.requestAlwaysAuthorization() }
        sincronizar()
    }

    func remover(_ id: UUID) {
        lembretes.removeAll { $0.id == id }
        guardar()
        sincronizar()
    }

    /// Onde a pessoa está agora (para "usar onde estou agora").
    func posicaoAtual() async -> CLLocation? {
        await withCheckedContinuation { c in
            DispatchQueue.main.async { self.posicaoAtual { c.resume(returning: $0) } }
        }
    }

    private func posicaoAtual(_ pronto: @escaping (CLLocation?) -> Void) {
        esperandoPosicao.append(pronto)
        if permissao == .notDetermined { gestor.requestWhenInUseAuthorization(); return }
        guard permissao == .authorizedAlways || permissao == .authorizedWhenInUse else { return entregarPosicao(nil) }
        gestor.requestLocation()
    }

    private func entregarPosicao(_ local: CLLocation?) {
        let lista = esperandoPosicao
        esperandoPosicao = []
        DispatchQueue.main.async { lista.forEach { $0(local) } }
    }

    private func guardar() {
        if let dados = try? JSONEncoder().encode(lembretes) { UserDefaults.standard.set(dados, forKey: Self.chave) }
    }

    /// As regiões vigiadas pelo iPhone seguem a lista: entra o que é novo, sai o que foi apagado.
    private func sincronizar() {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let ids = Set(lembretes.map(\.id.uuidString))
        for r in gestor.monitoredRegions where r.identifier.hasPrefix("dc.lugar.") && !ids.contains(String(r.identifier.dropFirst(9))) {
            gestor.stopMonitoring(for: r)
        }
        let vigiadas = Set(gestor.monitoredRegions.map(\.identifier))
        for l in lembretes where !vigiadas.contains("dc.lugar." + l.id.uuidString) {
            let raio = min(max(l.raio, 100), gestor.maximumRegionMonitoringDistance)
            let regiao = CLCircularRegion(center: CLLocationCoordinate2D(latitude: l.latitude, longitude: l.longitude),
                                          radius: raio, identifier: "dc.lugar." + l.id.uuidString)
            regiao.notifyOnEntry = true
            regiao.notifyOnExit = false
            gestor.startMonitoring(for: regiao)
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.permissao = manager.authorizationStatus
            if !self.esperandoPosicao.isEmpty {
                if self.permissao == .authorizedAlways || self.permissao == .authorizedWhenInUse { manager.requestLocation() }
                else if self.permissao != .notDetermined { self.entregarPosicao(nil) }
            }
            self.sincronizar()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        entregarPosicao(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        entregarPosicao(nil)
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard region.identifier.hasPrefix("dc.lugar.") else { return }
        let id = String(region.identifier.dropFirst(9))
        DispatchQueue.main.async {
            guard let l = self.lembretes.first(where: { $0.id.uuidString == id }) else { return }
            let c = UNMutableNotificationContent()
            c.title = "Chegou: \(l.lugar)"
            c.body = l.texto
            c.sound = .default
            c.categoryIdentifier = "DC_GERAL"
            c.userInfo = ["dc": ["tipo": "geral", "url": "/"]]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "dc.lugar.\(id).\(Int(Date().timeIntervalSince1970))", content: c, trigger: nil))
            if !l.repetir { self.remover(l.id) }
        }
    }
}

// MARK: - Telas

struct TelaDosLugares: View {
    let aoFechar: () -> Void
    @ObservedObject private var lugares = Lugares.shared
    @State private var novo = false

    init(aoFechar: @escaping () -> Void) { self.aoFechar = aoFechar }

    var body: some View {
        NavigationStack {
            List {
                if lugares.lembretes.isEmpty {
                    Section {
                        Text("Ex.: quando chegar no escritório, me lembrar de levar o contrato. O aviso chega na hora em que você chega, mesmo com o app fechado.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach(lugares.lembretes) { l in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(l.texto).font(.body.weight(.semibold))
                            Text("\(l.lugar) · \(Int(l.raio)) m · \(l.repetir ? "toda vez" : "uma vez")")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .swipeActions { Button(role: .destructive) { lugares.remover(l.id) } label: { Label("Apagar", systemImage: "trash") } }
                    }
                } footer: {
                    if !lugares.lembretes.isEmpty && !lugares.vigiaComAppFechado {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Para avisar com o app fechado, a localização do Deixa Comigo precisa estar em \"Sempre\".")
                            Button("Abrir os Ajustes do iPhone") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Lembretes por lugar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar", action: aoFechar) }
                ToolbarItem(placement: .primaryAction) {
                    Button { novo = true } label: { Label("Novo", systemImage: "plus") }
                        .disabled(lugares.lembretes.count >= Lugares.maximo)
                }
            }
            .sheet(isPresented: $novo) { NovoLembreteDeLugar { novo = false } }
        }
    }
}

struct NovoLembreteDeLugar: View {
    let aoFechar: () -> Void
    @State private var texto = ""
    @State private var busca = ""
    @State private var achados: [MKMapItem] = []
    @State private var buscando = false
    @State private var lugar: (nome: String, coordenada: CLLocationCoordinate2D)?
    @State private var raio: Double = 200
    @State private var repetir = true
    @State private var aviso: String?

    private static let cor = Color(red: 0.545, green: 0.361, blue: 0.965)

    init(aoFechar: @escaping () -> Void) { self.aoFechar = aoFechar }

    var body: some View {
        NavigationStack {
            Form {
                Section("O que lembrar") {
                    TextField("Ex.: levar o contrato", text: $texto, axis: .vertical)
                }
                Section("Onde") {
                    if let lugar {
                        Label(lugar.nome, systemImage: "mappin.circle.fill").foregroundStyle(Self.cor)
                    }
                    Button { usarOndeEstou() } label: { Label("Usar onde estou agora", systemImage: "location.fill") }
                    HStack {
                        TextField("Ou procure um endereço", text: $busca).onSubmit { procurar() }
                        if buscando { ProgressView() } else if !busca.isEmpty { Button("Procurar") { procurar() } }
                    }
                    ForEach(achados, id: \.self) { item in
                        Button {
                            lugar = (item.name ?? "Lugar", item.placemark.coordinate)
                            achados = []
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name ?? "Lugar")
                                Text(item.placemark.title ?? "").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let aviso { Text(aviso).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Quando") {
                    Picker("Distância", selection: $raio) {
                        Text("100 m").tag(100.0)
                        Text("200 m").tag(200.0)
                        Text("500 m").tag(500.0)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Toda vez que eu chegar", isOn: $repetir)
                }
                Section {
                    Text("Na primeira vez, o iPhone pergunta se o Deixa Comigo pode usar a localização. Escolha \"Sempre\" para o aviso chegar com o app fechado.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Novo lembrete")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", action: aoFechar) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { salvar() }
                        .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || lugar == nil)
                }
            }
        }
    }

    private func usarOndeEstou() {
        aviso = "Procurando onde você está…"
        Task { @MainActor in
            guard let local = await Lugares.shared.posicaoAtual() else {
                aviso = "Não consegui sua localização. Libere a localização do Deixa Comigo nos Ajustes."
                return
            }
            aviso = nil
            lugar = ("Onde estou agora", local.coordinate)
            if let m = try? await CLGeocoder().reverseGeocodeLocation(local).first {
                lugar = (m.name ?? m.thoroughfare ?? "Onde estou agora", local.coordinate)
            }
        }
    }

    private func procurar() {
        let q = busca.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        buscando = true
        let pedido = MKLocalSearch.Request()
        pedido.naturalLanguageQuery = q
        Task { @MainActor in
            let resposta = try? await MKLocalSearch(request: pedido).start()
            buscando = false
            achados = Array((resposta?.mapItems ?? []).prefix(6))
            aviso = achados.isEmpty ? "Não achei esse endereço. Tente com a cidade." : nil
        }
    }

    private func salvar() {
        guard let lugar else { return }
        Lugares.shared.adicionar(LembreteDeLugar(texto: texto.trimmingCharacters(in: .whitespacesAndNewlines), lugar: lugar.nome,
                                                 latitude: lugar.coordenada.latitude, longitude: lugar.coordenada.longitude,
                                                 raio: raio, repetir: repetir))
        aoFechar()
    }
}
