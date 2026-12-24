import SwiftUI

/// **El cierre de mes en el iPhone** (C1–C11 del handoff «Cierre de mes»).
///
/// Las cuentas llegan hechas en `ResumenCierre`; aquí solo se enseñan y se
/// recoge lo que se escribe a mano. Una nota del handoff manda en casi todo:
/// **se guarda al salir de cada campo**, para que otra persona pueda seguir.
///
/// El PDF (C18), la primera vez (C20) y los avisos en el resto de la app
/// (C12–C17) no están aquí todavía: por eso no hay ningún botón de PDF.

// MARK: - C1 · La lista de meses

struct CierreDeMesView: View {
    @State private var vm = CierreViewModel.compartido
    @State private var anio: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                if let p = vm.porCerrar { tarjeta(p) }
                if vm.primero == nil && vm.cargado && vm.error == nil {
                    ContentUnavailableView(L.t("Todavía no se ha cerrado ningún mes", "No month has been closed yet"),
                                           systemImage: "calendar.badge.checkmark")
                }
                if vm.anios.count > 1 {
                    Picker(L.t("Año", "Year"), selection: Binding(get: { elegido }, set: { anio = $0 })) {
                        ForEach(vm.anios, id: \.self) { Text(String($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if vm.primero != nil { lista }
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
        }
        .overlay { if !vm.cargado { ProgressView() } }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Cierre de mes", "Month-end close"), nil)
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.cargar() }
        .refreshable { await vm.cargar() }
    }

    private var elegido: Int { anio ?? vm.anios.last ?? 0 }

    /// Destacado, solo el mes más antiguo sin cerrar: se cierran en orden.
    private func tarjeta(_ p: String) -> some View {
        let c = vm.vigente(p)
        let pasos = c.map { vm.pasos($0.uid) } ?? []
        let hechos = pasos.filter { $0.estado == .hecho || $0.estado == .avisa }.count
        let espera = c?.estado == .porFirmar
        let mes = FechasCierre.mes(p)
        return VStack(alignment: .leading, spacing: 10) {
            Text(L.t("Toca cerrar", "Next to close")).font(.subheadline).foregroundStyle(Color(hex: 0xBFD8CB))
            Text(FechasCierre.mesAnio(p)).font(.title.bold())
            if !pasos.isEmpty {
                HStack(spacing: 4) {
                    ForEach(pasos.indices, id: \.self) { i in
                        Capsule().fill(i < hechos ? Color(hex: 0x7FE0AF) : .white.opacity(0.18)).frame(height: 6)
                    }
                }
                .accessibilityHidden(true)
            }
            Text(espera ? L.t("Falta la segunda firma", "Second signature missing")
                 : pasos.isEmpty ? estado(c)
                 : estado(c) + " · " + L.t("\(hechos) de \(pasos.count) pasos", "\(hechos) of \(pasos.count) steps"))
                .font(.subheadline).foregroundStyle(Color(hex: 0xBFD8CB))
            NavigationLink { MesDeCierreView(periodo: p) } label: {
                Text(espera ? L.t("Ver \(mes)", "View \(mes)") : L.t("Seguir con \(mes)", "Continue with \(mes)"))
                    .font(.body.weight(.semibold)).foregroundStyle(Color(hex: 0x0B3D26))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("seguirCierre")
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x0B3D26), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func estado(_ c: CierreFila?) -> String {
        guard let c, vm.empezado(c) else { return L.t("Abierto", "Open") }
        return c.version > 1 ? L.t("Reabierto", "Reopened") : L.t("En preparación", "In preparation")
    }

    @ViewBuilder
    private var lista: some View {
        let meses = vm.meses(elegido)
        TarjetaCierre {
            ForEach(meses, id: \.self) { p in
                if p != meses.first { Divider() }
                fila(p)
            }
            if let t = anteriores {
                if !meses.isEmpty { Divider() }
                HStack(spacing: 12) {
                    PlacaCierre("lock", .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("Antes del primer cierre", "Before the first close"))
                        Text(t).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Lo anterior al primer cierre también está bloqueado.
    private var anteriores: String? {
        guard let p = vm.primero, vm.ultimoCerrado != nil, p.hasPrefix(String(elegido)), !p.hasSuffix("-01") else { return nil }
        let de = "\(elegido)-01", a = FechasCierre.mover(p, -1)
        return de == a
            ? L.t("\(FechasCierre.Mes(de)): bloqueado, sin conciliar", "\(FechasCierre.Mes(de)): locked, not reconciled")
            : L.t("\(FechasCierre.Mes(de)) a \(FechasCierre.mes(a)): bloqueados, sin conciliar uno por uno",
                  "\(FechasCierre.Mes(de)) to \(FechasCierre.mes(a)): locked, not reconciled one by one")
    }

    @ViewBuilder
    private func fila(_ p: String) -> some View {
        if let c = vm.vigente(p), c.bloquea {
            NavigationLink { MesDeCierreView(periodo: p) } label: {
                FilaCierre {
                    PlacaCierre("lock", Paleta.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FechasCierre.Mes(p))
                        Group {
                            if let q = c.cerradoPor { Text(L.t("Cerró \(q)", "Closed by \(q)")) }
                            if let q = c.firmadoPor { Text(L.t("Firmó \(q)", "Signed by \(q)")) }
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(Money.saldo(c.resumen?.libros.fin ?? 0)).fontWeight(.semibold).monospacedDigit()
                        Label(L.t("Cerrado", "Closed"), systemImage: "lock")
                            .labelStyle(EtiquetaCierre()).foregroundStyle(Paleta.brand)
                    }
                    Flecha()
                }
                .padding(.vertical, 12).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            let curso = p == vm.mesEnCurso
            FilaCierre {
                PlacaCierre(curso ? "clock" : "lock.open", .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(FechasCierre.Mes(p))
                    if curso {
                        let d = FechasCierre.largo(FechasCierre.mover(p, 1) + "-01")
                        Text(L.t("Se puede cerrar desde el \(d)", "Can be closed starting \(d)"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Label(curso ? L.t("En curso", "In progress") : L.t("Abierto", "Open"), systemImage: curso ? "clock" : "lock.open")
                    .labelStyle(EtiquetaCierre()).foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Un mes: preparándose o cerrado

/// La misma pantalla sigue abierta al cerrar: cambia de C2 a C10 ella sola.
struct MesDeCierreView: View {
    let periodo: String
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        Group {
            if let c = vm.vigente(periodo) {
                if c.bloquea { MesCerradoView(uid: c.uid) } else { PrepararMesView(uid: c.uid) }
            } else {
                VStack(spacing: 16) {
                    if let e = vm.error {
                        Text(e).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
                .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
                .task { await vm.empezar(periodo) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - C2 · Preparar el mes

struct PrepararMesView: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(Navegacion.self) private var nav: Navegacion?
    @State private var contando = false
    @State private var cerrando = false

    private var c: CierreFila? { vm.cierre(uid) }
    private var escribe: Bool { Permisos.vigentes(sesion).escribe }

    var body: some View {
        let pasos = vm.pasos(uid)
        let faltan = pasos.filter { $0.estado == .impide }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                if let r = vm.resumen(uid) {
                    if faltan > 0 {
                        FranjaCierre(.naranja, "exclamationmark.circle",
                                     faltan == 1 ? L.t("Falta 1 cosa para cerrar", "1 thing left before closing")
                                     : L.t("Faltan \(faltan) cosas para cerrar", "\(faltan) things left before closing"),
                                     L.t("Se guarda solo: puede seguir otra persona", "Saves on its own: someone else can continue"))
                    } else {
                        FranjaCierre(.verde, "checkmark", L.t("Todo listo para cerrar", "Everything’s ready to close"),
                                     L.t("No queda nada pendiente", "Nothing left to do"))
                    }
                    if let q = c?.devueltoPor, let nota = c?.devueltoNota, !nota.isEmpty {
                        AvisoCierre(titulo: L.t("Nota de \(q)", "Note from \(q)"), detalle: nota, simbolo: "arrow.uturn.backward")
                    }
                    TarjetaCierre {
                        ForEach(pasos) { p in
                            if p.id != pasos.first?.id { Divider().padding(.leading, 40) }
                            paso(p)
                        }
                    }
                    avisos(r)
                    BotonCierre(L.t("Revisar y cerrar", "Review and close")) { cerrando = true }
                        .disabled(faltan > 0 || !vm.conConexion || !escribe)
                        .accessibilityIdentifier("revisarYCerrar")
                    if !vm.conConexion {
                        PieCierre(L.t("Para cerrar hace falta conexión", "You need to be online to close"))
                    }
                } else if vm.error == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(FechasCierre.mesAnio(c?.periodo ?? ""),
                       c.map { $0.version > 1 ? L.t("Reabierto", "Reopened") : L.t("En preparación", "In preparation") })
        .task { await vm.calcular(uid) }
        // Al volver de aprobar un movimiento o de emparejar una línea.
        .sincronizable { await vm.calcular(uid) }
        .sheet(isPresented: $contando) { HojaEfectivo(uid: uid) }
        .sheet(isPresented: $cerrando) { HojaCerrarMes(uid: uid) }
    }

    @ViewBuilder
    private func paso(_ p: PasoCierre) -> some View {
        switch p.clase {
        case .porRevisar:
            Button { nav?.pestana = .revisar } label: { filaPaso(p) }.buttonStyle(.plain)
        case .cortes:
            NavigationLink { DepositosView() } label: { filaPaso(p) }.buttonStyle(.plain)
        case .cuenta(let id):
            NavigationLink { ConciliarCuentaView(uid: uid, cuenta: id) } label: { filaPaso(p) }
                .buttonStyle(.plain).accessibilityIdentifier("cuenta-\(id)")
        case .caja:
            Button { contando = true } label: { filaPaso(p) }.buttonStyle(.plain).accessibilityIdentifier("pasoCaja")
        case .iglesia:
            // Sin entrada mientras espera; apagarla atenuaría también el texto.
            if p.estado == .espera { filaPaso(p) } else {
                NavigationLink { IglesiaEnteraView(uid: uid) } label: { filaPaso(p) }
                    .buttonStyle(.plain).accessibilityIdentifier("pasoIglesia")
            }
        }
    }

    private func filaPaso(_ p: PasoCierre) -> some View {
        HStack(spacing: 12) {
            MarcaPaso(estado: p.estado)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.titulo)
                Text(p.detalle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Flecha()
        }
        .padding(.vertical, 11).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func avisos(_ r: ResumenCierre) -> some View {
        let sin = r.aviso("sin_comprobante"), viejas = r.aviso("partida_vieja")
        if sin > 0 || viejas > 0 {
            let gastos = vm.detalles[uid]?.sinComprobante ?? []
            VStack(alignment: .leading, spacing: 10) {
                TituloCierre(L.t("Solo avisa", "Just a heads-up"))
                TarjetaCierre {
                    if sin > 0 {
                        NavigationLink {
                            if gastos.count == 1 { MovimientoDelCierre(id: gastos[0].id) } else { GastosSinComprobante(gastos: gastos) }
                        } label: {
                            filaAviso(TextosCierre.sinComprobante(sin),
                                      gastos.count == 1 ? "\(gastos[0].titulo) · \(Money.fmt(gastos[0].monto))" : nil)
                        }
                        .buttonStyle(.plain).disabled(gastos.isEmpty)
                    }
                    if sin > 0 && viejas > 0 { Divider().padding(.leading, 40) }
                    if viejas > 0, let cuenta = r.cuentas.first(where: { $0.pendientes.contains { $0.dias > 90 } }) {
                        let suyas = r.pendientes.filter { $0.dias > 90 }
                        NavigationLink { PartidasView(cuenta: cuenta, periodo: r.periodo) } label: {
                            filaAviso(TextosCierre.viejas(viejas, r, hace: true),
                                      suyas.count == 1 ? "\(TextosCierre.medio(suyas[0])) · \(Money.fmt(abs(suyas[0].monto)))" : nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                PieCierre(L.t("Esto no impide cerrar. Sale escrito en el PDF.",
                              "This doesn’t block closing. It’s written in the PDF."))
            }
        }
    }

    private func filaAviso(_ titulo: String, _ detalle: String?) -> some View {
        HStack(spacing: 12) {
            MarcaPaso(estado: .avisa)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                if let detalle { Text(detalle).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Flecha()
        }
        .padding(.vertical, 11).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Lo que se repite en C2, C8 y C9.
enum TextosCierre {
    static func sinComprobante(_ n: Int) -> String {
        n == 1 ? L.t("1 gasto sin comprobante", "1 expense without receipt")
            : L.t("\(n) gastos sin comprobante", "\(n) expenses without receipt")
    }
    static func esCheque(_ p: ResumenCierre.Partida) -> Bool {
        let m = p.metodo.lowercased()
        return p.clase == "gasto" && (m.hasPrefix("cheque") || m.hasPrefix("check"))
    }
    /// «Cheque 1042», «Transferencia»… o lo que sea la partida.
    static func medio(_ p: ResumenCierre.Partida) -> String {
        if esCheque(p) {
            let numero = p.metodo.split(separator: " ").dropFirst().joined(separator: " ")
            return L.t("Cheque", "Check") + (numero.isEmpty ? "" : " " + numero)
        }
        return p.metodo
    }
    static func viejas(_ n: Int, _ r: ResumenCierre, hace: Bool) -> String {
        let cheques = r.pendientes.filter { $0.dias > 90 }.allSatisfy(esCheque)
        let de = hace ? "de hace más de 90 días" : "de más de 90 días"
        switch (cheques, n == 1) {
        case (true, true): return L.t("1 cheque \(de)", "1 check over 90 days old")
        case (true, false): return L.t("\(n) cheques \(de)", "\(n) checks over 90 days old")
        case (false, true): return L.t("1 partida \(de)", "1 item over 90 days old")
        case (false, false): return L.t("\(n) partidas \(de)", "\(n) items over 90 days old")
        }
    }
    /// «1 gasto sin comprobante y 1 cheque de más de 90 días».
    static func avisos(_ r: ResumenCierre) -> String {
        var t: [String] = []
        for a in r.avisos where a.cuantos > 0 {
            switch a.aviso {
            case "sin_comprobante": t.append(sinComprobante(a.cuantos))
            case "partida_vieja": t.append(viejas(a.cuantos, r, hace: false))
            case "corte_sin_depositar":
                t.append(a.cuantos == 1 ? L.t("1 corte sin depositar", "1 batch not deposited")
                         : L.t("\(a.cuantos) cortes sin depositar", "\(a.cuantos) batches not deposited"))
            case "corte_sin_firma":
                t.append(a.cuantos == 1 ? L.t("1 corte sin segunda firma", "1 batch without second signature")
                         : L.t("\(a.cuantos) cortes sin segunda firma", "\(a.cuantos) batches without second signature"))
            default: break
            }
        }
        guard t.count > 1 else { return t.first ?? "" }
        return t.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + t.last!
    }
}

/// La ficha de un movimiento a partir de su id, que es lo que manda el servidor.
struct MovimientoDelCierre: View {
    let id: String
    @State private var m: Movimiento?
    @State private var buscado = false

    var body: some View {
        Group {
            if let m { MovimientoDetalle(m: m) } else if buscado {
                ContentUnavailableView(L.t("No está en este aparato", "Not on this device"), systemImage: "doc.questionmark")
            } else { ProgressView() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { m = try? await repositorioMovimientos().porId(id); buscado = true }
    }
}

/// El corte de un depósito. **No por `Navegacion.corteDestacado`**: ese lo
/// recoge también la raíz de Tesorería, y sacaría a la persona del cierre.
struct CorteDelCierre: View {
    let deposito: String
    @State private var corte: Corte?
    @State private var buscado = false

    var body: some View {
        Group {
            if let corte { CorteDetalle(corte: corte) } else if buscado {
                ContentUnavailableView(L.t("No está en este aparato", "Not on this device"), systemImage: "doc.questionmark")
            } else { ProgressView() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            corte = (try? await repositorioDepositos().cortes(estado: .depositado))?.first { $0.deposito?.id == deposito }
            buscado = true
        }
    }
}

private struct GastosSinComprobante: View {
    let gastos: [DetalleCierre.Renglon]
    var body: some View {
        ScrollView {
            TarjetaCierre {
                ForEach(gastos) { g in
                    if g.id != gastos.first?.id { Divider() }
                    NavigationLink { MovimientoDelCierre(id: g.id) } label: {
                        HStack {
                            CifraCierre(g.titulo, FechasCierre.corto(g.dia), Money.fmt(g.monto))
                            Flecha()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(TextosCierre.sinComprobante(gastos.count), nil)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - C3 · Conciliar una cuenta

struct ConciliarCuentaView: View {
    let uid: String
    let cuenta: String
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(Navegacion.self) private var nav: Navegacion?
    @State private var texto = ""
    @State private var corte = Date()
    @State private var listo = false
    @State private var lineas: [LineaCierre] = []
    @State private var fallo: String?
    @FocusState private var escribiendo: Bool
    @Environment(\.dynamicTypeSize) private var letra

    private var fila: CierreFila? { vm.cierre(uid) }
    private var c: ResumenCierre.Cuenta? { vm.resumen(uid)?.cuentas.first { $0.cuenta == cuenta } }
    private var editable: Bool { fila?.estado == .preparando && Permisos.vigentes(sesion).escribe }
    private var periodo: String { fila?.periodo ?? "" }

    var body: some View {
        ScrollView {
            if let c {
                VStack(alignment: .leading, spacing: 20) {
                    // Con la letra muy grande, fija taparía los campos.
                    if letra.isAccessibilitySize { franja(c) }
                    campos(c)
                    if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
                    // Si ya cuadra, las líneas sueltas son lo único que falta y
                    // van primero (C3c); si no, primero las cuentas (C3b).
                    let sola = diferencia(c) == 0
                    if editable && sola && c.sinApuntar > 0 { sueltas(c) }
                    segunElBanco(c)
                    if editable, let d = diferencia(c), d != 0 {
                        NavigationLink { DiferenciaView(uid: uid, cuenta: cuenta) } label: {
                            RotuloBoton(L.t("Encontrar la diferencia", "Find the difference"), estilo: .suave)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("encontrarDiferencia")
                    }
                    if editable && !sola && c.sinApuntar > 0 { sueltas(c) }
                    if !c.pendientes.isEmpty {
                        let n = c.pendientes.count
                        NavigationLink { PartidasView(cuenta: c, periodo: periodo) } label: {
                            RotuloBoton(n == 1 ? L.t("Ver 1 partida pendiente", "View 1 outstanding item")
                                        : L.t("Ver \(n) partidas pendientes", "View \(n) outstanding items"), estilo: .suave)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("verPartidas")
                    }
                    if !c.hastaFinDeMes.isEmpty { finDeMes(c) }
                    if c.hastaFinDeMes.isEmpty || quedaAlgoMas(c) { libros(c) }
                }
                .padding(.horizontal, Esp.pantalla).padding(.top, 12).padding(.bottom, 24)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // Fija bajo la barra, también con el teclado abierto.
        .safeAreaInset(edge: .top, spacing: 0) {
            if let c, !letra.isAccessibilitySize {
                franja(c).padding(.horizontal, Esp.pantalla).padding(.vertical, 6)
                    .background(Color(.systemGroupedBackground))
            }
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(c?.rotuloCorto ?? "", c.map {
            [$0.esTarjeta ? L.t("Tarjeta", "Card") : ($0.institucion ?? ""), FechasCierre.mes(periodo)]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        })
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(L.t("Listo", "Done")) { escribiendo = false }
            }
        }
        .task { await preparar() }
        // Al apuntar o emparejar una línea en Banco, sale de aquí.
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in Task { await recalcular() } }
        .onChange(of: escribiendo) { _, dentro in if !dentro { Task { await guardarSaldo() } } }
        .onChange(of: corte) { _, d in if listo { Task { await guardarCorte(d) } } }
        .onDisappear { Task { await guardarSaldo() } }
    }

    private func preparar() async {
        guard let c, !listo else { if let c { lineas = await vm.lineas(c) }; return }
        texto = c.saldoFinal.map { Money.saldo($0 * c.signo) } ?? ""
        corte = FechasCierre.fecha(c.hasta)
        lineas = await vm.lineas(c)
        // El `onChange` de poner la fecha salta en la vuelta siguiente.
        try? await Task.sleep(nanoseconds: 50_000_000)
        listo = true
    }

    private func recalcular() async {
        await vm.calcular(uid)
        if let c { lineas = await vm.lineas(c) }
    }

    private var escrito: Centavos? { texto.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Money.desdeTexto(texto) }

    /// Con el signo del banco. **Nula mientras faltan líneas**: sería falsa.
    private func diferencia(_ c: ResumenCierre.Cuenta) -> Centavos? {
        guard editable else { return c.diferencia }
        guard !c.trayendo, let e = escrito, let d = c.deberia else { return nil }
        return e * c.signo - d
    }

    private func guardarSaldo() async {
        guard listo, editable, let c else { return }
        // Un texto que no es dinero no borra lo que había guardado.
        if !texto.isEmpty && escrito == nil { texto = c.saldoFinal.map { Money.saldo($0 * c.signo) } ?? ""; return }
        let nuevo = escrito.map { $0 * c.signo }
        if let e = escrito { texto = Money.saldo(e) }
        guard nuevo != c.saldoFinal else { return }
        await guardar(.saldoFinal(cuenta: cuenta, nuevo))
    }
    private func guardarCorte(_ d: Date) async {
        let dia = FechasCierre.texto(d)
        guard editable, let c, dia != c.hasta else { return }
        await guardar(.corte(cuenta: cuenta, dia))
        if let c = self.c { lineas = await vm.lineas(c) }
    }
    private func guardar(_ cambio: CambioCierre) async {
        do { try await vm.guardar(uid, cambio); fallo = nil } catch { fallo = error.localizedDescription }
    }

    // La franja

    @ViewBuilder
    private func franja(_ c: ResumenCierre.Cuenta) -> some View {
        if c.sinConciliar {
            FranjaCierre(.gris, "building.columns", L.t("Sin conciliar con el banco", "Not reconciled with the bank"), nil)
        } else if c.trayendo {
            FranjaCierre(.gris, "arrow.triangle.2.circlepath", L.t("El banco no está listo", "The bank isn’t ready"), nil)
        } else if let d = diferencia(c) {
            if d != 0 {
                FranjaDiferencia(diferencia: d * c.signo)
            } else if c.sinApuntar > 0 {
                FranjaCierre(.naranja, "exclamationmark.circle",
                             c.sinApuntar == 1 ? L.t("Cuadra, pero queda 1 línea", "Balances, but 1 line is left")
                             : L.t("Cuadra, pero quedan \(c.sinApuntar) líneas", "Balances, but \(c.sinApuntar) lines are left"),
                             c.sinApuntar == 1 ? L.t("Está en el banco y no en Tamio", "It’s at the bank but not in Tamio")
                             : L.t("Están en el banco y no en Tamio", "They’re at the bank but not in Tamio"))
            } else {
                FranjaCierre(.verde, "checkmark", L.t("Conciliada", "Reconciled"),
                             L.t("Cuadra con el estado de cuenta", "Matches the bank statement"), Money.fmt(0))
            }
        } else {
            FranjaCierre(.gris, "pencil", L.t("Escribe el saldo final", "Enter the ending balance"),
                         L.t("Con el estado de cuenta en la mano", "With the bank statement in hand"))
        }
    }

    private func campos(_ c: ResumenCierre.Cuenta) -> some View {
        FilaCierre(spacing: 10, alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(c.esTarjeta ? L.t("Se debe al corte", "Owed at statement date") : L.t("Saldo final", "Ending balance"))
                    .font(.subheadline)
                CampoDinero(texto: $texto, enfocado: $escribiendo).accessibilityIdentifier("saldoFinal")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("Fecha de corte", "Statement date")).font(.subheadline)
                DatePicker("", selection: $corte, displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, Fechas.calendarioUTC.timeZone)
                    .environment(\.calendar, Fechas.calendarioUTC)
                    .frame(minHeight: 50)
                    .accessibilityLabel(L.t("Fecha de corte", "Statement date"))
            }
        }
        .disabled(!editable)
    }

    private func sueltas(_ c: ResumenCierre.Cuenta) -> some View {
        let s = lineas.filter(\.suelta)
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Falta por resolver", "Left to resolve"))
            TarjetaCierre {
                ForEach(s) { l in
                    if l.id != s.first?.id { Divider() }
                    NavigationLink { BancoView().onAppear { filtrarBanco() } } label: {
                        FilaCierre {
                            PlacaCierre(l.monto < 0 ? "arrow.up" : "arrow.down", l.monto < 0 ? .secondary : Paleta.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.nombre)
                                Text(FechasCierre.corto(l.dia) + L.t(" · sin apuntar en Tamio", " · not recorded in Tamio"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(Money.firmado(abs(l.monto), ingreso: l.monto > 0)).fontWeight(.semibold).monospacedDigit()
                                .foregroundStyle(Money.color(ingreso: l.monto > 0))
                            Flecha()
                        }
                        .padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            PieCierre(L.t("Cada línea abre Banco. Al apuntarla o emparejarla sale de aquí.",
                          "Each line opens Bank. Once you record or match it, it leaves this list."))
        }
    }

    private func filtrarBanco() { nav?.bancoDestino = .init(lista: "sinApuntar", cuentaId: cuenta) }

    private func segunElBanco(_ c: ResumenCierre.Cuenta) -> some View {
        let anterior = FechasCierre.mover(periodo, -1)
        let del = c.encadenada ? L.t("Del cierre de \(FechasCierre.mes(anterior))", "From \(FechasCierre.Mes(anterior))’s close") : nil
        let antes = FechasCierre.largo(FechasCierre.texto(FechasCierre.fecha(c.desde).addingTimeInterval(-86_400)))
        let dice = editable ? escrito : c.saldoFinal.map { $0 * c.signo }
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Según el banco", "According to the bank"))
            TarjetaCierre {
                CifraCierre(c.esTarjeta ? L.t("Se debía al \(antes)", "Owed on \(antes)") : L.t("Saldo inicial", "Starting balance"),
                            del, c.saldoInicial.map { Money.saldo($0 * c.signo) } ?? "—")
                Divider()
                if c.esTarjeta {
                    CifraCierre(L.t("Compras", "Purchases"), nil, "+" + Money.fmt(-c.salidas))
                    Divider()
                    CifraCierre(L.t("Pagos", "Payments"), nil, "−" + Money.fmt(c.entradas))
                } else {
                    CifraCierre(L.t("Entradas", "Money in"), nil, Money.firmado(c.entradas, ingreso: true), color: Paleta.brand)
                    Divider()
                    CifraCierre(L.t("Salidas", "Money out"), nil, Money.firmado(-c.salidas, ingreso: false), color: Paleta.negativo)
                }
                Divider()
                CifraCierre(L.t("Debería terminar en", "Should end at"), nil,
                            c.deberia.map { Money.saldo($0 * c.signo) } ?? "—", fuerte: true)
                Divider()
                CifraCierre(L.t("El estado de cuenta dice", "The statement says"), nil,
                            dice.map(Money.saldo) ?? L.t("Sin escribir", "Not entered"),
                            fuerte: true, color: dice == nil ? .secondary : .primary)
            }
        }
    }

    /// Con partidas o diferencias anotadas, lo de después del corte no basta
    /// para llegar a los libros: el total sale en «Del banco a los libros».
    private func quedaAlgoMas(_ c: ResumenCierre.Cuenta) -> Bool { !c.pendientes.isEmpty || c.anotadasTotal != 0 }

    private func finDeMes(_ c: ResumenCierre.Cuenta) -> some View {
        let p = c.hastaFinDeMes, fin = FechasCierre.finDeMes(periodo)
        let suma = p.reduce(0) { $0 + $1.monto }
        let de = FechasCierre.diaSiguiente(c.hasta)
        let rango = L.t("\(Int(de.suffix(2)) ?? 0) al \(FechasCierre.largo(fin))", "\(FechasCierre.largo(de)) to \(Int(fin.suffix(2)) ?? 0)")
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Hasta fin de mes", "Through month end"))
            TarjetaCierre {
                CifraCierre(c.esTarjeta && p.allSatisfy { $0.monto < 0 } ? L.t("Compras del \(rango)", "Purchases from \(rango)")
                            : L.t("Movimientos del \(rango)", "Activity from \(rango)"),
                            p.count == 1 ? "\(p[0].quien), \(FechasCierre.corto(p[0].dia))" : L.t("\(p.count) movimientos", "\(p.count) transactions"),
                            Money.firmado(abs(suma), ingreso: suma * c.signo > 0))
                if !quedaAlgoMas(c) {
                    Divider()
                    CifraCierre(c.esTarjeta ? L.t("Se debe al \(FechasCierre.largo(fin))", "Owed as of \(FechasCierre.largo(fin))")
                                : L.t("Saldo al \(FechasCierre.largo(fin))", "Balance as of \(FechasCierre.largo(fin))"), nil,
                                c.saldoLibros.map { Money.saldo($0 * c.signo) } ?? L.t("Sin calcular", "Not calculated"), fuerte: true,
                                color: c.saldoLibros == nil ? .secondary : .primary)
                }
            }
            PieCierre(L.t("\(c.esTarjeta ? "El estado de la tarjeta" : "El estado de cuenta") corta el \(Int(c.hasta.suffix(2)) ?? 0). Tamio suma lo que pasó hasta el \(Int(fin.suffix(2)) ?? 0) para que cuadre con los libros de \(FechasCierre.mes(periodo)).",
                          "The \(c.esTarjeta ? "card’s" : "account’s") statement ends on \(FechasCierre.largo(c.hasta)). Tamio adds what happened through the \(Int(fin.suffix(2)) ?? 0)th so it matches \(FechasCierre.mes(periodo))’s books."))
        }
    }

    /// Lo guardado manda aquí: el saldo en libros es una cifra del servidor.
    private func libros(_ c: ResumenCierre.Cuenta) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Del banco a los libros", "From the bank to the books"))
            TarjetaCierre {
                if c.conciliada, let fin = c.saldoFinal, let libros = c.saldoLibros {
                    let s = c.signo
                    CifraCierre(L.t("Saldo final del banco", "Bank ending balance"), nil, Money.saldo(fin * s))
                    ForEach(GrupoPartidas.de(c.pendientes)) { g in
                        Divider()
                        CifraCierre(g.cuenta, nil, Money.firmado(abs(g.suma), ingreso: g.suma * s > 0),
                                    color: Money.color(ingreso: g.suma * s > 0))
                    }
                    let despues = c.hastaFinDeMes.reduce(0) { $0 + $1.monto } * s
                    if !c.hastaFinDeMes.isEmpty {
                        Divider()
                        CifraCierre(L.t("Hasta fin de mes", "Through month end"), nil, Money.firmado(abs(despues), ingreso: despues > 0),
                                    color: Money.color(ingreso: despues > 0))
                    }
                    if c.anotadasTotal != 0 {
                        Divider()
                        CifraCierre(L.t("Diferencias anotadas", "Noted differences"), anotadas(c),
                                    Money.firmado(abs(c.anotadasTotal), ingreso: c.anotadasTotal * s > 0),
                                    color: Money.color(ingreso: c.anotadasTotal * s > 0))
                    }
                    Divider()
                    CifraCierre(L.t("Saldo en libros", "Book balance"), nil, Money.saldo(libros * s), fuerte: true)
                } else {
                    CifraCierre(L.t("Saldo en libros", "Book balance"),
                                L.t("Sale cuando la cuenta cuadra y no quedan líneas sueltas",
                                    "Appears once the account balances and no loose lines are left"),
                                L.t("Sin calcular", "Not calculated"), color: .secondary)
                }
            }
        }
    }

    private func anotadas(_ c: ResumenCierre.Cuenta) -> String {
        guard c.anotadas.count == 1, let a = c.anotadas.first else {
            return L.t("\(c.anotadas.count) parejas", "\(c.anotadas.count) matches")
        }
        let t = Money.fmt(abs(a.enTamio)), b = Money.fmt(abs(a.enBanco))
        return L.t("1 pareja: \(t) en Tamio, \(b) en el banco", "1 match: \(t) in Tamio, \(b) at the bank")
    }
}

/// «No cuadra: faltan $45.00». Con el signo de la pantalla: negativa, el papel
/// dice menos.
private struct FranjaDiferencia: View {
    let diferencia: Centavos
    var body: some View {
        FranjaCierre(.naranja, "exclamationmark.triangle",
                     diferencia < 0 ? L.t("No cuadra: faltan", "Off by") : L.t("No cuadra: sobran", "Off by"),
                     diferencia < 0 ? L.t("El papel dice menos que las líneas del banco", "The statement shows less than the bank lines")
                     : L.t("El papel dice más que las líneas del banco", "The statement shows more than the bank lines"),
                     Money.fmt(abs(diferencia)))
    }
}

// MARK: - C4 · Partidas pendientes

/// Las partidas por lo que son. Lo que no es ni un depósito ni un pago
/// (un traspaso entre cuentas, algo apuntado antes de tiempo) suma aparte.
struct GrupoPartidas: Identifiable {
    enum Clase: Int { case deposito, pago, otra }
    var clase: Clase
    var partidas: [ResumenCierre.Partida]
    var id: Int { clase.rawValue }
    var suma: Centavos { partidas.reduce(0) { $0 + $1.monto } }

    static func de(_ p: [ResumenCierre.Partida]) -> [GrupoPartidas] {
        Dictionary(grouping: p) { x -> Clase in
            switch x.clase { case "deposito", "ingreso": .deposito; case "gasto": .pago; default: .otra }
        }
        .map { GrupoPartidas(clase: $0.key, partidas: $0.value.sorted { $0.dia > $1.dia }) }
        .sorted { $0.id < $1.id }
    }

    var titulo: String {
        switch clase {
        case .deposito: L.t("Depósitos en tránsito", "Deposits in transit")
        case .pago: L.t("Cheques y pagos sin cobrar", "Outstanding checks and payments")
        case .otra: L.t("Otras partidas", "Other items")
        }
    }
    /// «2 cheques».
    var corta: String {
        let n = partidas.count
        switch clase {
        case .deposito: return n == 1 ? L.t("1 depósito", "1 deposit") : L.t("\(n) depósitos", "\(n) deposits")
        case .pago where partidas.allSatisfy(TextosCierre.esCheque):
            return n == 1 ? L.t("1 cheque", "1 check") : L.t("\(n) cheques", "\(n) checks")
        case .pago: return n == 1 ? L.t("1 pago", "1 payment") : L.t("\(n) pagos", "\(n) payments")
        case .otra: return n == 1 ? L.t("1 más", "1 other") : L.t("\(n) más", "\(n) others")
        }
    }
    /// «2 cheques sin cobrar».
    var cuenta: String {
        let n = partidas.count
        switch clase {
        case .deposito: return n == 1 ? L.t("1 depósito en tránsito", "1 deposit in transit")
            : L.t("\(n) depósitos en tránsito", "\(n) deposits in transit")
        case .pago where partidas.allSatisfy(TextosCierre.esCheque):
            return n == 1 ? L.t("1 cheque sin cobrar", "1 outstanding check") : L.t("\(n) cheques sin cobrar", "\(n) outstanding checks")
        case .pago: return n == 1 ? L.t("1 pago sin cobrar", "1 outstanding payment")
            : L.t("\(n) cheques y pagos sin cobrar", "\(n) outstanding checks and payments")
        case .otra: return n == 1 ? L.t("1 partida más", "1 other item") : L.t("\(n) partidas más", "\(n) other items")
        }
    }
}

struct PartidasView: View {
    let partidas: [ResumenCierre.Partida]
    let subtitulo: String
    let periodo: String

    init(cuenta: ResumenCierre.Cuenta, periodo: String) {
        partidas = cuenta.pendientes
        subtitulo = cuenta.rotuloCorto + " · " + FechasCierre.corto(cuenta.hasta)
        self.periodo = periodo
    }
    /// Las de todas las cuentas, desde el mes cerrado (C10).
    init(_ r: ResumenCierre) {
        partidas = r.pendientes
        subtitulo = r.cuentas.count == 1 ? r.cuentas[0].rotuloCorto : FechasCierre.mesAnio(r.periodo)
        periodo = r.periodo
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(GrupoPartidas.de(partidas)) { g in
                    VStack(alignment: .leading, spacing: 10) {
                        TituloCierre(g.titulo)
                        TarjetaCierre {
                            ForEach(g.partidas) { p in
                                if p.id != g.partidas.first?.id { Divider() }
                                if p.tipo == "linea" { fila(p, entra: false) } else { NavigationLink {
                                    if p.tipo == "deposito" { CorteDelCierre(deposito: p.uid) } else { MovimientoDelCierre(id: p.uid) }
                                } label: { fila(p) }
                                .buttonStyle(.plain) }
                            }
                        }
                    }
                }
                if partidas.contains(where: { $0.dias > 90 }) {
                    PieCierre(L.t("Con más de 90 días, pregunta si el cheque se perdió. Muchos bancos ya no pagan uno de más de 180 días.",
                                  "Past 90 days, ask whether the check was lost. Many banks won’t pay one over 180 days old."))
                }
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Partidas pendientes", "Outstanding items"), subtitulo)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fila(_ p: ResumenCierre.Partida, entra: Bool = true) -> some View {
        let vieja = p.dias > 90, mes = String(p.dia.prefix(7))
        let titulo = p.clase == "deposito" ? L.t("Corte del \(FechasCierre.largo(p.dia))", "\(FechasCierre.largo(p.dia)) batch")
            : [TextosCierre.medio(p), p.quien].filter { !$0.isEmpty }.joined(separator: " · ")
        var d: [String] = []
        if p.clase == "deposito" && mes == periodo {
            let m = FechasCierre.mes(FechasCierre.mover(periodo, 1))
            d.append(L.t("Llega al banco en \(m)", "Reaches the bank in \(m)"))
        } else {
            d.append(FechasCierre.corto(p.dia))
            if !p.folio.isEmpty { d.append("Folio " + p.folio) }
            if mes < periodo { d.append(L.t("viene de \(FechasCierre.mes(mes))", "carried from \(FechasCierre.mes(mes))")) }
        }
        let dias = p.dias == 0 ? L.t("Mismo día", "Same day") : p.dias == 1 ? L.t("1 día", "1 day") : L.t("\(p.dias) días", "\(p.dias) days")
        return FilaCierre {
            PlacaCierre(p.clase == "deposito" ? "building.columns" : "doc.text",
                        vieja ? Paleta.aviso : p.clase == "deposito" ? Paleta.brand : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                Text(d.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.firmado(abs(p.monto), ingreso: p.monto > 0)).fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(Money.color(ingreso: p.monto > 0))
                if vieja {
                    Label(dias, systemImage: "exclamationmark.circle").labelStyle(EtiquetaCierre()).foregroundStyle(Paleta.aviso)
                } else {
                    Text(dias).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if entra { Flecha() }
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - C5 · Encontrar la diferencia

struct DiferenciaView: View {
    let uid: String
    let cuenta: String
    @State private var vm = CierreViewModel.compartido
    @State private var lineas: [LineaCierre]?
    @State private var apuntando = false
    @State private var actualizando = false
    @State private var fallo: String?

    private var c: ResumenCierre.Cuenta? { vm.resumen(uid)?.cuentas.first { $0.cuenta == cuenta } }

    var body: some View {
        ScrollView {
            if let c {
                let d = c.diferencia ?? 0
                VStack(alignment: .leading, spacing: 20) {
                    if d == 0 {
                        FranjaCierre(.verde, "checkmark", L.t("Conciliada", "Reconciled"),
                                     L.t("Cuadra con el estado de cuenta", "Matches the bank statement"), Money.fmt(0))
                    } else {
                        FranjaDiferencia(diferencia: d * c.signo)
                        probable(d)
                        if let lineas { buscado(c, d, BusquedaDiferencia(diferencia: d, lineas: lineas, pendientes: c.pendientes)) }
                    }
                    acciones(c)
                    AvisoCierre(titulo: L.t("No hay botón para ajustar", "There’s no adjust button"),
                                detalle: L.t("Un ajuste escondería el error. La diferencia siempre es un movimiento que falta, que sobra o que está mal escrito.",
                                             "An adjustment would hide the error. The difference is always a transaction that’s missing, extra or entered wrong."),
                                simbolo: "info.circle")
                }
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            }
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Encontrar la diferencia", "Find the difference"), c?.rotuloCorto)
        .navigationBarTitleDisplayMode(.inline)
        .task { await recargar() }
        .sheet(isPresented: $apuntando, onDismiss: { Task { await recargar() } }) {
            if let c { HojaCargoDelPapel(uid: uid, cuenta: c) }
        }
    }

    private func recargar() async { if let c { lineas = await vm.lineas(c) } }

    private func probable(_ d: Centavos) -> some View {
        let m = Money.fmt(abs(d))
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Lo más probable", "Most likely"))
            VStack(alignment: .leading, spacing: 14) {
                Text(d < 0
                     ? L.t("Un cargo que está en el papel y el banco no mandó a Tamio. Busca \(m) en el estado de cuenta: suele ser una comisión.",
                           "A charge that’s on the statement but the bank didn’t send to Tamio. Look for \(m) on the statement: it’s usually a fee.")
                     : L.t("Un depósito que está en el papel y el banco no mandó a Tamio. Busca \(m) en el estado de cuenta: suelen ser intereses.",
                           "A deposit that’s on the statement but the bank didn’t send to Tamio. Look for \(m) on the statement: it’s usually interest."))
                    .fixedSize(horizontal: false, vertical: true)
                BotonCierre(d < 0 ? L.t("Apuntar el cargo del papel", "Record the missing charge")
                            : L.t("Apuntar el depósito del papel", "Record the missing deposit"), "plus") { apuntando = true }
                    .accessibilityIdentifier("apuntarCargo")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private func buscado(_ c: ResumenCierre.Cuenta, _ d: Centavos, _ b: BusquedaDiferencia) -> some View {
        let periodo = vm.cierre(uid)?.periodo ?? "", mes = FechasCierre.mes(periodo)
        let monto = Money.fmt(abs(d))
        // El signo no se separa de su cifra al partir la línea.
        let suma = Money.saldo(b.sueltasTotal).replacingOccurrences(of: "−", with: "−\u{2060}")
        func hay(_ n: Int) -> String { n == 0 ? L.t("Ninguno", "None") : n == 1 ? L.t("Hay 1", "Found 1") : L.t("Hay \(n)", "Found \(n)") }
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Tamio ya buscó", "Tamio already looked for"))
            TarjetaCierre {
                filaBusqueda("magnifyingglass", L.t("Un movimiento de \(monto)", "A \(monto) transaction"),
                             L.t("En \(mes), en esta cuenta", "In \(mes), in this account"), hay(b.delMonto.count))
                if let mitad = b.deLaMitad {
                    Divider()
                    filaBusqueda("arrow.left.arrow.right", L.t("Uno de \(Money.fmt(abs(d) / 2))", "One for \(Money.fmt(abs(d) / 2))"),
                                 L.t("Estaría puesto con el signo al revés", "It would have the wrong sign"), hay(mitad.count))
                }
                Divider()
                filaBusqueda("checklist", L.t("Líneas sin apuntar que sumen \(monto)", "Unrecorded lines that add up to \(monto)"),
                             b.sueltas == 0 ? L.t("No hay líneas sin apuntar", "No unrecorded lines")
                             : b.sueltas == 1 ? L.t("Hay 1 y es de \(suma)", "There’s 1, for \(suma)")
                             : L.t("Hay \(b.sueltas) y suman \(suma)", "There are \(b.sueltas), adding up to \(suma)"),
                             b.queLaSuman.isEmpty ? L.t("Ninguna", "None") : L.t("Hay \(b.queLaSuman.count)", "Found \(b.queLaSuman.count)"))
                if let inicial = c.saldoInicial {
                    Divider()
                    let antes = FechasCierre.mover(periodo, -1)
                    filaBusqueda("building.columns", L.t("El saldo inicial", "The starting balance"),
                                 Money.saldo(inicial * c.signo) + (c.encadenada
                                    ? L.t(", del cierre de \(FechasCierre.mes(antes))", ", from \(FechasCierre.Mes(antes))’s close") : ""),
                                 L.t("Compáralo", "Compare it"))
                }
            }
        }
    }

    private func filaBusqueda(_ simbolo: String, _ titulo: String, _ detalle: String, _ valor: String) -> some View {
        FilaCierre {
            PlacaCierre(simbolo, .secondary, lado: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                Text(detalle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(valor).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private func acciones(_ c: ResumenCierre.Cuenta) -> some View {
        let mes = vm.cierre(uid)?.periodo ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            TarjetaCierre {
                Button { Task { await actualizar() } } label: {
                    HStack(spacing: 12) {
                        PlacaCierre("arrow.clockwise", Paleta.brand, lado: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Actualizar el banco", "Update the bank"))
                            if let u = ultima { Text(u).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if actualizando { ProgressView() }
                    }
                    .padding(.vertical, 11).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(actualizando || !vm.conConexion)
                Divider()
                NavigationLink { LineasDelMes(cuenta: c, periodo: mes) } label: {
                    HStack(spacing: 12) {
                        PlacaCierre("list.bullet", .secondary, lado: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Ver las líneas de \(FechasCierre.mes(mes))", "View \(FechasCierre.mes(mes))’s lines"))
                            if let n = lineas?.count {
                                Text(n == 1 ? L.t("1 línea", "1 line") : L.t("\(n) líneas", "\(n) lines"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Flecha()
                    }
                    .padding(.vertical, 11).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let fallo { PieCierre(fallo) }
        }
    }

    private var ultima: String? {
        guard let s = BancoRepository.estado().activas.compactMap(\.sincronizadaEn).max(), let d = Fechas.desdeISO(s) else { return nil }
        let hora = Fechas.formateadorIglesia("h:mm a").string(from: d)
        return FechasCierre.clave(d) == vm.hoyClave
            ? L.t("Última vez, hoy a las \(hora)", "Last time, today at \(hora)")
            : L.t("Última vez, \(FechasCierre.sello(s))", "Last time, \(FechasCierre.sello(s))")
    }

    private func actualizar() async {
        guard !ModoRevision.sinLogin else { return }
        actualizando = true
        defer { actualizando = false }
        do { try await BancoRepository.actualizar(); fallo = nil } catch { fallo = error.localizedDescription }
        await vm.calcular(uid)
        await recargar()
    }
}

private struct LineasDelMes: View {
    let cuenta: ResumenCierre.Cuenta
    let periodo: String
    @State private var lineas: [LineaCierre] = []

    var body: some View {
        ScrollView {
            TarjetaCierre {
                ForEach(lineas) { l in
                    if l.id != lineas.first?.id { Divider() }
                    CifraCierre(l.nombre, FechasCierre.corto(l.dia) + (l.suelta ? L.t(" · sin apuntar en Tamio", " · not recorded in Tamio") : ""),
                                Money.firmado(abs(l.monto), ingreso: l.monto > 0), color: Money.color(ingreso: l.monto > 0))
                }
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Líneas de \(FechasCierre.mes(periodo))", "\(FechasCierre.Mes(periodo)) lines"), cuenta.rotuloCorto)
        .navigationBarTitleDisplayMode(.inline)
        .task { lineas = await CierreViewModel.compartido.lineas(cuenta) }
    }
}

struct HojaCargoDelPapel: View {
    let uid: String
    let cuenta: ResumenCierre.Cuenta
    @Environment(\.dismiss) private var cerrar
    @State private var importe = ""
    @State private var dia = Date()
    @State private var categoria = ""
    @State private var fondo = ""
    @State private var fondos = FondosViewModel.compartido
    @FocusState private var enfocado: Bool

    private var gasto: Bool { (cuenta.diferencia ?? 0) < 0 }

    var body: some View {
        HojaCierre(titulo: gasto ? L.t("Cargo del papel", "Charge from the statement") : L.t("Depósito del papel", "Deposit from the statement"),
                   boton: gasto ? L.t("Crear el gasto", "Create the expense") : L.t("Crear el ingreso", "Create the income"),
                   apagado: (Money.desdeTexto(importe) ?? 0) <= 0 || categoria.isEmpty, accion: crear) {
            EtiquetaCampo(L.t("Importe", "Amount")) { CampoDinero(texto: $importe, enfocado: $enfocado) }
            EtiquetaCampo(L.t("Fecha en el estado de cuenta", "Date on the statement")) {
                DatePicker("", selection: $dia, in: FechasCierre.fecha(cuenta.desde)...FechasCierre.fecha(cuenta.hasta), displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, Fechas.calendarioUTC.timeZone)
                    .environment(\.calendar, Fechas.calendarioUTC)
            }
            TarjetaCierre {
                fila(L.t("Categoría", "Category")) {
                    Picker(L.t("Categoría", "Category"), selection: $categoria) {
                        if categoria.isEmpty { Text(L.t("Elegir", "Choose")).tag("") }
                        ForEach(Catalogos.clavesDeCategoria(gasto ? .gasto : .ingreso), id: \.self) {
                            Text(Catalogos.etiquetaDeCategoria($0)).tag($0)
                        }
                    }
                }
                if fondos.hayFondos {
                    Divider()
                    fila(L.t("Fondo", "Fund")) {
                        Picker(L.t("Fondo", "Fund"), selection: $fondo) {
                            Text(fondos.general).tag("")
                            ForEach(fondos.activos) { Text($0.nombre).tag($0.id) }
                        }
                    }
                }
                Divider()
                CifraCierre(L.t("Cuenta", "Account"), nil, cuenta.rotuloCorto)
            }
            let mes = FechasCierre.mes(CierreViewModel.compartido.cierre(uid)?.periodo ?? "")
            PieCierre(gasto
                ? L.t("Crea el gasto en Tamio y lo suma a las salidas de \(mes) con la marca «Del papel». Si el banco lo manda después, Tamio los junta.",
                      "Creates the expense in Tamio and adds it to \(mes)’s money out, marked “From the statement”. If the bank sends it later, Tamio joins them.")
                : L.t("Crea el ingreso en Tamio y lo suma a las entradas de \(mes) con la marca «Del papel». Si el banco lo manda después, Tamio los junta.",
                      "Creates the income in Tamio and adds it to \(mes)’s money in, marked “From the statement”. If the bank sends it later, Tamio joins them."))
        }
        .onAppear {
            importe = Money.fmt(abs(cuenta.diferencia ?? 0))
            dia = FechasCierre.fecha(cuenta.hasta)
            if gasto { categoria = (BancoCategoria.info("BANK_FEES")?.tamio ?? .varios).rawValue }
        }
    }

    private func fila<P: View>(_ t: String, @ViewBuilder _ p: () -> P) -> some View {
        HStack { Text(t); Spacer(); p().labelsHidden().tint(Paleta.brand) }.frame(minHeight: 44)
    }

    private func crear() async throws {
        guard let m = Money.desdeTexto(importe) else { return }
        try await CierreViewModel.compartido.apuntar(uid, CargoDelPapel(
            cuenta: cuenta.cuenta, monto: gasto ? -m : m, dia: dia, categoria: categoria, fondo: fondo.isEmpty ? nil : fondo,
            nombre: cuenta.institucion ?? L.t("Banco", "Bank")))
        cerrar()
    }
}

// MARK: - C6 · Contar el efectivo

struct HojaEfectivo: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var texto = ""
    @State private var nota = ""
    @FocusState private var enfocado: Bool

    private var caja: ResumenCierre.Caja? { vm.resumen(uid)?.caja }
    private var contado: Centavos? { Money.desdeTexto(texto) }
    private var diferencia: Centavos? {
        guard let contado, let d = caja?.debeHaberHoy else { return nil }
        return contado - d
    }

    var body: some View {
        let falta = (diferencia ?? 0) != 0
        HojaCierre(titulo: L.t("Efectivo en caja", "Cash on hand"), boton: L.t("Guardar", "Save"),
                   apagado: contado == nil || falta && nota.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   accion: guardar) {
            if let caja, let esperado = caja.esperado, let debe = caja.debeHaberHoy {
                let fin = FechasCierre.finDeMes(vm.cierre(uid)?.periodo ?? "")
                TarjetaCierre {
                    CifraCierre(L.t("En caja al \(FechasCierre.largo(fin))", "On hand as of \(FechasCierre.largo(fin))"), nil, Money.saldo(esperado))
                    Divider()
                    let entra = caja.desdeEntonces >= 0
                    CifraCierre(entra ? L.t("Entró desde entonces", "Came in since then") : L.t("Salió desde entonces", "Went out since then"),
                                rango(fin), Money.firmado(abs(caja.desdeEntonces), ingreso: entra), color: Money.color(ingreso: entra))
                    Divider()
                    CifraCierre(L.t("Debe haber hoy", "There should be today"), nil, Money.saldo(debe), fuerte: true)
                }
            }
            EtiquetaCampo(L.t("Lo que contaste hoy", "What you counted today")) {
                CampoDinero(texto: $texto, enfocado: $enfocado).accessibilityIdentifier("contado")
            }
            if let d = diferencia {
                if d == 0 {
                    FranjaCierre(.verde, "checkmark", L.t("Cuadra", "It balances"), nil, Money.fmt(0))
                } else {
                    FranjaCierre(.naranja, "exclamationmark.triangle", d < 0 ? L.t("Faltan", "Short by") : L.t("Sobran", "Over by"),
                                 nil, Money.fmt(abs(d)))
                    CampoNota(titulo: L.t("Nota", "Note"), marca: L.t("Obligatoria", "Required"), texto: $nota)
                }
            }
        }
        .onAppear {
            nota = vm.cierre(uid)?.efectivoNota ?? ""
            if let c = vm.cierre(uid)?.efectivoContado { texto = Money.fmt(c) } else { enfocado = true }
        }
    }

    private func rango(_ fin: String) -> String {
        let de = FechasCierre.diaSiguiente(fin), a = vm.hoyClave
        if de.prefix(7) == a.prefix(7) {
            return L.t("Del \(Int(de.suffix(2))!) al \(FechasCierre.largo(a))", "\(FechasCierre.largo(de)) to \(Int(a.suffix(2))!)")
        }
        return L.t("Del \(FechasCierre.largo(de)) al \(FechasCierre.largo(a))", "\(FechasCierre.largo(de)) to \(FechasCierre.largo(a))")
    }

    private func guardar() async throws {
        guard let contado else { return }
        try await vm.guardar(uid, .efectivo(contado: contado, nota: (diferencia ?? 0) == 0 ? "" : nota))
        cerrar()
    }
}

// MARK: - C7 · La iglesia entera

struct IglesiaEnteraView: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var motivo = ""
    @State private var cargado = false
    @State private var editandoFuera = false
    @State private var fuera = ""
    @State private var fallo: String?
    @FocusState private var escribiendo: Bool

    private var fila: CierreFila? { vm.cierre(uid) }
    private var editable: Bool { fila?.estado == .preparando && Permisos.vigentes(sesion).escribe }

    var body: some View {
        let fin = FechasCierre.finDeMes(fila?.periodo ?? "")
        ScrollView {
            if let r = vm.resumen(uid) {
                VStack(alignment: .leading, spacing: 20) {
                    if r.sinExplicar == 0 {
                        FranjaCierre(.verde, "checkmark", L.t("Sin explicar", "Unexplained"),
                                     L.t("La iglesia entera cuadra", "The whole church balances"), Money.fmt(0))
                    } else {
                        FranjaCierre(.naranja, "exclamationmark.triangle", L.t("Sin explicar", "Unexplained"),
                                     L.t("Se puede cerrar si escribes el motivo", "You can close if you write the reason"),
                                     Money.saldo(r.sinExplicar))
                        CampoNota(titulo: L.t("Motivo", "Reason"), marca: L.t("Sale en el PDF", "Goes in the PDF"), texto: $motivo)
                            .focused($escribiendo).disabled(!editable)
                    }
                    if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
                    loQueHay(r)
                    LibrosDelMes(r: r, periodo: r.periodo)
                    if let f = r.fondos, f.count > 1 { SaldosPorFondo(fondos: f, total: r.libros.fin) }
                }
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("La iglesia entera", "The whole church"), L.t("Al \(FechasCierre.largo(fin))", "As of \(FechasCierre.largo(fin))"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !cargado, let c = fila else { return }
            // La nota de la caja llega puesta como motivo.
            motivo = c.sinExplicarMotivo.isEmpty ? c.efectivoNota : c.sinExplicarMotivo
            cargado = true
        }
        .onChange(of: escribiendo) { _, dentro in if !dentro { Task { await guardarMotivo() } } }
        .onDisappear { Task { await guardarMotivo() } }
        .alert(L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"), isPresented: $editandoFuera) {
            TextField("$0.00", text: $fuera).keyboardType(.decimalPad)
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Guardar", "Save")) {
                if let c = Money.desdeTexto(fuera) { Task { await guardar(.cuentasFuera(c)) } }
            }
        }
    }

    private func guardarMotivo() async {
        guard editable, let c = fila, let r = vm.resumen(uid), r.sinExplicar != 0 else { return }
        let t = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != c.sinExplicarMotivo { await guardar(.motivo(t)) }
    }
    private func guardar(_ cambio: CambioCierre) async {
        do { try await vm.guardar(uid, cambio); fallo = nil } catch { fallo = error.localizedDescription }
    }

    private func loQueHay(_ r: ResumenCierre) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Lo que hay", "What there is"))
            TarjetaCierre {
                ForEach(r.cuentas) { c in
                    CifraCierre(c.rotulo, c.sinConciliar ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                                : c.esTarjeta ? L.t("Lo que se debe", "What’s owed") : nil, c.saldoLibros.map(Money.saldo) ?? "—")
                    Divider()
                }
                CifraCierre(L.t("Efectivo en caja", "Cash on hand"), detalleCaja(r.caja), Money.saldo(r.caja.alTerminar ?? 0))
                Divider()
                Button { fuera = Money.fmt(r.cuentasFuera); editandoFuera = true } label: {
                    CifraCierre(L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"),
                                editable ? L.t("Toca para escribir su saldo", "Tap to enter their balance") : nil,
                                Money.saldo(r.cuentasFuera), color: editable ? Paleta.brand : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!editable)
                Divider()
                CifraCierre("Total", nil, Money.saldo(r.total), fuerte: true)
            }
        }
    }

    private func detalleCaja(_ c: ResumenCierre.Caja) -> String? {
        if let d = c.diferencia, d != 0 {
            return d < 0 ? L.t("Contado: faltan \(Money.fmt(-d))", "Counted: \(Money.fmt(-d)) short")
                : L.t("Contado: sobran \(Money.fmt(d))", "Counted: \(Money.fmt(d)) over")
        }
        return c.contadoDia.map { L.t("Contado el \(FechasCierre.largo($0))", "Counted on \(FechasCierre.largo($0))") }
    }
}

private struct LibrosDelMes: View {
    let r: ResumenCierre
    let periodo: String
    var body: some View {
        let fin = FechasCierre.largo(FechasCierre.finDeMes(periodo))
        VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Lo que dicen los libros", "What the books say"))
            TarjetaCierre {
                CifraCierre(L.t("Saldo al empezar \(FechasCierre.mes(periodo))", "Balance at the start of \(FechasCierre.mes(periodo))"), nil,
                            Money.saldo(r.libros.inicio))
                Divider()
                IngresosYGastos(r: r)
                Divider()
                CifraCierre(L.t("Saldo al \(fin)", "Balance as of \(fin)"), nil, Money.saldo(r.libros.fin), fuerte: true)
            }
        }
    }
}

private struct IngresosYGastos: View {
    let r: ResumenCierre
    var body: some View {
        CifraCierre(L.t("Ingresos", "Income"), nil, Money.firmado(abs(r.libros.ingresos), ingreso: true), color: Paleta.brand)
        Divider()
        CifraCierre(L.t("Gastos", "Expenses"), nil, Money.firmado(abs(r.libros.gastos), ingreso: false), color: Paleta.negativo)
    }
}

private struct SaldosPorFondo: View {
    let fondos: [ResumenCierre.FondoSaldo]
    let total: Centavos
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Saldos por fondo", "Fund balances"))
            TarjetaCierre {
                ForEach(fondos) { f in
                    CifraCierre(f.nombre.isEmpty ? FondosViewModel.compartido.general : f.nombre,
                                f.restringido ? L.t("Restringido", "Restricted") : nil, Money.saldo(f.saldo),
                                color: f.saldo < 0 ? Paleta.negativo : .primary)
                    Divider()
                }
                CifraCierre(L.t("Total de los fondos", "Fund total"), nil, Money.saldo(total), fuerte: true)
            }
        }
    }
}

// MARK: - C8 · Revisar y cerrar

/// Las cifras que se firman, iguales para quien cierra y para quien firma.
private struct CifrasDelCierre: View {
    let r: ResumenCierre
    var body: some View {
        let fin = FechasCierre.largo(FechasCierre.finDeMes(r.periodo))
        let n = r.avisos.reduce(0) { $0 + $1.cuantos }
        TarjetaCierre {
            CifraCierre(L.t("Saldo al \(fin)", "Balance as of \(fin)"), nil, Money.saldo(r.libros.fin), fuerte: true)
            Divider()
            IngresosYGastos(r: r)
            Divider()
            if r.sinBanco {
                CifraCierre(L.t("Cuentas conciliadas", "Accounts reconciled"), nil,
                            L.t("Sin conciliar con el banco", "Not reconciled with the bank"))
            } else {
                CifraCierre(L.t("Cuentas conciliadas", "Accounts reconciled"), nil,
                            L.t("\(r.conciliadas) de \(r.cuentas.count)", "\(r.conciliadas) of \(r.cuentas.count)"))
            }
            Divider()
            CifraCierre(L.t("Partidas pendientes", "Outstanding items"), nil, "\(r.pendientes.count)")
            Divider()
            CifraCierre(L.t("Sin explicar", "Unexplained"), nil, Money.saldo(r.sinExplicar))
            if n > 0 {
                Divider()
                CifraCierre(L.t("Avisos", "Notices"), TextosCierre.avisos(r), "\(n)")
            }
        }
    }
}

struct HojaCerrarMes: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var nota = ""
    @State private var visto: ResumenCierre?

    var body: some View {
        let p = vm.cierre(uid)?.periodo ?? "", mes = FechasCierre.mes(p), Mes = FechasCierre.Mes(p)
        HojaCierre(titulo: L.t("Cerrar \(mes)", "Close \(mes)"), boton: L.t("Cerrar y firmar", "Close and sign"), simbolo: "lock",
                   apagado: !vm.conConexion || visto == nil, accion: firmar) {
            TituloCierre(L.t("Qué va a pasar", "What will happen"))
            VStack(alignment: .leading, spacing: 12) {
                renglon("lock", L.t("\(Mes) queda bloqueado: nadie cambia sus cifras.", "\(Mes) is locked: no one can change its figures."))
                if vm.ultimoCerrado == nil {
                    renglon("clock.arrow.circlepath", L.t("Todo lo anterior a \(mes) queda bloqueado también.",
                                                         "Everything before \(mes) is locked too."))
                }
                if let otra = vm.otra(que: nil) {
                    renglon("signature", L.t("\(otra.nombre) recibe el aviso para la segunda firma.", "\(otra.nombre) is asked for the second signature."))
                } else {
                    renglon("signature", L.t("Se cierra con una sola firma: nadie más tiene acceso a Tesorería.",
                                             "It closes with one signature: no one else has access to Treasury."))
                }
                renglon("lock.open", L.t("Solo el administrador puede reabrirlo, y queda escrito.",
                                         "Only the administrator can reopen it, and it’s put on record."))
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            if let visto { CifrasDelCierre(r: visto) }
            CampoNota(titulo: L.t("Nota", "Note"), marca: L.t("Opcional", "Optional"), texto: $nota)
            if let yo = vm.miFirma {
                HStack(spacing: 12) {
                    Avatar(iniciales: yo.iniciales, color: Paleta.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(yo.nombre)
                        Text(yo.cargo + L.t(" · firma como quien cierra", " · signs as the person closing"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .onAppear {
            guard visto == nil else { return }
            visto = vm.resumen(uid)
            nota = vm.cierre(uid)?.nota ?? ""
        }
    }

    private func renglon(_ simbolo: String, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: simbolo).foregroundStyle(Paleta.brand).frame(width: 22)
            Text(t).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Guardar la nota cambia la huella, así que se cierra con la nueva; antes
    /// se comprueba que lo ÚNICO distinto de lo que se vio sea ella.
    private func firmar() async throws {
        guard var antes = visto else { return }
        let t = nota.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != vm.cierre(uid)?.nota {
            try await vm.guardar(uid, .nota(t))
            guard vm.error == nil, let ahora = vm.resumen(uid) else { throw FalloCierre.sinConexion }
            antes.huella = ahora.huella
            visto = ahora
            guard antes == ahora else { throw FalloCierre.cambio }
        }
        do { try await vm.cerrar(uid, huella: antes.huella) } catch {
            visto = vm.resumen(uid)
            throw error
        }
        cerrar()
    }
}

// MARK: - C9 y C10 · Un mes con firma

struct MesCerradoView: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var firmando = false
    @State private var reabriendo = false

    var body: some View {
        ScrollView {
            if let c = vm.cierre(uid) {
                VStack(alignment: .leading, spacing: 20) {
                    if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                    cabecera(c)
                    if c.estado == .porFirmar { espera(c) }
                    if c.unaFirma {
                        AvisoCierre(titulo: L.t("Cerrado con una sola firma", "Closed with one signature"),
                                    detalle: L.t("Nadie más tenía acceso a Tesorería. El PDF lo dice en la primera hoja.",
                                                 "No one else had access to Treasury. The PDF says so on the first page."), simbolo: "lock")
                    }
                    // En un mes que ya se reabrió, lo primero es qué pasó.
                    if c.version > 1 { historial(c.periodo) }
                    firmas(c)
                    if let r = c.resumen { cuentas(r) }
                    if c.version == 1 && c.estado == .cerrado { historial(c.periodo) }
                    if c.estado == .cerrado { reabrir(c) }
                }
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            }
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(FechasCierre.mesAnio(vm.cierre(uid)?.periodo ?? ""), nil)
        .refreshable { await vm.cargar() }
        .sheet(isPresented: $firmando) { HojaSegundaFirma(uid: uid) }
        .sheet(isPresented: $reabriendo) { HojaReabrir(uid: uid) }
    }

    private func cabecera(_ c: CierreFila) -> some View {
        let espera = c.estado == .porFirmar
        let fin = FechasCierre.largo(FechasCierre.finDeMes(c.periodo))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                PlacaCierre(espera ? "signature" : "lock", espera ? Paleta.aviso : Paleta.brand)
                VStack(alignment: .leading, spacing: 3) {
                    Text(FechasCierre.mesAnio(c.periodo)).font(.title3.weight(.semibold))
                    Label(espera ? L.t("Falta la segunda firma", "Second signature missing")
                          : L.t("Cerrado el \(FechasCierre.selloDia(c.completoEn))", "Closed \(FechasCierre.selloDia(c.completoEn))"),
                          systemImage: espera ? "signature" : "lock")
                        .labelStyle(EtiquetaCierre()).foregroundStyle(espera ? Paleta.aviso : Paleta.brand)
                }
                Spacer(minLength: 8)
                // El número se pone cuando el mes tiene todas sus firmas.
                if !espera {
                    Text(L.t("Versión \(c.version)", "Version \(c.version)")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Saldo al \(fin)", "Balance as of \(fin)")).font(.subheadline).foregroundStyle(.secondary)
                AmountText(cents: c.resumen?.libros.fin ?? 0, size: 36)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    @ViewBuilder
    private func espera(_ c: CierreFila) -> some View {
        let mes = FechasCierre.Mes(c.periodo)
        if vm.puedeFirmar(c) {
            BotonCierre(L.t("Dar la segunda firma", "Give the second signature"), "signature") { firmando = true }
                .disabled(!vm.conConexion || !Permisos.vigentes(sesion).escribe)
                .accessibilityIdentifier("darSegundaFirma")
        } else {
            let otra = vm.otra(que: c.cerradoPorId)?.nombre
            AvisoCierre(titulo: L.t("\(mes) ya está bloqueado", "\(mes) is already locked"),
                        detalle: (otra.map { L.t("Falta la firma de \($0).", "\($0)’s signature is missing.") }
                                  ?? L.t("Falta la segunda firma.", "The second signature is missing."))
                        + L.t(" Quien cierra no puede dar también la segunda.", " Whoever closes can’t give the second one too."),
                        simbolo: "lock")
        }
    }

    private func firmas(_ c: CierreFila) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Firmas", "Signatures"))
            TarjetaCierre {
                firma(c.cerradoPor ?? "", vm.persona(c.cerradoPorId)?.cargo, FechasCierre.sello(c.cerradoEn), true)
                if let q = c.firmadoPor {
                    Divider().padding(.leading, 40)
                    firma(q, vm.persona(c.firmadoPorId)?.cargo, FechasCierre.sello(c.firmadoEn), true)
                } else if c.estado == .porFirmar, let q = vm.otra(que: c.cerradoPorId) {
                    Divider().padding(.leading, 40)
                    firma(q.nombre, q.cargo, avisado(c.cerradoEn), false)
                }
            }
        }
    }

    /// El aviso es la tarjeta de C17, que le sale desde que se cerró.
    private func avisado(_ iso: String?) -> String {
        guard let d = iso.flatMap(Fechas.desdeISO), FechasCierre.clave(d) != vm.hoyClave else { return L.t("avisado hoy", "notified today") }
        return L.t("avisado el \(FechasCierre.selloDia(iso))", "notified \(FechasCierre.selloDia(iso))")
    }

    private func firma(_ nombre: String, _ cargo: String?, _ detalle: String, _ hecha: Bool) -> some View {
        HStack(spacing: 12) {
            MarcaPaso(estado: hecha ? .hecho : .espera)
            VStack(alignment: .leading, spacing: 2) {
                Text(nombre)
                Text([cargo, detalle].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func cuentas(_ r: ResumenCierre) -> some View {
        if !r.cuentas.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                TituloCierre(L.t("Cuentas", "Accounts"))
                TarjetaCierre {
                    ForEach(r.cuentas) { c in
                        NavigationLink { ConciliarCuentaView(uid: uid, cuenta: c.cuenta) } label: {
                            filaCuenta(c.esTarjeta ? "creditcard" : "building.columns", c.esTarjeta ? Paleta.bancoTarjeta : Paleta.brand,
                                       c.rotulo, c.sinConciliar ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                                       : L.t("Conciliada al \(FechasCierre.largo(c.hasta))", "Reconciled as of \(FechasCierre.largo(c.hasta))"),
                                       Money.saldo(c.saldoLibros ?? 0), true)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                    filaCuenta("banknote", Paleta.brand, L.t("Efectivo en caja", "Cash on hand"),
                               r.caja.contadoDia.map { L.t("Contado el \(FechasCierre.largo($0))", "Counted on \(FechasCierre.largo($0))") },
                               Money.saldo(r.caja.alTerminar ?? 0), false)
                    if !r.pendientes.isEmpty {
                        let n = r.pendientes.count
                        Divider()
                        NavigationLink { PartidasView(r) } label: {
                            filaCuenta("clock", .secondary, n == 1 ? L.t("1 partida pendiente", "1 outstanding item")
                                       : L.t("\(n) partidas pendientes", "\(n) outstanding items"),
                                       GrupoPartidas.de(r.pendientes).map(\.corta).joined(separator: L.t(" y ", " and ")), nil, true)
                        }
                        .buttonStyle(.plain)
                    }
                    if let f = r.fondos, f.count > 1 {
                        Divider()
                        NavigationLink {
                            ScrollView { SaldosPorFondo(fondos: f, total: r.libros.fin).padding(Esp.pantalla) }
                                .background(Color(.systemGroupedBackground))
                                .encabezadoNav(FechasCierre.mesAnio(r.periodo), nil).navigationBarTitleDisplayMode(.inline)
                        } label: {
                            filaCuenta("chart.pie", .secondary, L.t("Saldos por fondo", "Fund balances"),
                                       L.t("\(f.count) fondos", "\(f.count) funds"), nil, true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func filaCuenta(_ s: String, _ color: Color, _ titulo: String, _ detalle: String?, _ valor: String?, _ entra: Bool) -> some View {
        FilaCierre {
            PlacaCierre(s, color)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                if let detalle { Text(detalle).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            if let valor { Text(valor).fontWeight(.semibold).monospacedDigit() }
            if entra { Flecha() }
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func historial(_ p: String) -> some View {
        let s = vm.historial(p)
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Historial", "History"))
            TarjetaCierre {
                ForEach(s) { x in
                    if x.id != s.first?.id { Divider().padding(.leading, 34) }
                    HStack(spacing: 12) {
                        Image(systemName: x.clase == .firmo ? "lock" : x.clase == .cerro ? "signature" : "lock.open")
                            .foregroundStyle(x.clase == .firmo ? Paleta.brand : Paleta.aviso).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.titulo)
                            Text(x.cuando + (x.texto.map { L.t(" · «\($0)»", " · “\($0)”") }
                                             ?? (vm.versiones(p).count > 1 ? L.t(" · versión \(x.version)", " · version \(x.version)") : "")))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Apagado y con su porqué, no escondido.
    private func reabrir(_ c: CierreFila) -> some View {
        let p = Permisos.vigentes(sesion)
        let ultimo = vm.ultimoCerrado ?? c.periodo
        let porque: String? = ultimo != c.periodo
            ? L.t("Primero hay que reabrir \(FechasCierre.mes(ultimo)).", "\(FechasCierre.Mes(ultimo)) has to be reopened first.")
            : p.rol != .administrador
            ? L.t("Solo el administrador puede reabrir un mes.", "Only the administrator can reopen a month.")
                + (vm.administrador.map { L.t(" Pídeselo a \($0.nombre).", " Ask \($0.nombre).") } ?? "")
            : !p.escribe ? SoloLectura.Rechazo().localizedDescription
            : !vm.conConexion ? L.t("Para reabrir hace falta conexión", "You need to be online to reopen") : nil
        return VStack(alignment: .leading, spacing: 8) {
            Button { reabriendo = true } label: {
                RotuloBoton(L.t("Reabrir \(FechasCierre.mes(c.periodo))", "Reopen \(FechasCierre.mes(c.periodo))"), "lock.open", estilo: .rojo)
            }
            .buttonStyle(.plain).disabled(porque != nil).opacity(porque == nil ? 1 : 0.45)
            .accessibilityIdentifier("reabrirMes")
            if let porque { PieCierre(porque) }
        }
    }
}

struct HojaSegundaFirma: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var devolviendo = false
    @State private var nota = ""

    var body: some View {
        if let c = vm.cierre(uid) {
            if devolviendo {
                HojaCierre(titulo: L.t("Devolver \(FechasCierre.mes(c.periodo))", "Send \(FechasCierre.mes(c.periodo)) back"),
                           boton: L.t("Devolver con la nota", "Send back with the note"),
                           apagado: nota.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, accion: {
                    try await vm.devolver(uid, nota: nota.trimmingCharacters(in: .whitespacesAndNewlines))
                    cerrar()
                }) {
                    let mes = FechasCierre.Mes(c.periodo)
                    Text(L.t("\(mes) vuelve a «En preparación» y se puede cambiar. La primera firma se anula.",
                             "\(mes) goes back to “In preparation” and can be changed. The first signature is voided."))
                        .fixedSize(horizontal: false, vertical: true)
                    CampoNota(titulo: L.t("Nota para \(c.cerradoPor ?? "")", "Note for \(c.cerradoPor ?? "")"),
                              marca: L.t("Obligatoria", "Required"), texto: $nota)
                }
            } else {
                HojaCierre(titulo: L.t("Segunda firma", "Second signature"), boton: L.t("Firmar", "Sign"), simbolo: "signature",
                           segundo: (L.t("Devolver", "Send back"), "arrow.uturn.backward", { devolviendo = true }), accion: {
                    try await vm.firmar(uid)
                    cerrar()
                }) {
                    TarjetaCierre {
                        persona(vm.persona(c.cerradoPorId), c.cerradoPor ?? "",
                                L.t("\(c.cerradoPor ?? "") cerró \(FechasCierre.mes(c.periodo))", "\(c.cerradoPor ?? "") closed \(FechasCierre.mes(c.periodo))"),
                                hoy(c.cerradoEn), L.t("Primera firma", "First signature"), "checkmark", Paleta.brand)
                        if let yo = vm.miFirma {
                            Divider()
                            persona(yo, yo.nombre, yo.nombre, L.t("te toca firmar", "your turn to sign"),
                                    L.t("Segunda firma", "Second signature"), "exclamationmark.circle", Paleta.aviso)
                        }
                    }
                    if !c.nota.isEmpty {
                        TituloCierre(L.t("Nota de quien cerró", "Note from the person who closed"))
                        Text(c.nota).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    if let r = c.resumen { CifrasDelCierre(r: r) }
                    if !c.sinExplicarMotivo.isEmpty && c.resumen?.sinExplicar != 0 {
                        AvisoCierre(titulo: L.t("Motivo", "Reason"), detalle: c.sinExplicarMotivo, simbolo: "text.quote")
                    }
                }
            }
        }
    }

    private func hoy(_ iso: String?) -> String {
        guard let d = iso.flatMap(Fechas.desdeISO), FechasCierre.clave(d) == vm.hoyClave else { return FechasCierre.sello(iso) }
        return L.t("hoy, ", "today, ") + Fechas.formateadorIglesia("h:mm a").string(from: d)
    }

    private func persona(_ p: FirmanteCierre?, _ nombre: String, _ titulo: String, _ detalle: String,
                         _ marca: String, _ simbolo: String, _ color: Color) -> some View {
        let iniciales = FirmanteCierre(id: "", nombre: nombre, rol: .tesorero).iniciales
        return FilaCierre {
            Avatar(iniciales: iniciales, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                Text([p?.cargo, detalle].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Label(marca, systemImage: simbolo).labelStyle(EtiquetaCierre()).foregroundStyle(color)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - C11 · Reabrir

struct HojaReabrir: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var motivo = ""

    var body: some View {
        if let c = vm.cierre(uid) {
            let mes = FechasCierre.mes(c.periodo), Mes = FechasCierre.Mes(c.periodo)
            let limpio = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
            HojaCierre(titulo: L.t("Reabrir \(mes)", "Reopen \(mes)"), boton: L.t("Reabrir \(mes)", "Reopen \(mes)"), simbolo: "lock.open",
                       estilo: .rojo, apagado: limpio.isEmpty, accion: {
                try await vm.reabrir(uid, motivo: limpio)
                cerrar()
            }) {
                Text(L.t("\(Mes) se podrá cambiar otra vez.", "\(Mes) can be changed again."))
                TarjetaCierre {
                    fila("signature", Paleta.aviso, c.unaFirma ? L.t("La firma se anula", "The signature is voided")
                         : L.t("Las dos firmas se anulan", "Both signatures are voided"),
                         L.t("Habrá que cerrar y firmar de nuevo", "It will need to be closed and signed again"))
                    Divider()
                    fila("doc.text", Paleta.brand, L.t("La versión \(c.version) se guarda", "Version \(c.version) is kept"),
                         L.t("El nuevo cierre será la versión \(c.version + 1)", "The new close will be version \(c.version + 1)"))
                }
                CampoNota(titulo: L.t("Motivo", "Reason"), marca: L.t("Obligatorio", "Required"), texto: $motivo)
                PieCierre(L.t("El motivo queda en el Registro y en el historial del mes.",
                              "The reason stays in the Log and in the month’s history."))
            }
        }
    }

    private func fila(_ s: String, _ color: Color, _ t: String, _ d: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: s).foregroundStyle(color).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(t)
                Text(d).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Piezas

private struct TarjetaCierre<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { contenido }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

private struct TituloCierre: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View { Text(t).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader) }
}

private struct PieCierre: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View {
        Text(t).font(.footnote).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
    }
}

private struct Flecha: View {
    @Environment(\.dynamicTypeSize) private var letra
    var body: some View {
        if !letra.isAccessibilitySize {
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
    }
}

/// Una fila que se apila con la letra de accesibilidad: lado a lado, el texto
/// quedaba en una columna de tres letras.
private struct FilaCierre<C: View>: View {
    var spacing: CGFloat = 12
    var alignment: VerticalAlignment = .center
    @ViewBuilder let contenido: C
    @Environment(\.dynamicTypeSize) private var letra
    var body: some View {
        let marco = letra.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        marco { contenido }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PlacaCierre: View {
    let simbolo: String
    let color: Color
    var lado: CGFloat = 40
    init(_ simbolo: String, _ color: Color, lado: CGFloat = 40) { self.simbolo = simbolo; self.color = color; self.lado = lado }
    var body: some View {
        Image(systemName: simbolo).font(.system(size: lado * 0.42, weight: .medium)).foregroundStyle(color)
            .frame(width: lado, height: lado).background(color.opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Símbolo y palabra: ninguna marca depende solo del color.
private struct MarcaPaso: View {
    let estado: PasoCierre.Estado
    var body: some View {
        Group {
            switch estado {
            case .hecho: Image(systemName: "checkmark.circle.fill").foregroundStyle(Paleta.sobreRelleno, Paleta.brand)
                    .accessibilityLabel(L.t("Hecho", "Done"))
            case .impide: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.sobreRelleno, Paleta.aviso)
                    .accessibilityLabel(L.t("Impide cerrar", "Blocks closing"))
            case .espera: Image(systemName: "circle").foregroundStyle(.tertiary)
                    .accessibilityLabel(L.t("Todavía no", "Not yet"))
            case .avisa: Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary)
                    .accessibilityLabel(L.t("Solo avisa", "Just a heads-up"))
            }
        }
        .font(.system(size: 26))
        .frame(width: 28)
    }
}

private struct EtiquetaCierre: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }.font(.footnote.weight(.semibold))
    }
}

private struct CifraCierre: View {
    let titulo: String
    let detalle: String?
    let valor: String
    var fuerte = false
    var color: Color = .primary
    init(_ titulo: String, _ detalle: String?, _ valor: String, fuerte: Bool = false, color: Color = .primary) {
        self.titulo = titulo; self.detalle = detalle; self.valor = valor; self.fuerte = fuerte; self.color = color
    }

    @Environment(\.dynamicTypeSize) private var letra

    var body: some View {
        // Con letra muy grande la cifra baja: al lado partiría el rótulo.
        let grande = letra.isAccessibilitySize
        let marco = grande ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        marco {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).fontWeight(fuerte ? .semibold : .regular)
                if let detalle, !detalle.isEmpty { Text(detalle).font(.footnote).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !grande { Spacer(minLength: 0) }
            Text(valor).fontWeight(fuerte ? .semibold : .regular).monospacedDigit().foregroundStyle(color)
                .multilineTextAlignment(.trailing).layoutPriority(1)
        }
        .padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// La franja de arriba: verde cuadra, naranja falta algo, gris informa.
private struct FranjaCierre: View {
    enum Estilo { case verde, naranja, gris }
    let estilo: Estilo
    let simbolo: String
    let titulo: String
    let detalle: String?
    let monto: String?
    init(_ estilo: Estilo, _ simbolo: String, _ titulo: String, _ detalle: String?, _ monto: String? = nil) {
        self.estilo = estilo; self.simbolo = simbolo; self.titulo = titulo; self.detalle = detalle; self.monto = monto
    }
    private var color: Color { estilo == .verde ? Paleta.brand : estilo == .naranja ? Paleta.aviso : .primary }
    private var fondo: Color {
        estilo == .verde ? Paleta.brandFill : estilo == .naranja ? Paleta.avisoFill : Color(.tertiarySystemFill)
    }
    var body: some View {
        FilaCierre {
            Image(systemName: simbolo).font(.title3.weight(.medium)).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).fontWeight(.semibold).foregroundStyle(color)
                if let detalle { Text(detalle).font(.footnote) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let monto {
                Text(monto).font(.title.bold()).monospacedDigit().foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(fondo, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("franjaCierre")
    }
}

/// Gris: informa y no pide nada.
private struct AvisoCierre: View {
    let titulo: String
    let detalle: String?
    let simbolo: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: simbolo).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).fontWeight(.semibold)
                if let detalle { Text(detalle).font(.subheadline).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct RotuloBoton: View {
    enum Estilo { case lleno, suave, rojo, gris }
    let t: String
    let simbolo: String?
    let estilo: Estilo
    init(_ t: String, _ simbolo: String? = nil, estilo: Estilo = .lleno) { self.t = t; self.simbolo = simbolo; self.estilo = estilo }
    @Environment(\.isEnabled) private var encendido

    var body: some View {
        HStack(spacing: 8) {
            if let simbolo { Image(systemName: simbolo) }
            Text(t)
        }
        .font(.body.weight(.semibold)).foregroundStyle(texto)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(fondo, in: Capsule()).contentShape(Capsule())
    }
    private var texto: Color {
        switch estilo {
        case .lleno: encendido ? Paleta.sobreRelleno : Color(.secondaryLabel)
        case .suave: Paleta.brand
        case .rojo: Paleta.negativo
        case .gris: .primary
        }
    }
    private var fondo: Color {
        switch estilo {
        case .lleno: encendido ? Paleta.brand : Color(.tertiarySystemFill)
        case .suave: Paleta.brandFill
        case .rojo: Paleta.negativoFill
        case .gris: Color(.tertiarySystemFill)
        }
    }
}

private struct BotonCierre: View {
    let t: String
    let simbolo: String?
    let accion: () -> Void
    init(_ t: String, _ simbolo: String? = nil, accion: @escaping () -> Void) { self.t = t; self.simbolo = simbolo; self.accion = accion }
    var body: some View { Button(action: accion) { RotuloBoton(t, simbolo) }.buttonStyle(.plain) }
}

private struct EtiquetaCampo<C: View>: View {
    let t: String
    @ViewBuilder let campo: C
    init(_ t: String, @ViewBuilder campo: () -> C) { self.t = t; self.campo = campo() }
    var body: some View { VStack(alignment: .leading, spacing: 6) { Text(t).font(.subheadline); campo } }
}

private struct CampoDinero: View {
    @Binding var texto: String
    var enfocado: FocusState<Bool>.Binding
    var body: some View {
        TextField("$0.00", text: $texto)
            .keyboardType(.decimalPad).font(.title3.weight(.semibold)).monospacedDigit()
            .focused(enfocado)
            .padding(.horizontal, 16).frame(minHeight: 50)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(enfocado.wrappedValue ? Paleta.brand : Color(.separator), lineWidth: enfocado.wrappedValue ? 2 : 0.5))
    }
}

private struct CampoNota: View {
    let titulo: String
    let marca: String
    @Binding var texto: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FilaCierre {
                Text(titulo).font(.subheadline)
                Spacer(minLength: 0)
                Text(marca).font(.subheadline).foregroundStyle(.secondary)
            }
            TextField("", text: $texto, axis: .vertical)
                .lineLimit(3...8).padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(.separator), lineWidth: 0.5))
                .accessibilityLabel(titulo).accessibilityIdentifier("notaCierre")
        }
    }
}

/// Las hojas del cierre: ✕, el contenido y su botón siempre a la vista. El
/// fallo sale encima del botón que lo provocó.
private struct HojaCierre<C: View>: View {
    let titulo: String
    let boton: String
    var simbolo: String?
    var estilo: RotuloBoton.Estilo = .lleno
    var apagado = false
    var segundo: (String, String, () -> Void)?
    let accion: () async throws -> Void
    @ViewBuilder let contenido: C
    @Environment(\.dismiss) private var cerrar
    @State private var trabajando = false
    @State private var fallo: String?
    /// Lo que mide el contenido: la hoja sube solo lo que hace falta, y si no
    /// cabe se abre entera. Arriba y abajo, la barra y el botón.
    @State private var alto: CGFloat = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { contenido }.padding(Esp.pantalla)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alto = $0 }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(titulo).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Image(systemName: "xmark") }.tint(.primary)
                        .accessibilityLabel(L.t("Cerrar", "Close")).disabled(trabajando)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
                    FilaCierre(spacing: 8) {
                        if let segundo {
                            Button(action: segundo.2) { RotuloBoton(segundo.0, segundo.1, estilo: .gris) }.buttonStyle(.plain)
                        }
                        Button { Task { await hacer() } } label: { RotuloBoton(boton, simbolo, estilo: estilo) }
                            .buttonStyle(.plain).disabled(apagado)
                            .opacity(apagado && estilo == .rojo ? 0.45 : 1)
                            .accessibilityIdentifier("accionHoja")
                    }
                    .disabled(trabajando)
                }
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 10)
                .background(Color(.systemGroupedBackground))
            }
        }
        .interactiveDismissDisabled(trabajando)
        .presentationDetents(alto > 0 && alto < 520 ? [.height(alto + 150)] : [.large])
    }

    private func hacer() async {
        trabajando = true
        defer { trabajando = false }
        do { fallo = nil; try await accion() } catch { fallo = error.localizedDescription }
    }
}
