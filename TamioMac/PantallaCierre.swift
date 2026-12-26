import PDFKit
import SwiftUI

/// **El cierre de mes en el Mac** (C1–C23 del handoff «Cierre de mes»).
///
/// Las cuentas son las de `CierreViewModel`, las mismas del iPhone y del iPad;
/// aquí solo cambia la forma: los meses a la izquierda y el elegido a la
/// derecha, el título y los botones en la barra de la ventana, y las hojas con
/// sus botones abajo a la derecha. Se guarda al salir de cada campo.

// MARK: - Dónde se está

/// **Qué mes se ve y qué hay abierto dentro.** Vive en `EstadoVentana` y no en
/// la pantalla: el título, la flecha atrás y «Revisar y cerrar» están en la
/// barra de la ventana, y al volver de Banco o de Gastos hay que encontrarse la
/// cuenta que se estaba conciliando.
@Observable
final class RutaCierreMac {
    enum Paso: Hashable {
        case inicio(String), cuenta(String, String), iglesia(String), partidas(String, String?)
        case fondos(String), lineas(String, String), sinComprobante(String)
    }
    var mes: String?
    var anio: Int?
    var pila: [Paso] = []
    /// Los que ya pasaron por «Con cuánto empezó»: lo que se deje vacío ahí sale
    /// después como paso de su cuenta.
    var preparados: Set<String> = []
    /// La hoja C8, que se pide desde la barra.
    var cerrando = false

    func abrir(_ periodo: String) { mes = periodo; anio = Int(periodo.prefix(4)); pila = [] }

    @MainActor private var vm: CierreViewModel { .compartido }
    /// El de arriba: el que toca o, si no toca ninguno, el último cerrado.
    @MainActor var arriba: String? { vm.porCerrar ?? vm.ultimoCerrado ?? vm.primero }
    @MainActor var elegido: String? { mes ?? arriba }
    @MainActor var anioElegido: Int { anio ?? vm.anios.last ?? 0 }

    @MainActor var titulo: String {
        switch pila.last {
        case .none: L.t("Cierre de mes", "Month-end close")
        case .inicio: L.t("Con cuánto empezó", "Starting balances")
        case .cuenta(let uid, let c): cuenta(uid, c)?.rotuloCorto ?? ""
        case .iglesia: L.t("La iglesia entera", "The whole church")
        case .partidas: L.t("Partidas pendientes", "Outstanding items")
        case .fondos: L.t("Saldos por fondo", "Fund balances")
        case .lineas(let uid, _): L.t("Líneas de \(FechasCierre.mes(periodo(uid)))", "\(FechasCierre.Mes(periodo(uid))) lines")
        case .sinComprobante(let uid): TextosCierre.sinComprobante(vm.detalles[uid]?.sinComprobante.count ?? 0)
        }
    }

    @MainActor var subtitulo: String {
        switch pila.last {
        case .none:
            guard let p = elegido else { return "" }
            let c = vm.vigente(p)
            let e = c?.estado == .porFirmar ? L.t("falta la segunda firma", "second signature missing")
                : c?.bloquea == true ? (c!.version > 1 ? L.t("versión \(c!.version)", "version \(c!.version)") : L.t("cerrado", "closed"))
                : Self.estado(c).lowercased()
            return FechasCierre.mesAnio(p) + " · " + e
        case .inicio(let p): return FechasCierre.mesAnio(p)
        case .cuenta(let uid, let c):
            let x = cuenta(uid, c), p = periodo(uid)
            return [x?.esTarjeta == true ? L.t("Tarjeta", "Card") : (x?.institucion ?? ""), FechasCierre.mes(p) + " " + p.prefix(4)]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        case .iglesia(let uid):
            let f = FechasCierre.largoAnio(FechasCierre.finDeMes(periodo(uid)))
            return L.t("Al \(f)", "As of \(f)")
        case .partidas(let uid, let c):
            if let c, let x = cuenta(uid, c) { return x.rotuloCorto + " · " + FechasCierre.corto(x.hasta) }
            return FechasCierre.mesAnio(periodo(uid))
        case .lineas(let uid, let c): return cuenta(uid, c)?.rotuloCorto ?? ""
        case .fondos(let uid), .sinComprobante(let uid): return FechasCierre.mesAnio(periodo(uid))
        }
    }

    @MainActor private func periodo(_ uid: String) -> String { vm.cierre(uid)?.periodo ?? "" }
    @MainActor private func cuenta(_ uid: String, _ c: String) -> ResumenCierre.Cuenta? { vm.resumen(uid)?.cuentas.first { $0.cuenta == c } }

    @MainActor static func estado(_ c: CierreFila?) -> String {
        guard let c, CierreViewModel.compartido.empezado(c) else { return L.t("Abierto", "Open") }
        return c.version > 1 ? L.t("Reabierto", "Reopened") : L.t("En preparación", "In preparation")
    }
}

/// Lo que va en la barra de la ventana: el año y «Revisar y cerrar». Es una
/// vista y no código suelto en la barra para que siga ella sola lo que cambia.
struct BarraCierreMac: View {
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        let ruta = estado.cierre
        if ruta.pila.isEmpty, vm.primero != nil {
            HStack(spacing: 8) {
                if vm.anios.count > 1 {
                    Picker(L.t("Año", "Year"), selection: Binding(get: { ruta.anioElegido }, set: { ruta.anio = $0 })) {
                        ForEach(vm.anios, id: \.self) { Text(String($0)).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if let p = ruta.elegido, let c = vm.vigente(p), !c.bloquea {
                    let pasos = vm.pasos(c.uid)
                    // Con el del sistema, apagado casi no se veía en la barra.
                    BotonMac(L.t("Revisar y cerrar", "Review and close"), id: "revisarYCerrar") { ruta.cerrando = true }
                        .disabled(pasos.isEmpty || pasos.contains { $0.estado == .impide } || !vm.conConexion
                                  || vm.sinGuardar.contains { $0.uid == c.uid } || !Permisos.vigentes(sesion).escribe)
                        .help(vm.conConexion ? L.t("Revisar las cifras y firmar", "Check the figures and sign")
                              : L.t("Para cerrar hace falta conexión", "You need to be online to close"))
                }
            }
        }
    }
}

// MARK: - C1 · Los meses y el elegido

struct PantallaCierreMac: View {
    @Environment(EstadoVentana.self) private var estado
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        @Bindable var ruta = estado.cierre
        Group {
            if !vm.cargado {
                ProgressView()
            } else if let paso = ruta.pila.last {
                dentro(paso).id(paso)
            } else if vm.primero == nil && vm.error == nil {
                PrimeraVezMac()
            } else if let mes = ruta.elegido {
                // En la ventana mínima, con 330 fijos al mes le quedaban 200
                // puntos y «November» se partía: ahí la lista cede.
                GeometryReader { geo in
                    HStack(alignment: .top, spacing: 0) {
                        ListaMesesMac(mes: mes).frame(width: min(Letra.pt(330), max(Letra.pt(220), geo.size.width - Letra.pt(282))))
                        MesDeCierreMac(periodo: mes).id(mes).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            } else {
                ContentUnavailableView(vm.error ?? "", systemImage: "wifi.exclamationmark")
            }
        }
        .frame(minWidth: 0, idealWidth: Letra.pt(900), maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.suelo)
        .task { await vm.cargar(); irAlPasoDePrueba() }
        .onChange(of: estado.recarga) { Task { await recargar() } }
        // Si el mes se cierra desde otro aparato, lo que se estaba preparando
        // se cierra solo y queda a la vista el mes (C23).
        .onChange(of: ruta.elegido.flatMap { vm.vigente($0)?.bloquea }) { antes, ahora in
            if antes == false && ahora == true { ruta.pila = [] }
        }
        .sheet(isPresented: $ruta.cerrando) {
            if let c = ruta.elegido.flatMap(vm.vigente) { HojaCerrarMesMac(uid: c.uid) }
        }
        .sheet(item: $vm.ajeno) { AvisoYaCerradoMac(ajeno: $0) }
    }

    /// `-modoRevision.paso cheques|visa|iglesia|partidas|fondos|cerrar`: abre ahí,
    /// para mirar cada pantalla con la maqueta sin ir pulsando.
    private func irAlPasoDePrueba() {
        #if DEBUG
        guard ModoRevision.casoDeCierre != nil, let paso = UserDefaults.standard.string(forKey: "modoRevision.paso"),
              let uid = estado.cierre.elegido.flatMap(vm.vigente)?.uid else { return }
        Task {
            await vm.calcular(uid)
            switch paso {
            case "iglesia": estado.cierre.pila = [.iglesia(uid)]
            case "partidas": estado.cierre.pila = [.partidas(uid, nil)]
            case "fondos": estado.cierre.pila = [.fondos(uid)]
            case "cerrar": estado.cierre.cerrando = true
            default: estado.cierre.pila = [.cuenta(uid, paso)]
            }
        }
        #endif
    }

    private func recargar() async {
        await vm.cargar()
        if let c = estado.cierre.elegido.flatMap(vm.vigente) { await vm.calcular(c.uid) }
    }

    @ViewBuilder
    private func dentro(_ paso: RutaCierreMac.Paso) -> some View {
        switch paso {
        case .inicio(let p):
            // Desde una cuenta vuelve a ella; la primera vez entra al mes.
            let desdeCuenta = estado.cierre.pila.count > 1
            InicioCuentasMac(periodo: p, boton: desdeCuenta ? L.t("Guardar", "Save")
                             : L.t("Preparar \(FechasCierre.mes(p))", "Prepare \(FechasCierre.mes(p))")) {
                estado.cierre.preparados.insert(p)
                if !desdeCuenta { estado.cierre.mes = p }
                estado.cierre.pila.removeLast()
            }
        case .cuenta(let uid, let c): ConciliarCuentaMac(uid: uid, cuenta: c)
        case .iglesia(let uid): IglesiaEnteraMac(uid: uid)
        case .partidas(let uid, let c):
            let r = vm.resumen(uid)
            LecturaMac {
                PanelPartidasMac(partidas: (c.map { id in r?.cuentas.first { $0.cuenta == id }?.pendientes ?? [] }) ?? r?.pendientes ?? [],
                                 periodo: r?.periodo ?? "")
            }
        case .fondos(let uid):
            LecturaMac { if let r = vm.resumen(uid) { SaldosPorFondoMac(fondos: r.fondos ?? [], total: r.libros.fin, conTitulo: false) } }
        case .lineas(let uid, let c):
            LecturaMac { if let x = vm.resumen(uid)?.cuentas.first(where: { $0.cuenta == c }) { LineasDelMesMac(cuenta: x) } }
        case .sinComprobante(let uid): LecturaMac { SinComprobanteMac(gastos: vm.detalles[uid]?.sinComprobante ?? []) }
        }
    }
}

private struct ListaMesesMac: View {
    let mes: String
    @Environment(EstadoVentana.self) private var estado
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        let ruta = estado.cierre
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let a = ruta.arriba {
                    if a == vm.porCerrar { TituloMac(L.t("Toca cerrar", "Next to close")).padding(.bottom, -4) }
                    TarjetaCierreMac { elegible(a) }
                }
                let meses = vm.meses(ruta.anioElegido).filter { $0 != ruta.arriba }
                if !meses.isEmpty {
                    TarjetaCierreMac {
                        ForEach(meses, id: \.self) { p in
                            if p != meses.first { Divider() }
                            if vm.vigente(p)?.bloquea == true { elegible(p) } else { abierto(p).padding(.vertical, 7) }
                        }
                    }
                }
                if let t = anteriores {
                    TarjetaCierreMac {
                        FilaCierreMac(simbolo: "flag", titulo: L.t("Antes del primer cierre", "Before the first close"), detalle: t)
                    }
                }
            }
            .padding(.leading, 22).padding(.trailing, 12).padding(.top, 8).padding(.bottom, 24)
        }
        .scrollIndicators(.never)
    }

    private func elegible(_ p: String) -> some View {
        let si = p == mes
        return Button { estado.cierre.mes = p; estado.cierre.pila = [] } label: {
            Group {
                if let c = vm.vigente(p), c.bloquea { cerrada(p, c, si) } else { preparandose(p, si) }
            }
            .padding(.vertical, 7).padding(.horizontal, 8)
            .background(si ? Paleta.brandFill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, -8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(si ? .isSelected : [])
        .accessibilityIdentifier("mes-\(p)")
    }

    private func preparandose(_ p: String, _ elegida: Bool) -> some View {
        let c = vm.vigente(p)
        let pasos = c.map { vm.pasos($0.uid) } ?? []
        let hechos = pasos.filter { $0.estado == .hecho || $0.estado == .avisa }.count
        let e = c?.estado == .porFirmar ? L.t("Falta la segunda firma", "Second signature missing") : RutaCierreMac.estado(c)
        return CuerpoFilaMac(placa: PlacaMac("circle.lefthalf.filled", Paleta.brand, sobreVerde: elegida), titulo: FechasCierre.Mes(p),
                             detalle: pasos.isEmpty ? e : e + " · " + L.t("\(hechos) de \(pasos.count) pasos", "\(hechos) of \(pasos.count) steps"))
    }

    private func cerrada(_ p: String, _ c: CierreFila, _ elegida: Bool) -> some View {
        HStack(spacing: 10) {
            PlacaMac("lock", Paleta.brand, sobreVerde: elegida)
            VStack(alignment: .leading, spacing: 0) {
                Text(FechasCierre.Mes(p)).font(.sistema(size: 13, weight: .medium))
                Group {
                    if let q = c.cerradoPor { Text(L.t("Cerró \(q)", "Closed by \(q)")) }
                    if let q = c.firmadoPor { Text(L.t("Firmó \(q)", "Signed by \(q)")) }
                    if c.estado == .porFirmar {
                        Text(L.t("Falta la segunda firma", "Second signature missing")).foregroundStyle(Paleta.aviso)
                    }
                }
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
                if let b = vm.cambios[c.uid] { MarcaMac(TextosCierre.cambios(b.cambios.count), "exclamationmark.circle", Paleta.aviso) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Money.saldo(c.resumen?.libros.fin ?? 0)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                MarcaMac(L.t("Cerrado", "Closed"), "lock", Paleta.brand)
            }
            .fixedSize()
        }
    }

    private func abierto(_ p: String) -> some View {
        let curso = p == vm.mesEnCurso
        let d = FechasCierre.largo(FechasCierre.mover(p, 1) + "-01")
        return CuerpoFilaMac(placa: PlacaMac(curso ? "clock" : "lock.open", .secondary), titulo: FechasCierre.Mes(p),
                             detalle: curso ? L.t("Se puede cerrar desde el \(d)", "Can be closed starting \(d)") : nil) {
            MarcaMac(curso ? L.t("En curso", "In progress") : L.t("Abierto", "Open"), curso ? "clock" : "lock.open", .secondary).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    /// Lo anterior al primer cierre también está bloqueado.
    private var anteriores: String? {
        let anio = estado.cierre.anioElegido
        guard let p = vm.primero, vm.ultimoCerrado != nil, p.hasPrefix(String(anio)), !p.hasSuffix("-01") else { return nil }
        let de = "\(anio)-01", a = FechasCierre.mover(p, -1)
        return de == a
            ? L.t("\(FechasCierre.Mes(de)): bloqueado, sin conciliar", "\(FechasCierre.Mes(de)): locked, not reconciled")
            : L.t("\(FechasCierre.Mes(de)) a \(FechasCierre.mes(a)): bloqueados, sin conciliar uno por uno",
                  "\(FechasCierre.Mes(de)) to \(FechasCierre.mes(a)): locked, not reconciled one by one")
    }
}

/// El mes de la derecha: cambia de C2 a C10 él solo al cerrarse.
struct MesDeCierreMac: View {
    let periodo: String
    @Environment(EstadoVentana.self) private var estado
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        if let c = vm.vigente(periodo), c.bloquea {
            MesCerradoMac(uid: c.uid)
        } else if !estado.cierre.preparados.contains(periodo) && vm.faltaInicio(periodo) {
            InicioCuentasMac(periodo: periodo, boton: L.t("Preparar \(FechasCierre.mes(periodo))", "Prepare \(FechasCierre.mes(periodo))")) {
                estado.cierre.preparados.insert(periodo)
            }
        } else if let c = vm.vigente(periodo) {
            PrepararMesMac(uid: c.uid)
        } else {
            Group {
                if let e = vm.error { Text(e).font(.sistema(size: 13)).foregroundStyle(.secondary) } else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task { await vm.entrar(periodo) }
        }
    }
}

/// La columna del mes: 720 como mucho, para que un nombre no quede lejos de su
/// cifra en una ventana ancha.
private struct ColumnaMesMac<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { contenido }
                .frame(maxWidth: Letra.pt(720), alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12).padding(.trailing, 20).padding(.top, 8).padding(.bottom, 24)
        }
    }
}

/// Una lista que se abre dentro del cierre: a ancho de lectura.
private struct LecturaMac<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { contenido }
                .frame(maxWidth: Letra.pt(720), alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 22).padding(.trailing, 20).padding(.top, 8).padding(.bottom, 24)
        }
    }
}

// MARK: - C20 · La primera vez

private struct PrimeraVezMac: View {
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = CierreViewModel.compartido
    @State private var elegido: String?
    @State private var eligiendo = false
    @State private var empezando = false

    var body: some View {
        let meses = vm.paraEmpezar
        let mes = elegido ?? meses[0]
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 10) {
                    PlacaMac("calendar.badge.checkmark", Paleta.brand, lado: 56)
                    Text(L.t("Cierra cada mes", "Close every month")).font(.sistema(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(L.t("Compara Tamio con el estado de cuenta del banco, deja dos firmas y bloquea las cifras. Es lo que pide una junta o un auditor.",
                             "Compare Tamio with the bank statement, leave two signatures and lock the figures. It’s what a board or an auditor asks for."))
                        .font(.sistema(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 40)
                VStack(alignment: .leading, spacing: 8) {
                    TituloMac(L.t("¿Desde qué mes?", "Starting with which month?"))
                    TarjetaCierreMac {
                        ForEach(meses.prefix(2), id: \.self) { p in
                            if p != meses[0] { Divider() }
                            Button { elegido = p } label: {
                                fila(FechasCierre.mesAnio(p), p == meses[0] ? L.t("El último mes que terminó", "The last month that ended") : nil, p == mes)
                            }
                            .buttonStyle(.plain)
                        }
                        Divider()
                        let otro = !meses.prefix(2).contains(mes)
                        Button { eligiendo = true } label: {
                            fila(L.t("Otro mes", "Another month"), otro ? FechasCierre.mesAnio(mes) : nil, otro, entra: true)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("otroMes")
                        .popover(isPresented: $eligiendo, arrowEdge: .trailing) { otros(Array(meses.dropFirst(2)), mes) }
                    }
                }
                PieMac(L.t("Los meses anteriores quedan como «Antes del primer cierre»: se bloquean al cerrar y no se concilian uno por uno.",
                           "Earlier months stay as “Before the first close”: they lock when you close and aren’t reconciled one by one."))
                BotonMac(L.t("Empezar con \(FechasCierre.mes(mes))", "Start with \(FechasCierre.mes(mes))"), id: "empezarCierre") { Task { await empezar(mes) } }
                    .disabled(empezando || !vm.conConexion || !Permisos.vigentes(sesion).escribe)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: Letra.pt(560)).frame(maxWidth: .infinity)
            .padding(.horizontal, 22).padding(.bottom, 24)
        }
    }

    private func otros(_ meses: [String], _ mes: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(meses, id: \.self) { p in
                    Button { elegido = p; eligiendo = false } label: {
                        HStack {
                            Text(FechasCierre.mesAnio(p)).font(.sistema(size: 13))
                            Spacer()
                            if p == mes { Image(systemName: "checkmark").foregroundStyle(Paleta.brand) }
                        }
                        .padding(.vertical, 5).padding(.horizontal, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 8)
        }
        .frame(width: Letra.pt(200), height: Letra.pt(280))
    }

    private func fila(_ titulo: String, _ detalle: String?, _ marcado: Bool, entra: Bool = false) -> some View {
        CuerpoFilaMac(placa: PlacaMac("calendar", marcado ? Paleta.brand : .secondary), titulo: titulo, detalle: detalle, entra: entra) {
            if marcado { MarcaMac(L.t("Elegido", "Selected"), "checkmark", Paleta.brand) }
        }
        .padding(.vertical, 7).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(marcado ? .isSelected : [])
    }

    private func empezar(_ p: String) async {
        empezando = true
        defer { empezando = false }
        vm.elegir(p)
        if vm.faltaInicio(p) { estado.cierre.pila = [.inicio(p)] } else {
            await vm.empezar(p)
            await vm.cargar()
            estado.cierre.mes = p
        }
    }
}

/// C20b. También se entra desde C3 mientras la cuenta no tenga un cierre del
/// que salga su saldo inicial.
private struct InicioCuentasMac: View {
    let periodo: String
    let boton: String
    let alTerminar: () -> Void
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var saldos: [String: Centavos] = [:]
    /// Tarjeta → el corte del estado de cuenta anterior.
    @State private var cortes: [String: Date] = [:]
    @State private var candidatas: [ResumenCierre.Partida] = []
    @State private var previas: [String] = []
    @State private var listo = false
    @State private var anadiendo = false
    @State private var trabajando = false
    @State private var fallo: String?

    private var uid: String? { vm.vigente(periodo)?.uid }
    private var cuentas: [CuentaPorEmpezar] {
        guard let r = uid.flatMap(vm.resumen) else { return vm.porEmpezar }
        return r.cuentas.filter { !$0.encadenada && !$0.sinConciliar }
            .map { .init(id: $0.cuenta, rotuloCorto: $0.rotuloCorto, esTarjeta: $0.esTarjeta) }
    }

    var body: some View {
        let mes = FechasCierre.mes(periodo), antes = FechasCierre.mover(periodo, -1)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L.t("Copia del estado de cuenta de \(FechasCierre.mes(antes)) con cuánto empezó \(mes).",
                         "From \(FechasCierre.mes(antes))’s statement, copy what \(mes) started with."))
                    .font(.sistema(size: 13)).fixedSize(horizontal: false, vertical: true)
                if listo {
                    ForEach(cuentas) { c in
                        let s = c.esTarjeta ? -1 : 1
                        let saldo = CampoSaldoMac(titulo: c.esTarjeta ? L.t("\(c.rotuloCorto): se debía", "\(c.rotuloCorto): owed") : c.rotuloCorto,
                                      valor: saldos[c.id].map { $0 * s }, id: "inicial-\(c.id)") { saldos[c.id] = $0.map { $0 * s } }
                        if c.esTarjeta {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .top, spacing: 10) {
                                    saldo
                                    EtiquetaCampoMac(L.t("Fecha de corte", "Statement date")) {
                                        CampoDiaMac(dia: corte(c.id), titulo: L.t("Fecha de corte", "Statement date"), entre: vm.mesAnterior(periodo))
                                    }
                                }
                                PieMac(TextosCierre.corteAnterior(periodo, desde: empieza(c.id))).padding(.horizontal, -14)
                            }
                        } else { saldo }
                    }
                    pendientes(mes)
                }
                if let fallo { AvisoMac(titulo: fallo, simbolo: "exclamationmark.triangle") }
                BotonMac(boton, id: "prepararMes") { Task { await guardar() } }
                    .disabled(trabajando || !vm.conConexion || !Permisos.vigentes(sesion).escribe)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: Letra.pt(560)).frame(maxWidth: .infinity)
            .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 24)
        }
        .task {
            guard !listo else { return }
            for c in cuentas where c.esTarjeta { cortes[c.id] = FechasCierre.fecha(FechasCierre.finDeMes(FechasCierre.mover(periodo, -1))) }
            for c in uid.flatMap(vm.resumen)?.cuentas ?? [] {
                saldos[c.cuenta] = c.saldoInicial
                if c.esTarjeta { cortes[c.cuenta] = FechasCierre.fecha(FechasCierre.diaAnterior(c.desde)) }
            }
            candidatas = await vm.candidatas(periodo)
            if let uid { previas = await vm.previas(uid) }
            listo = true
        }
        .sheet(isPresented: $anadiendo) { HojaPreviasMac(periodo: periodo, candidatas: candidatas, elegidas: previas) { previas = $0 } }
    }

    /// El estado nuevo empieza al día siguiente del corte de antes.
    private func empieza(_ id: String) -> String {
        cortes[id].map { FechasCierre.diaSiguiente(FechasCierre.texto($0)) } ?? periodo + "-01"
    }
    private func corte(_ id: String) -> Binding<Date> {
        Binding(get: { cortes[id] ?? FechasCierre.fecha(periodo) }, set: { cortes[id] = $0 })
    }

    private func pendientes(_ mes: String) -> some View {
        let elegidas = candidatas.filter { previas.contains($0.clave) }
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Lo que ya venía pendiente", "What was already outstanding"))
            TarjetaCierreMac {
                ForEach(elegidas) { p in FilaPreviaMac(p: p); Divider() }
                Button { anadiendo = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").frame(width: Letra.pt(28))
                        Text(L.t("Añadir cheque o depósito", "Add a check or deposit"))
                        Spacer(minLength: 0)
                    }
                    .font(.sistema(size: 13, weight: .semibold)).foregroundStyle(Paleta.brand)
                    .frame(minHeight: Letra.pt(34)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("anadirPrevia")
            }
            PieMac(L.t("Son los que se apuntaron antes de \(mes) y el banco todavía no había cobrado.",
                       "These were recorded before \(mes) and hadn’t cleared the bank yet."))
        }
    }

    private func guardar() async {
        trabajando = true
        defer { trabajando = false }
        // El campo que se estaba escribiendo guarda al soltarlo.
        NSApp.keyWindow?.makeFirstResponder(nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        guard let uid = await vm.empezar(periodo) else { fallo = vm.error; return }
        do {
            // Las de cheques empiezan el día 1, y por eso no preguntan.
            let desde = Dictionary(cuentas.map { ($0.id, empieza($0.id)) }) { a, _ in a }
            try await vm.guardar(uid, .inicio(saldos: saldos, desde: desde, previas: previas))
            alTerminar()
        } catch { fallo = error.localizedDescription; vm.avisarDelCierreAjeno() }
    }
}

private struct FilaPreviaMac: View {
    let p: ResumenCierre.Partida
    var marcada: Bool?
    var body: some View {
        CuerpoFilaMac(placa: PlacaMac(p.clase == "deposito" ? "building.columns" : "doc.text", .secondary),
                      titulo: TextosCierre.titulo(p), detalle: FechasCierre.corto(p.dia)) {
            HStack(spacing: 10) {
                ImporteMac(p.monto)
                if let marcada {
                    Image(systemName: marcada ? "checkmark.circle.fill" : "circle").font(.sistema(size: 16))
                        .foregroundStyle(marcada ? AnyShapeStyle(Paleta.brand) : AnyShapeStyle(.tertiary))
                }
            }
        }
        .padding(.vertical, 7).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(marcada == true ? .isSelected : [])
    }
}

/// Lo de antes del mes que el banco aún no había visto. Con historia importada
/// pueden ser cientos: salen los más recientes y lo demás se busca.
private struct HojaPreviasMac: View {
    let periodo: String
    let candidatas: [ResumenCierre.Partida]
    let alGuardar: ([String]) -> Void
    @State private var elegidas: [String]
    @State private var texto = ""
    @Environment(\.dismiss) private var cerrar
    private static let tope = 60

    init(periodo: String, candidatas: [ResumenCierre.Partida], elegidas: [String], alGuardar: @escaping ([String]) -> Void) {
        self.periodo = periodo; self.candidatas = candidatas; self.alGuardar = alGuardar
        _elegidas = State(initialValue: elegidas)
    }

    private var visibles: [ResumenCierre.Partida] {
        let t = Catalogos.normalizar(texto)
        guard !t.isEmpty else { return candidatas }
        return candidatas.filter {
            Catalogos.normalizar([TextosCierre.titulo($0), $0.folio, Money.fmt(abs($0.monto))].joined(separator: " ")).contains(t)
        }
    }

    var body: some View {
        let mes = FechasCierre.mes(periodo), v = visibles
        HojaCierreMac(titulo: L.t("Añadir cheque o depósito", "Add a check or deposit"), ancho: 520, boton: L.t("Listo", "Done"), conIntro: true,
                      accion: { alGuardar(elegidas); cerrar() }) {
            if candidatas.isEmpty {
                ContentUnavailableView(L.t("Nada pendiente antes de \(mes)", "Nothing outstanding before \(mes)"), systemImage: "checkmark.circle")
            } else {
                TextField(L.t("Nombre, número o importe", "Name, number or amount"), text: $texto).textFieldStyle(.roundedBorder)
                TarjetaCierreMac {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(v.prefix(Self.tope)) { p in
                            if p.id != v.first?.id { Divider() }
                            Button { alternar(p.clave) } label: { FilaPreviaMac(p: p, marcada: elegidas.contains(p.clave)) }.buttonStyle(.plain)
                        }
                    }
                }
                if v.count > Self.tope {
                    PieMac(L.t("Hay \(v.count - Self.tope) más. Escribe algo para encontrarlos.",
                               "There are \(v.count - Self.tope) more. Type something to find them."))
                }
            }
        }
    }

    private func alternar(_ k: String) {
        if let i = elegidas.firstIndex(of: k) { elegidas.remove(at: i) } else { elegidas.append(k) }
    }
}

// MARK: - C2 · Preparar el mes

private struct PrepararMesMac: View {
    let uid: String
    @Environment(EstadoVentana.self) private var estado
    @State private var vm = CierreViewModel.compartido
    @State private var contando = false
    @State private var cambiandoDeMes = false
    @State private var borrando = false
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let c = vm.cierre(uid), pasos = vm.pasos(uid)
        let faltan = pasos.filter { $0.estado == .impide }.count
        ColumnaMesMac {
            let esperan = vm.sinGuardar.filter { $0.uid == uid }
            if !esperan.isEmpty {
                AvisoMac(titulo: TextosCierre.noSeGuardo,
                         detalle: TextosCierre.noSeGuardo(esperan.compactMap { $0.cambio.perdido(vm.resumen(uid)) }), simbolo: "wifi.slash")
            } else if let e = vm.error { AvisoMac(titulo: e, simbolo: "wifi.exclamationmark") }
            if let p = vm.choque {
                AvisoMac(titulo: TextosCierre.loCambioOtro, detalle: TextosCierre.loCambioOtro(p), simbolo: "person.2")
                    .onDisappear { vm.choque = nil }
            }
            if let r = vm.resumen(uid) {
                if faltan > 0 {
                    FranjaMac(.aviso, "exclamationmark.circle",
                              faltan == 1 ? L.t("Falta 1 cosa para cerrar", "1 thing left before closing")
                              : L.t("Faltan \(faltan) cosas para cerrar", "\(faltan) things left before closing"),
                              L.t("Se guarda solo: puede seguir otra persona", "Saves on its own: someone else can continue"))
                } else {
                    FranjaMac(.ok, "checkmark", L.t("Todo listo para cerrar", "Everything’s ready to close"),
                              L.t("No queda nada pendiente", "Nothing left to do"))
                }
                if r.sinBanco { SinBancoMac() }
                if let q = c?.devueltoPor, let nota = c?.devueltoNota, !nota.isEmpty {
                    AvisoMac(titulo: L.t("Nota de \(q)", "Note from \(q)"), detalle: nota, simbolo: "arrow.uturn.backward")
                }
                if let c, vm.esElPrimero(c) { elPrimero(c) }
                TarjetaCierreMac {
                    ForEach(pasos) { p in
                        if p.id != pasos.first?.id { Divider() }
                        paso(p)
                    }
                }
                avisos(r)
                if !vm.conConexion { PieMac(L.t("Para cerrar hace falta conexión", "You need to be online to close")) }
            } else if vm.error == nil {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
            }
        }
        .task { await vm.calcular(uid) }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in Task { await vm.calcular(uid) } }
        .sheet(isPresented: $contando) { HojaEfectivoMac(uid: uid) }
    }

    /// C20c: hasta cerrar el primero se puede empezar por otro. Solo quien
    /// administra: borra lo que escribió cualquiera.
    private func elPrimero(_ c: CierreFila) -> some View {
        let mes = FechasCierre.mes(c.periodo), admin = Permisos.vigentes(sesion).administraPermisos
        return TarjetaCierreMac {
            VStack(alignment: .leading, spacing: 10) {
                CuerpoFilaMac(placa: PlacaMac("flag", .secondary), titulo: TextosCierre.elPrimero(c.periodo), detalle: TextosCierre.sePuedeCambiar(admin)) { EmptyView() }
                BotonMac(L.t("Empezar por otro mes", "Start with another month"), estilo: .gris, lleno: true, id: "empezarPorOtro") { cambiandoDeMes = true }
                    .disabled(!admin || borrando || !vm.conConexion)
            }
            .padding(.vertical, 10)
        }
        .alert(TextosCierre.porOtroTitulo, isPresented: $cambiandoDeMes) {
            Button(TextosCierre.porOtroSi, role: .destructive) { Task { await porOtro(c.uid) } }
            Button(L.t("Seguir con \(mes)", "Stay with \(FechasCierre.Mes(c.periodo))"), role: .cancel) {}
        } message: { Text(TextosCierre.porOtro(c.periodo)) }
    }

    private func porOtro(_ uid: String) async {
        borrando = true
        defer { borrando = false }
        do {
            try await vm.empezarPorOtro(uid)
            estado.cierre.pila = []; estado.cierre.mes = nil; estado.cierre.preparados = []
        } catch { vm.error = error.localizedDescription }
    }

    @ViewBuilder
    private func paso(_ p: PasoCierre) -> some View {
        switch p.clase {
        case .porRevisar: fila(p, "pasoPorRevisar") { estado.seccion = .porRevisar }
        case .cortes: fila(p, "pasoCortes") { estado.seccion = .depositos }
        case .cuenta(let id): fila(p, "cuenta-\(id)") { estado.cierre.pila.append(.cuenta(uid, id)) }
        case .caja: fila(p, "pasoCaja") { contando = true }
        case .iglesia:
            // Sin entrada mientras espera; apagarla atenuaría también el texto.
            if p.estado == .espera {
                CuerpoFilaMac(placa: MarcaPasoMac(estado: p.estado), titulo: p.titulo, detalle: p.detalle, entra: true).padding(.vertical, 7)
            } else {
                fila(p, "pasoIglesia") { estado.cierre.pila.append(.iglesia(uid)) }
            }
        }
    }

    private func fila(_ p: PasoCierre, _ id: String, _ accion: @escaping () -> Void) -> some View {
        FilaBotonMac(placa: MarcaPasoMac(estado: p.estado), titulo: p.titulo, detalle: p.detalle, id: id, accion: accion)
    }

    @ViewBuilder
    private func avisos(_ r: ResumenCierre) -> some View {
        let sin = r.aviso("sin_comprobante"), viejas = r.aviso("partida_vieja")
        if sin > 0 || viejas > 0 {
            let gastos = vm.detalles[uid]?.sinComprobante ?? []
            VStack(alignment: .leading, spacing: 8) {
                TituloMac(L.t("Solo avisa", "Just a heads-up"))
                TarjetaCierreMac {
                    if sin > 0 {
                        FilaBotonMac(placa: MarcaPasoMac(estado: .avisa), titulo: TextosCierre.sinComprobante(sin),
                                     detalle: gastos.count == 1 ? "\(gastos[0].titulo) · \(Money.fmt(gastos[0].monto))" : nil, id: "sinComprobante") {
                            if gastos.count == 1 { estado.abrirMovimiento(id: gastos[0].id) } else { estado.cierre.pila.append(.sinComprobante(uid)) }
                        }
                        .disabled(gastos.isEmpty)
                    }
                    if sin > 0 && viejas > 0 { Divider() }
                    if viejas > 0, let cuenta = r.cuentas.first(where: { $0.pendientes.contains { $0.dias > 90 } }) {
                        let suyas = r.pendientes.filter { $0.dias > 90 }
                        FilaBotonMac(placa: MarcaPasoMac(estado: .avisa), titulo: TextosCierre.viejas(viejas, r, hace: true),
                                     detalle: suyas.count == 1 ? "\(TextosCierre.medio(suyas[0])) · \(Money.fmt(abs(suyas[0].monto)))" : nil, id: "viejas") {
                            estado.cierre.pila.append(.partidas(uid, cuenta.cuenta))
                        }
                    }
                }
                PieMac(L.t("Esto no impide cerrar. Sale escrito en el PDF.", "This doesn’t block closing. It’s written in the PDF."))
            }
        }
    }
}

private struct SinBancoMac: View {
    var body: some View {
        AvisoMac(titulo: L.t("Sin conciliar con el banco", "Not reconciled with the bank"),
                 detalle: L.t("Aquí no hay banco conectado. El saldo de cada cuenta se escribe a mano y el PDF lo dice.",
                              "There’s no bank connected here. Each account’s balance is typed in by hand, and the PDF says so."),
                 simbolo: "wifi.slash")
    }
}

private struct SinComprobanteMac: View {
    let gastos: [DetalleCierre.Renglon]
    @Environment(EstadoVentana.self) private var estado
    var body: some View {
        TarjetaCierreMac {
            ForEach(gastos) { g in
                if g.id != gastos.first?.id { Divider() }
                FilaBotonMac(placa: PlacaMac("paperclip", .secondary), titulo: g.titulo, detalle: FechasCierre.corto(g.dia), id: "gasto-\(g.id)",
                             valor: { ImporteMac(-abs(g.monto)) }) { estado.abrirMovimiento(id: g.id) }
            }
        }
    }
}

extension EstadoVentana {
    /// Desde el cierre a la tabla del movimiento, con él elegido y su inspector.
    /// El servidor manda solo el id, y puede no haber bajado a este Mac.
    func abrirMovimiento(id: String) {
        Task { @MainActor in
            if let m = try? await repositorioMovimientos().porId(id) { abrirGasto = m } else { noEstaAqui = true }
        }
    }
    func abrirCorte(deposito: String) {
        Task { @MainActor in
            if let c = (try? await repositorioDepositos().cortes(estado: .depositado))?.first(where: { $0.deposito?.id == deposito }) {
                abrirCorte = c
            } else { noEstaAqui = true }
        }
    }
}

// MARK: - C3 · Conciliar una cuenta

private struct ConciliarCuentaMac: View {
    let uid: String
    let cuenta: String
    @State private var vm = CierreViewModel.compartido
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var texto = ""
    @State private var corte = Date()
    @State private var listo = false
    @State private var lineas: [LineaCierre] = []
    @State private var fallo: String?
    @State private var esperaCorte: Task<Void, Never>?
    @FocusState private var escribiendo: Bool

    private var fila: CierreFila? { vm.cierre(uid) }
    private var c: ResumenCierre.Cuenta? { vm.resumen(uid)?.cuentas.first { $0.cuenta == cuenta } }
    private var editable: Bool { fila?.estado == .preparando && Permisos.vigentes(sesion).escribe }
    private var periodo: String { fila?.periodo ?? "" }
    /// La que sigue a esta y todavía pide su saldo o su conciliación.
    private var siguiente: String? {
        let t = vm.resumen(uid)?.cuentas ?? []
        guard let i = t.firstIndex(where: { $0.cuenta == cuenta }) else { return nil }
        return t[(i + 1)...].first { !$0.sinConciliar }?.cuenta
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let c {
                    let dos = geo.size.width >= Letra.pt(700)
                    let marco = dos ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                    marco {
                        VStack(alignment: .leading, spacing: 14) { izquierda(c) }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 14) { derecha(c) }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, 22).padding(.trailing, 20).padding(.top, 6).padding(.bottom, 24)
                }
            }
        }
        .task { await preparar() }
        // Al apuntar o emparejar una línea en Banco, sale de aquí.
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in Task { await recalcular() } }
        .onChange(of: escribiendo) { _, dentro in if !dentro { Task { await guardarSaldo() } } }
        // El campo de fecha del Mac cambia con cada cifra y cada flecha: se
        // guarda cuando se queda quieto.
        .onChange(of: corte) { _, d in
            guard listo else { return }
            esperaCorte?.cancel()
            esperaCorte = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { await guardarCorte(d) } }
        }
        .onDisappear {
            esperaCorte?.cancel()
            Task { await guardarSaldo(); if listo { await guardarCorte(corte) } }
        }
    }

    // A la izquierda las cifras; a la derecha lo que falta por resolver

    @ViewBuilder
    private func izquierda(_ c: ResumenCierre.Cuenta) -> some View {
        let espera = espera(c) != nil
        franja(c)
        campos(c)
        if c.sinConciliar { PieMac(TextosCierre.saldoAMano) }
        if escribiendo {
            PieMac(siguiente == nil ? L.t("Tabulador pasa al campo siguiente. Intro guarda el saldo.", "Tab moves to the next field. Return saves the balance.")
                   : L.t("Tabulador pasa al campo siguiente. Intro guarda el saldo y va a la cuenta siguiente.",
                         "Tab moves to the next field. Return saves the balance and goes to the next account."))
        }
        if let fallo { AvisoMac(titulo: fallo, simbolo: "exclamationmark.triangle") }
        if !c.sinConciliar { segunElBanco(c, espera: espera) }
        if !espera && !c.sinConciliar {
            if !c.hastaFinDeMes.isEmpty { finDeMes(c) }
            if c.hastaFinDeMes.isEmpty || quedaAlgoMas(c) { libros(c) }
        }
    }

    @ViewBuilder
    private func derecha(_ c: ResumenCierre.Cuenta) -> some View {
        if let e = espera(c) {
            TarjetaEsperaMac(uid: uid, c: c, espera: e)
        } else {
            let d = diferencia(c) ?? 0
            if c.sinConciliar { sinConciliar(c) }
            // La búsqueda parte de lo guardado: sale al dejar el campo.
            if editable && d != 0 && (c.diferencia ?? 0) != 0 { PanelDiferenciaMac(uid: uid, cuenta: cuenta) }
            if editable && c.sinApuntar > 0 { sueltas(c) }
            if d == 0 {
                if !c.pendientes.isEmpty {
                    PanelPartidasMac(partidas: c.pendientes, periodo: periodo)
                } else if c.conciliada && c.sinApuntar == 0 {
                    let mes = FechasCierre.mes(periodo)
                    VStack(alignment: .leading, spacing: 8) {
                        TituloMac(L.t("Partidas pendientes", "Outstanding items"))
                        TarjetaCierreMac {
                            CuerpoFilaMac(placa: MarcaPasoMac(estado: .hecho), titulo: L.t("Ninguna", "None"),
                                          detalle: c.esTarjeta ? L.t("Todas las compras de \(mes) están en los libros", "All \(mes) purchases are in the books")
                                          : L.t("Todo lo de \(mes) está en los libros", "Everything from \(mes) is in the books"))
                                .padding(.vertical, 7)
                        }
                    }
                }
            }
        }
    }

    private func preparar() async {
        guard let c, !listo else { if let c { lineas = await vm.lineas(c) }; return }
        texto = vm.saldoEscrito(uid, c).map { Money.saldo($0 * c.signo) } ?? ""
        corte = FechasCierre.fecha(vm.corteEscrito(uid, c))
        lineas = await vm.lineas(c)
        // El `onChange` de poner la fecha salta en la vuelta siguiente.
        try? await Task.sleep(nanoseconds: 50_000_000)
        listo = true
        if editable && c.saldoFinal == nil && !c.sinConciliar { escribiendo = true }
    }

    private func recalcular() async {
        await vm.calcular(uid)
        if let c { lineas = await vm.lineas(c) }
    }

    private var escrito: Centavos? { texto.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Money.desdeTexto(texto) }

    private func resta(_ c: ResumenCierre.Cuenta) -> Centavos? {
        guard editable else { return c.diferencia }
        guard let e = escrito, let d = c.deberia else { return nil }
        return e * c.signo - d
    }
    private func espera(_ c: ResumenCierre.Cuenta) -> ResumenCierre.EsperaBanco? {
        editable ? c.espera(vm.detalles[uid]?.bancos[cuenta], diferencia: resta(c)) : nil
    }
    /// Con el signo del banco. **Nula mientras faltan líneas**: sería falsa.
    private func diferencia(_ c: ResumenCierre.Cuenta) -> Centavos? {
        c.sinConciliar || espera(c) != nil ? nil : resta(c)
    }

    private func guardarSaldo() async {
        guard listo, editable, let c else { return }
        // Un texto que no es dinero no borra lo que había guardado.
        if !texto.isEmpty && escrito == nil { texto = vm.saldoEscrito(uid, c).map { Money.saldo($0 * c.signo) } ?? ""; return }
        let nuevo = escrito.map { $0 * c.signo }
        if let e = escrito { texto = Money.saldo(e) }
        guard nuevo != c.saldoFinal else { vm.olvidar(uid, "saldo-" + cuenta); return }
        await guardar(.saldoFinal(cuenta: cuenta, nuevo))
    }
    private func guardarCorte(_ d: Date) async {
        let dia = FechasCierre.texto(d)
        guard editable, let c else { return }
        guard dia != c.hasta else { vm.olvidar(uid, "corte-" + cuenta); return }
        await guardar(.corte(cuenta: cuenta, dia))
        if let c = self.c { lineas = await vm.lineas(c) }
    }
    private func guardar(_ cambio: CambioCierre) async {
        do { try await vm.guardar(uid, cambio); fallo = nil } catch {
            // Sin red, lo dice lo que quedó esperando (`vm.sinGuardar`).
            fallo = cambio.campo != nil && error as? FalloCierre == .sinConexion ? nil : error.localizedDescription
            vm.avisarDelCierreAjeno()
        }
    }
    private func intro() {
        Task {
            await guardarSaldo()
            guard fallo == nil, !vm.quedaSinGuardar(uid, cuenta: cuenta) else { return }
            if let s = siguiente { estado.cierre.pila[estado.cierre.pila.count - 1] = .cuenta(uid, s) } else { escribiendo = false }
        }
    }

    @ViewBuilder
    private func franja(_ c: ResumenCierre.Cuenta) -> some View {
        // Antes que «Conciliada»: esa cuenta sale de un saldo que no ha entrado.
        if vm.quedaSinGuardar(uid, cuenta: cuenta) {
            FranjaMac(.aviso, "wifi.slash", TextosCierre.noSeGuardo, TextosCierre.seGuardara)
        } else if c.sinConciliar {
            FranjaMac(.neu, "wifi.slash", L.t("Sin conciliar con el banco", "Not reconciled with the bank"), TextosCierre.sinConciliar(c))
        } else if let e = espera(c) {
            FranjaMac(.neu, c.trayendo ? "clock" : "exclamationmark.circle", e.titulo(periodo),
                      L.t("La diferencia sale cuando estén todas", "The difference appears once they’re all here"))
        } else if let d = diferencia(c) {
            if d != 0 {
                let x = d * c.signo
                FranjaMac(.aviso, "exclamationmark.triangle", x < 0 ? L.t("No cuadra: faltan", "Off by") : L.t("No cuadra: sobran", "Off by"),
                          x < 0 ? L.t("El papel dice menos que las líneas del banco", "The statement shows less than the bank lines")
                          : L.t("El papel dice más que las líneas del banco", "The statement shows more than the bank lines"), Money.fmt(abs(x)))
            } else if c.sinApuntar > 0 {
                FranjaMac(.aviso, "exclamationmark.circle",
                          c.sinApuntar == 1 ? L.t("Cuadra, pero queda 1 línea", "Balances, but 1 line is left")
                          : L.t("Cuadra, pero quedan \(c.sinApuntar) líneas", "Balances, but \(c.sinApuntar) lines are left"),
                          c.sinApuntar == 1 ? L.t("Está en el banco y no en Tamio", "It’s at the bank but not in Tamio")
                          : L.t("Están en el banco y no en Tamio", "They’re at the bank but not in Tamio"))
            } else {
                FranjaMac(.ok, "checkmark", L.t("Conciliada", "Reconciled"),
                          L.t("Cuadra con el estado de cuenta", "Matches the bank statement"), Money.fmt(0))
            }
        } else {
            FranjaMac(.neu, "pencil", L.t("Escribe el saldo final", "Enter the ending balance"),
                      L.t("Con el estado de cuenta en la mano", "With the bank statement in hand"))
        }
    }

    /// La cuenta se cierra con el saldo escrito a mano (C22c). Se puede volver
    /// atrás mientras el mes siga abierto.
    private func sinConciliar(_ c: ResumenCierre.Cuenta) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "wifi.slash").font(.sistema(size: 14, weight: .medium)).foregroundStyle(.secondary).frame(width: Letra.pt(20)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("Esta cuenta no se compara con el banco", "This account isn’t compared with the bank")).font(.sistema(size: 13, weight: .semibold))
                    Text(TextosCierre.noSeCompara(FechasCierre.mes(periodo), FechasCierre.Mes(periodo))).font(.sistema(size: 12)).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            BotonMac(L.t("Conciliar esta cuenta", "Reconcile this account"), estilo: .suave, lleno: true, id: "conciliarDeNuevo") {
                Task { await guardar(.sinConciliar(cuenta: cuenta, false)) }
            }
            .disabled(!editable)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(16)
    }

    private func campos(_ c: ResumenCierre.Cuenta) -> some View {
        HStack(alignment: .top, spacing: 10) {
            EtiquetaCampoMac(c.esTarjeta ? L.t("Se debe al corte", "Owed at statement date") : L.t("Saldo final", "Ending balance")) {
                CampoDineroMac(texto: $texto, enfocado: $escribiendo).onSubmit(intro).accessibilityIdentifier("saldoFinal")
            }
            EtiquetaCampoMac(L.t("Fecha de corte", "Statement date")) { CampoDiaMac(dia: $corte, titulo: L.t("Fecha de corte", "Statement date")) }
        }
        .disabled(!editable)
    }

    private func sueltas(_ c: ResumenCierre.Cuenta) -> some View {
        let s = lineas.filter(\.suelta)
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Falta por resolver", "Left to resolve"))
            TarjetaCierreMac {
                ForEach(s) { l in
                    if l.id != s.first?.id { Divider() }
                    FilaBotonMac(placa: PlacaMac(l.monto < 0 ? "arrow.up" : "arrow.down", l.monto < 0 ? .secondary : Paleta.brand), titulo: l.nombre,
                                 detalle: FechasCierre.corto(l.dia) + L.t(" · sin apuntar en Tamio", " · not recorded in Tamio"), id: "suelta-\(l.id)",
                                 valor: { ImporteMac(l.monto) }) {
                        estado.bancoCuenta = cuenta
                        estado.bancoLista = "sinApuntar"
                        estado.seccion = .banco
                    }
                }
            }
            PieMac(L.t("Cada línea abre Banco. Al apuntarla o emparejarla sale de aquí.",
                       "Each line opens Bank. Once you record or match it, it leaves this list."))
        }
    }

    private func segunElBanco(_ c: ResumenCierre.Cuenta, espera: Bool) -> some View {
        let anterior = FechasCierre.mover(periodo, -1)
        let del = c.encadenada ? L.t("Del cierre de \(FechasCierre.mes(anterior))", "From \(FechasCierre.Mes(anterior))’s close") : nil
        let antes = FechasCierre.largo(FechasCierre.texto(FechasCierre.fecha(c.desde).addingTimeInterval(-86_400)))
        let dice = editable ? escrito : c.saldoFinal.map { $0 * c.signo }
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Según el banco", "According to the bank"))
            TarjetaCierreMac {
                let entra = editable && !c.encadenada
                let inicial = CifraMac(c.esTarjeta ? L.t("Se debía al \(antes)", "Owed on \(antes)") : L.t("Saldo inicial", "Starting balance"), del,
                                       c.saldoInicial.map { Money.saldo($0 * c.signo) } ?? L.t("Sin escribir", "Not entered"),
                                       color: c.saldoInicial == nil ? .secondary : .primary, entra: entra)
                if entra {
                    Button { estado.cierre.pila.append(.inicio(periodo)) } label: { inicial.contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityIdentifier("saldoInicial")
                } else { inicial }
                Divider()
                if espera {
                    CifraMac(c.esTarjeta ? L.t("Compras", "Purchases") : L.t("Entradas", "Money in"), nil, L.t("Incompletas", "Incomplete"), color: .secondary)
                    Divider()
                    CifraMac(c.esTarjeta ? L.t("Pagos", "Payments") : L.t("Salidas", "Money out"), nil,
                             c.esTarjeta ? L.t("Incompletos", "Incomplete") : L.t("Incompletas", "Incomplete"), color: .secondary)
                } else if c.esTarjeta {
                    CifraMac(L.t("Compras", "Purchases"), nil, "+" + Money.fmt(-c.salidas))
                    Divider()
                    CifraMac(L.t("Pagos", "Payments"), nil, "−" + Money.fmt(c.entradas))
                } else {
                    CifraMac(L.t("Entradas", "Money in"), nil, c.entradas == 0 ? Money.fmt(0) : Money.firmado(c.entradas, ingreso: true), color: Paleta.brand)
                    Divider()
                    CifraMac(L.t("Salidas", "Money out"), nil, c.salidas == 0 ? Money.fmt(0) : Money.firmado(-c.salidas, ingreso: false), color: Paleta.negativo)
                }
                // Con líneas por llegar, esta suma sería falsa.
                if !espera {
                    Divider()
                    CifraMac(L.t("Debería terminar en", "Should end at"), nil, c.deberia.map { Money.saldo($0 * c.signo) } ?? "—", fuerte: true)
                    Divider()
                    CifraMac(L.t("El estado de cuenta dice", "The statement says"), nil, dice.map(Money.saldo) ?? L.t("Sin escribir", "Not entered"),
                             fuerte: true, color: dice == nil ? .secondary : .primary)
                }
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
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Hasta fin de mes", "Through month end"))
            TarjetaCierreMac {
                CifraMac(c.esTarjeta && p.allSatisfy { $0.monto < 0 } ? L.t("Compras del \(rango)", "Purchases from \(rango)")
                         : L.t("Movimientos del \(rango)", "Activity from \(rango)"),
                         p.count == 1 ? "\(p[0].quien), \(FechasCierre.corto(p[0].dia))" : L.t("\(p.count) movimientos", "\(p.count) transactions"),
                         Money.firmado(abs(suma), ingreso: suma * c.signo > 0))
                if !quedaAlgoMas(c) {
                    Divider()
                    CifraMac(c.esTarjeta ? L.t("Se debe al \(FechasCierre.largo(fin))", "Owed as of \(FechasCierre.largo(fin))")
                             : L.t("Saldo al \(FechasCierre.largo(fin))", "Balance as of \(FechasCierre.largo(fin))"), nil,
                             c.saldoLibros.map { Money.saldo($0 * c.signo) } ?? L.t("Sin calcular", "Not calculated"), fuerte: true,
                             color: c.saldoLibros == nil ? .secondary : .primary)
                }
            }
            PieMac(L.t("\(c.esTarjeta ? "La tarjeta" : "El estado de cuenta") corta el \(Int(c.hasta.suffix(2)) ?? 0). Tamio suma lo que pasó hasta el \(Int(fin.suffix(2)) ?? 0) para que cuadre con los libros de \(FechasCierre.mes(periodo)).",
                       "The \(c.esTarjeta ? "card’s" : "account’s") statement ends on \(FechasCierre.largo(c.hasta)). Tamio adds what happened through the \(Int(fin.suffix(2)) ?? 0)th so it matches \(FechasCierre.mes(periodo))’s books."))
        }
    }

    /// Lo guardado manda aquí: el saldo en libros es una cifra del servidor.
    private func libros(_ c: ResumenCierre.Cuenta) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloMac(c.conciliada ? L.t("Del banco a los libros", "From the bank to the books") : L.t("Saldo en libros", "Book balance"))
            TarjetaCierreMac {
                if c.conciliada, let fin = c.saldoFinal, let libros = c.saldoLibros {
                    let s = c.signo
                    CifraMac(L.t("Saldo final del banco", "Bank ending balance"), nil, Money.saldo(fin * s))
                    ForEach(GrupoPartidas.de(c.pendientes)) { g in
                        Divider()
                        CifraMac(g.cuenta, nil, Money.firmado(abs(g.suma), ingreso: g.suma * s > 0), color: Money.color(ingreso: g.suma * s > 0))
                    }
                    let despues = c.hastaFinDeMes.reduce(0) { $0 + $1.monto } * s
                    if !c.hastaFinDeMes.isEmpty {
                        Divider()
                        CifraMac(L.t("Hasta fin de mes", "Through month end"), nil, Money.firmado(abs(despues), ingreso: despues > 0),
                                 color: Money.color(ingreso: despues > 0))
                    }
                    if c.anotadasTotal != 0 {
                        Divider()
                        CifraMac(L.t("Diferencias anotadas", "Noted differences"), anotadas(c),
                                 Money.firmado(abs(c.anotadasTotal), ingreso: c.anotadasTotal * s > 0), color: Money.color(ingreso: c.anotadasTotal * s > 0))
                    }
                    Divider()
                    CifraMac(L.t("Saldo en libros", "Book balance"), nil, Money.saldo(libros * s), fuerte: true)
                } else {
                    CifraMac(L.t("Saldo en libros", "Book balance"),
                             L.t("Sale cuando la cuenta cuadra y no quedan líneas sueltas", "Appears once the account balances and no loose lines are left"),
                             L.t("Sin calcular", "Not calculated"), fuerte: true, color: .secondary)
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

/// C22: qué le pasa al banco y qué se puede hacer mientras tanto.
private struct TarjetaEsperaMac: View {
    let uid: String
    let c: ResumenCierre.Cuenta
    let espera: ResumenCierre.EsperaBanco
    @State private var vm = CierreViewModel.compartido
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var apuntando = false
    @State private var fallo: String?

    var body: some View {
        let mes = FechasCierre.mes(vm.cierre(uid)?.periodo ?? "")
        VStack(alignment: .leading, spacing: 12) {
            switch espera {
            case .trayendo(let desde):
                texto("clock", Paleta.enlace, L.t("El banco todavía manda el historial", "The bank is still sending its history"),
                      (desde.map { L.t("Trae líneas desde el \(FechasCierre.largo($0)). ", "Bringing lines since \(FechasCierre.largo($0)). ") } ?? "")
                      + L.t("Suele tardar menos de un minuto. Puedes escribir el saldo mientras tanto.",
                            "It usually takes less than a minute. You can enter the balance in the meantime."))
            case .pideLogin(let desde):
                let banco = c.institucion ?? L.t("El banco", "The bank")
                let admin = Permisos.vigentes(sesion).rol == .administrador
                texto("key", Paleta.aviso, L.t("\(banco) pide volver a entrar", "\(banco) needs you to sign in again"),
                      (desde.map { L.t("Tamio no recibe líneas desde el \(FechasCierre.largo($0)). ", "Tamio hasn’t received lines since \(FechasCierre.largo($0)). ") } ?? "")
                      + (admin ? L.t("Entra otra vez para traer las que faltan.", "Sign in again to bring in the missing ones.")
                         : vm.administrador.map { L.t("Pide a \($0.nombre) que entre otra vez.", "Ask \($0.nombre) to sign in again.") }
                            ?? L.t("Solo el administrador puede volver a entrar.", "Only the administrator can sign in again.")))
                if admin {
                    BotonMac(L.t("Volver a entrar", "Sign in again"), lleno: true, id: "volverAEntrar") {
                        estado.ajustePedido = .banco
                        estado.seccion = .config
                    }
                }
            case .historial(let desde):
                texto("exclamationmark.circle", Paleta.aviso,
                      desde.map { L.t("El historial empieza el \(FechasCierre.largo($0))", "The history starts on \(FechasCierre.largo($0))") }
                        ?? L.t("Historial incompleto", "Incomplete history"),
                      faltan(desde) + L.t("Escribe esos cargos y depósitos del papel, o cierra \(mes) sin conciliar con el banco.",
                                          "Enter those charges and deposits from the statement, or close \(mes) without reconciling."))
                BotonMac(L.t("Añadir líneas del papel", "Add lines from the statement"), estilo: .suave, lleno: true, id: "lineasDelPapel") { apuntando = true }
                BotonMac(L.t("Cerrar sin conciliar", "Close without reconciling"), estilo: .gris, lleno: true, id: "cerrarSinConciliar") { Task { await sinConciliar() } }
            }
            if let fallo { Text(fallo).font(.sistema(size: 11)).foregroundStyle(Paleta.negativo) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .tarjetaMac(16)
        .sheet(isPresented: $apuntando) { HojaCargoDelPapelMac(uid: uid, cuenta: c, libre: true) }
    }

    private func texto(_ s: String, _ color: Color, _ t: String, _ d: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: s).font(.sistema(size: 14, weight: .medium)).foregroundStyle(color).frame(width: Letra.pt(20)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.sistema(size: 13, weight: .semibold))
                Text(d).font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// «Faltan las líneas del 1 al 11.»
    private func faltan(_ desde: String?) -> String {
        guard let desde else { return L.t("Faltan líneas. ", "Lines are missing. ") }
        let fin = min(FechasCierre.texto(FechasCierre.fecha(desde).addingTimeInterval(-86_400)), c.hasta), de = c.desde
        if de == fin { return L.t("Faltan las líneas del \(FechasCierre.largo(de)). ", "Lines from \(FechasCierre.largo(de)) are missing. ") }
        if de.prefix(7) == fin.prefix(7) {
            let a = Int(de.suffix(2)) ?? 0, b = Int(fin.suffix(2)) ?? 0
            return L.t("Faltan las líneas del \(a) al \(b). ", "Lines from \(FechasCierre.largo(de)) to \(b) are missing. ")
        }
        return L.t("Faltan las líneas del \(FechasCierre.largo(de)) al \(FechasCierre.largo(fin)). ",
                   "Lines from \(FechasCierre.largo(de)) to \(FechasCierre.largo(fin)) are missing. ")
    }

    private func sinConciliar() async {
        do { try await vm.guardar(uid, .sinConciliar(cuenta: c.cuenta, true)); fallo = nil }
        catch { fallo = error.localizedDescription; vm.avisarDelCierreAjeno() }
    }
}

// MARK: - C4 · Partidas pendientes

private struct PanelPartidasMac: View {
    let partidas: [ResumenCierre.Partida]
    let periodo: String
    @Environment(EstadoVentana.self) private var estado

    var body: some View {
        ForEach(GrupoPartidas.de(partidas)) { g in
            VStack(alignment: .leading, spacing: 8) {
                TituloMac(g.titulo)
                TarjetaCierreMac {
                    ForEach(g.partidas) { p in
                        if p.id != g.partidas.first?.id { Divider() }
                        if p.tipo == "linea" { fila(p, entra: false).padding(.vertical, 7) } else {
                            Button {
                                if p.tipo == "deposito" { estado.abrirCorte(deposito: p.uid) } else { estado.abrirMovimiento(id: p.uid) }
                            } label: { fila(p, entra: true).padding(.vertical, 7).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityIdentifier("partida-\(p.uid)")
                        }
                    }
                }
            }
        }
        if partidas.contains(where: { $0.dias > 90 }) {
            PieMac(L.t("Con más de 90 días, pregunta si el cheque se perdió. Muchos bancos ya no pagan uno de más de 180 días.",
                       "Past 90 days, ask whether the check was lost. Many banks won’t pay one over 180 days old."))
        }
    }

    private func fila(_ p: ResumenCierre.Partida, entra: Bool) -> some View {
        let vieja = p.dias > 90, mes = String(p.dia.prefix(7))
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
        return CuerpoFilaMac(placa: PlacaMac(p.clase == "deposito" ? "building.columns" : "doc.text",
                                             vieja ? Paleta.aviso : p.clase == "deposito" ? Paleta.brand : .secondary),
                             titulo: TextosCierre.titulo(p), detalle: d.joined(separator: " · "), entra: entra) {
            VStack(alignment: .trailing, spacing: 1) {
                ImporteMac(p.monto)
                if vieja { MarcaMac(dias, "exclamationmark.circle", Paleta.aviso) } else {
                    Text(dias).font(.sistema(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - C5 · Encontrar la diferencia

private struct PanelDiferenciaMac: View {
    let uid: String
    let cuenta: String
    @State private var vm = CierreViewModel.compartido
    @Environment(EstadoVentana.self) private var estado
    @State private var lineas: [LineaCierre]?
    @State private var apuntando = false
    @State private var actualizando = false
    @State private var fallo: String?

    private var c: ResumenCierre.Cuenta? { vm.resumen(uid)?.cuentas.first { $0.cuenta == cuenta } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let c {
                let d = c.diferencia ?? 0
                probable(d)
                if let lineas { buscado(c, d, BusquedaDiferencia(diferencia: d, lineas: lineas, pendientes: c.pendientes)) }
                acciones
                AvisoMac(titulo: L.t("No hay botón para ajustar", "There’s no adjust button"),
                         detalle: L.t("Un ajuste escondería el error. La diferencia siempre es un movimiento que falta, que sobra o que está mal escrito.",
                                      "An adjustment would hide the error. The difference is always a transaction that’s missing, extra or entered wrong."),
                         simbolo: "info.circle")
            }
        }
        .task(id: c?.diferencia) { await recargar() }
        .sheet(isPresented: $apuntando, onDismiss: { Task { await recargar() } }) {
            if let c { HojaCargoDelPapelMac(uid: uid, cuenta: c) }
        }
    }

    private func recargar() async { if let c { lineas = await vm.lineas(c) } }

    private func probable(_ d: Centavos) -> some View {
        let m = Money.fmt(abs(d))
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Lo más probable", "Most likely"))
            VStack(alignment: .leading, spacing: 12) {
                Text(d < 0
                     ? L.t("Un cargo que está en el papel y el banco no mandó a Tamio. Busca \(m) en el estado de cuenta: suele ser una comisión.",
                           "A charge that’s on the statement but the bank didn’t send to Tamio. Look for \(m) on the statement: it’s usually a fee.")
                     : L.t("Un depósito que está en el papel y el banco no mandó a Tamio. Busca \(m) en el estado de cuenta: suelen ser intereses.",
                           "A deposit that’s on the statement but the bank didn’t send to Tamio. Look for \(m) on the statement: it’s usually interest."))
                    .font(.sistema(size: 13)).fixedSize(horizontal: false, vertical: true)
                BotonMac(d < 0 ? L.t("Apuntar el cargo del papel", "Record the missing charge")
                         : L.t("Apuntar el depósito del papel", "Record the missing deposit"), "plus", lleno: true, id: "apuntarCargo") { apuntando = true }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(16)
        }
    }

    private func buscado(_ c: ResumenCierre.Cuenta, _ d: Centavos, _ b: BusquedaDiferencia) -> some View {
        let periodo = vm.cierre(uid)?.periodo ?? "", mes = FechasCierre.mes(periodo)
        let monto = Money.fmt(abs(d))
        // El signo no se separa de su cifra al partir la línea.
        let suma = Money.saldo(b.sueltasTotal).replacingOccurrences(of: "−", with: "−\u{2060}")
        func hay(_ n: Int) -> String { n == 0 ? L.t("Ninguno", "None") : n == 1 ? L.t("Hay 1", "Found 1") : L.t("Hay \(n)", "Found \(n)") }
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Tamio ya buscó", "Tamio already looked for"))
            TarjetaCierreMac {
                fila("magnifyingglass", L.t("Un movimiento de \(monto)", "A \(monto) transaction"),
                     L.t("En \(mes), en esta cuenta", "In \(mes), in this account"), hay(b.delMonto.count))
                if let mitad = b.deLaMitad {
                    Divider()
                    fila("arrow.left.arrow.right", L.t("Uno de \(Money.fmt(abs(d) / 2))", "One for \(Money.fmt(abs(d) / 2))"),
                         L.t("Estaría puesto con el signo al revés", "It would have the wrong sign"), hay(mitad.count))
                }
                Divider()
                fila("checklist", L.t("Líneas sin apuntar que sumen \(monto)", "Unrecorded lines that add up to \(monto)"),
                     b.sueltas == 0 ? L.t("No hay líneas sin apuntar", "No unrecorded lines")
                     : b.sueltas == 1 ? L.t("Hay 1 y es de \(suma)", "There’s 1, for \(suma)")
                     : L.t("Hay \(b.sueltas) y suman \(suma)", "There are \(b.sueltas), adding up to \(suma)"),
                     b.queLaSuman.isEmpty ? L.t("Ninguna", "None") : L.t("Hay \(b.queLaSuman.count)", "Found \(b.queLaSuman.count)"))
                if let inicial = c.saldoInicial {
                    Divider()
                    let antes = FechasCierre.mover(periodo, -1)
                    fila("building.columns", L.t("El saldo inicial", "The starting balance"),
                         Money.saldo(inicial * c.signo) + (c.encadenada
                            ? L.t(", del cierre de \(FechasCierre.mes(antes))", ", from \(FechasCierre.Mes(antes))’s close") : ""),
                         L.t("Compáralo", "Compare it"))
                }
            }
        }
    }

    private func fila(_ simbolo: String, _ titulo: String, _ detalle: String, _ valor: String) -> some View {
        CuerpoFilaMac(placa: PlacaMac(simbolo, .secondary, lado: 26), titulo: titulo, detalle: detalle) {
            Text(valor).font(.sistema(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 7).accessibilityElement(children: .combine)
    }

    private var acciones: some View {
        let mes = vm.cierre(uid)?.periodo ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            TarjetaCierreMac {
                Button { Task { await actualizar() } } label: {
                    CuerpoFilaMac(placa: PlacaMac("arrow.clockwise", .secondary), titulo: L.t("Actualizar el banco", "Update the bank"), detalle: ultima) {
                        if actualizando { ProgressView().controlSize(.small) }
                    }
                    .padding(.vertical, 7).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(actualizando || !vm.conConexion)
                Divider()
                FilaBotonMac(placa: PlacaMac("list.bullet", .secondary), titulo: L.t("Ver las líneas de \(FechasCierre.mes(mes))", "View \(FechasCierre.mes(mes))’s lines"),
                             detalle: (lineas?.count).map { $0 == 1 ? L.t("1 línea", "1 line") : L.t("\($0) líneas", "\($0) lines") }, id: "verLineas") {
                    estado.cierre.pila.append(.lineas(uid, cuenta))
                }
            }
            if let fallo { PieMac(fallo) }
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

private struct LineasDelMesMac: View {
    let cuenta: ResumenCierre.Cuenta
    @State private var lineas: [LineaCierre] = []
    var body: some View {
        TarjetaCierreMac {
            ForEach(lineas) { l in
                if l.id != lineas.first?.id { Divider() }
                CifraMac(l.nombre, FechasCierre.corto(l.dia) + (l.suelta ? L.t(" · sin apuntar en Tamio", " · not recorded in Tamio") : ""),
                         Money.firmado(abs(l.monto), ingreso: l.monto > 0), color: Money.color(ingreso: l.monto > 0))
            }
        }
        .task { lineas = await CierreViewModel.compartido.lineas(cuenta) }
    }
}

private struct HojaCargoDelPapelMac: View {
    let uid: String
    let cuenta: ResumenCierre.Cuenta
    /// Sin una diferencia que lo diga (C22c), se elige si es cargo o depósito.
    var libre = false
    @Environment(\.dismiss) private var cerrar
    @State private var entra = false
    @State private var importe = ""
    @State private var dia = Date()
    @State private var categoria = ""
    @State private var fondo = ""
    @State private var fondos = FondosViewModel.compartido
    @FocusState private var enfocado: Bool

    private var gasto: Bool { libre ? !entra : (cuenta.diferencia ?? 0) < 0 }
    private var monto: Centavos { (Money.desdeTexto(importe) ?? 0) * (gasto ? -1 : 1) }
    /// Lo mismo ya está apuntado en Tamio y al banco le falta la línea: se
    /// empareja con eso. Crear otro lo contaría dos veces.
    private var yaEsta: ResumenCierre.Partida? {
        // El banco no cobra un cheque antes de que se escriba; cinco días de
        // margen por si se apuntó tarde.
        let tope = FechasCierre.texto(dia.addingTimeInterval(5 * 86_400))
        return cuenta.partidas
            .filter { $0.monto == monto && ($0.tipo == "movimiento" || $0.tipo == "deposito") && $0.clase != "adelantado" && $0.dia <= tope }
            .min { abs(FechasCierre.fecha($0.dia).timeIntervalSince(dia)) < abs(FechasCierre.fecha($1.dia).timeIntervalSince(dia)) }
    }

    var body: some View {
        HojaCierreMac(titulo: gasto ? L.t("Cargo del papel", "Charge from the statement") : L.t("Depósito del papel", "Deposit from the statement"),
                      ancho: 440,
                      boton: yaEsta != nil ? L.t("Añadir la línea", "Add the line")
                          : gasto ? L.t("Crear el gasto", "Create the expense") : L.t("Crear el ingreso", "Create the income"),
                      apagado: monto == 0 || yaEsta == nil && categoria.isEmpty, conIntro: true, cancelar: true, accion: crear) {
            if libre {
                Picker(L.t("Qué es", "What it is"), selection: $entra) {
                    Text(L.t("Cargo", "Charge")).tag(false)
                    Text(L.t("Depósito", "Deposit")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                .onChange(of: entra) { _, _ in categoria = "" }
            }
            HStack(alignment: .top, spacing: 10) {
                EtiquetaCampoMac(L.t("Importe", "Amount")) { CampoDineroMac(texto: $importe, enfocado: $enfocado) }
                EtiquetaCampoMac(L.t("Fecha en el estado de cuenta", "Date on the statement")) {
                    CampoDiaMac(dia: $dia, titulo: L.t("Fecha en el estado de cuenta", "Date on the statement"),
                                entre: FechasCierre.fecha(cuenta.desde)...FechasCierre.fecha(cuenta.hasta))
                }
            }
            if let p = yaEsta {
                VStack(alignment: .leading, spacing: 8) {
                    TituloMac(L.t("Ya está en Tamio", "Already in Tamio"))
                    TarjetaCierreMac { FilaPreviaMac(p: p) }
                    PieMac(L.t("Se empareja con este apunte. No se crea otro.", "It’s matched with this record. A new one isn’t created."))
                }
            } else { nuevo }
        }
        .onAppear {
            dia = FechasCierre.fecha(libre ? cuenta.desde : cuenta.hasta)
            if libre { enfocado = true; return }
            importe = Money.fmt(abs(cuenta.diferencia ?? 0))
            if gasto { categoria = (BancoCategoria.info("BANK_FEES")?.tamio ?? .varios).rawValue }
        }
    }

    @ViewBuilder
    private var nuevo: some View {
        TarjetaCierreMac {
            fila(L.t("Categoría", "Category")) {
                Picker(L.t("Categoría", "Category"), selection: $categoria) {
                    if categoria.isEmpty { Text(L.t("Elegir", "Choose")).tag("") }
                    ForEach(Catalogos.clavesDeCategoria(gasto ? .gasto : .ingreso), id: \.self) { Text(Catalogos.etiquetaDeCategoria($0)).tag($0) }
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
            CifraMac(L.t("Cuenta", "Account"), nil, cuenta.rotuloCorto)
        }
        let mes = FechasCierre.mes(CierreViewModel.compartido.cierre(uid)?.periodo ?? "")
        PieMac(gasto
            ? L.t("Crea el gasto en Tamio y lo suma a las salidas de \(mes) con la marca «Del papel». Si el banco lo manda después, Tamio los junta.",
                  "Creates the expense in Tamio and adds it to \(mes)’s money out, marked “From the statement”. If the bank sends it later, Tamio joins them.")
            : L.t("Crea el ingreso en Tamio y lo suma a las entradas de \(mes) con la marca «Del papel». Si el banco lo manda después, Tamio los junta.",
                  "Creates the income in Tamio and adds it to \(mes)’s money in, marked “From the statement”. If the bank sends it later, Tamio joins them."))
    }

    private func fila<P: View>(_ t: String, @ViewBuilder _ p: () -> P) -> some View {
        HStack { Text(t).font(.sistema(size: 13)); Spacer(); p().labelsHidden().fixedSize() }.frame(minHeight: Letra.pt(34))
    }

    private func crear() async throws {
        try await CierreViewModel.compartido.apuntar(uid, CargoDelPapel(
            cuenta: cuenta.cuenta, monto: monto, dia: dia, categoria: categoria, fondo: fondo.isEmpty ? nil : fondo,
            nombre: yaEsta.map(TextosCierre.titulo) ?? cuenta.institucion ?? L.t("Banco", "Bank"), pareja: yaEsta))
        cerrar()
    }
}

// MARK: - C6 · Contar el efectivo

private struct HojaEfectivoMac: View {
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
        HojaCierreMac(titulo: L.t("Efectivo en caja", "Cash on hand"), ancho: 420, boton: L.t("Guardar", "Save"),
                      apagado: contado == nil || falta && nota.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, conIntro: true, accion: guardar) {
            if let caja, let esperado = caja.esperado, let debe = caja.debeHaberHoy {
                let fin = FechasCierre.finDeMes(vm.cierre(uid)?.periodo ?? "")
                TarjetaCierreMac {
                    CifraMac(L.t("En caja al \(FechasCierre.largo(fin))", "On hand as of \(FechasCierre.largo(fin))"), nil, Money.saldo(esperado))
                    Divider()
                    let entra = caja.desdeEntonces >= 0
                    CifraMac(entra ? L.t("Entró desde entonces", "Came in since then") : L.t("Salió desde entonces", "Went out since then"),
                             rango(fin), Money.firmado(abs(caja.desdeEntonces), ingreso: entra), color: Money.color(ingreso: entra))
                    Divider()
                    CifraMac(L.t("Debe haber hoy", "There should be today"), nil, Money.saldo(debe), fuerte: true)
                }
            }
            EtiquetaCampoMac(L.t("Lo que contaste hoy", "What you counted today")) {
                CampoDineroMac(texto: $texto, enfocado: $enfocado).accessibilityIdentifier("contado")
            }
            if let d = diferencia {
                if d == 0 {
                    FranjaMac(.ok, "checkmark", L.t("Cuadra", "It balances"), nil, Money.fmt(0))
                } else {
                    FranjaMac(.aviso, "exclamationmark.triangle", d < 0 ? L.t("Faltan", "Short by") : L.t("Sobran", "Over by"), nil, Money.fmt(abs(d)))
                    CampoNotaMac(titulo: L.t("Nota", "Note"), marca: L.t("Obligatoria", "Required"), texto: $nota)
                }
            }
        }
        .onAppear {
            nota = vm.cierre(uid)?.efectivoNota ?? ""
            if let c = vm.cierre(uid)?.efectivoContado { texto = Money.fmt(c) }
            enfocado = true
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

private struct IglesiaEnteraMac: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var motivo = ""
    @State private var cargado = false
    @State private var editandoFuera = false
    /// Sin banco, una por cuenta de Tamio (C21b).
    @State private var nombres: [String] = []
    @State private var fuera = ""
    @State private var fallo: String?
    @FocusState private var escribiendo: Bool

    private var fila: CierreFila? { vm.cierre(uid) }
    private var editable: Bool { fila?.estado == .preparando && Permisos.vigentes(sesion).escribe }
    private var aMano: [SaldoAMano] { vm.fueraEscrito(uid).aMano }
    /// Lo que no es de ninguna de esas cuentas.
    private var otras: Centavos { vm.fueraEscrito(uid).total - aMano.reduce(0) { $0 + $1.saldo } }
    private var sinGuardar: Bool { vm.borrador(uid, "motivo") != nil || vm.borrador(uid, "fuera") != nil }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let r = vm.resumen(uid) {
                    VStack(alignment: .leading, spacing: 16) {
                        if r.sinBanco { SinBancoMac() }
                        cabecera(r)
                        if sinGuardar {
                            AvisoMac(titulo: TextosCierre.noSeGuardo, detalle: TextosCierre.seGuardara, simbolo: "wifi.slash")
                        } else if let fallo { AvisoMac(titulo: fallo, simbolo: "exclamationmark.triangle") }
                        let marco = geo.size.width >= Letra.pt(700) ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                        marco {
                            loQueHay(r).frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 14) {
                                libros(r)
                                if r.sinBanco { PieMac(TextosCierre.saldoAMano) }
                                if let f = r.fondos, f.count > 1 { SaldosPorFondoMac(fondos: f, total: r.libros.fin) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.leading, 22).padding(.trailing, 20).padding(.top, 6).padding(.bottom, 24)
                }
            }
        }
        .task {
            let suyas = aMano.map(\.nombre)
            nombres = suyas + (await vm.cuentasAMano()).filter { !suyas.contains($0) }
            if nombres.isEmpty { nombres = [L.t("Cuenta de cheques", "Checking account")] }
        }
        .onAppear {
            guard !cargado, let c = fila else { return }
            // La nota de la caja llega puesta como motivo.
            motivo = vm.motivoEscrito(uid) ?? (c.sinExplicarMotivo.isEmpty ? c.efectivoNota : c.sinExplicarMotivo)
            cargado = true
        }
        .onChange(of: escribiendo) { _, dentro in if !dentro { Task { await guardarMotivo() } } }
        .onDisappear { Task { await guardarMotivo() } }
        .alert(L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"), isPresented: $editandoFuera) {
            TextField("$0.00", text: $fuera)
            Button(L.t("Guardar", "Save")) {
                if let c = Money.desdeTexto(fuera) {
                    Task { await guardar(.cuentasFuera(c + aMano.reduce(0) { $0 + $1.saldo }, aMano: aMano)) }
                }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        }
    }

    @ViewBuilder
    private func cabecera(_ r: ResumenCierre) -> some View {
        if r.sinBanco && aMano.isEmpty {
            FranjaMac(.neu, "pencil", L.t("Escribe el saldo de cada cuenta", "Enter each account’s balance"),
                      L.t("Con el estado de cuenta en la mano", "With the bank statement in hand"))
        } else if r.sinExplicar == 0 {
            FranjaMac(.ok, "checkmark", L.t("Sin explicar", "Unexplained"), L.t("La iglesia entera cuadra", "The whole church balances"), Money.fmt(0))
        } else {
            FranjaMac(.aviso, "exclamationmark.triangle", L.t("Sin explicar", "Unexplained"),
                      L.t("Se puede cerrar si escribes el motivo", "You can close if you write the reason"), Money.saldo(r.sinExplicar))
            CampoNotaMac(titulo: L.t("Motivo", "Reason"), marca: L.t("Sale en el PDF", "Goes in the PDF"), texto: $motivo)
                .focused($escribiendo).disabled(!editable)
        }
    }

    private func guardarMotivo() async {
        guard editable, let c = fila, let r = vm.resumen(uid), r.sinExplicar != 0 else { return }
        let t = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != c.sinExplicarMotivo { await guardar(.motivo(t)) } else { vm.olvidar(uid, "motivo") }
    }
    private func guardar(_ cambio: CambioCierre) async {
        do { try await vm.guardar(uid, cambio); fallo = nil } catch {
            // Sin red, lo dice lo que quedó esperando (`vm.sinGuardar`).
            fallo = cambio.campo != nil && error as? FalloCierre == .sinConexion ? nil : error.localizedDescription
            vm.avisarDelCierreAjeno()
        }
    }
    private func escribir(_ nombre: String, _ c: Centavos?) async {
        let fuera = otras
        var m = aMano.filter { $0.nombre != nombre }
        if let c { m.append(.init(nombre: nombre, saldo: c)) }
        m.sort { (nombres.firstIndex(of: $0.nombre) ?? 0) < (nombres.firstIndex(of: $1.nombre) ?? 0) }
        guard m != aMano else { return }
        await guardar(.cuentasFuera(fuera + m.reduce(0) { $0 + $1.saldo }, aMano: m))
    }

    private func loQueHay(_ r: ResumenCierre) -> some View {
        let fin = FechasCierre.largo(FechasCierre.finDeMes(r.periodo))
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Lo que hay", "What there is"))
            if r.sinBanco {
                ForEach(nombres, id: \.self) { n in
                    CampoSaldoMac(titulo: L.t("\(n), al \(fin)", "\(n), as of \(fin)"), valor: aMano.first { $0.nombre == n }?.saldo, id: "aMano") { c in
                        Task { await escribir(n, c) }
                    }
                    .disabled(!editable)
                }
                .padding(.bottom, 4)
            }
            TarjetaCierreMac {
                ForEach(r.cuentas) { c in
                    CifraMac(c.rotulo, c.sinConciliar ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                             : c.esTarjeta ? L.t("Lo que se debe", "What’s owed") : nil, c.saldoLibros.map(Money.saldo) ?? "—")
                    Divider()
                }
                CifraMac(L.t("Efectivo en caja", "Cash on hand"), detalleCaja(r.caja), Money.saldo(r.caja.alTerminar ?? 0))
                Divider()
                Button { fuera = Money.fmt(otras); editandoFuera = true } label: {
                    CifraMac(L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"),
                             editable ? L.t("Toca para escribir su saldo", "Tap to enter their balance") : nil,
                             Money.saldo(otras), color: editable ? Paleta.brand : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).allowsHitTesting(editable).accessibilityIdentifier("cuentasFuera")
                Divider()
                CifraMac("Total", nil, Money.saldo(r.total), fuerte: true)
            }
        }
    }

    private func libros(_ r: ResumenCierre) -> some View {
        let fin = FechasCierre.largo(FechasCierre.finDeMes(r.periodo)), mes = FechasCierre.mes(r.periodo)
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Lo que dicen los libros", "What the books say"))
            TarjetaCierreMac {
                CifraMac(L.t("Saldo al empezar \(mes)", "Balance at the start of \(mes)"), nil, Money.saldo(r.libros.inicio))
                Divider()
                IngresosYGastosMac(r: r)
                Divider()
                CifraMac(L.t("Saldo al \(fin)", "Balance as of \(fin)"), nil, Money.saldo(r.libros.fin), fuerte: true)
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

private struct IngresosYGastosMac: View {
    let r: ResumenCierre
    var body: some View {
        CifraMac(L.t("Ingresos", "Income"), nil, Money.firmado(abs(r.libros.ingresos), ingreso: true), color: Paleta.brand)
        Divider()
        CifraMac(L.t("Gastos", "Expenses"), nil, Money.firmado(abs(r.libros.gastos), ingreso: false), color: Paleta.negativo)
    }
}

private struct SaldosPorFondoMac: View {
    let fondos: [ResumenCierre.FondoSaldo]
    let total: Centavos
    var conTitulo = true
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if conTitulo { TituloMac(L.t("Saldos por fondo", "Fund balances")) }
            TarjetaCierreMac {
                ForEach(fondos) { f in
                    CifraMac(f.nombre.isEmpty ? FondosViewModel.compartido.general : f.nombre, f.restringido ? L.t("Restringido", "Restricted") : nil,
                             Money.saldo(f.saldo), color: f.saldo < 0 ? Paleta.negativo : .primary)
                    Divider()
                }
                CifraMac(L.t("Total de los fondos", "Fund total"), nil, Money.saldo(total), fuerte: true)
            }
        }
    }
}

// MARK: - C8 · Revisar y cerrar

/// Las cifras que se firman, iguales para quien cierra y para quien firma.
private struct CifrasDelCierreMac: View {
    let r: ResumenCierre
    var body: some View {
        let fin = FechasCierre.largo(FechasCierre.finDeMes(r.periodo))
        let n = r.avisos.reduce(0) { $0 + $1.cuantos }
        TarjetaCierreMac {
            CifraMac(L.t("Saldo al \(fin)", "Balance as of \(fin)"), nil, Money.saldo(r.libros.fin), fuerte: true)
            Divider()
            IngresosYGastosMac(r: r)
            Divider()
            CifraMac(L.t("Cuentas conciliadas", "Accounts reconciled"), nil,
                     r.sinBanco ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                     : L.t("\(r.conciliadas) de \(r.cuentas.count)", "\(r.conciliadas) of \(r.cuentas.count)"))
            Divider()
            CifraMac(L.t("Partidas pendientes", "Outstanding items"), nil, "\(r.pendientes.count)")
            Divider()
            CifraMac(L.t("Sin explicar", "Unexplained"), nil, Money.saldo(r.sinExplicar))
            if n > 0 {
                Divider()
                CifraMac(L.t("Avisos", "Notices"), TextosCierre.avisos(r), "\(n)")
            }
        }
    }
}

private struct HojaCerrarMesMac: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var nota = ""
    @State private var visto: ResumenCierre?

    var body: some View {
        let p = vm.cierre(uid)?.periodo ?? "", mes = FechasCierre.mes(p), Mes = FechasCierre.Mes(p)
        HojaCierreMac(titulo: L.t("Cerrar \(mes)", "Close \(mes)"), ancho: 520, boton: L.t("Cerrar y firmar", "Close and sign"), simbolo: "lock",
                      apagado: !vm.conConexion || visto == nil, cancelar: true, accion: firmar) {
            VStack(alignment: .leading, spacing: 8) {
                TituloMac(L.t("Qué va a pasar", "What will happen"))
                VStack(alignment: .leading, spacing: 8) {
                    renglon("lock", L.t("\(Mes) queda bloqueado: nadie cambia sus cifras.", "\(Mes) is locked: no one can change its figures."))
                    if vm.ultimoCerrado == nil {
                        renglon("clock.arrow.circlepath", L.t("Todo lo anterior a \(mes) queda bloqueado también.", "Everything before \(mes) is locked too."))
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
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(16)
            }
            if let visto { CifrasDelCierreMac(r: visto) }
            CampoNotaMac(titulo: L.t("Nota", "Note"), marca: L.t("Opcional", "Optional"), texto: $nota, lineas: 2...6)
            if let yo = vm.miFirma {
                TarjetaCierreMac {
                    CuerpoFilaMac(placa: InicialesMac(yo.iniciales, Paleta.brand), titulo: yo.nombre,
                                  detalle: yo.cargo + L.t(" · firma como quien cierra", " · signs as the person closing"))
                        .padding(.vertical, 7).accessibilityElement(children: .combine)
                }
            }
        }
        .onAppear {
            guard visto == nil else { return }
            visto = vm.resumen(uid)
            nota = vm.cierre(uid)?.nota ?? ""
        }
    }

    private func renglon(_ simbolo: String, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: simbolo).foregroundStyle(Paleta.brand).frame(width: Letra.pt(18))
            Text(t).fixedSize(horizontal: false, vertical: true)
        }
        .font(.sistema(size: 13))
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

private struct MesCerradoMac: View {
    let uid: String
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = CierreViewModel.compartido
    @State private var firmando = false
    @State private var reabriendo = false
    @State private var pdf: CierreFila?
    @State private var ancla = AnclaCompartir()

    var body: some View {
        ColumnaMesMac {
            if let c = vm.cierre(uid) {
                if let e = vm.error { AvisoMac(titulo: e, simbolo: "wifi.exclamationmark") }
                cabecera(c)
                if let b = vm.cambios[uid] { ElBancoCambioMac(c: c, b: b) { reabriendo = true } }
                if c.estado == .porFirmar { espera(c) }
                if c.unaFirma {
                    AvisoMac(titulo: L.t("Cerrado con una sola firma", "Closed with one signature"),
                             detalle: L.t("Nadie más tenía acceso a Tesorería. El PDF lo dice en la primera hoja.",
                                          "No one else had access to Treasury. The PDF says so on the first page."), simbolo: "lock")
                }
                cuerpo(c)
                if c.estado == .cerrado {
                    HStack(spacing: 8) {
                        BotonMac(L.t("Ver el PDF", "View PDF"), "doc.text", estilo: .suave, lleno: true, id: "verPDF") { pdf = c }
                        BotonMac(L.t("Compartir", "Share"), "square.and.arrow.up", estilo: .gris, lleno: true, id: "compartirPDF") { compartir(c) }
                            .background(VistaAncla(ancla: ancla))
                    }
                    reabrir(c)
                } else {
                    BotonMac(L.t("Ver el PDF provisional", "View provisional PDF"), "doc.text", estilo: .suave, lleno: true, id: "verPDF") { pdf = c }
                }
            }
        }
        .sheet(isPresented: $firmando) { HojaSegundaFirmaMac(uid: uid) }
        .sheet(isPresented: $reabriendo) { HojaReabrirMac(uid: uid) }
        .sheet(item: $pdf) { CierrePDFMac(c: $0) }
    }

    /// Las firmas al lado del historial. Si el mes se reabrió, el historial es
    /// largo y va entero, debajo.
    @ViewBuilder
    private func cuerpo(_ c: CierreFila) -> some View {
        let r = c.resumen, larga = c.version > 1
        // En la ventana mínima no caben dos: cada palabra se partía. Una debajo de otra.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) { firmasYAlLado(c, larga) }
            VStack(alignment: .leading, spacing: 16) { firmasYAlLado(c, larga) }
        }
        if larga { historial(c.periodo) }
        if let r, !r.cuentas.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                TituloMac(L.t("Cuentas", "Accounts"))
                TarjetaCierreMac { cuentas(r) }
            }
        }
        if !larga, let r, tieneMas(r) { TarjetaCierreMac { mas(r) } }
    }

    private func cabecera(_ c: CierreFila) -> some View {
        let espera = c.estado == .porFirmar, color = espera ? Paleta.aviso : Paleta.brand
        let fin = FechasCierre.largo(FechasCierre.finDeMes(c.periodo))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PlacaMac(espera ? "signature" : "lock", color)
                VStack(alignment: .leading, spacing: 0) {
                    TituloMac(FechasCierre.mesAnio(c.periodo))
                    MarcaMac(espera ? L.t("Falta la segunda firma", "Second signature missing")
                             : L.t("Cerrado el \(FechasCierre.selloDia(c.completoEn))", "Closed \(FechasCierre.selloDia(c.completoEn))"),
                             espera ? "signature" : "lock", color)
                }
                Spacer(minLength: 8)
                // El número se pone cuando el mes tiene todas sus firmas.
                if !espera {
                    Text(L.t("Versión \(c.version)", "Version \(c.version)")).font(.sistema(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(L.t("Saldo al \(fin)", "Balance as of \(fin)")).font(.sistema(size: 12)).foregroundStyle(.secondary)
                CantidadMac(c.resumen?.libros.fin ?? 0)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(16)
    }

    @ViewBuilder
    private func espera(_ c: CierreFila) -> some View {
        let mes = FechasCierre.Mes(c.periodo)
        if vm.puedeFirmar(c) {
            BotonMac(L.t("Dar la segunda firma", "Give the second signature"), "signature", lleno: true, id: "darSegundaFirma") { firmando = true }
                .disabled(!vm.conConexion || !Permisos.vigentes(sesion).escribe)
        } else {
            let otra = vm.otra(que: c.cerradoPorId)?.nombre
            AvisoMac(titulo: L.t("\(mes) ya está bloqueado", "\(mes) is already locked"),
                     detalle: (otra.map { L.t("Falta la firma de \($0).", "\($0)’s signature is missing.") }
                               ?? L.t("Falta la segunda firma.", "The second signature is missing."))
                     + L.t(" Quien cierra no puede dar también la segunda.", " Whoever closes can’t give the second one too."), simbolo: "lock")
        }
    }

    private func firmas(_ c: CierreFila) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Firmas", "Signatures"))
            TarjetaCierreMac {
                firma(c.cerradoPor ?? "", vm.persona(c.cerradoPorId)?.cargo, FechasCierre.sello(c.cerradoEn), true)
                if let q = c.firmadoPor {
                    Divider()
                    firma(q, vm.persona(c.firmadoPorId)?.cargo, FechasCierre.sello(c.firmadoEn), true)
                } else if c.estado == .porFirmar, let q = vm.otra(que: c.cerradoPorId) {
                    Divider()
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
        CuerpoFilaMac(placa: MarcaPasoMac(estado: hecha ? .hecho : .espera), titulo: nombre,
                      detalle: [cargo, detalle].compactMap { $0 }.joined(separator: " · "))
            .padding(.vertical, 7).accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func cuentas(_ r: ResumenCierre) -> some View {
        ForEach(r.cuentas) { c in
            FilaBotonMac(placa: PlacaMac(c.esTarjeta ? "creditcard" : "building.columns", c.esTarjeta ? Paleta.bancoTarjeta : Paleta.brand), titulo: c.rotulo,
                         detalle: c.sinConciliar ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                         : L.t("Conciliada al \(FechasCierre.largo(c.hasta))", "Reconciled as of \(FechasCierre.largo(c.hasta))"), id: "cuenta-\(c.cuenta)",
                         valor: { SaldoMac(c.saldoLibros ?? 0) }) { estado.cierre.pila.append(.cuenta(uid, c.cuenta)) }
            Divider()
        }
        CuerpoFilaMac(placa: PlacaMac("banknote", Paleta.brand), titulo: L.t("Efectivo en caja", "Cash on hand"),
                      detalle: r.caja.contadoDia.map { L.t("Contado el \(FechasCierre.largo($0))", "Counted on \(FechasCierre.largo($0))") }) {
            SaldoMac(r.caja.alTerminar ?? 0)
        }
        .padding(.vertical, 7).accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func firmasYAlLado(_ c: CierreFila, _ larga: Bool) -> some View {
        let lado = Letra.pt(210)
        firmas(c).frame(minWidth: lado, idealWidth: lado, maxWidth: .infinity)
        if larga {
            if let r = c.resumen, tieneMas(r) { TarjetaCierreMac { mas(r) }.frame(minWidth: lado, idealWidth: lado, maxWidth: .infinity) }
        } else if c.estado == .cerrado {
            historial(c.periodo).frame(minWidth: lado, idealWidth: lado, maxWidth: .infinity)
        }
    }

    private func tieneMas(_ r: ResumenCierre) -> Bool { !r.cuentas.isEmpty && (!r.pendientes.isEmpty || (r.fondos?.count ?? 0) > 1) }

    /// Las partidas y los fondos.
    @ViewBuilder
    private func mas(_ r: ResumenCierre) -> some View {
        if !r.pendientes.isEmpty {
            let n = r.pendientes.count
            FilaBotonMac(placa: PlacaMac("clock", .secondary), titulo: n == 1 ? L.t("1 partida pendiente", "1 outstanding item")
                         : L.t("\(n) partidas pendientes", "\(n) outstanding items"),
                         detalle: GrupoPartidas.de(r.pendientes).map(\.corta).joined(separator: L.t(" y ", " and ")), id: "verPartidas") {
                estado.cierre.pila.append(.partidas(uid, nil))
            }
        }
        if let f = r.fondos, f.count > 1 {
            if !r.pendientes.isEmpty { Divider() }
            FilaBotonMac(placa: PlacaMac("chart.pie", .secondary), titulo: L.t("Saldos por fondo", "Fund balances"),
                         detalle: L.t("\(f.count) fondos", "\(f.count) funds"), id: "verFondos") { estado.cierre.pila.append(.fondos(uid)) }
        }
    }

    private func historial(_ p: String) -> some View {
        let s = vm.historial(p)
        return VStack(alignment: .leading, spacing: 8) {
            TituloMac(L.t("Historial", "History"))
            TarjetaCierreMac {
                ForEach(s) { x in
                    if x.id != s.first?.id { Divider() }
                    // Cada suceso abre el PDF de su versión: la 1 se guarda entera.
                    Button { pdf = vm.versiones(p).first { $0.version == x.version } } label: {
                        CuerpoFilaMac(placa: Image(systemName: x.clase == .firmo ? "lock" : x.clase == .cerro ? "signature" : x.clase == .anoto ? "building.columns" : "lock.open")
                                        .font(.sistema(size: 13)).foregroundStyle(x.clase == .firmo ? Paleta.brand : Paleta.aviso).frame(width: Letra.pt(16)),
                                      titulo: x.titulo,
                                      detalle: x.cuando + (x.texto.map { L.t(" · «\($0)»", " · “\($0)”") }
                                                           ?? (vm.versiones(p).count > 1 ? L.t(" · versión \(x.version)", " · version \(x.version)") : "")))
                            .padding(.vertical, 7).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L.t("Abre el PDF de la versión \(x.version)", "Opens the PDF of version \(x.version)"))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Apagado y con su porqué, no escondido.
    @ViewBuilder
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
        BotonMac(L.t("Reabrir \(FechasCierre.mes(c.periodo))", "Reopen \(FechasCierre.mes(c.periodo))"), "lock.open", estilo: .gris, lleno: true, id: "reabrirMes") {
            reabriendo = true
        }
        .disabled(porque != nil)
        if let porque { PieMac(porque) }
    }

    private func compartir(_ c: CierreFila) {
        guard let h = HojaCierrePDF(c), let url = PDFExport.render(h, nombre: h.nombreArchivo), let v = ancla.vista else { return }
        NSSharingServicePicker(items: [url]).show(relativeTo: v.bounds, of: v, preferredEdge: .minY)
    }
}

// MARK: - C15 · El banco cambió algo de un mes cerrado

private struct ElBancoCambioMac: View {
    let c: CierreFila
    let b: CambiosDelBanco
    let reabrir: () -> Void
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cuando: String?
    @State private var trabajando = false
    @State private var fallo: String?

    var body: some View {
        let mes = FechasCierre.mes(c.periodo), Mes = FechasCierre.Mes(c.periodo)
        let p = Permisos.vigentes(sesion)
        let puede = p.rol == .administrador && vm.ultimoCerrado == c.periodo
        let suma = abs(b.cambios.reduce(0) { $0 + $1.diferencia })
        VStack(alignment: .leading, spacing: 8) {
            TituloMac(TextosCierre.cambios(b.cambios.count))
            VStack(alignment: .leading, spacing: 12) {
                Text(que(mes) + L.t(" El mes sigue cerrado con las cifras de antes.", " The month stays closed with the earlier figures."))
                    .font(.sistema(size: 13)).fixedSize(horizontal: false, vertical: true)
                ForEach(b.cambios) { x in
                    HStack(alignment: .top, spacing: 10) {
                        cifra(L.t("Antes", "Before"), x.antes, L.t("No estaba", "It wasn’t there"), x, Color.primary.opacity(0.07))
                        cifra(L.t("Ahora", "Now"), x.ahora, L.t("Ya no está", "It’s gone"), x, Paleta.avisoFill)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                Text((suma == 0 ? "" : L.t("Son \(Money.fmt(suma)) de diferencia. ", "That’s a \(Money.fmt(suma)) difference. "))
                     + (puede ? L.t("Puedes dejarlo anotado o reabrir \(mes).", "You can note it or reopen \(Mes).")
                        : L.t("Puedes dejarlo anotado.", "You can note it.")))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let fallo { Text(fallo).font(.sistema(size: 11)).foregroundStyle(Paleta.negativo) }
                HStack(spacing: 8) {
                    BotonMac(L.t("Dejar anotado", "Note it"), estilo: .suave, lleno: true, id: "dejarAnotado") { Task { await anotar() } }
                    if puede { BotonMac(L.t("Reabrir", "Reopen"), estilo: .gris, lleno: true, id: "reabrirPorCambio", accion: reabrir) }
                }
                .disabled(trabajando || !vm.conConexion || !p.escribe)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(16)
        }
        .task { if b.cambios.count == 1, b.cambios[0].ahora != nil { cuando = await vm.cuandoCambio(b.cambios[0].linea) } }
    }

    private func que(_ mes: String) -> String {
        let el = cuando.map { L.t("El \(FechasCierre.largo($0)) el banco", "On \(FechasCierre.largo($0)) the bank") } ?? L.t("El banco", "The bank")
        guard b.cambios.count == 1, let x = b.cambios.first else {
            return L.t("\(el) cambió \(b.cambios.count) líneas de \(mes).", "\(el) changed \(b.cambios.count) \(mes) lines.")
        }
        return x.antes == nil ? L.t("\(el) añadió una línea de \(mes).", "\(el) added a line dated in \(mes).")
            : x.ahora == nil ? L.t("\(el) quitó una línea de \(mes).", "\(el) removed a line dated in \(mes).")
            : L.t("\(el) corrigió una línea de \(mes).", "\(el) corrected a line dated in \(mes).")
    }

    private func cifra(_ t: String, _ m: Centavos?, _ nada: String, _ x: CambioDelBanco, _ fondo: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.sistema(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text(m.map(Money.saldo) ?? nada).font(.sistema(size: m == nil ? 13 : 15, weight: m == nil ? .regular : .semibold)).monospacedDigit()
            Text(m == nil ? "" : ([x.nombre, x.dia.map(FechasCierre.corto) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")))
                .font(.sistema(size: 11)).foregroundStyle(.secondary)
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fondo, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func anotar() async {
        trabajando = true
        defer { trabajando = false }
        do { try await vm.anotar(b); fallo = nil } catch { fallo = error.localizedDescription }
    }
}

// MARK: - C9 · La segunda firma

struct HojaSegundaFirmaMac: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var devolviendo = false
    @State private var viendoPDF = false
    @State private var nota = ""

    var body: some View {
        if let c = vm.cierre(uid) {
            if devolviendo { devolver(c) } else { firmar(c) }
        }
    }

    private func devolver(_ c: CierreFila) -> some View {
        let limpia = nota.trimmingCharacters(in: .whitespacesAndNewlines), mes = FechasCierre.Mes(c.periodo)
        return HojaCierreMac(titulo: L.t("Devolver \(FechasCierre.mes(c.periodo))", "Send \(FechasCierre.mes(c.periodo)) back"), ancho: 440,
                             boton: L.t("Devolver con la nota", "Send back with the note"), apagado: limpia.isEmpty, cancelar: true, accion: {
            try await vm.devolver(uid, nota: limpia)
            cerrar()
        }) {
            Text(L.t("\(mes) vuelve a «En preparación» y se puede cambiar. La primera firma se anula.",
                     "\(mes) goes back to “In preparation” and can be changed. The first signature is voided."))
                .font(.sistema(size: 13)).fixedSize(horizontal: false, vertical: true)
            CampoNotaMac(titulo: L.t("Nota para \(c.cerradoPor ?? "")", "Note for \(c.cerradoPor ?? "")"), marca: L.t("Obligatoria", "Required"), texto: $nota)
        }
    }

    private func firmar(_ c: CierreFila) -> some View {
        let mes = FechasCierre.mes(c.periodo), quien = c.cerradoPor ?? ""
        return HojaCierreMac(titulo: L.t("Segunda firma", "Second signature"), ancho: 540, boton: L.t("Firmar", "Sign"), simbolo: "signature", accion: {
            try await vm.firmar(uid)
            cerrar()
        }, botones: {
            BotonMac(L.t("Ver el PDF", "View PDF"), "doc.text", estilo: .suave, id: "verPDF") { viendoPDF = true }
            BotonMac(L.t("Devolver con una nota", "Send back with a note"), "arrow.uturn.backward", estilo: .gris, id: "devolver") { devolviendo = true }
        }) {
            TarjetaCierreMac {
                persona(quien, vm.persona(c.cerradoPorId)?.cargo, L.t("\(quien) cerró \(mes)", "\(quien) closed \(mes)"), hoy(c.cerradoEn),
                        L.t("Primera firma", "First signature"), "checkmark", Paleta.brand)
                if let yo = vm.miFirma {
                    Divider()
                    persona(yo.nombre, yo.cargo, yo.nombre, L.t("te toca firmar", "your turn to sign"),
                            L.t("Segunda firma", "Second signature"), "exclamationmark.circle", Paleta.aviso)
                }
            }
            if !c.nota.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    TituloMac(L.t("Nota de quien cerró", "Note from the person who closed"))
                    Text(c.nota).font(.sistema(size: 13)).padding(14).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(16)
                }
            }
            if let r = c.resumen { CifrasDelCierreMac(r: r) }
            if !c.sinExplicarMotivo.isEmpty && c.resumen?.sinExplicar != 0 {
                AvisoMac(titulo: L.t("Motivo", "Reason"), detalle: c.sinExplicarMotivo, simbolo: "text.quote")
            }
        }
        .sheet(isPresented: $viendoPDF) { CierrePDFMac(c: c) }
    }

    private func hoy(_ iso: String?) -> String {
        guard let d = iso.flatMap(Fechas.desdeISO), FechasCierre.clave(d) == vm.hoyClave else { return FechasCierre.sello(iso) }
        return L.t("hoy, ", "today, ") + Fechas.formateadorIglesia("h:mm a").string(from: d)
    }

    private func persona(_ nombre: String, _ cargo: String?, _ titulo: String, _ detalle: String, _ marca: String, _ simbolo: String, _ color: Color) -> some View {
        CuerpoFilaMac(placa: InicialesMac(FirmanteCierre(id: "", nombre: nombre, rol: .tesorero).iniciales, simbolo == "checkmark" ? color : .secondary),
                      titulo: titulo, detalle: [cargo, detalle].compactMap { $0 }.joined(separator: " · ")) { MarcaMac(marca, simbolo, color) }
            .padding(.vertical, 7).accessibilityElement(children: .combine)
    }
}

// MARK: - C11 · Reabrir

struct HojaReabrirMac: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var motivo = ""

    var body: some View {
        if let c = vm.cierre(uid) {
            let mes = FechasCierre.mes(c.periodo), Mes = FechasCierre.Mes(c.periodo)
            let limpio = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
            HojaCierreMac(titulo: L.t("Reabrir \(mes)", "Reopen \(mes)"), ancho: 440, boton: L.t("Reabrir \(mes)", "Reopen \(mes)"), simbolo: "lock.open",
                          estilo: .rojo, apagado: limpio.isEmpty, cancelar: true, accion: {
                try await vm.reabrir(uid, motivo: limpio)
                cerrar()
            }) {
                Text(L.t("\(Mes) se podrá cambiar otra vez.", "\(Mes) can be changed again.")).font(.sistema(size: 13))
                TarjetaCierreMac {
                    fila("signature", Paleta.aviso, c.unaFirma ? L.t("La firma se anula", "The signature is voided")
                         : L.t("Las dos firmas se anulan", "Both signatures are voided"),
                         L.t("Habrá que cerrar y firmar de nuevo", "It will need to be closed and signed again"))
                    Divider()
                    fila("doc.text", Paleta.brand, L.t("La versión \(c.version) se guarda", "Version \(c.version) is kept"),
                         L.t("El nuevo cierre será la versión \(c.version + 1)", "The new close will be version \(c.version + 1)"))
                }
                CampoNotaMac(titulo: L.t("Motivo", "Reason"), marca: L.t("Obligatorio", "Required"), texto: $motivo)
                PieMac(L.t("El motivo queda en el Registro y en el historial del mes.", "The reason stays in the Log and in the month’s history."))
            }
        }
    }

    private func fila(_ s: String, _ color: Color, _ t: String, _ d: String) -> some View {
        CuerpoFilaMac(placa: Image(systemName: s).font(.sistema(size: 13)).foregroundStyle(color).frame(width: Letra.pt(18)), titulo: t, detalle: d)
            .padding(.vertical, 7).accessibilityElement(children: .combine)
    }
}

// MARK: - C18 · El PDF

/// Las páginas a tamaño de papel, con Compartir e Imprimir, como el corte y la
/// conciliación: el PDF sale de la MISMA hoja que se ve.
struct CierrePDFMac: View {
    let c: CierreFila
    @Environment(\.dismiss) private var cerrar
    @State private var hoja: HojaCierrePDF?
    @State private var ancla = AnclaCompartir()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(L.t("Cierre de \(FechasCierre.mes(c.periodo))", "\(FechasCierre.Mes(c.periodo)) close")).font(.sistema(size: 13, weight: .semibold))
                    if let hoja {
                        Text(L.t("\(hoja.numeroDePaginas) páginas", "\(hoja.numeroDePaginas) pages")).font(.sistema(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Button { hoja.map { PapelCierreMac.compartir($0, ancla) } } label: { Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up") }
                    .background(VistaAncla(ancla: ancla))
                Button { hoja.map { PapelCierreMac.imprimir($0, ancla) } } label: { Label(L.t("Imprimir…", "Print…"), systemImage: "printer") }
                    .keyboardShortcut("p", modifiers: .command)
                Button(L.t("Cerrar", "Close")) { cerrar() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .overlay(alignment: .bottom) { Divider() }
            ScrollView { if let hoja { PaginasCierreMac(hoja: hoja).padding(28).frame(maxWidth: .infinity) } }
                .background(Color.suelo)
        }
        .frame(minWidth: PDFExport.anchoCarta + 96, idealWidth: Letra.pt(760), minHeight: 560, idealHeight: 820)
        .onAppear { if hoja == nil { hoja = HojaCierrePDF(c) } }
    }
}

struct PaginasCierreMac: View {
    let hoja: HojaCierrePDF
    var body: some View {
        VStack(spacing: 20) {
            ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                hoja.pagina(i).compositingGroup().shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            }
        }
    }
}

@MainActor
enum PapelCierreMac {
    static func compartir(_ h: HojaCierrePDF, _ ancla: AnclaCompartir) {
        guard let url = PDFExport.render(h, nombre: h.nombreArchivo), let v = ancla.vista else { return }
        NSSharingServicePicker(items: [url]).show(relativeTo: v.bounds, of: v, preferredEdge: .minY)
    }
    /// **El PDF ya hecho, no la vista**, a escala 1 y sin girar: la hoja ya
    /// mide lo que mide el papel.
    static func imprimir(_ h: HojaCierrePDF, _ ancla: AnclaCompartir) {
        guard let url = PDFExport.render(h, nombre: h.nombreArchivo), let doc = PDFDocument(url: url) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.jobDisposition = .spool
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        op.jobTitle = h.nombreArchivo
        if let w = ancla.vista?.window { op.runModal(for: w, delegate: nil, didRun: nil, contextInfo: nil) } else { op.run() }
    }
}

// MARK: - C23 · Dos personas a la vez

private struct AvisoYaCerradoMac: View {
    let ajeno: CierreAjeno
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        let c = vm.cierre(ajeno.uid), mes = FechasCierre.mes(c?.periodo ?? "")
        let quien = c?.cerradoPor ?? L.t("Alguien", "Someone")
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "lock").font(.sistema(size: 20, weight: .medium)).foregroundStyle(Paleta.brand).accessibilityHidden(true)
            TituloMac(L.t("\(quien) ya cerró \(mes)", "\(quien) already closed \(mes)"))
            Text(cuando(c) + L.t(" Lo que resolviste antes sí entró.", " What you resolved before did go in.")
                 + (ajeno.perdido == nil ? "" : L.t(" Lo último que escribiste no se guardó.", " The last thing you typed wasn’t saved.")))
                .font(.sistema(size: 13)).fixedSize(horizontal: false, vertical: true)
            if let p = ajeno.perdido { TarjetaCierreMac { CifraMac(p.titulo, nil, p.valor) } }
            BotonMac(L.t("Ver el cierre", "View the close"), lleno: true, id: "verElCierre") { vm.ajeno = nil }
                .keyboardShortcut(.defaultAction)
        }
        .padding(18).frame(width: Letra.pt(300))
        .background(Color.suelo)
    }

    private func cuando(_ c: CierreFila?) -> String {
        guard let d = c?.cerradoEn.flatMap(Fechas.desdeISO), vm.hoy.timeIntervalSince(d) > 600 else {
            return L.t("Lo cerró hace un momento.", "It was closed a moment ago.")
        }
        return L.t("Lo cerró el \(FechasCierre.sello(c?.cerradoEn)).", "It was closed \(FechasCierre.sello(c?.cerradoEn)).")
    }
}

// MARK: - Piezas

struct TituloMac: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View {
        Text(t).font(.sistema(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

struct PieMac: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View {
        Text(t).font(.sistema(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14)
    }
}

struct TarjetaCierreMac<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { contenido }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tarjetaMac(16)
    }
}

struct PlacaMac: View {
    let simbolo: String
    let color: Color
    let lado: CGFloat
    /// En una fila elegida: el tinte de la placa se perdería sobre el verde.
    let sobreVerde: Bool
    init(_ simbolo: String, _ color: Color, lado: CGFloat = 28, sobreVerde: Bool = false) {
        self.simbolo = simbolo; self.color = color; self.lado = lado; self.sobreVerde = sobreVerde
    }
    var body: some View {
        Image(systemName: simbolo).font(.sistema(size: lado * 0.44, weight: .medium)).foregroundStyle(color)
            .frame(width: Letra.pt(lado), height: Letra.pt(lado))
            .background(sobreVerde ? Color.tarjeta : color.opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}

private struct InicialesMac: View {
    let t: String
    let color: Color
    init(_ t: String, _ color: Color) { self.t = t; self.color = color }
    var body: some View {
        Text(t).font(.sistema(size: 10.5, weight: .bold)).foregroundStyle(color)
            .frame(width: Letra.pt(28), height: Letra.pt(28)).background(color.opacity(0.14), in: Circle()).accessibilityHidden(true)
    }
}

/// Símbolo y palabra: ninguna marca depende solo del color.
struct MarcaMac: View {
    let t: String
    let simbolo: String
    let color: Color
    init(_ t: String, _ simbolo: String, _ color: Color) { self.t = t; self.simbolo = simbolo; self.color = color }
    var body: some View {
        HStack(spacing: 5) { Image(systemName: simbolo); Text(t) }.font(.sistema(size: 12, weight: .semibold)).foregroundStyle(color)
    }
}

private struct MarcaPasoMac: View {
    let estado: PasoCierre.Estado
    var body: some View {
        Group {
            switch estado {
            case .hecho: Image(systemName: "checkmark.circle.fill").foregroundStyle(Paleta.sobreRelleno, Paleta.brand)
                    .accessibilityLabel(L.t("Hecho", "Done"))
            case .impide: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.sobreRelleno, Paleta.aviso)
                    .accessibilityLabel(L.t("Impide cerrar", "Blocks closing"))
            case .espera: Image(systemName: "circle").foregroundStyle(.tertiary).accessibilityLabel(L.t("Todavía no", "Not yet"))
            case .avisa: Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary).accessibilityLabel(L.t("Solo avisa", "Just a heads-up"))
            }
        }
        .font(.sistema(size: 20)).frame(width: Letra.pt(22), height: Letra.pt(22))
    }
}

/// El dibujo de una fila: su placa, el nombre con su detalle, lo de la derecha y
/// la flecha si entra en algún sitio.
struct CuerpoFilaMac<P: View, V: View>: View {
    let placa: P
    let titulo: String
    let detalle: String?
    let entra: Bool
    let valor: V
    init(placa: P, titulo: String, detalle: String? = nil, entra: Bool = false, @ViewBuilder valor: () -> V) {
        self.placa = placa; self.titulo = titulo; self.detalle = detalle; self.entra = entra; self.valor = valor()
    }
    var body: some View {
        HStack(spacing: 10) {
            placa
            VStack(alignment: .leading, spacing: 0) {
                Text(titulo).font(.sistema(size: 13, weight: .medium))
                if let detalle, !detalle.isEmpty { Text(detalle).font(.sistema(size: 12)).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            valor.layoutPriority(1)
            if entra { FlechaMac() }
        }
    }
}
extension CuerpoFilaMac where V == EmptyView {
    init(placa: P, titulo: String, detalle: String? = nil, entra: Bool = false) {
        self.init(placa: placa, titulo: titulo, detalle: detalle, entra: entra) { EmptyView() }
    }
}

private struct FilaCierreMac: View {
    let simbolo: String
    let titulo: String
    let detalle: String
    var body: some View {
        CuerpoFilaMac(placa: PlacaMac(simbolo, .secondary), titulo: titulo, detalle: detalle).padding(.vertical, 7)
            .accessibilityElement(children: .combine)
    }
}

struct FilaBotonMac<P: View, V: View>: View {
    let placa: P
    let titulo: String
    let detalle: String?
    let id: String
    let valor: V
    let accion: () -> Void
    init(placa: P, titulo: String, detalle: String?, id: String, @ViewBuilder valor: () -> V, accion: @escaping () -> Void) {
        self.placa = placa; self.titulo = titulo; self.detalle = detalle; self.id = id; self.valor = valor(); self.accion = accion
    }
    var body: some View {
        Button(action: accion) {
            CuerpoFilaMac(placa: placa, titulo: titulo, detalle: detalle, entra: true) { valor }.padding(.vertical, 7).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}
extension FilaBotonMac where V == EmptyView {
    init(placa: P, titulo: String, detalle: String?, id: String, accion: @escaping () -> Void) {
        self.init(placa: placa, titulo: titulo, detalle: detalle, id: id, valor: { EmptyView() }, accion: accion)
    }
}

private struct FlechaMac: View {
    var body: some View { Image(systemName: "chevron.right").font(.sistema(size: 11, weight: .semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
}

struct ImporteMac: View {
    let c: Centavos
    init(_ c: Centavos) { self.c = c }
    var body: some View {
        Text(Money.firmado(abs(c), ingreso: c > 0)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Money.color(ingreso: c > 0)).fixedSize()
    }
}

private struct SaldoMac: View {
    let c: Centavos
    init(_ c: Centavos) { self.c = c }
    var body: some View { Text(Money.saldo(c)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit().fixedSize() }
}

/// La cifra grande, con los centavos pequeños.
struct CantidadMac: View {
    let c: Centavos
    init(_ c: Centavos) { self.c = c }
    var body: some View {
        let t = Money.saldo(c), i = t.count > 3 ? t.index(t.endIndex, offsetBy: -3) : t.endIndex
        (Text(t[..<i]).font(.sistema(size: 28, weight: .bold, design: .rounded))
            + Text(t[i...]).font(.sistema(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(.secondary))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel(t)
    }
}

struct CifraMac: View {
    let titulo: String
    let detalle: String?
    let valor: String
    var fuerte = false
    var color: Color = .primary
    var entra = false
    init(_ titulo: String, _ detalle: String?, _ valor: String, fuerte: Bool = false, color: Color = .primary, entra: Bool = false) {
        self.titulo = titulo; self.detalle = detalle; self.valor = valor; self.fuerte = fuerte; self.color = color; self.entra = entra
    }
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(titulo).font(.sistema(size: 13, weight: fuerte ? .bold : .regular))
                if let detalle, !detalle.isEmpty { Text(detalle).font(.sistema(size: 11)).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(valor).font(.sistema(size: 13, weight: fuerte ? .bold : .medium)).monospacedDigit().foregroundStyle(color).layoutPriority(1)
            if entra { FlechaMac() }
        }
        .padding(.vertical, detalle?.isEmpty == false ? 6 : 3).frame(minHeight: Letra.pt(30))
        .accessibilityElement(children: .combine)
    }
}

/// La franja de arriba: verde cuadra, naranja falta algo, gris informa.
private struct FranjaMac: View {
    let tono: TonoMac
    let simbolo: String
    let titulo: String
    let detalle: String?
    let monto: String?
    init(_ tono: TonoMac, _ simbolo: String, _ titulo: String, _ detalle: String?, _ monto: String? = nil) {
        self.tono = tono; self.simbolo = simbolo; self.titulo = titulo; self.detalle = detalle; self.monto = monto
    }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: simbolo).font(.sistema(size: 16, weight: .medium)).foregroundStyle(tono.tinta).frame(width: Letra.pt(20)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(titulo).font(.sistema(size: 13, weight: .semibold)).foregroundStyle(tono.tinta)
                if let detalle { Text(detalle).font(.sistema(size: 12)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let monto {
                Text(monto).font(.sistema(size: 28, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(tono.tinta)
                    .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: Letra.pt(54), alignment: .leading)
        .background(tono.relleno, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("franjaCierre")
    }
}

/// Gris: informa y no pide nada.
private struct AvisoMac: View {
    let titulo: String
    var detalle: String?
    let simbolo: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: simbolo).font(.sistema(size: 13)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.sistema(size: 13, weight: .semibold))
                if let detalle { Text(detalle).font(.sistema(size: 12)).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        .background(TonoMac.neu.relleno, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Los botones del cierre: cápsula de 30, a su ancho o a todo lo que haya.
struct BotonMac: View {
    enum Estilo { case lleno, suave, rojo, gris }
    let t: String
    let simbolo: String?
    let estilo: Estilo
    let lleno: Bool
    let id: String
    let accion: () -> Void
    init(_ t: String, _ simbolo: String? = nil, estilo: Estilo = .lleno, lleno: Bool = false, id: String, accion: @escaping () -> Void) {
        self.t = t; self.simbolo = simbolo; self.estilo = estilo; self.lleno = lleno; self.id = id; self.accion = accion
    }
    var body: some View {
        Button(action: accion) {
            HStack(spacing: 7) {
                if let simbolo { Image(systemName: simbolo) }
                // En la ventana más estrecha, antes un poco más chico que cortado.
                Text(t).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(Capsula(estilo: estilo, lleno: lleno))
        .accessibilityIdentifier(id)
    }

    private struct Capsula: ButtonStyle {
        let estilo: Estilo
        let lleno: Bool
        @Environment(\.isEnabled) private var encendido
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.sistema(size: 13, weight: .semibold))
                .foregroundStyle(encendido ? texto : .secondary)
                .padding(.horizontal, 14)
                .frame(maxWidth: lleno ? .infinity : nil, minHeight: Letra.pt(30))
                .background(encendido ? fondo : TonoMac.neu.relleno, in: Capsule())
                .opacity(configuration.isPressed ? 0.7 : encendido ? 1 : 0.75)
                .contentShape(Capsule())
        }
        private var texto: Color {
            switch estilo {
            case .lleno: Paleta.sobreRelleno
            case .suave: Paleta.brand
            case .rojo: Paleta.negativo
            case .gris: .primary
            }
        }
        private var fondo: Color {
            switch estilo {
            case .lleno: Paleta.brand
            case .suave: Paleta.brandFill
            case .rojo: Paleta.negativoFill
            case .gris: TonoMac.neu.relleno
            }
        }
    }
}

private struct EtiquetaCampoMac<C: View>: View {
    let t: String
    @ViewBuilder let campo: C
    init(_ t: String, @ViewBuilder campo: () -> C) { self.t = t; self.campo = campo() }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) { Text(t).font(.sistema(size: 12, weight: .medium)); campo }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CajaCampoMac: ViewModifier {
    var dentro = false
    func body(content: Content) -> some View {
        content
            .background(Color.tarjeta, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(dentro ? Paleta.brand : Color.filo.opacity(0.14), lineWidth: dentro ? 2 : 1))
    }
}

private struct CampoDineroMac: View {
    @Binding var texto: String
    var enfocado: FocusState<Bool>.Binding
    var body: some View {
        TextField("", text: $texto, prompt: Text("$0.00"))
            .textFieldStyle(.plain).font(.sistema(size: 16, weight: .semibold)).monospacedDigit()
            .focused(enfocado)
            .padding(.horizontal, 12).frame(minHeight: Letra.pt(34))
            .modifier(CajaCampoMac(dentro: enfocado.wrappedValue))
    }
}

private struct CampoDiaMac: View {
    @Binding var dia: Date
    let titulo: String
    var entre: ClosedRange<Date>?
    var body: some View {
        Group {
            if let entre { DatePicker("", selection: $dia, in: entre, displayedComponents: .date) } else { DatePicker("", selection: $dia, displayedComponents: .date) }
        }
        .labelsHidden()
        .environment(\.locale, L.locale)  // si no, el formato del sistema
        .environment(\.timeZone, Fechas.calendarioUTC.timeZone)
        .environment(\.calendar, Fechas.calendarioUTC)
        .frame(minHeight: Letra.pt(34))
        .accessibilityLabel(titulo)
    }
}

/// Un saldo que se escribe a mano: se formatea y se entrega al soltar el campo.
/// Un texto que no es dinero devuelve el de antes; vacío, lo borra.
private struct CampoSaldoMac: View {
    let titulo: String
    let valor: Centavos?
    let id: String
    let alSoltar: (Centavos?) -> Void
    @State private var texto: String
    @FocusState private var dentro: Bool

    init(titulo: String, valor: Centavos?, id: String, alSoltar: @escaping (Centavos?) -> Void) {
        self.titulo = titulo; self.valor = valor; self.id = id; self.alSoltar = alSoltar
        _texto = State(initialValue: valor.map(Money.saldo) ?? "")
    }

    var body: some View {
        EtiquetaCampoMac(titulo) {
            CampoDineroMac(texto: $texto, enfocado: $dentro).onSubmit { dentro = false }.accessibilityLabel(titulo).accessibilityIdentifier(id)
        }
        .onChange(of: dentro) { _, d in if !d { soltar() } }
        .onDisappear { if dentro { soltar() } }
    }

    private func soltar() {
        let limpio = texto.trimmingCharacters(in: .whitespaces)
        if limpio.isEmpty { alSoltar(nil); return }
        guard let c = Money.desdeTexto(limpio) else { texto = valor.map(Money.saldo) ?? ""; return }
        texto = Money.saldo(c)
        alSoltar(c)
    }
}

private struct CampoNotaMac: View {
    let titulo: String
    let marca: String
    @Binding var texto: String
    var lineas: ClosedRange<Int> = 3...8
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(titulo).font(.sistema(size: 12, weight: .medium))
                Spacer(minLength: 0)
                Text(marca).font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
            TextField("", text: $texto, axis: .vertical)
                .textFieldStyle(.plain).font(.sistema(size: 13)).lineLimit(lineas)
                .padding(10).modifier(CajaCampoMac())
                .accessibilityLabel(titulo).accessibilityIdentifier("notaCierre")
        }
    }
}

/// **Las hojas del cierre**: ✕ y el título arriba, el contenido, y los botones
/// abajo a la derecha. El fallo sale encima del botón que lo provocó.
///
/// Intro no dispara «Cerrar», «Firmar» ni «Reabrir»: son lo que no se deshace
/// con un clic.
struct HojaCierreMac<C: View, B: View>: View {
    let titulo: String
    let ancho: CGFloat
    let boton: String
    let simbolo: String?
    let estilo: BotonMac.Estilo
    let apagado: Bool
    let conIntro: Bool
    let cancelar: Bool
    /// ⌘S guarda: en las hojas donde se escribe, no en las que firman.
    var guardaConS = false
    let accion: () async throws -> Void
    let botones: B
    let contenido: C
    @Environment(\.dismiss) private var cerrar
    @State private var trabajando = false
    @State private var fallo: String?
    @State private var alto: CGFloat = 200

    init(titulo: String, ancho: CGFloat, boton: String, simbolo: String? = nil, estilo: BotonMac.Estilo = .lleno, apagado: Bool = false,
         conIntro: Bool = false, cancelar: Bool = false, guardaConS: Bool = false, accion: @escaping () async throws -> Void, @ViewBuilder botones: () -> B, @ViewBuilder contenido: () -> C) {
        self.guardaConS = guardaConS
        self.titulo = titulo; self.ancho = ancho; self.boton = boton; self.simbolo = simbolo; self.estilo = estilo; self.apagado = apagado
        self.conIntro = conIntro; self.cancelar = cancelar; self.accion = accion; self.botones = botones(); self.contenido = contenido()
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { cerrar() } label: {
                    Image(systemName: "xmark").font(.sistema(size: 12, weight: .semibold)).frame(width: Letra.pt(28), height: Letra.pt(28))
                        .background(Color.tarjeta, in: Circle()).overlay(Circle().strokeBorder(Color.filo.opacity(0.10), lineWidth: 0.5)).contentShape(Circle())
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel(L.t("Cerrar", "Close"))
                Spacer()
                TituloMac(titulo)
                Spacer()
                Color.clear.frame(width: Letra.pt(28), height: 1)
            }
            // La hoja mide lo que su contenido; si no cabe, se desplaza.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { contenido }.padding(.horizontal, 14).padding(.vertical, 4)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alto = $0 }
            }
            .frame(height: min(alto, Letra.pt(600)))
            .scrollBounceBehavior(.basedOnSize)
            .padding(.horizontal, -14)
            if let fallo { AvisoMac(titulo: fallo, simbolo: "exclamationmark.triangle") }
            HStack(spacing: 8) {
                if guardaConS { botones }
                Spacer(minLength: 0)
                if cancelar { BotonMac(L.t("Cancelar", "Cancel"), estilo: .gris, id: "cancelarHoja") { cerrar() } }
                if !guardaConS { botones }
                principal
            }
        }
        .disabled(trabajando)
        .padding(14).frame(width: Letra.pt(ancho))
        .background(Color.suelo)
        .interactiveDismissDisabled(trabajando)
        // Con la hoja fuera ya puede salir «Ruth ya cerró octubre» (C23).
        .onDisappear { CierreViewModel.compartido.avisarDelCierreAjeno() }
    }

    @ViewBuilder
    private var principal: some View {
        let b = BotonMac(boton, simbolo, estilo: estilo, id: "accionHoja") { Task { await hacer() } }.disabled(apagado)
        if conIntro { b.keyboardShortcut(.defaultAction) } else if guardaConS { b.keyboardShortcut("s", modifiers: .command) } else { b }
    }

    private func hacer() async {
        trabajando = true
        defer { trabajando = false }
        do { fallo = nil; try await accion() } catch FalloCierre.yaCerrado { cerrar() } catch { fallo = error.localizedDescription }
    }
}
extension HojaCierreMac where B == EmptyView {
    init(titulo: String, ancho: CGFloat, boton: String, simbolo: String? = nil, estilo: BotonMac.Estilo = .lleno, apagado: Bool = false,
         conIntro: Bool = false, cancelar: Bool = false, guardaConS: Bool = false, accion: @escaping () async throws -> Void, @ViewBuilder contenido: () -> C) {
        self.init(titulo: titulo, ancho: ancho, boton: boton, simbolo: simbolo, estilo: estilo, apagado: apagado, conIntro: conIntro, cancelar: cancelar, guardaConS: guardaConS,
                  accion: accion, botones: { EmptyView() }, contenido: contenido)
    }
}

// MARK: - C12 y C13 · El candado en el resto del Mac

/// La franja gris: qué está cerrado y quién lo arregla. Lo que no se puede hacer
/// se apaga, no se esconde.
struct FranjaCandadoMac: View {
    let titulo: String
    let texto: String
    var enlace: String?
    var id = "verElCierre"
    var accion: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: "lock").font(.sistema(size: 13, weight: .medium)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.sistema(size: 13, weight: .semibold)).accessibilityIdentifier("franjaCandado")
                Text(texto).font(.sistema(size: 12)).foregroundStyle(.secondary)
                if let enlace {
                    Button(enlace, action: accion).buttonStyle(.plain).font(.sistema(size: 12, weight: .semibold))
                        .foregroundStyle(Paleta.brand).padding(.top, 3).accessibilityIdentifier(id)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        .background(TonoMac.neu.relleno, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// C12: un apunte de un mes cerrado, o de antes del primer cierre.
struct FranjaMesCerradoMac: View {
    enum Caso { case movimiento, corte, pareja, traspaso }
    let periodo: String
    var caso: Caso = .movimiento
    @State private var candado = CandadoDeMeses.compartido
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let previo = candado.previo(periodo), mes = FechasCierre.mes(periodo)
        // La secretaria sabe que está cerrado; el cierre no lo abre.
        FranjaCandadoMac(titulo: Self.titulo(periodo), texto: Self.texto(periodo, caso),
                         enlace: !Permisos.vigentes(sesion).ve(.tesoreria) ? nil
                            : previo ? L.t("Ver los cierres", "See the closes") : L.t("Ver el cierre de \(mes)", "View \(mes)’s close")) {
            estado.verCierre(previo ? nil : periodo)
        }
    }

    @MainActor static func titulo(_ periodo: String) -> String {
        let c = CandadoDeMeses.compartido, n = c.nombre(periodo)
        return c.previo(periodo) ? L.t("\(n) está bloqueado", "\(n) is locked") : L.t("\(n) está cerrado", "\(n) is closed")
    }

    @MainActor static func texto(_ periodo: String, _ caso: Caso) -> String {
        let c = CandadoDeMeses.compartido, quien = c.quienLoReabre(periodo), mes = FechasCierre.mes(periodo)
        if c.previo(periodo) {
            let p = c.primero.map(FechasCierre.mes) ?? ""
            return L.t("Va antes del primer cierre, el de \(p). Para corregirlo, \(quien).",
                       "It’s before the first close, \(p). To correct it, \(quien).")
        }
        switch caso {
        case .movimiento:
            return L.t("No se puede editar, borrar ni cambiar de fondo. Para corregirlo, \(quien).",
                       "It can’t be edited, deleted or moved to another fund. To fix it, \(quien).")
        case .corte:
            return L.t("Este corte ya se depositó y no se puede cambiar. Para corregirlo, \(quien).",
                       "This batch was already deposited and can’t be changed. To fix it, \(quien).")
        case .pareja:
            let articulo = mes.first.map { "AEIOU".contains($0) } ?? false ? "An" : "A"
            return L.t("La pareja no se puede deshacer. Un cheque de \(mes) que se cobre después sí se empareja.",
                       "This match can’t be undone. \(articulo) \(mes) check that clears later can still be matched.")
        case .traspaso:
            let abierto = c.mesAbierto.map(FechasCierre.mes) ?? ""
            return L.t("Este traspaso movió saldos que ya se cerraron. Haz otro en \(abierto) o pide que reabran \(mes).",
                       "This transfer moved balances that are already closed. Make another one in \(abierto) or ask to have \(mes) reopened.")
        }
    }
}

extension EstadoVentana {
    /// Desde cualquier pantalla al cierre de ese mes; sin mes, al de arriba.
    func verCierre(_ periodo: String?) {
        if let periodo { cierre.abrir(periodo) } else { cierre.mes = nil; cierre.anio = nil; cierre.pila = [] }
        seccion = .cierre
    }
}

/// C12f: el saldo de apertura de la iglesia y el de cada fondo.
struct FranjaAperturaMac: View {
    /// Dentro de una hoja, que se cierra antes de cambiar de pantalla.
    var antes: () -> Void = {}
    @State private var candado = CandadoDeMeses.compartido
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    var body: some View {
        FranjaCandadoMac(titulo: L.t("Hay meses cerrados", "Some months are closed"), texto: candado.porQueNoLaApertura,
                         enlace: Permisos.vigentes(sesion).ve(.tesoreria) ? L.t("Ver los meses cerrados", "View closed months") : nil,
                         id: "verMesesCerrados") { antes(); estado.verCierre(nil) }
    }
}

/// **C13 · El aviso sale al elegir la fecha, no al guardar.** Ofrece el día 1
/// del mes abierto más antiguo; reabrir, solo a quien puede y solo si es el
/// último cerrado.
struct AvisoMesCerradoMac: View {
    let periodo: String
    var titulo: String?
    let texto: String
    /// «Usar el 1 de noviembre»; vacío si con otra fecha no se arregla (C14).
    let boton: String?
    var ocupado = false
    /// La salida de más, debajo de «Reabrir»: «No registrarla en octubre».
    var otra: (titulo: String, hacer: () -> Void)?
    let usar: () -> Void
    @State private var candado = CandadoDeMeses.compartido
    @State private var vm = CierreViewModel.compartido
    @State private var reabriendo: CierreFila?
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let mes = FechasCierre.mes(periodo)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "lock").font(.sistema(size: 13, weight: .medium)).foregroundStyle(Paleta.aviso).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo ?? L.t("\(candado.nombre(periodo)) ya está cerrado", "\(candado.nombre(periodo)) is already closed"))
                        .font(.sistema(size: 13, weight: .semibold)).foregroundStyle(Paleta.aviso).accessibilityIdentifier("avisoMesCerrado")
                    Text(texto).font(.sistema(size: 12))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 2)
            if let boton { sobreAviso(BotonMac(boton, estilo: .suave, lleno: true, id: "usarDiaAbierto", accion: usar).disabled(ocupado)) }
            if candado.esElUltimo(periodo) {
                if Permisos.vigentes(sesion).administraPermisos {
                    sobreAviso(BotonMac(L.t("Reabrir \(mes)", "Reopen \(mes)"), "lock.open", estilo: .gris, lleno: true, id: "reabrirDesdeAviso") {
                        Task { await abrirReabrir() }
                    })
                } else {
                    let quien = vm.administrador?.nombre ?? L.t("un administrador", "an administrator")
                    Text(L.t("O pide a \(quien) que reabra \(mes).", "Or ask \(quien) to reopen \(mes)."))
                        .font(.sistema(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 2)
                }
            }
            if let otra { sobreAviso(BotonMac(otra.titulo, estilo: .gris, lleno: true, id: "otraSalida", accion: otra.hacer).disabled(ocupado)) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .sheet(item: $reabriendo) { HojaReabrirMac(uid: $0.uid) }
        .task { if vm.equipo.isEmpty { await vm.cargar() } }
    }

    /// Los rellenos de los botones son translúcidos: sin una base debajo, el
    /// naranja del aviso los ensucia.
    private func sobreAviso(_ b: some View) -> some View { b.background(Color.tarjeta, in: Capsule()) }

    private func abrirReabrir() async {
        if vm.vigente(periodo) == nil { await vm.cargar() }
        reabriendo = vm.vigente(periodo)
    }
}

/// El mismo aviso para una fecha que se está eligiendo.
struct AvisoFechaCerradaMac: View {
    @Binding var fecha: Date
    /// «Un gasto», «Un ingreso», «Un traspaso».
    let que: String
    /// Se guarda el día, no el instante.
    var soloDia = false
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        let periodo = soloDia ? CandadoDeMeses.periodo(delDia: fecha) : CandadoDeMeses.periodo(fecha)
        if candado.bloqueado(periodo: periodo) {
            let dia = FechasCierre.largo(soloDia ? Fechas.claveDia(fecha) : FechasCierre.clave(fecha))
            AvisoMesCerradoMac(periodo: periodo,
                               texto: L.t("\(que) con fecha \(dia) no puede entrar.", "\(que) dated \(dia) can’t go in."),
                               boton: L.t("Usar el \(candado.diaAbiertoLegible)", "Use \(candado.diaAbiertoLegible)")) {
                if let d = candado.primerDiaAbierto { fecha = d }
            }
        }
    }
}

/// C16: «Cerrado el 5 nov» o «Provisional: …». Antes del primer cierre, nada.
struct LineaDelMesMac: View {
    let periodo: String
    @State private var candado = CandadoDeMeses.compartido
    var body: some View {
        if let l = candado.linea(periodo) {
            MarcaMac(l.texto, l.cerrado ? "lock" : "circle", l.cerrado ? Paleta.brand : .secondary)
                .accessibilityElement(children: .combine).accessibilityIdentifier("lineaDelMes")
        }
    }
}

/// **El comprobante (Mac 3): PDF o foto, también en un mes cerrado**, porque no
/// cambia ninguna cifra firmada. Lo que sube vive aquí y no en la ficha: se
/// puede ir a otra pantalla mientras tanto y se guarda solo al terminar.
@MainActor @Observable
final class ComprobantesMac {
    static let compartido = ComprobantesMac()
    /// Movimiento → nombre del archivo que está subiendo.
    private(set) var subiendo: [String: String] = [:]
    /// Ruta → nombre original. En el servidor el archivo lleva un nombre
    /// inventado, así que el de verdad solo se sabe en esta sesión.
    private var nombres: [String: String] = [:]

    static func elegir() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .image]
        panel.allowsMultipleSelection = false
        panel.prompt = L.t("Adjuntar", "Attach")
        panel.message = L.t("Elige la foto o el PDF del comprobante", "Choose the photo or PDF of the receipt")
        return panel.runModal() == .OK ? panel.url : nil
    }

    func adjuntar(a m: Movimiento, al estado: EstadoVentana) {
        if SoloLectura.activo { SoloLectura.avisar(); return }
        guard subiendo[m.id] == nil, let url = Self.elegir() else { return }
        subiendo[m.id] = url.lastPathComponent
        Task {
            defer { subiendo[m.id] = nil }
            do {
                let ruta = try await subir(url)
                // Se relee: mientras subía, alguien pudo cambiar el importe.
                guard var n = try await repositorioMovimientos().porId(m.id) else { return }
                n.comprobante = ruta
                try await repositorioMovimientos().actualizar(n)
                estado.recargar()
                await MotorSincronizacion.compartido.sincronizar()
            } catch { Self.avisar(L.t("No se pudo subir el comprobante", "Couldn’t upload the receipt"), error) }
        }
    }

    func subir(_ url: URL) async throws -> String {
        let ruta = try await almacenComprobantes().subir(url)
        nombres[ruta] = url.lastPathComponent
        return ruta
    }

    static func ver(_ ruta: String) async {
        do { NSWorkspace.shared.open(try await almacenComprobantes().urlFirmada(ruta)) }
        catch { avisar(L.t("No se pudo abrir el comprobante", "Couldn’t open the receipt"), error) }
    }

    /// El nombre del archivo, o qué es cuando el del servidor no dice nada.
    func nombre(_ ruta: String) -> String {
        if let n = nombres[ruta] { return n }
        let archivo = (ruta as NSString).lastPathComponent as NSString
        guard UUID(uuidString: archivo.deletingPathExtension) != nil else { return archivo as String }
        return archivo.pathExtension == "pdf" ? L.t("Documento PDF", "PDF document") : L.t("Foto", "Photo")
    }

    private static func avisar(_ titulo: String, _ error: Error) {
        let a = NSAlert()
        a.messageText = titulo
        a.informativeText = error.localizedDescription
        a.runModal()
    }
}

/// «Comprobante» en el inspector. En un gasto sale siempre; en un ingreso, solo
/// si lo tiene: nadie espera el recibo de un diezmo.
struct ComprobanteInspectorMac: View {
    let m: Movimiento
    @State private var archivos = ComprobantesMac.compartido
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    private var ruta: String? { (m.comprobante ?? "").isEmpty ? nil : m.comprobante }

    var body: some View {
        let sube = archivos.subiendo[m.id], escribe = Permisos.vigentes(sesion).escribe
        if m.tipo == .gasto || ruta != nil || sube != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.t("COMPROBANTE", "RECEIPT")).font(.sistema(size: 11, weight: .bold)).kerning(0.55).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    if let sube {
                        archivo(sube, L.t("Subiendo…", "Uploading…"))
                        ProgressView().progressViewStyle(.linear).tint(Paleta.brand).accessibilityLabel(L.t("Subiendo el comprobante", "Uploading the receipt"))
                        Text(L.t("Puedes seguir trabajando. Se guarda solo al terminar.", "You can keep working. It saves on its own when it’s done."))
                            .font(.sistema(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else if let ruta {
                        archivo(archivos.nombre(ruta), L.t("Comprobante adjunto", "Receipt attached"))
                        HStack(spacing: 8) {
                            BotonMac(L.t("Ver", "View"), estilo: .gris, lleno: true, id: "verComprobante") { Task { await ComprobantesMac.ver(ruta) } }
                            BotonMac(L.t("Reemplazar", "Replace"), estilo: .gris, lleno: true, id: "reemplazarComprobante") { archivos.adjuntar(a: m, al: estado) }
                                .disabled(!escribe)
                        }
                    } else {
                        Text(L.t("Falta. Puede ser un PDF o una foto.", "Missing. It can be a PDF or a photo."))
                            .font(.sistema(size: 13)).fixedSize(horizontal: false, vertical: true)
                        BotonMac(L.t("Adjuntar comprobante", "Attach receipt"), "paperclip", estilo: .suave, lleno: true, id: "adjuntarComprobante") {
                            archivos.adjuntar(a: m, al: estado)
                        }
                        .disabled(!escribe)
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).tarjetaMac(14)
            }
        }
    }

    private func archivo(_ nombre: String, _ detalle: String) -> some View {
        HStack(spacing: 10) {
            PlacaMac("paperclip", .secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(nombre).font(.sistema(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(detalle).font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - C14 y C17 · En Por revisar y en Inicio

extension RevisionTipo {
    var simboloDelCierre: String {
        switch self {
        case .firmaCierre: "signature"
        case .bancoCambio: "building.columns"
        default: "lock"
        }
    }
}

/// Los avisos del cierre de un mes, en una tarjeta con su título (C17).
struct TarjetaAvisosCierreMac: View {
    let periodo: String
    let asuntos: [Revision]
    let elegido: String?
    let abrir: (Revision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L.t("Cierre de \(FechasCierre.mes(periodo))", "\(FechasCierre.Mes(periodo)) close")).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(asuntos.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.sistema(size: 13)).padding(.horizontal, 14)
            TarjetaCierreMac {
                ForEach(asuntos) { a in
                    if a.id != asuntos.first?.id { Divider() }
                    let si = a.id == elegido && a.tipo == .noEntro
                    Button { abrir(a) } label: { fila(a, si) }
                        .buttonStyle(.plain).accessibilityIdentifier("aviso-\(a.tipo.rawValue)").accessibilityAddTraits(si ? .isSelected : [])
                }
            }
        }
    }

    private func fila(_ a: Revision, _ si: Bool) -> some View {
        let noEntro = a.tipo == .noEntro, signo = a.ficha?.conSigno == true
        return CuerpoFilaMac(placa: PlacaMac(a.ficha?.simbolo ?? a.tipo.simboloDelCierre, Paleta.aviso, sobreVerde: si),
                             titulo: noEntro ? a.notaPie ?? a.concepto : a.concepto, detalle: a.detalleLista) {
            VStack(alignment: .trailing, spacing: 1) {
                if let c = a.cifra {
                    Text(signo ? Money.firmado(abs(c), ingreso: c > 0) : Money.fmt(c)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(signo ? Money.color(ingreso: c > 0) : .primary)
                }
                MarcaMac(a.noEntro?.sePuedeMover == false ? L.t("Ver", "View") : a.tipo.etiquetaCorta, "exclamationmark.circle", Paleta.aviso)
            }
            .fixedSize()
        }
        .padding(.vertical, 8)
        .background { if si { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Paleta.brandFill).padding(.horizontal, -8).padding(.vertical, 1) } }
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// **C14 · No entró**, en el inspector de Por revisar. Se anotó sin conexión y
/// el mes se cerró antes de que subiera: está aquí entero y no cuenta en ningún
/// total hasta que alguien elige.
struct FichaNoEntroMac: View {
    let asunto: Revision
    @State private var vm = RevisarViewModel.compartido
    @State private var candado = CandadoDeMeses.compartido
    @State private var preguntando = false
    @State private var ocupado = false
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        if let n = asunto.noEntro, let f = asunto.ficha {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.nombre).font(.sistema(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(f.debajo).font(.sistema(size: 13)).foregroundStyle(.secondary)
                    Text(f.conSigno ? Money.firmado(abs(f.cifra), ingreso: f.cifra > 0) : Money.fmt(f.cifra))
                        .font(.sistema(size: 30, weight: .heavy)).kerning(-0.8).monospacedDigit()
                        .foregroundStyle(f.conSigno ? Money.color(ingreso: f.cifra > 0) : .primary).lineLimit(1).minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .combine)
                AvisoMesCerradoMac(periodo: n.periodo,
                                   titulo: f.titulo, texto: f.texto,
                                   boton: n.sePuedeMover ? L.t("Usar el \(candado.diaAbiertoLegible)", "Use \(candado.diaAbiertoLegible)") : nil,
                                   ocupado: ocupado || !Permisos.vigentes(sesion).escribe) { resolver(.usarDiaAbierto) }
                TituloMac(f.tituloDatos)
                TarjetaCierreMac {
                    ForEach(Array(f.datos.enumerated()), id: \.offset) { i, d in
                        if i > 0 { Divider() }
                        CifraMac(d.rotulo, d.detalle, d.valor, fuerte: d.fuerte)
                    }
                }
                BotonMac(f.descartar, estilo: .gris, id: "descartar") { preguntando = true }
                    .disabled(ocupado || !Permisos.vigentes(sesion).escribe)
                    .confirmationDialog(L.t("¿Descartar «\(f.nombre)»?", "Discard “\(f.nombre)”?"), isPresented: $preguntando, titleVisibility: .visible) {
                        Button(f.descartar, role: .destructive) { resolver(.descartar) }
                    } message: {
                        Text(f.alDescartar)
                    }
            }
            // Entró solo porque alguien reabrió el mes, desde aquí o desde otro aparato.
            .onChange(of: candado.noEntro) { _, quedan in
                if !quedan.contains(where: { $0.id == n.id }) { Task { await vm.cargar(); estado.recargar() } }
            }
        }
    }

    private func resolver(_ k: AccionKind) {
        ocupado = true
        Task {
            await vm.resolver(asunto, kind: k)
            estado.recargar()
            await MotorSincronizacion.compartido.sincronizar()
            ocupado = false
        }
    }
}

/// **C17 · La fila de Inicio.** Sale cuando el mes termina; antes del primer
/// cierre, nada.
struct TarjetaCierreInicioMac: View {
    @State private var vm = CierreViewModel.compartido
    @State private var candado = CandadoDeMeses.compartido
    @Environment(EstadoVentana.self) private var estado

    var body: some View {
        Group {
            if vm.ultimoCerrado != nil, let p = vm.porCerrar, vm.vigente(p)?.estado != .porFirmar { tarjeta(p) }
        }
        .task(id: candado.ultimo) { if candado.ultimo != nil { await vm.cargar() } }
    }

    private func tarjeta(_ p: String) -> some View {
        let pasos = vm.vigente(p).map { vm.pasos($0.uid) } ?? []
        let faltan = pasos.filter { $0.estado == .impide }.count
        let listo = !pasos.isEmpty && faltan == 0, mes = FechasCierre.Mes(p)
        return HStack(spacing: 16) {
            CuerpoFilaMac(placa: PlacaMac("calendar.badge.checkmark", listo ? Paleta.brand : Paleta.aviso),
                          titulo: listo ? L.t("\(mes) está listo para cerrar", "\(mes) is ready to close") : L.t("\(mes) está por cerrar", "\(mes) is due to close"),
                          detalle: listo ? L.t("No queda nada pendiente", "Nothing left to do")
                            : pasos.isEmpty ? L.t("Compara Tamio con el estado de cuenta", "Compare Tamio with the bank statement")
                            : faltan == 1 ? L.t("Falta 1 cosa", "1 thing left") : L.t("Faltan \(faltan) cosas", "\(faltan) things left"))
                .accessibilityElement(children: .combine)
            BotonMac(listo ? L.t("Revisar y cerrar", "Review and close") : L.t("Seguir con \(FechasCierre.mes(p))", "Continue with \(FechasCierre.mes(p))"),
                     estilo: .suave, id: "cerrarDesdeInicio") { estado.verCierre(p) }
                .fixedSize()
        }
        .padding(.horizontal, 16).padding(.vertical, 12).tarjetaMac(14)
    }
}

// MARK: - C16 · En Reportes

/// La hoja del cierre del mes elegido, como un reporte más.
struct CierreEnReportesMac: View {
    let periodo: String
    @Binding var hoja: HojaCierrePDF?
    @State private var vm = CierreViewModel.compartido

    var body: some View {
        let c = vm.vigente(periodo)
        Group {
            if c != nil, let hoja {
                ScrollView { PaginasCierreMac(hoja: hoja).padding(28).frame(maxWidth: .infinity) }.background(Color.suelo)
            } else if vm.cargado {
                ContentUnavailableView(L.t("Sin cierre en \(FechasCierre.mes(periodo))", "No close for \(FechasCierre.mes(periodo))"),
                                       systemImage: "calendar.badge.checkmark",
                                       description: Text(L.t("Elige otro periodo en el selector de arriba.", "Pick another period in the selector above.")))
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { if !vm.cargado { await vm.cargar() } }
        // Medir la hoja es dibujarla: solo cuando cambia el cierre.
        .task(id: c.map { "\($0.uid) \($0.estado) \($0.firmadoEn ?? "")" } ?? periodo) { hoja = c.flatMap { HojaCierrePDF($0) } }
    }
}

/// C16c: a partir del primer cierre, los meses que se exportan sin cerrar. Avisa
/// y no impide.
struct AvisoSinCerrarMac: View {
    let meses: [String]
    @State private var candado = CandadoDeMeses.compartido
    var body: some View {
        let abiertos = meses.filter { candado.linea($0)?.cerrado == false }.sorted()
        if let p = abiertos.first {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "lock.open").foregroundStyle(Paleta.aviso)
                VStack(alignment: .leading, spacing: 1) {
                    Text(abiertos.count == 1 ? L.t("\(FechasCierre.Mes(p)) no está cerrado", "\(FechasCierre.Mes(p)) isn’t closed")
                         : L.t("\(abiertos.count) meses no están cerrados", "\(abiertos.count) months aren’t closed"))
                        .fontWeight(.semibold).foregroundStyle(Paleta.aviso)
                    Text(L.t("Si cambia algo después de exportar, el contador tendrá cifras viejas. Puedes exportar igual.",
                             "If something changes after you export, your accountant will have old figures. You can still export."))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(.sistema(size: 12))
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityElement(children: .combine).accessibilityIdentifier("avisoSinCerrar")
        }
    }
}

// MARK: - C13d · Al importar un archivo

/// Una fila del archivo que cae en un mes cerrado.
struct FilaCerradaMac: Identifiable {
    let id: String, dia: String, periodo: String, titulo: String, detalle: String, monto: Centavos
}

/// Lo que puede entrar: sin las filas de meses cerrados, o con su fecha cambiada
/// al primer día abierto.
@MainActor
func conCandadoMac<T>(_ filas: [T], _ fecha: WritableKeyPath<T, Date>, mover: Bool) -> [T] {
    let candado = CandadoDeMeses.compartido
    guard candado.ultimo != nil else { return filas }
    guard mover, let dia = candado.primerDiaAbierto else { return filas.filter { !candado.bloqueado($0[keyPath: fecha]) } }
    return filas.map { f in
        var f = f
        if candado.bloqueado(f[keyPath: fecha]) { f[keyPath: fecha] = dia }
        return f
    }
}

/// C13d: cuántas no entran, de qué meses son y qué se puede hacer.
struct SeccionCerradasMac: View {
    let filas: [FilaCerradaMac]
    let otras: Int
    @Binding var mover: Bool
    var aportes = false
    @State private var candado = CandadoDeMeses.compartido

    private func cuenta(_ n: Int) -> String {
        aportes ? (n == 1 ? L.t("1 aporte", "1 gift") : L.t("\(n) aportes", "\(n) gifts"))
            : n == 1 ? L.t("1 movimiento", "1 transaction") : L.t("\(n) movimientos", "\(n) transactions")
    }

    var body: some View {
        let f = filas.sorted { $0.dia > $1.dia }, n = f.count
        if let ultimo = candado.ultimo, n > 0 {
            // Reabrir solo sirve si con ese mes basta (C13e).
            let solo = f.allSatisfy { $0.periodo == ultimo }
            let mes = FechasCierre.mes(ultimo)
            if mover {
                VStack(alignment: .leading, spacing: 8) {
                    TarjetaCierreMac {
                        CifraMac(L.t("Con fecha del \(candado.diaAbiertoLegible)", "Dated \(candado.diaAbiertoLegible)"), nil, "\(n)")
                    }
                    HStack {
                        PieMac(L.t("Eran de \(mes) o de antes, que ya están cerrados.", "They were from \(mes) or earlier, which are already closed."))
                        Spacer(minLength: 8)
                        BotonMac(L.t("Dejarlas fuera", "Leave them out"), estilo: .gris, id: "dejarlasFuera") { mover = false }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    TarjetaCierreMac {
                        CifraMac(L.t("Entran", "Going in"), nil, cuenta(otras), color: Paleta.brand)
                        Divider()
                        CifraMac(L.t("No entran", "Not going in"), solo ? L.t("Tienen fecha de \(mes)", "Dated \(FechasCierre.Mes(ultimo))")
                                 : L.t("Tienen fecha de \(mes) o antes", "Dated \(FechasCierre.Mes(ultimo)) or earlier"),
                                 cuenta(n), color: Paleta.aviso)
                    }
                    AvisoMesCerradoMac(periodo: solo ? ultimo : "",
                                       titulo: solo ? (n == 1 ? L.t("1 fila es de \(mes), que está cerrado", "1 row is from \(FechasCierre.Mes(ultimo)), which is closed")
                                                    : L.t("\(n) filas son de \(mes), que está cerrado", "\(n) rows are from \(FechasCierre.Mes(ultimo)), which is closed"))
                                        : n == 1 ? L.t("1 fila es de un mes cerrado", "1 row is from a closed month")
                                                      : L.t("\(n) filas son de meses cerrados", "\(n) rows are from closed months"),
                                       texto: (solo ? "" : Self.reparto(f.map(\.periodo)) + (otras == 0 ? "" : " ")) + (otras == 0 ? "" : (otras == 1
                                           ? L.t("La otra se puede importar.", "The other one can be imported.")
                                           : L.t("Las otras \(otras) se pueden importar.", "The other \(otras) can be imported."))),
                                       boton: n == 1 ? L.t("Ponerle el \(candado.diaAbiertoLegible)", "Date it \(candado.diaAbiertoLegible)")
                                                     : L.t("Ponerles el \(candado.diaAbiertoLegible)", "Date them \(candado.diaAbiertoLegible)")) { mover = true }
                    TarjetaCierreMac {
                        ForEach(f.prefix(3)) { c in
                            if c.id != f.first?.id { Divider() }
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text([FechasCierre.corto(c.dia), c.titulo].filter { !$0.isEmpty }.joined(separator: " · ")).font(.sistema(size: 13))
                                    Text(c.detalle).font(.sistema(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                ImporteMac(c.monto)
                            }
                            .padding(.vertical, 6)
                        }
                        if n > 3 {
                            Divider()
                            Text(L.t("y \(n - 3) más", "and \(n - 3) more")).font(.sistema(size: 12)).foregroundStyle(.secondary).padding(.vertical, 6)
                        }
                    }
                }
            }
        }
    }

    /// «Importar las otras 41»; nil si no queda ninguna fuera.
    static func boton(_ fuera: Int, _ mover: Bool, _ entran: Int) -> String? {
        guard fuera > 0, !mover, entran > 0 else { return nil }
        return entran == 1 ? L.t("Importar la otra", "Import the other one") : L.t("Importar las otras \(entran)", "Import the other \(entran)")
    }

    /// «5 de octubre y 2 de septiembre.»
    static func reparto(_ periodos: [String]) -> String {
        let t = Dictionary(grouping: periodos) { $0 }.sorted { $0.key > $1.key }
            .map { L.t("\($0.value.count) de \(FechasCierre.mes($0.key))", "\($0.value.count) from \(FechasCierre.mes($0.key))") }
        guard t.count > 1 else { return (t.first ?? "") + "." }
        return t.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + t.last! + "."
    }
}
