import SwiftUI

/// **El cierre de mes en el iPhone y en el iPad** (C1–C23 del handoff «Cierre
/// de mes»). El candado y los avisos que salen en otras pantallas también
/// están aquí, para que todas digan lo mismo.
///
/// Las cuentas llegan hechas en `ResumenCierre`; aquí solo se enseñan y se
/// recoge lo que se escribe a mano. Una nota del handoff manda en casi todo:
/// **se guarda al salir de cada campo**, para que otra persona pueda seguir.

// MARK: - C1 · La lista de meses

struct CierreDeMesView: View {
    @State private var vm = CierreViewModel.compartido
    @State private var anio: Int?
    /// El mes con el que se empieza la primera vez.
    @State private var empezando: String?
    /// iPad: el mes que se eligió en la lista, y los que ya pasaron por «Con
    /// cuánto empezó».
    @State private var tocado: String?
    @State private var preparados: Set<String> = []
    @State private var ancha = false
    @Environment(\.horizontalSizeClass) private var clase

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle, let mes { dosColumnas(mes, min(400, max(340, geo.size.width * 0.42))) } else { sola }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= Esp.anchoMaestroDetalle } action: { ancha = $0 }
        .overlay { if !vm.cargado { ProgressView() } }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Cierre de mes", "Month-end close"), ancha ? mes.map(subtitulo) : nil)
        .toolbarTitleDisplayMode(clase == .regular ? .inlineLarge : .inline)
        .task { await vm.cargar() }
        .navigationDestination(item: $empezando) { p in
            MesDeCierreView(periodo: p, alPreparar: ancha ? { preparados.insert(p); empezando = nil } : nil)
        }
    }

    private var sola: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                if let p = vm.porCerrar { tarjeta(p) }
                if vm.primero == nil && vm.cargado && vm.error == nil { PrimeraVez(ancha: ancha, empezar: empezar) }
                selectorDeAnio
                if vm.primero != nil { lista }
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            .frame(maxWidth: ancha ? 560 : .infinity).frame(maxWidth: .infinity)
        }
        .refreshable { await vm.cargar() }
    }

    /// Con dos columnas no se empuja nada si no hay saldos que escribir: el mes
    /// sale en la de la derecha.
    private func empezar(_ p: String) {
        vm.elegir(p)
        preparados.remove(p)
        if ancha && !vm.faltaInicio(p) { Task { await vm.empezar(p); await vm.cargar() } } else { empezando = p }
    }

    @ViewBuilder
    private var selectorDeAnio: some View {
        if vm.anios.count > 1 {
            Picker(L.t("Año", "Year"), selection: Binding(get: { elegido }, set: { anio = $0 })) {
                ForEach(vm.anios, id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    // iPad: la lista a la izquierda y el mes a la derecha

    /// El de arriba: el que toca o, si no toca ninguno, el último cerrado.
    private var arriba: String? { vm.porCerrar ?? vm.ultimoCerrado ?? vm.primero }
    private var mes: String? { tocado ?? arriba }

    private func subtitulo(_ p: String) -> String {
        let c = vm.vigente(p)
        let e = c?.estado == .porFirmar ? L.t("falta la segunda firma", "second signature missing")
            : c?.bloquea == true ? (c!.version > 1 ? L.t("versión \(c!.version)", "version \(c!.version)") : L.t("cerrado", "closed"))
            : estado(c).lowercased()
        return FechasCierre.mesAnio(p) + " · " + e
    }

    private func dosColumnas(_ mes: String, _ izquierda: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                    if let a = arriba {
                        if a == vm.porCerrar { TituloCierre(L.t("Toca cerrar", "Next to close")) }
                        TarjetaCierre { elegible(a, mes) }
                    }
                    selectorDeAnio
                    let meses = vm.meses(elegido).filter { $0 != arriba }
                    if !meses.isEmpty {
                        TarjetaCierre {
                            ForEach(meses, id: \.self) { p in
                                if p != meses.first { Divider() }
                                if vm.vigente(p)?.bloquea == true { elegible(p, mes) } else { fila(p) }
                            }
                        }
                    }
                    if let t = anteriores { TarjetaCierre { antes(t) } }
                }
                .padding(.leading, Esp.pantalla).padding(.trailing, 10).padding(.vertical, 8)
            }
            .refreshable { await vm.cargar() }
            .frame(width: izquierda)
            // La columna nace debajo de «Con cuánto empezó», antes de terminarlo:
            // sin esto se quedaba pidiendo los saldos otra vez.
            let listo = preparados.contains(mes)
            MesDeCierreView(periodo: mes, enDetalle: true, preparado: listo).id(mes + (listo ? "+" : ""))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Una fila que se elige: el verde queda dentro de su tarjeta.
    private func elegible(_ p: String, _ mes: String) -> some View {
        let si = p == mes
        return Button { tocado = p } label: {
            Group {
                if let c = vm.vigente(p), c.bloquea { filaCerrada(p, c, elegida: si) } else { filaAbierta(p, elegida: si) }
            }
            .padding(.vertical, 10).padding(.horizontal, 11)
            .background { if si { RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Paleta.brandFill) } }
            .padding(.vertical, 1).padding(.horizontal, -11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(si ? .isSelected : [])
        .accessibilityIdentifier("mes-\(p)")
    }

    private func filaAbierta(_ p: String, elegida: Bool) -> some View {
        let c = vm.vigente(p)
        let pasos = c.map { vm.pasos($0.uid) } ?? []
        let hechos = pasos.filter { $0.estado == .hecho || $0.estado == .avisa }.count
        return FilaCierre {
            PlacaCierre("circle.lefthalf.filled", Paleta.brand, sobreVerde: elegida)
            VStack(alignment: .leading, spacing: 2) {
                Text(FechasCierre.Mes(p))
                Text(pasos.isEmpty ? estado(c) : estado(c) + " · " + L.t("\(hechos) de \(pasos.count) pasos", "\(hechos) of \(pasos.count) steps"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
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
                antes(t)
            }
        }
    }

    private func antes(_ t: String) -> some View {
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
                filaCerrada(p, c, elegida: false).padding(.vertical, 12).contentShape(Rectangle())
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

extension CierreDeMesView {
    private func filaCerrada(_ p: String, _ c: CierreFila, elegida: Bool) -> some View {
        FilaCierre {
            PlacaCierre("lock", Paleta.brand, sobreVerde: elegida)
            VStack(alignment: .leading, spacing: 2) {
                Text(FechasCierre.Mes(p))
                Group {
                    if let q = c.cerradoPor { Text(L.t("Cerró \(q)", "Closed by \(q)")) }
                    if let q = c.firmadoPor { Text(L.t("Firmó \(q)", "Signed by \(q)")) }
                    if c.estado == .porFirmar {
                        Text(L.t("Falta la segunda firma", "Second signature missing")).foregroundStyle(Paleta.aviso)
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
                if let b = vm.cambios[c.uid] {
                    Label(TextosCierre.cambios(b.cambios.count), systemImage: "exclamationmark.circle")
                        .labelStyle(EtiquetaCierre()).foregroundStyle(Paleta.aviso)
                }
            }
            // Sin `Spacer`: con sus dos separaciones, «Closed by Ruth Garza» no cabía en una línea.
            .frame(maxWidth: .infinity, alignment: .leading)
            FinDeFila {
                Text(Money.saldo(c.resumen?.libros.fin ?? 0)).fontWeight(.semibold).monospacedDigit().fixedSize()
                Label(L.t("Cerrado", "Closed"), systemImage: "lock")
                    .labelStyle(EtiquetaCierre()).foregroundStyle(Paleta.brand)
            }
            .fixedSize()
            if !elegida { Flecha() }
        }
    }
}

// MARK: - Un mes: preparándose o cerrado

/// La misma pantalla sigue abierta al cerrar: cambia de C2 a C10 ella sola.
struct MesDeCierreView: View {
    let periodo: String
    /// iPad: a la derecha de la lista. El título y la barra son de la pantalla.
    let enDetalle: Bool
    let alPreparar: (() -> Void)?
    @State private var vm = CierreViewModel.compartido
    /// Ya pasó por «Con cuánto empezó». Lo que haya dejado vacío sale como paso
    /// de su cuenta: sin esto, no podría entrar al mes hasta tener el papel.
    @State private var preparado: Bool

    init(periodo: String, enDetalle: Bool = false, preparado: Bool = false, alPreparar: (() -> Void)? = nil) {
        self.periodo = periodo; self.enDetalle = enDetalle; self.alPreparar = alPreparar
        _preparado = State(initialValue: preparado)
    }

    var body: some View {
        Group {
            if let c = vm.vigente(periodo), c.bloquea {
                MesCerradoView(uid: c.uid, enDetalle: enDetalle)
            } else if !preparado && vm.faltaInicio(periodo) {
                InicioCuentasView(periodo: periodo, boton: L.t("Preparar \(FechasCierre.mes(periodo))", "Prepare \(FechasCierre.mes(periodo))"),
                                  enDetalle: enDetalle) {
                    preparado = true
                    alPreparar?()
                }
            } else if let c = vm.vigente(periodo) {
                PrepararMesView(uid: c.uid, enDetalle: enDetalle)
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
                .task { await vm.entrar(periodo) }
            }
        }
        .fullScreenCover(item: $vm.ajeno) { AvisoYaCerrado(ajeno: $0) }
        .transaction(value: vm.ajeno) { $0.disablesAnimations = true }
    }
}

// MARK: - C20 · La primera vez

private struct PrimeraVez: View {
    let ancha: Bool
    let empezar: (String) -> Void
    @State private var vm = CierreViewModel.compartido
    @State private var elegido: String?
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let meses = vm.paraEmpezar
        let mes = elegido ?? meses[0]
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 12) {
                PlacaCierre("calendar.badge.checkmark", Paleta.brand, lado: 72)
                Text(L.t("Cierra cada mes", "Close every month")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(L.t("Compara Tamio con el estado de cuenta del banco, deja dos firmas y bloquea las cifras. Es lo que pide una junta o un auditor.",
                         "Compare Tamio with the bank statement, leave two signatures and lock the figures. It’s what a board or an auditor asks for."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 10) {
                TituloCierre(L.t("¿Desde qué mes?", "Starting with which month?"))
                TarjetaCierre {
                    ForEach(meses.prefix(2), id: \.self) { p in
                        if p != meses[0] { Divider() }
                        Button { elegido = p } label: {
                            fila(FechasCierre.mesAnio(p), p == meses[0] ? L.t("El último mes que terminó", "The last month that ended") : nil, p == mes)
                        }
                        .buttonStyle(.plain)
                    }
                    Divider()
                    NavigationLink { OtroMes(meses: Array(meses.dropFirst(2)), elegido: $elegido) } label: {
                        let otro = !meses.prefix(2).contains(mes)
                        fila(L.t("Otro mes", "Another month"), otro ? FechasCierre.mesAnio(mes) : nil, otro, entra: true)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("otroMes")
                }
                PieCierre(L.t("Los meses anteriores quedan como «Antes del primer cierre»: se bloquean al cerrar y no se concilian uno por uno.",
                              "Earlier months stay as “Before the first close”: they lock when you close and aren’t reconciled one by one."))
            }
            BotonCierre(L.t("Empezar con \(FechasCierre.mes(mes))", "Start with \(FechasCierre.mes(mes))")) { empezar(mes) }
                .disabled(!vm.conConexion || !Permisos.vigentes(sesion).escribe)
                .accessibilityIdentifier("empezarCierre")
                .frame(maxWidth: ancha ? 260 : .infinity).frame(maxWidth: .infinity)
        }
    }

    private func fila(_ titulo: String, _ detalle: String?, _ marcado: Bool, entra: Bool = false) -> some View {
        FilaCierre {
            PlacaCierre("calendar", marcado ? Paleta.brand : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                if let detalle { Text(detalle).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            if marcado {
                Label(L.t("Elegido", "Selected"), systemImage: "checkmark").labelStyle(EtiquetaCierre()).foregroundStyle(Paleta.brand)
            }
            if entra { Flecha() }
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(marcado ? .isSelected : [])
    }
}

private struct OtroMes: View {
    let meses: [String]
    @Binding var elegido: String?
    @Environment(\.dismiss) private var volver

    var body: some View {
        ScrollView {
            TarjetaCierre {
                ForEach(meses, id: \.self) { p in
                    if p != meses.first { Divider() }
                    Button { elegido = p; volver() } label: {
                        HStack {
                            Text(FechasCierre.mesAnio(p))
                            Spacer()
                            if p == elegido { Image(systemName: "checkmark").foregroundStyle(Paleta.brand).fontWeight(.semibold) }
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Otro mes", "Another month"), nil)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// C20b. También se entra desde C3 mientras la cuenta no tenga un cierre del
/// que salga su saldo inicial.
struct InicioCuentasView: View {
    let periodo: String
    let boton: String
    var enDetalle = false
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
            VStack(alignment: .leading, spacing: 20) {
                Text(L.t("Copia del estado de cuenta de \(FechasCierre.mes(antes)) con cuánto empezó \(mes).",
                         "From \(FechasCierre.mes(antes))’s statement, copy what \(mes) started with."))
                    .fixedSize(horizontal: false, vertical: true)
                if listo {
                    ForEach(cuentas) { c in
                        let s = c.esTarjeta ? -1 : 1
                        let saldo = CampoSaldo(c.esTarjeta ? L.t("\(c.rotuloCorto): se debía", "\(c.rotuloCorto): owed") : c.rotuloCorto,
                                   saldos[c.id].map { $0 * s }, id: "inicial-\(c.id)") { saldos[c.id] = $0.map { $0 * s } }
                        if c.esTarjeta {
                            VStack(alignment: .leading, spacing: 10) {
                                FilaCierre(spacing: 10, alignment: .top) {
                                    saldo
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(L.t("Fecha de corte", "Statement date")).font(.subheadline)
                                        DatePicker("", selection: corte(c.id), in: vm.mesAnterior(periodo), displayedComponents: .date)
                                            .labelsHidden()
                                            .environment(\.timeZone, Fechas.calendarioUTC.timeZone)
                                            .environment(\.calendar, Fechas.calendarioUTC)
                                            .frame(minHeight: 50)
                                            .accessibilityLabel(L.t("Fecha de corte", "Statement date"))
                                            .accessibilityIdentifier("corteAnterior-\(c.id)")
                                    }
                                }
                                PieCierre(TextosCierre.corteAnterior(periodo, desde: empieza(c.id)))
                            }
                        } else { saldo }
                    }
                    pendientes(mes)
                }
                if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
                BotonCierre(boton) { Task { await guardar() } }
                    .disabled(trabajando || !vm.conConexion || !Permisos.vigentes(sesion).escribe)
                    .accessibilityIdentifier("prepararMes")
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .modifier(SitioParaListo())
        .background(Color(.systemGroupedBackground))
        .encabezadoCierre(!enDetalle, L.t("Con cuánto empezó", "Starting balances"), FechasCierre.mesAnio(periodo))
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
        .sheet(isPresented: $anadiendo) {
            HojaPrevias(periodo: periodo, candidatas: candidatas, elegidas: previas) { previas = $0 }
        }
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
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Lo que ya venía pendiente", "What was already outstanding"))
            TarjetaCierre {
                ForEach(elegidas) { p in
                    FilaPrevia(p: p)
                    Divider()
                }
                Button { anadiendo = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus").frame(width: 20)
                        Text(L.t("Añadir cheque o depósito", "Add a check or deposit"))
                        Spacer(minLength: 0)
                    }
                    .fontWeight(.semibold).foregroundStyle(Paleta.brand)
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("anadirPrevia")
            }
            PieCierre(L.t("Son los que se apuntaron antes de \(mes) y el banco todavía no había cobrado.",
                          "These were recorded before \(mes) and hadn’t cleared the bank yet."))
        }
    }

    private func guardar() async {
        trabajando = true
        defer { trabajando = false }
        // El campo que se estaba escribiendo guarda al soltarlo.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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

/// La misma pantalla, empujada desde C3: al guardar vuelve a la cuenta.
private struct InicioDesdeLaCuenta: View {
    let periodo: String
    @Environment(\.dismiss) private var volver
    var body: some View { InicioCuentasView(periodo: periodo, boton: L.t("Guardar", "Save")) { volver() } }
}

private struct FilaPrevia: View {
    let p: ResumenCierre.Partida
    var marcada: Bool?
    var body: some View {
        FilaCierre {
            PlacaCierre(p.clase == "deposito" ? "building.columns" : "doc.text", .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(TextosCierre.titulo(p))
                Text(FechasCierre.corto(p.dia)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(Money.firmado(abs(p.monto), ingreso: p.monto > 0)).fontWeight(.semibold).monospacedDigit()
                .foregroundStyle(Money.color(ingreso: p.monto > 0))
            if let marcada {
                Image(systemName: marcada ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(marcada ? AnyShapeStyle(Paleta.brand) : AnyShapeStyle(.tertiary))
            }
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(marcada == true ? .isSelected : [])
    }
}

/// Lo de antes del mes que el banco aún no había visto. Con historia importada
/// pueden ser cientos: salen los más recientes y lo demás se busca.
private struct HojaPrevias: View {
    let periodo: String
    let candidatas: [ResumenCierre.Partida]
    @State var elegidas: [String]
    let alGuardar: ([String]) -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var texto = ""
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
        HojaCierre(titulo: L.t("Añadir cheque o depósito", "Add a check or deposit"), boton: L.t("Listo", "Done"),
                   accion: { alGuardar(elegidas); cerrar() }) {
            if candidatas.isEmpty {
                ContentUnavailableView(L.t("Nada pendiente antes de \(mes)", "Nothing outstanding before \(mes)"), systemImage: "checkmark.circle")
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L.t("Nombre, número o importe", "Name, number or amount"), text: $texto).autocorrectionDisabled()
                }
                .padding(.horizontal, 14).frame(minHeight: 44).background(Color(.tertiarySystemFill), in: Capsule())
                TarjetaCierre {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(v.prefix(Self.tope)) { p in
                            if p.id != v.first?.id { Divider() }
                            Button { alternar(p.clave) } label: { FilaPrevia(p: p, marcada: elegidas.contains(p.clave)) }.buttonStyle(.plain)
                        }
                    }
                }
                if v.count > Self.tope {
                    PieCierre(L.t("Hay \(v.count - Self.tope) más. Escribe algo para encontrarlos.",
                                  "There are \(v.count - Self.tope) more. Type something to find them."))
                }
            }
        }
    }

    private func alternar(_ k: String) {
        if let i = elegidas.firstIndex(of: k) { elegidas.remove(at: i) } else { elegidas.append(k) }
    }
}

// MARK: - C23 · Dos personas a la vez

/// Si el mes se cierra desde otro aparato, lo que se estaba preparando se cierra
/// solo y queda a la vista el mes.
private struct SaleSiSeCierra: ViewModifier {
    let estado: CierreFila.Estado?
    @Environment(\.dismiss) private var volver
    func body(content: Content) -> some View {
        content.onChange(of: estado) { antes, ahora in
            if antes == .preparando && (ahora == .porFirmar || ahora == .cerrado) { volver() }
        }
    }
}

/// Encima de todo, también de la barra de pestañas: lo que se estaba haciendo
/// ya no se puede hacer.
private struct AvisoYaCerrado: View {
    let ajeno: CierreAjeno
    @State private var vm = CierreViewModel.compartido

    /// Con letra grande no cabe: se desliza, y el botón siempre se alcanza.
    var body: some View {
        ViewThatFits(in: .vertical) {
            contenido
            ScrollView { contenido }
        }
        .frame(maxWidth: 320)
        .background(Color(.systemGroupedBackground), in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationBackground(.black.opacity(0.4))
        .accessibilityAddTraits(.isModal)
    }

    private var contenido: some View {
        let c = vm.cierre(ajeno.uid), mes = FechasCierre.mes(c?.periodo ?? "")
        let quien = c?.cerradoPor ?? L.t("Alguien", "Someone")
        return VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "lock").font(.title2.weight(.medium)).foregroundStyle(Paleta.brand).accessibilityHidden(true)
            Text(L.t("\(quien) ya cerró \(mes)", "\(quien) already closed \(mes)")).font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(cuando(c) + L.t(" Lo que resolviste antes sí entró.", " What you resolved before did go in.")
                 + (ajeno.perdido == nil ? "" : L.t(" Lo último que escribiste no se guardó.", " The last thing you typed wasn’t saved.")))
                .fixedSize(horizontal: false, vertical: true)
            if let p = ajeno.perdido {
                FilaCierre {
                    Text(p.titulo).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Text(p.valor).fontWeight(.semibold).monospacedDigit().fixedSize()
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityElement(children: .combine)
            }
            BotonCierre(L.t("Ver el cierre", "View the close")) { vm.ajeno = nil }.accessibilityIdentifier("verElCierre")
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cuando(_ c: CierreFila?) -> String {
        guard let d = c?.cerradoEn.flatMap(Fechas.desdeISO), vm.hoy.timeIntervalSince(d) > 600 else {
            return L.t("Lo cerró hace un momento.", "It was closed a moment ago.")
        }
        return L.t("Lo cerró el \(FechasCierre.sello(c?.cerradoEn)).", "It was closed \(FechasCierre.sello(c?.cerradoEn)).")
    }
}

// MARK: - C2 · Preparar el mes

struct PrepararMesView: View {
    let uid: String
    var enDetalle = false
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(Navegacion.self) private var nav: Navegacion?
    @State private var contando = false
    @State private var cerrando = false
    @State private var cambiandoDeMes = false
    @State private var borrando = false
    @Environment(\.dismiss) private var volver

    private var c: CierreFila? { vm.cierre(uid) }
    private var escribe: Bool { Permisos.vigentes(sesion).escribe }
    /// Cerrar ahora firmaría las cifras sin lo último que se escribió.
    private var sinGuardar: Bool { vm.sinGuardar.contains { $0.uid == uid } }

    var body: some View {
        let pasos = vm.pasos(uid)
        let faltan = pasos.filter { $0.estado == .impide }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if sinGuardar {
                    AvisoCierre(titulo: TextosCierre.noSeGuardo,
                                detalle: TextosCierre.noSeGuardo(vm.sinGuardar.filter { $0.uid == uid }.compactMap { $0.cambio.perdido(vm.resumen(uid)) }),
                                simbolo: "wifi.slash")
                } else if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                if let p = vm.choque {
                    AvisoCierre(titulo: TextosCierre.loCambioOtro, detalle: TextosCierre.loCambioOtro(p), simbolo: "person.2")
                        .onDisappear { vm.choque = nil }
                }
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
                    if r.sinBanco {
                        AvisoCierre(titulo: L.t("Sin conciliar con el banco", "Not reconciled with the bank"),
                                    detalle: L.t("Aquí no hay banco conectado. El saldo de cada cuenta se escribe a mano y el PDF lo dice.",
                                                 "There’s no bank connected here. Each account’s balance is typed in by hand, and the PDF says so."),
                                    simbolo: "wifi.slash")
                    }
                    if let q = c?.devueltoPor, let nota = c?.devueltoNota, !nota.isEmpty {
                        AvisoCierre(titulo: L.t("Nota de \(q)", "Note from \(q)"), detalle: nota, simbolo: "arrow.uturn.backward")
                    }
                    if let c, vm.esElPrimero(c) { elPrimero(c) }
                    TarjetaCierre {
                        ForEach(pasos) { p in
                            if p.id != pasos.first?.id { Divider().padding(.leading, 40) }
                            paso(p)
                        }
                    }
                    avisos(r)
                    if !enDetalle {
                        BotonCierre(L.t("Revisar y cerrar", "Review and close")) { cerrando = true }
                            .disabled(faltan > 0 || !vm.conConexion || sinGuardar || !escribe)
                            .accessibilityIdentifier("revisarYCerrar")
                    }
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
        .encabezadoCierre(!enDetalle, FechasCierre.mesAnio(c?.periodo ?? ""),
                          c.map { $0.version > 1 ? L.t("Reabierto", "Reopened") : L.t("En preparación", "In preparation") })
        .toolbar {
            if enDetalle {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L.t("Revisar y cerrar", "Review and close")) { cerrando = true }
                        .buttonStyle(.glassProminent).tint(Paleta.brand)
                        .disabled(vm.resumen(uid) == nil || faltan > 0 || !vm.conConexion || sinGuardar || !escribe)
                        .accessibilityIdentifier("revisarYCerrar")
                }
            }
        }
        .task { await vm.calcular(uid) }
        // Al volver de aprobar un movimiento o de emparejar una línea.
        .sincronizable { await vm.calcular(uid) }
        .sheet(isPresented: $contando) { HojaEfectivo(uid: uid) }
        .sheet(isPresented: $cerrando) { HojaCerrarMes(uid: uid) }
    }


    /// C20c: hasta cerrar el primero se puede empezar por otro. Solo quien
    /// administra: borra lo que escribió cualquiera.
    private func elPrimero(_ c: CierreFila) -> some View {
        let mes = FechasCierre.mes(c.periodo), admin = Permisos.vigentes(sesion).administraPermisos
        return TarjetaCierre {
            VStack(alignment: .leading, spacing: 12) {
                FilaCierre {
                    PlacaCierre("flag", .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TextosCierre.elPrimero(c.periodo)).fontWeight(.semibold)
                        Text(TextosCierre.sePuedeCambiar(admin)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Button { cambiandoDeMes = true } label: { RotuloBoton(L.t("Empezar por otro mes", "Start with another month"), estilo: .gris) }
                    .buttonStyle(.plain).disabled(!admin || borrando || !vm.conConexion).accessibilityIdentifier("empezarPorOtro")
            }
            .padding(.vertical, 12)
        }
        .alert(TextosCierre.porOtroTitulo, isPresented: $cambiandoDeMes) {
            Button(TextosCierre.porOtroSi, role: .destructive) { Task { await porOtro(c.uid) } }
            Button(L.t("Seguir con \(mes)", "Stay with \(FechasCierre.Mes(c.periodo))"), role: .cancel) {}
        } message: { Text(TextosCierre.porOtro(c.periodo)) }
    }

    private func porOtro(_ uid: String) async {
        borrando = true
        defer { borrando = false }
        do { try await vm.empezarPorOtro(uid); if !enDetalle { volver() } } catch { vm.error = error.localizedDescription }
    }

    @ViewBuilder
    private func paso(_ p: PasoCierre) -> some View {
        switch p.clase {
        case .porRevisar:
            NavigationLink { RevisarView(mes: c?.periodo) } label: { filaPaso(p) }.buttonStyle(.plain).accessibilityIdentifier("pasoPorRevisar")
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
        GeometryReader { geo in
            if let c {
                if geo.size.width >= Esp.anchoMaestroDetalle && !letra.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 0) {
                        fijando(c) { izquierda(c) }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) { derecha(c) }
                                .padding(.leading, 4).padding(.trailing, Esp.pantalla).padding(.top, 6).padding(.bottom, 24)
                        }
                    }
                } else {
                    fijando(c) { enColumna(c) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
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
        .modifier(SaleSiSeCierra(estado: fila?.estado))
    }

    /// La franja, fija bajo la barra, también con el teclado abierto. Con la
    /// letra muy grande taparía los campos, y baja con ellos.
    private func fijando<V: View>(_ c: ResumenCierre.Cuenta, @ViewBuilder _ contenido: () -> V) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if letra.isAccessibilitySize { franja(c) }
                contenido()
            }
            .padding(.horizontal, Esp.pantalla).padding(.top, 12).padding(.bottom, 24)
        }
        .modifier(SitioParaListo())
        .safeAreaInset(edge: .top, spacing: 0) {
            if !letra.isAccessibilitySize {
                franja(c).padding(.horizontal, Esp.pantalla).padding(.vertical, 6)
                    .background(Color(.systemGroupedBackground))
            }
        }
    }

    @ViewBuilder
    private func enColumna(_ c: ResumenCierre.Cuenta) -> some View {
        let espera = espera(c)
        if let espera { TarjetaEspera(uid: uid, c: c, espera: espera) }
        campos(c)
        if c.sinConciliar { PieCierre(TextosCierre.saldoAMano).padding(.top, -8); sinConciliar(c) }
        if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
        // Si ya cuadra, las líneas sueltas son lo único que falta y van
        // primero (C3c); si no, primero las cuentas (C3b).
        let sola = diferencia(c) == 0
        if editable && sola && c.sinApuntar > 0 { sueltas(c) }
        if !c.sinConciliar { segunElBanco(c, espera: espera != nil) }
        if editable, let d = diferencia(c), d != 0 {
            NavigationLink { DiferenciaView(uid: uid, cuenta: cuenta) } label: {
                RotuloBoton(L.t("Encontrar la diferencia", "Find the difference"), estilo: .suave)
            }
            .buttonStyle(.plain).accessibilityIdentifier("encontrarDiferencia")
        }
        if editable && !sola && c.sinApuntar > 0 { sueltas(c) }
        if !c.pendientes.isEmpty && espera == nil {
            let n = c.pendientes.count
            NavigationLink { PartidasView(cuenta: c, periodo: periodo) } label: {
                RotuloBoton(n == 1 ? L.t("Ver 1 partida pendiente", "View 1 outstanding item")
                            : L.t("Ver \(n) partidas pendientes", "View \(n) outstanding items"), estilo: .suave)
            }
            .buttonStyle(.plain).accessibilityIdentifier("verPartidas")
        }
        hastaLosLibros(c, espera != nil)
    }

    @ViewBuilder
    private func hastaLosLibros(_ c: ResumenCierre.Cuenta, _ espera: Bool) -> some View {
        if !espera && !c.sinConciliar {
            if !c.hastaFinDeMes.isEmpty { finDeMes(c) }
            if c.hastaFinDeMes.isEmpty || quedaAlgoMas(c) { libros(c) }
        }
    }

    // iPad: las cifras a la izquierda y lo que falta por resolver a la derecha

    @ViewBuilder
    private func izquierda(_ c: ResumenCierre.Cuenta) -> some View {
        let espera = espera(c) != nil
        campos(c)
        if c.sinConciliar { PieCierre(TextosCierre.saldoAMano).padding(.top, -8) }
        if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
        if !c.sinConciliar { segunElBanco(c, espera: espera) }
        hastaLosLibros(c, espera)
    }

    @ViewBuilder
    private func derecha(_ c: ResumenCierre.Cuenta) -> some View {
        if let e = espera(c) {
            TarjetaEspera(uid: uid, c: c, espera: e)
        } else {
            let d = diferencia(c) ?? 0
            if c.sinConciliar { sinConciliar(c) }
            // La búsqueda parte de lo guardado: sale al dejar el campo.
            if editable && d != 0 && (c.diferencia ?? 0) != 0 {
                PanelDiferencia(uid: uid, cuenta: cuenta, conFranja: false)
            }
            if editable && c.sinApuntar > 0 { sueltas(c) }
            if d == 0 {
                if !c.pendientes.isEmpty {
                    PanelPartidas(partidas: c.pendientes, periodo: periodo)
                } else if c.conciliada && c.sinApuntar == 0 {
                    VStack(alignment: .leading, spacing: 10) {
                        TituloCierre(L.t("Partidas pendientes", "Outstanding items"))
                        TarjetaCierre {
                            let mes = FechasCierre.mes(periodo)
                            HStack(spacing: 12) {
                                MarcaPaso(estado: .hecho)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L.t("Ninguna", "None"))
                                    Text(c.esTarjeta ? L.t("Todas las compras de \(mes) están en los libros", "All \(mes) purchases are in the books")
                                         : L.t("Todo lo de \(mes) está en los libros", "Everything from \(mes) is in the books"))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 11).accessibilityElement(children: .combine)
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

    // La franja

    @ViewBuilder
    private func franja(_ c: ResumenCierre.Cuenta) -> some View {
        // Antes que «Conciliada»: esa cuenta sale de un saldo que no ha entrado.
        if vm.quedaSinGuardar(uid, cuenta: cuenta) {
            FranjaCierre(.naranja, "wifi.slash", TextosCierre.noSeGuardo, TextosCierre.seGuardara)
        } else if c.sinConciliar {
            FranjaCierre(.gris, "wifi.slash", L.t("Sin conciliar con el banco", "Not reconciled with the bank"), TextosCierre.sinConciliar(c))
        } else if let e = espera(c) {
            FranjaCierre(.gris, c.trayendo ? "clock" : "exclamationmark.circle", e.titulo(periodo),
                         L.t("La diferencia sale cuando estén todas", "The difference appears once they’re all here"))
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

    /// La cuenta se cierra con el saldo escrito a mano (C22c). Se puede volver
    /// atrás mientras el mes siga abierto.
    private func sinConciliar(_ c: ResumenCierre.Cuenta) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "wifi.slash").font(.body.weight(.medium)).foregroundStyle(.secondary).modifier(AnchoIcono(ancho: 24)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("Esta cuenta no se compara con el banco", "This account isn’t compared with the bank")).fontWeight(.semibold)
                    Text(TextosCierre.noSeCompara(FechasCierre.mes(periodo), FechasCierre.Mes(periodo))).font(.subheadline).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Button { Task { await guardar(.sinConciliar(cuenta: cuenta, false)) } } label: {
                RotuloBoton(L.t("Conciliar esta cuenta", "Reconcile this account"), estilo: .suave)
            }
            .buttonStyle(.plain).disabled(!editable).accessibilityIdentifier("conciliarDeNuevo")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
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

    private func segunElBanco(_ c: ResumenCierre.Cuenta, espera: Bool) -> some View {
        let anterior = FechasCierre.mover(periodo, -1)
        let del = c.encadenada ? L.t("Del cierre de \(FechasCierre.mes(anterior))", "From \(FechasCierre.Mes(anterior))’s close") : nil
        let antes = FechasCierre.largo(FechasCierre.texto(FechasCierre.fecha(c.desde).addingTimeInterval(-86_400)))
        let dice = editable ? escrito : c.saldoFinal.map { $0 * c.signo }
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Según el banco", "According to the bank"))
            TarjetaCierre {
                let inicial = CifraCierre(c.esTarjeta ? L.t("Se debía al \(antes)", "Owed on \(antes)") : L.t("Saldo inicial", "Starting balance"),
                                          del, c.saldoInicial.map { Money.saldo($0 * c.signo) } ?? L.t("Sin escribir", "Not entered"),
                                          color: c.saldoInicial == nil ? .secondary : .primary)
                if editable && !c.encadenada {
                    NavigationLink { InicioDesdeLaCuenta(periodo: periodo) } label: {
                        HStack { inicial; Flecha() }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("saldoInicial")
                } else { inicial }
                Divider()
                if espera {
                    CifraCierre(c.esTarjeta ? L.t("Compras", "Purchases") : L.t("Entradas", "Money in"), nil, L.t("Incompletas", "Incomplete"), color: .secondary)
                    Divider()
                    CifraCierre(c.esTarjeta ? L.t("Pagos", "Payments") : L.t("Salidas", "Money out"), nil,
                                c.esTarjeta ? L.t("Incompletos", "Incomplete") : L.t("Incompletas", "Incomplete"), color: .secondary)
                } else if c.esTarjeta {
                    CifraCierre(L.t("Compras", "Purchases"), nil, "+" + Money.fmt(-c.salidas))
                    Divider()
                    CifraCierre(L.t("Pagos", "Payments"), nil, "−" + Money.fmt(c.entradas))
                } else {
                    CifraCierre(L.t("Entradas", "Money in"), nil, c.entradas == 0 ? Money.fmt(0) : Money.firmado(c.entradas, ingreso: true), color: Paleta.brand)
                    Divider()
                    CifraCierre(L.t("Salidas", "Money out"), nil, c.salidas == 0 ? Money.fmt(0) : Money.firmado(-c.salidas, ingreso: false), color: Paleta.negativo)
                }
                // Con líneas por llegar, esta suma sería falsa.
                if !espera {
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

/// C22: qué le pasa al banco y qué se puede hacer mientras tanto.
private struct TarjetaEspera: View {
    let uid: String
    let c: ResumenCierre.Cuenta
    let espera: ResumenCierre.EsperaBanco
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var apuntando = false
    @State private var fallo: String?

    var body: some View {
        let mes = FechasCierre.mes(vm.cierre(uid)?.periodo ?? "")
        VStack(alignment: .leading, spacing: 14) {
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
                    NavigationLink { SeccionBanco().encabezadoNav(L.t("Banco", "Bank"), nil).navigationBarTitleDisplayMode(.inline) } label: {
                        RotuloBoton(L.t("Volver a entrar", "Sign in again"))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("volverAEntrar")
                }
            case .historial(let desde):
                texto("exclamationmark.circle", Paleta.aviso,
                      desde.map { L.t("El historial empieza el \(FechasCierre.largo($0))", "The history starts on \(FechasCierre.largo($0))") }
                        ?? L.t("Historial incompleto", "Incomplete history"),
                      faltan(desde) + L.t("Escribe esos cargos y depósitos del papel, o cierra \(mes) sin conciliar con el banco.",
                                          "Enter those charges and deposits from the statement, or close \(mes) without reconciling."))
                VStack(spacing: 12) {
                    Button { apuntando = true } label: { RotuloBoton(L.t("Añadir líneas del papel", "Add lines from the statement"), estilo: .suave) }
                        .accessibilityIdentifier("lineasDelPapel")
                    Button { Task { await sinConciliar() } } label: { RotuloBoton(L.t("Cerrar sin conciliar", "Close without reconciling"), estilo: .gris) }
                        .accessibilityIdentifier("cerrarSinConciliar")
                }
                .buttonStyle(.plain)
            }
            if let fallo { Text(fallo).font(.footnote).foregroundStyle(Paleta.negativo) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .sheet(isPresented: $apuntando) { HojaCargoDelPapel(uid: uid, cuenta: c, libre: true) }
    }

    private func texto(_ s: String, _ color: Color, _ t: String, _ d: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: s).font(.body.weight(.medium)).foregroundStyle(color).modifier(AnchoIcono(ancho: 24)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(t).fontWeight(.semibold)
                Text(d).font(.subheadline).foregroundStyle(.secondary)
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
            PanelPartidas(partidas: partidas, periodo: periodo)
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 8).anchoDeLectura()
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Partidas pendientes", "Outstanding items"), subtitulo)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Lo de C4 sin su pantalla: en el iPad es la columna derecha de la cuenta.
private struct PanelPartidas: View {
    let partidas: [ResumenCierre.Partida]
    let periodo: String

    var body: some View {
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
    }

    private func fila(_ p: ResumenCierre.Partida, entra: Bool = true) -> some View {
        let vieja = p.dias > 90, mes = String(p.dia.prefix(7))
        let titulo = TextosCierre.titulo(p)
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
            FinDeFila {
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

    var body: some View {
        ScrollView {
            PanelDiferencia(uid: uid, cuenta: cuenta).padding(.horizontal, Esp.pantalla).padding(.vertical, 8).anchoDeLectura()
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Encontrar la diferencia", "Find the difference"),
                       vm.resumen(uid)?.cuentas.first { $0.cuenta == cuenta }?.rotuloCorto)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Lo de C5 sin su pantalla: en el iPad es la columna derecha de la cuenta,
/// donde la franja con la diferencia ya está a la izquierda.
private struct PanelDiferencia: View {
    let uid: String
    let cuenta: String
    var conFranja = true
    @State private var vm = CierreViewModel.compartido
    @State private var lineas: [LineaCierre]?
    @State private var apuntando = false
    @State private var actualizando = false
    @State private var fallo: String?

    private var c: ResumenCierre.Cuenta? { vm.resumen(uid)?.cuentas.first { $0.cuenta == cuenta } }

    var body: some View {
        Group {
            if let c {
                let d = c.diferencia ?? 0
                VStack(alignment: .leading, spacing: 20) {
                    if d == 0 {
                        if conFranja {
                            FranjaCierre(.verde, "checkmark", L.t("Conciliada", "Reconciled"),
                                         L.t("Cuadra con el estado de cuenta", "Matches the bank statement"), Money.fmt(0))
                        }
                    } else {
                        if conFranja { FranjaDiferencia(diferencia: d * c.signo) }
                        probable(d)
                        if let lineas { buscado(c, d, BusquedaDiferencia(diferencia: d, lineas: lineas, pendientes: c.pendientes)) }
                    }
                    acciones(c)
                    AvisoCierre(titulo: L.t("No hay botón para ajustar", "There’s no adjust button"),
                                detalle: L.t("Un ajuste escondería el error. La diferencia siempre es un movimiento que falta, que sobra o que está mal escrito.",
                                             "An adjustment would hide the error. The difference is always a transaction that’s missing, extra or entered wrong."),
                                simbolo: "info.circle")
                }
            }
        }
        .task(id: c?.diferencia) { await recargar() }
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
        HojaCierre(titulo: gasto ? L.t("Cargo del papel", "Charge from the statement") : L.t("Depósito del papel", "Deposit from the statement"),
                   boton: yaEsta != nil ? L.t("Añadir la línea", "Add the line")
                       : gasto ? L.t("Crear el gasto", "Create the expense") : L.t("Crear el ingreso", "Create the income"),
                   apagado: monto == 0 || yaEsta == nil && categoria.isEmpty, accion: crear) {
            if libre {
                Picker(L.t("Qué es", "What it is"), selection: $entra) {
                    Text(L.t("Cargo", "Charge")).tag(false)
                    Text(L.t("Depósito", "Deposit")).tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: entra) { _, _ in categoria = "" }
            }
            EtiquetaCampo(L.t("Importe", "Amount")) { CampoDinero(texto: $importe, enfocado: $enfocado) }
            EtiquetaCampo(L.t("Fecha en el estado de cuenta", "Date on the statement")) {
                DatePicker("", selection: $dia, in: FechasCierre.fecha(cuenta.desde)...FechasCierre.fecha(cuenta.hasta), displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, Fechas.calendarioUTC.timeZone)
                    .environment(\.calendar, Fechas.calendarioUTC)
            }
            if let p = yaEsta {
                VStack(alignment: .leading, spacing: 10) {
                    TituloCierre(L.t("Ya está en Tamio", "Already in Tamio"))
                    TarjetaCierre { FilaPrevia(p: p) }
                    PieCierre(L.t("Se empareja con este apunte. No se crea otro.", "It’s matched with this record. A new one isn’t created."))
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

    private func fila<P: View>(_ t: String, @ViewBuilder _ p: () -> P) -> some View {
        FilaCierre(spacing: 8) { Text(t); Spacer(minLength: 0); p().labelsHidden().tint(Paleta.brand) }.frame(minHeight: 44)
    }

    private func crear() async throws {
        try await CierreViewModel.compartido.apuntar(uid, CargoDelPapel(
            cuenta: cuenta.cuenta, monto: monto, dia: dia, categoria: categoria, fondo: fondo.isEmpty ? nil : fondo,
            nombre: yaEsta.map(TextosCierre.titulo) ?? cuenta.institucion ?? L.t("Banco", "Bank"), pareja: yaEsta))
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
    @State private var ancha = false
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
        let fin = FechasCierre.finDeMes(fila?.periodo ?? "")
        ScrollView {
            if let r = vm.resumen(uid) {
                VStack(alignment: .leading, spacing: 20) {
                    if ancha && r.sinBanco {
                        AvisoCierre(titulo: L.t("Sin conciliar con el banco", "Not reconciled with the bank"),
                                    detalle: L.t("Aquí no hay banco conectado. El saldo de cada cuenta se escribe a mano y el PDF lo dice.",
                                                 "There’s no bank connected here. Each account’s balance is typed in by hand, and the PDF says so."),
                                    simbolo: "wifi.slash")
                    }
                    if r.sinBanco && aMano.isEmpty {
                        FranjaCierre(.gris, "pencil", L.t("Escribe el saldo de cada cuenta", "Enter each account’s balance"),
                                     L.t("Con el estado de cuenta en la mano", "With the bank statement in hand"))
                    } else if r.sinExplicar == 0 {
                        FranjaCierre(.verde, "checkmark", L.t("Sin explicar", "Unexplained"),
                                     L.t("La iglesia entera cuadra", "The whole church balances"), Money.fmt(0))
                    } else {
                        FranjaCierre(.naranja, "exclamationmark.triangle", L.t("Sin explicar", "Unexplained"),
                                     L.t("Se puede cerrar si escribes el motivo", "You can close if you write the reason"),
                                     Money.saldo(r.sinExplicar))
                        CampoNota(titulo: L.t("Motivo", "Reason"), marca: L.t("Sale en el PDF", "Goes in the PDF"), texto: $motivo)
                            .focused($escribiendo).disabled(!editable)
                    }
                    if sinGuardar {
                        AvisoCierre(titulo: TextosCierre.noSeGuardo, detalle: TextosCierre.seGuardara, simbolo: "wifi.slash")
                    } else if let fallo { AvisoCierre(titulo: fallo, detalle: nil, simbolo: "exclamationmark.triangle") }
                    DosColumnas(ancha: ancha) { loQueHay(r) } derecha: {
                        LibrosDelMes(r: r, periodo: r.periodo)
                        if r.sinBanco { PieCierre(TextosCierre.saldoAMano) }
                        if let f = r.fondos, f.count > 1 { SaldosPorFondo(fondos: f, total: r.libros.fin) }
                    }
                }
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= Esp.anchoMaestroDetalle } action: { ancha = $0 }
        .scrollDismissesKeyboard(.interactively)
        .modifier(SitioParaListo())
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("La iglesia entera", "The whole church"), L.t("Al \(FechasCierre.largo(fin))", "As of \(FechasCierre.largo(fin))"))
        .navigationBarTitleDisplayMode(.inline)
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
        .modifier(SaleSiSeCierra(estado: fila?.estado))
        .alert(L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"), isPresented: $editandoFuera) {
            TextField("$0.00", text: $fuera).keyboardType(.decimalPad)
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Guardar", "Save")) {
                if let c = Money.desdeTexto(fuera) {
                    Task { await guardar(.cuentasFuera(c + aMano.reduce(0) { $0 + $1.saldo }, aMano: aMano)) }
                }
            }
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
        return VStack(alignment: .leading, spacing: 10) {
            TituloCierre(L.t("Lo que hay", "What there is"))
            if r.sinBanco {
                ForEach(nombres, id: \.self) { n in
                    CampoSaldo(L.t("\(n), al \(fin)", "\(n), as of \(fin)"), aMano.first { $0.nombre == n }?.saldo, id: "aMano") { c in
                        Task { await escribir(n, c) }
                    }
                    .disabled(!editable)
                }
                .padding(.bottom, 6)
            }
            TarjetaCierre {
                ForEach(r.cuentas) { c in
                    CifraCierre(c.rotulo, c.sinConciliar ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                                : c.esTarjeta ? L.t("Lo que se debe", "What’s owed") : nil, c.saldoLibros.map(Money.saldo) ?? "—")
                    Divider()
                }
                CifraCierre(L.t("Efectivo en caja", "Cash on hand"), detalleCaja(r.caja), Money.saldo(r.caja.alTerminar ?? 0))
                Divider()
                Button { fuera = Money.fmt(otras); editandoFuera = true } label: {
                    CifraCierre(L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"),
                                editable ? L.t("Toca para escribir su saldo", "Tap to enter their balance") : nil,
                                Money.saldo(otras), color: editable ? Paleta.brand : .primary)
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
                   apagado: !vm.conConexion || visto == nil, ancho: 640, accion: firmar) {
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
            Image(systemName: simbolo).foregroundStyle(Paleta.brand).modifier(AnchoIcono(ancho: 22))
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
    var enDetalle = false
    @State private var vm = CierreViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var firmando = false
    @State private var reabriendo = false
    @State private var pdf: CierreFila?
    @Environment(\.dynamicTypeSize) private var letra

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let c = vm.cierre(uid) {
                    VStack(alignment: .leading, spacing: 20) {
                        if let e = vm.error { AvisoCierre(titulo: e, detalle: nil, simbolo: "wifi.exclamationmark") }
                        cabecera(c)
                        if let b = vm.cambios[uid] { ElBancoCambio(c: c, b: b) { reabriendo = true } }
                        if c.estado == .porFirmar { espera(c) }
                        if c.unaFirma {
                            AvisoCierre(titulo: L.t("Cerrado con una sola firma", "Closed with one signature"),
                                        detalle: L.t("Nadie más tenía acceso a Tesorería. El PDF lo dice en la primera hoja.",
                                                     "No one else had access to Treasury. The PDF says so on the first page."), simbolo: "lock")
                        }
                        if geo.size.width >= 480 && !letra.isAccessibilitySize { enAncho(c) } else { enColumna(c) }
                        if c.estado == .cerrado {
                            FilaCierre(spacing: 8) {
                                Button { pdf = c } label: { RotuloBoton(L.t("Ver el PDF", "View PDF"), "doc.text", estilo: .suave) }
                                    .accessibilityIdentifier("verPDF")
                                CompartirCierre(c: c) { RotuloBoton(L.t("Compartir", "Share"), "square.and.arrow.up", estilo: .gris) }
                            }
                            .buttonStyle(.plain)
                            reabrir(c)
                        } else {
                            Button { pdf = c } label: { RotuloBoton(L.t("Ver el PDF provisional", "View provisional PDF"), "doc.text", estilo: .suave) }
                                .buttonStyle(.plain).accessibilityIdentifier("verPDF")
                        }
                    }
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
                }
            }
            .refreshable { await vm.cargar() }
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoCierre(!enDetalle, FechasCierre.mesAnio(vm.cierre(uid)?.periodo ?? ""), nil)
        .sheet(isPresented: $firmando) { HojaSegundaFirma(uid: uid) }
        .sheet(isPresented: $reabriendo) { HojaReabrir(uid: uid) }
        .sheet(item: $pdf) { CierrePDFSheet(c: $0) }
    }

    @ViewBuilder
    private func enColumna(_ c: CierreFila) -> some View {
        // En un mes que ya se reabrió, lo primero es qué pasó.
        if c.version > 1 { historial(c.periodo) }
        firmas(c)
        if let r = c.resumen, !r.cuentas.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                TituloCierre(L.t("Cuentas", "Accounts"))
                TarjetaCierre {
                    cuentas(r)
                    if tieneMas(r) { Divider(); mas(r) }
                }
            }
        }
        if c.version == 1 && c.estado == .cerrado { historial(c.periodo) }
    }

    /// iPad: las firmas al lado del historial. Si el mes se reabrió, el
    /// historial es largo y va entero, debajo.
    @ViewBuilder
    private func enAncho(_ c: CierreFila) -> some View {
        let r = c.resumen, larga = c.version > 1
        HStack(alignment: .top, spacing: 14) {
            firmas(c).frame(maxWidth: .infinity)
            if larga {
                if let r, tieneMas(r) { TarjetaCierre { mas(r) }.frame(maxWidth: .infinity) }
            } else if c.estado == .cerrado {
                historial(c.periodo).frame(maxWidth: .infinity)
            }
        }
        if larga { historial(c.periodo) }
        if let r, !r.cuentas.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                TituloCierre(L.t("Cuentas", "Accounts"))
                TarjetaCierre { cuentas(r) }
            }
        }
        if !larga, let r, tieneMas(r) { TarjetaCierre { mas(r) } }
    }

    private func cabecera(_ c: CierreFila) -> some View {
        let espera = c.estado == .porFirmar
        let fin = FechasCierre.largo(FechasCierre.finDeMes(c.periodo))
        return VStack(alignment: .leading, spacing: 14) {
            FilaCierre {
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
    }

    private func tieneMas(_ r: ResumenCierre) -> Bool { !r.cuentas.isEmpty && (!r.pendientes.isEmpty || (r.fondos?.count ?? 0) > 1) }

    /// Las partidas y los fondos.
    @ViewBuilder
    private func mas(_ r: ResumenCierre) -> some View {
        if !r.pendientes.isEmpty {
            let n = r.pendientes.count
            NavigationLink { PartidasView(r) } label: {
                filaCuenta("clock", .secondary, n == 1 ? L.t("1 partida pendiente", "1 outstanding item")
                           : L.t("\(n) partidas pendientes", "\(n) outstanding items"),
                           GrupoPartidas.de(r.pendientes).map(\.corta).joined(separator: L.t(" y ", " and ")), nil, true)
            }
            .buttonStyle(.plain)
        }
        if let f = r.fondos, f.count > 1 {
            if !r.pendientes.isEmpty { Divider() }
            NavigationLink {
                ScrollView { SaldosPorFondo(fondos: f, total: r.libros.fin).padding(Esp.pantalla).anchoDeLectura() }
                    .background(Color(.systemGroupedBackground))
                    .encabezadoNav(FechasCierre.mesAnio(r.periodo), nil).navigationBarTitleDisplayMode(.inline)
            } label: {
                filaCuenta("chart.pie", .secondary, L.t("Saldos por fondo", "Fund balances"),
                           L.t("\(f.count) fondos", "\(f.count) funds"), nil, true)
            }
            .buttonStyle(.plain)
        }
    }

    private func filaCuenta(_ s: String, _ color: Color, _ titulo: String, _ detalle: String?, _ valor: String?, _ entra: Bool) -> some View {
        FilaCierre {
            PlacaCierre(s, color)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                if let detalle { Text(detalle).font(.subheadline).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let valor { Text(valor).fontWeight(.semibold).monospacedDigit().fixedSize() }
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
                    // Cada suceso abre el PDF de su versión: la 1 se guarda entera.
                    Button { pdf = vm.versiones(p).first { $0.version == x.version } } label: { HStack(spacing: 12) {
                        Image(systemName: x.clase == .firmo ? "lock" : x.clase == .cerro ? "signature" : x.clase == .anoto ? "building.columns" : "lock.open")
                            .foregroundStyle(x.clase == .firmo ? Paleta.brand : Paleta.aviso).modifier(AnchoIcono(ancho: 22))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.titulo)
                            Text(x.cuando + (x.texto.map { L.t(" · «\($0)»", " · “\($0)”") }
                                             ?? (vm.versiones(p).count > 1 ? L.t(" · versión \(x.version)", " · version \(x.version)") : "")))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 11).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(L.t("Abre el PDF de la versión \(x.version)", "Opens the PDF of version \(x.version)"))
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

// MARK: - C15 · El banco cambió algo de un mes cerrado

private struct ElBancoCambio: View {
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
        VStack(alignment: .leading, spacing: 10) {
            TituloCierre(TextosCierre.cambios(b.cambios.count))
            VStack(alignment: .leading, spacing: 14) {
                Text(que(mes) + L.t(" El mes sigue cerrado con las cifras de antes.", " The month stays closed with the earlier figures."))
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(b.cambios) { x in
                    FilaCierre(spacing: 10, alignment: .top) {
                        cifra(L.t("Antes", "Before"), x.antes, L.t("No estaba", "It wasn’t there"), x, Color(.tertiarySystemFill))
                        cifra(L.t("Ahora", "Now"), x.ahora, L.t("Ya no está", "It’s gone"), x, Paleta.avisoFill)
                    }
                }
                Text((suma == 0 ? "" : L.t("Son \(Money.fmt(suma)) de diferencia. ", "That’s a \(Money.fmt(suma)) difference. "))
                     + (puede ? L.t("Puedes dejarlo anotado o reabrir \(mes).", "You can note it or reopen \(Mes).")
                        : L.t("Puedes dejarlo anotado.", "You can note it.")))
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let fallo { Text(fallo).font(.footnote).foregroundStyle(Paleta.negativo) }
                FilaCierre(spacing: 8) {
                    Button { Task { await anotar() } } label: { RotuloBoton(L.t("Dejar anotado", "Note it"), estilo: .suave) }
                        .accessibilityIdentifier("dejarAnotado")
                    if puede { Button(action: reabrir) { RotuloBoton(L.t("Reabrir", "Reopen"), estilo: .gris) } }
                }
                .buttonStyle(.plain).disabled(trabajando || !vm.conConexion || !p.escribe)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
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
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(m.map(Money.saldo) ?? nada).font(m == nil ? .body : .title3.weight(.semibold)).monospacedDigit()
            Text(m == nil ? "" : ([x.nombre, x.dia.map(FechasCierre.corto) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fondo, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func anotar() async {
        trabajando = true
        defer { trabajando = false }
        do { try await vm.anotar(b); fallo = nil } catch { fallo = error.localizedDescription }
    }
}

struct HojaSegundaFirma: View {
    let uid: String
    @State private var vm = CierreViewModel.compartido
    @Environment(\.dismiss) private var cerrar
    @State private var devolviendo = false
    @State private var viendoPDF = false
    @State private var nota = ""
    /// En el iPad los tres botones van en una fila, abajo.
    @State private var ancha = false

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
                           previo: ancha ? (L.t("Ver el PDF", "View PDF"), "doc.text", { viendoPDF = true }) : nil,
                           segundo: (ancha ? L.t("Devolver con una nota", "Send back with a note") : L.t("Devolver", "Send back"),
                                     "arrow.uturn.backward", { devolviendo = true }), ancho: 640, accion: {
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
                    if !ancha {
                        Button { viendoPDF = true } label: { RotuloBoton(L.t("Ver el PDF", "View PDF"), "doc.text", estilo: .suave) }
                            .buttonStyle(.plain).accessibilityIdentifier("verPDF")
                    }
                }
                .onGeometryChange(for: Bool.self) { $0.size.width >= 480 } action: { ancha = $0 }
                .sheet(isPresented: $viendoPDF) { CierrePDFSheet(c: c) }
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

// MARK: - C18 · El PDF

/// El PDF de un cierre, a pantalla completa: la versión que se le dé. Ver e
/// imprimir no cambia nada, así que tampoco lo para la suscripción vencida.
struct CierrePDFSheet: View {
    let c: CierreFila
    @Environment(\.dismiss) private var cerrar
    @State private var hoja: HojaCierrePDF?
    @State private var url: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let hoja { PaginasPrevia(hoja: hoja, margen: Esp.pantalla) }
            }
            .background(Color(.systemGroupedBackground))
            .scrollEdgeEffectStyle(.soft, for: .all)
            .navigationTitle(L.t("Cierre de \(FechasCierre.mes(c.periodo))", "\(FechasCierre.Mes(c.periodo)) close"))
            .navigationSubtitle(hoja.map { L.t("\($0.numeroDePaginas) páginas", "\($0.numeroDePaginas) pages") } ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Image(systemName: "xmark") }.accessibilityLabel(L.t("Cerrar", "Close"))
                }
                if let url {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { imprimirPDF(url) } label: { Label(L.t("Imprimir", "Print"), systemImage: "printer") }
                        ShareLink(item: url) { Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .tint(.primary)
        }
        .onAppear {
            guard hoja == nil, let h = HojaCierrePDF(c) else { return }
            hoja = h
            url = PDFExport.render(h, nombre: h.nombreArchivo)
        }
        .hojaDocumento()
    }

}

@MainActor
private func imprimirPDF(_ url: URL) {
    let info = UIPrintInfo(dictionary: nil)
    info.jobName = url.deletingPathExtension().lastPathComponent
    info.outputType = .general
    let pc = UIPrintInteractionController.shared
    pc.printInfo = info
    pc.printingItem = url
    pc.present(animated: true)
}

/// C16a en el iPad: el cierre del mes elegido, hoja por hoja, dentro de
/// Reportes. En el teléfono se abre aparte (`CierrePDFSheet`).
struct CierreEnReportes: View {
    let periodo: String
    @State private var vm = CierreViewModel.compartido
    @State private var hoja: HojaCierrePDF?

    var body: some View {
        let c = vm.vigente(periodo)
        VStack(spacing: 16) {
            if let c, let hoja {
                HStack(spacing: 10) {
                    Spacer()
                    CompartirCierre(c: c) { Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up") }
                        .buttonStyle(.glass).tint(Color.secondary)
                    Button { if let url = PDFExport.render(hoja, nombre: hoja.nombreArchivo) { imprimirPDF(url) } } label: {
                        Label(L.t("Imprimir", "Print"), systemImage: "printer").fontWeight(.semibold)
                    }
                    .buttonStyle(.glass).tint(Paleta.brand)
                }
                PaginasPrevia(hoja: hoja, margen: 0).frame(maxWidth: 680)
            } else if vm.cargado {
                ContentUnavailableView(L.t("Sin cierre en \(FechasCierre.mes(periodo))", "No close for \(FechasCierre.mes(periodo))"),
                                       systemImage: "calendar.badge.checkmark",
                                       description: Text(L.t("Elige otro periodo en el selector de arriba.", "Pick another period in the selector above.")))
            } else {
                ProgressView().padding(.top, 60)
            }
        }
        .frame(maxWidth: .infinity)
        .task { if !vm.cargado { await vm.cargar() } }
        // Medir la hoja es dibujarla: solo cuando cambia el cierre.
        .task(id: c.map { "\($0.uid) \($0.estado) \($0.firmadoEn ?? "")" }) { hoja = c.flatMap { HojaCierrePDF($0) } }
    }
}

/// «Compartir» sin abrir el PDF antes. Se dibuja al tocar: armarlo cada vez que
/// se entra en un mes cerrado sería medir cinco hojas para nada.
private struct CompartirCierre<Rotulo: View>: View {
    let c: CierreFila
    @ViewBuilder let rotulo: Rotulo
    @State private var paquete: PaqueteCompartir?

    var body: some View {
        Button {
            guard let h = HojaCierrePDF(c), let url = PDFExport.render(h, nombre: h.nombreArchivo) else { return }
            paquete = PaqueteCompartir(urls: [url])
        } label: { rotulo }
        .accessibilityIdentifier("compartirPDF")
        .sheet(item: $paquete) { CompartirArchivos(urls: $0.urls) }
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
            Image(systemName: s).foregroundStyle(color).modifier(AnchoIcono(ancho: 22))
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

// MARK: - C12 y C13 · El candado en el resto de la app

/// La franja gris: qué está cerrado y quién lo arregla. Las acciones de la
/// pantalla se apagan, no se esconden.
struct FranjaCandado<Enlace: View>: View {
    let titulo: String
    let texto: String
    @ViewBuilder let enlace: Enlace

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "lock").fontWeight(.medium).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(titulo).font(.headline).accessibilityIdentifier("franjaCandado")
                Text(texto).font(.subheadline).foregroundStyle(.secondary)
                enlace.font(.subheadline.weight(.semibold)).tint(Paleta.brand).padding(.top, 6)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// C12: un apunte de un mes cerrado, o de antes del primer cierre.
struct FranjaMesCerrado: View {
    enum Caso { case movimiento, corte, pareja, traspaso }
    let periodo: String
    var caso: Caso = .movimiento
    /// «Hacer un traspaso en noviembre».
    var otro: (() -> Void)?
    @State private var candado = CandadoDeMeses.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    private var previo: Bool { candado.previo(periodo) }
    private var mes: String { FechasCierre.mes(periodo) }

    var body: some View {
        FranjaCandado(titulo: previo ? L.t("\(candado.nombre(periodo)) está bloqueado", "\(candado.nombre(periodo)) is locked")
                                     : L.t("\(candado.nombre(periodo)) está cerrado", "\(candado.nombre(periodo)) is closed"),
                      texto: texto) {
            // La secretaria sabe que está cerrado; el cierre no lo abre.
            if let otro, let abierto = candado.mesAbierto {
                let m = FechasCierre.mes(abierto)
                Button(L.t("Hacer un traspaso en \(m)", "Make a transfer in \(m)"), action: otro).accessibilityIdentifier("otroTraspaso")
            } else if Permisos.vigentes(sesion).ve(.tesoreria) {
                if previo {
                    NavigationLink(L.t("Ver los cierres", "See the closes")) { CierreDeMesView() }
                } else {
                    NavigationLink(L.t("Ver el cierre de \(mes)", "View \(mes)’s close")) { CierreDeUnMes(periodo: periodo) }
                        .accessibilityIdentifier("verElCierre")
                }
            }
        }
    }

    private var texto: String {
        let quien = candado.quienLoReabre(periodo)
        if previo {
            let p = candado.primero.map(FechasCierre.mes) ?? ""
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
            let abierto = candado.mesAbierto.map(FechasCierre.mes) ?? ""
            return L.t("Este traspaso movió saldos que ya se cerraron. Haz otro en \(abierto) o pide que reabran \(mes).",
                       "This transfer moved balances that are already closed. Make another one in \(abierto) or ask to have \(mes) reopened.")
        }
    }
}

/// C12f: el saldo de apertura de la iglesia y el de cada fondo.
struct FranjaApertura: View {
    @State private var candado = CandadoDeMeses.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    var body: some View {
        FranjaCandado(titulo: L.t("Hay meses cerrados", "Some months are closed"), texto: candado.porQueNoLaApertura) {
            if Permisos.vigentes(sesion).ve(.tesoreria) {
                NavigationLink(L.t("Ver los meses cerrados", "View closed months")) { CierreDeMesView() }
            }
        }
    }
}

/// Un cierre abierto desde otra pantalla: puede que nadie los haya bajado aún.
struct CierreDeUnMes: View {
    let periodo: String
    var enDetalle = false
    @State private var vm = CierreViewModel.compartido
    var body: some View {
        if vm.vigente(periodo) != nil {
            MesDeCierreView(periodo: periodo, enDetalle: enDetalle)
        } else {
            VStack {
                if vm.cargado { Text(vm.error ?? L.t("No se pudo leer el cierre.", "Couldn’t read the close.")).foregroundStyle(.secondary) }
                else { ProgressView() }
            }
            .multilineTextAlignment(.center).padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.systemGroupedBackground))
            .task { await vm.cargar() }
        }
    }
}

/// **C13 · El aviso sale al elegir la fecha, no al guardar.** Ofrece el día 1
/// del mes abierto más antiguo; reabrir, solo a quien puede y solo si es el
/// último cerrado.
struct AvisoMesCerrado: View {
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

    private var mes: String { FechasCierre.mes(periodo) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "lock").fontWeight(.medium).foregroundStyle(Paleta.aviso).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo ?? L.t("\(candado.nombre(periodo)) ya está cerrado", "\(candado.nombre(periodo)) is already closed"))
                        .font(.headline).foregroundStyle(Paleta.aviso).accessibilityIdentifier("avisoMesCerrado")
                    Text(texto).font(.subheadline)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6).padding(.bottom, 4)
            if let boton {
                Button(action: usar) { RotuloBoton(boton, estilo: .suave) }
                    .disabled(ocupado).accessibilityIdentifier("usarDiaAbierto")
            }
            if candado.esElUltimo(periodo) {
                if Permisos.vigentes(sesion).administraPermisos {
                    Button { Task { await abrirReabrir() } } label: { RotuloBoton(L.t("Reabrir \(mes)", "Reopen \(mes)"), "lock.open", estilo: .gris) }
                        .accessibilityIdentifier("reabrirDesdeAviso")
                } else {
                    let quien = vm.administrador?.nombre ?? L.t("un administrador", "an administrator")
                    Text(L.t("O pide a \(quien) que reabra \(mes).", "Or ask \(quien) to reopen \(mes)."))
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
                }
            }
            if let otra {
                Button(action: otra.hacer) { RotuloBoton(otra.titulo, estilo: .gris) }
                    .disabled(ocupado).accessibilityIdentifier("otraSalida")
            }
        }
        .buttonStyle(.plain)
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sheet(item: $reabriendo) { HojaReabrir(uid: $0.uid) }
        .task { if vm.equipo.isEmpty { await vm.cargar() } }
    }

    private func abrirReabrir() async {
        if vm.vigente(periodo) == nil { await vm.cargar() }
        reabriendo = vm.vigente(periodo)
    }
}

// MARK: - C14 y C17 · En Por revisar y en Inicio

/// Los avisos del cierre de un mes, en una tarjeta con su título (C17).
struct TarjetaAvisosCierre: View {
    let periodo: String
    let asuntos: [Revision]
    /// iPad: el que sale en la ficha de al lado.
    var elegido: String?
    let abrir: (Revision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L.t("Cierre de \(FechasCierre.mes(periodo))", "\(FechasCierre.Mes(periodo)) close")).fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(asuntos.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.subheadline).padding(.horizontal, 16)
            TarjetaCierre {
                ForEach(asuntos) { a in
                    if a.id != asuntos.first?.id { Divider().padding(.leading, 52) }
                    let si = a.id == elegido
                    Button { abrir(a) } label: {
                        fila(a)
                            .background {
                                if si {
                                    RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Paleta.brandFill)
                                        .padding(.horizontal, -11).padding(.vertical, 2)
                                }
                            }
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("aviso-\(a.tipo.rawValue)")
                    .accessibilityAddTraits(si ? .isSelected : [])
                }
            }
        }
    }

    private func fila(_ a: Revision) -> some View {
        FilaCierre {
            PlacaCierre(a.ficha?.simbolo ?? a.tipo.simboloDelCierre, Paleta.aviso)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.tipo == .noEntro ? a.notaPie ?? a.concepto : a.concepto)
                Text(a.detalleLista).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            FinDeFila {
                if let c = a.cifra {
                    let signo = a.ficha?.conSigno == true
                    Text(signo ? Money.firmado(abs(c), ingreso: c > 0) : Money.fmt(c)).fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(signo ? Money.color(ingreso: c > 0) : .primary)
                }
                Label(a.noEntro?.sePuedeMover == false ? L.t("Ver", "View") : a.tipo.etiquetaCorta, systemImage: "exclamationmark.circle")
                    .labelStyle(EtiquetaCierre()).foregroundStyle(Paleta.aviso)
            }
            .fixedSize()
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension RevisionTipo {
    var simboloDelCierre: String {
        switch self {
        case .firmaCierre: "signature"
        case .bancoCambio: "building.columns"
        default: "lock"
        }
    }
}

/// Lo que abre cada aviso: el mes, donde se firma o se anota, o lo que no entró.
struct DetalleAvisoCierre: View {
    let asunto: Revision
    var enDetalle = false
    var body: some View {
        if asunto.tipo == .noEntro { NoEntroView(asunto: asunto, enDetalle: enDetalle) }
        else { CierreDeUnMes(periodo: asunto.cierrePeriodo ?? "", enDetalle: enDetalle) }
    }
}

/// **C14 · No entró.** Se anotó sin conexión y el mes se cerró antes de que
/// subiera: está aquí entero y no cuenta en ningún total hasta que alguien
/// elige.
struct NoEntroView: View {
    let asunto: Revision
    /// iPad: al lado de la lista. El título es el de la bandeja.
    var enDetalle = false
    @State private var vm = RevisarViewModel.compartido
    @State private var candado = CandadoDeMeses.compartido
    @State private var preguntando = false
    @State private var ocupado = false
    @Environment(\.dismiss) private var volver
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        ScrollView {
            if let n = asunto.noEntro, let f = asunto.ficha {
                VStack(alignment: .leading, spacing: 16) {
                    TarjetaCierre {
                        FilaCierre {
                            if let m = n.movimiento {
                                PlacaCierre(Paleta.iconoCategoria(m.claveCategoria, nombre: m.categoria),
                                            n.esAlta ? Money.color(ingreso: m.esIngreso) : .secondary, lado: 48)
                            } else {
                                PlacaCierre(f.simbolo, n.clase == .deposito ? Paleta.brand : Paleta.enlace, lado: 48)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.nombre).font(.title3.weight(.semibold))
                                Text(f.debajo).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(f.conSigno ? Money.firmado(abs(f.cifra), ingreso: f.cifra > 0) : Money.fmt(f.cifra)).font(.title2.bold()).monospacedDigit()
                                .foregroundStyle(f.conSigno ? Money.color(ingreso: f.cifra > 0) : .primary).lineLimit(1).fixedSize()
                        }
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                    }
                    AvisoMesCerrado(periodo: n.periodo,
                                    titulo: f.titulo, texto: f.texto,
                                    boton: n.sePuedeMover ? L.t("Usar el \(candado.diaAbiertoLegible)", "Use \(candado.diaAbiertoLegible)") : nil,
                                    ocupado: ocupado || !Permisos.vigentes(sesion).escribe) { resolver(.usarDiaAbierto) }
                    TituloCierre(f.tituloDatos)
                    TarjetaCierre {
                        ForEach(Array(f.datos.enumerated()), id: \.offset) { i, d in
                            if i > 0 { Divider() }
                            CifraCierre(d.rotulo, d.detalle, d.valor, fuerte: d.fuerte)
                        }
                    }
                    Button { preguntando = true } label: { RotuloBoton(f.descartar, estilo: .gris) }
                        .buttonStyle(.plain).disabled(ocupado || !Permisos.vigentes(sesion).escribe)
                        .accessibilityIdentifier("descartar")
                        .confirmationDialog(L.t("¿Descartar «\(f.nombre)»?", "Discard “\(f.nombre)”?"),
                                            isPresented: $preguntando, titleVisibility: .visible) {
                            Button(f.descartar, role: .destructive) { resolver(.descartar) }
                        } message: {
                            Text(f.alDescartar)
                        }
                }
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 8)
            }
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoCierre(!enDetalle, L.t("Por revisar", "To review"), nil)
        // Entró solo porque alguien reabrió el mes, desde aquí o desde otro aparato.
        .onChange(of: candado.noEntro) { _, quedan in
            if !quedan.contains(where: { $0.id == asunto.noEntro?.id }) { Task { await vm.cargar(); volver() } }
        }
    }

    private func resolver(_ k: AccionKind) {
        ocupado = true
        Task {
            await vm.resolver(asunto, kind: k)
            await MotorSincronizacion.compartido.sincronizar()
            ocupado = false
        }
    }
}

/// **C17 · La tarjeta de Inicio.** Sale cuando el mes termina; antes del primer
/// cierre, nada.
struct TarjetaCierreInicio: View {
    /// iPad: el botón al lado y no debajo, y lleva a la sección en vez de
    /// empujar el mes encima de Inicio.
    var ancha = false
    @State private var vm = CierreViewModel.compartido
    @Environment(Navegacion.self) private var nav: Navegacion?
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        Group {
            if vm.ultimoCerrado != nil, let p = vm.porCerrar, vm.vigente(p)?.estado != .porFirmar { tarjeta(p) }
        }
        .task(id: candado.ultimo) { if candado.ultimo != nil { await vm.cargar() } }
    }

    private func tarjeta(_ p: String) -> some View {
        let pasos = vm.vigente(p).map { vm.pasos($0.uid) } ?? []
        let faltan = pasos.filter { $0.estado == .impide }.count
        let listo = !pasos.isEmpty && faltan == 0
        let mes = FechasCierre.Mes(p)
        let rotulo = RotuloBoton(listo ? L.t("Revisar y cerrar", "Review and close")
                                 : L.t("Seguir con \(FechasCierre.mes(p))", "Continue with \(FechasCierre.mes(p))"), estilo: .suave)
        let marco = ancha ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return TarjetaCierre {
            marco {
                FilaCierre {
                    PlacaCierre("calendar.badge.checkmark", listo ? Paleta.brand : Paleta.aviso)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(listo ? L.t("\(mes) está listo para cerrar", "\(mes) is ready to close") : L.t("\(mes) está por cerrar", "\(mes) is due to close"))
                            .font(.headline)
                        Text(listo ? L.t("No queda nada pendiente", "Nothing left to do")
                             : pasos.isEmpty ? L.t("Compara Tamio con el estado de cuenta", "Compare Tamio with the bank statement")
                             : faltan == 1 ? L.t("Falta 1 cosa", "1 thing left") : L.t("Faltan \(faltan) cosas", "\(faltan) things left"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Group {
                    if ancha {
                        Button { nav?.seccion = "cierre" } label: { rotulo }.frame(width: 240)
                    } else {
                        NavigationLink { MesDeCierreView(periodo: p) } label: { rotulo }
                    }
                }
                .buttonStyle(.plain).accessibilityIdentifier("cerrarDesdeInicio")
            }
            .padding(.vertical, 12)
        }
    }
}

/// C16: «Cerrado el 5 nov» o «Provisional: …», bajo el título de un reporte.
/// Antes del primer cierre no pinta nada.
struct LineaDelMes: View {
    let periodo: String
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        if let l = candado.linea(periodo) {
            Label(l.texto, systemImage: l.cerrado ? "lock" : "circle")
                .labelStyle(EtiquetaCierre())
                .foregroundStyle(l.cerrado ? Paleta.brand : .secondary)
                .accessibilityIdentifier("lineaDelMes")
        }
    }
}

/// El mismo aviso para una fecha que se está eligiendo.
struct AvisoFechaCerrada: View {
    @Binding var fecha: Date
    /// «Un gasto», «Un ingreso», «Un depósito», «Un traspaso».
    let que: String
    /// Se guarda el día, no el instante.
    var soloDia = false
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        let periodo = soloDia ? CandadoDeMeses.periodo(delDia: fecha) : CandadoDeMeses.periodo(fecha)
        if candado.bloqueado(periodo: periodo) {
            let dia = FechasCierre.largo(soloDia ? Fechas.claveDia(fecha) : FechasCierre.clave(fecha))
            AvisoMesCerrado(periodo: periodo,
                            texto: L.t("\(que) con fecha \(dia) no puede entrar.", "\(que) dated \(dia) can’t go in."),
                            boton: L.t("Usar el \(candado.diaAbiertoLegible)", "Use \(candado.diaAbiertoLegible)")) {
                if let d = candado.primerDiaAbierto { withAnimation(.snappy) { fecha = d } }
            }
        }
    }
}

extension View {
    /// Una franja suelta dentro de un `Form` o una `List`: sin fila detrás.
    func filaSuelta() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}

// MARK: - Piezas

private extension View {
    /// En el detalle del iPad el título lo pone la lista.
    @ViewBuilder
    func encabezadoCierre(_ propio: Bool, _ titulo: String, _ subtitulo: String?) -> some View {
        if propio { encabezadoNav(titulo, subtitulo).navigationBarTitleDisplayMode(.inline) } else { self }
    }
    /// En el iPad, una lista de cifras a todo lo ancho separa cada nombre de su
    /// número.
    func anchoDeLectura() -> some View { frame(maxWidth: 680).frame(maxWidth: .infinity) }
}

/// Lado a lado en el iPad; en el iPhone, una debajo de la otra.
private struct DosColumnas<A: View, B: View>: View {
    let ancha: Bool
    @ViewBuilder let izquierda: A
    @ViewBuilder let derecha: B
    @Environment(\.dynamicTypeSize) private var letra
    init(ancha: Bool, @ViewBuilder izquierda: () -> A, @ViewBuilder derecha: () -> B) {
        self.ancha = ancha; self.izquierda = izquierda(); self.derecha = derecha()
    }
    var body: some View {
        // Con la letra muy grande, dos columnas dejan una palabra por renglón.
        let marco = ancha && !letra.isAccessibilitySize ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        marco {
            VStack(alignment: .leading, spacing: 20) { izquierda }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 20) { derecha }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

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

/// El importe y lo que lleva debajo, al final de la fila. Con letra grande la
/// fila se apila, y pegados a la derecha quedaban bailando.
private struct FinDeFila<C: View>: View {
    @ViewBuilder let contenido: C
    @Environment(\.dynamicTypeSize) private var letra
    var body: some View {
        VStack(alignment: letra.isAccessibilitySize ? .leading : .trailing, spacing: 3) { contenido }
    }
}

/// Los textos de varias filas empiezan en la misma línea; con letra grande el
/// símbolo crece y toma lo que necesita, en vez de montarse en el texto.
private struct AnchoIcono: ViewModifier {
    let ancho: CGFloat
    @Environment(\.dynamicTypeSize) private var letra
    func body(content: Content) -> some View { content.frame(width: letra.isAccessibilitySize ? nil : ancho) }
}

private struct PlacaCierre: View {
    let simbolo: String
    let color: Color
    let lado: CGFloat
    /// En una fila elegida: el tinte de la placa se perdería sobre el verde.
    let sobreVerde: Bool
    init(_ simbolo: String, _ color: Color, lado: CGFloat = 40, sobreVerde: Bool = false) {
        self.simbolo = simbolo; self.color = color; self.lado = lado; self.sobreVerde = sobreVerde
    }
    var body: some View {
        Image(systemName: simbolo).font(.system(size: lado * 0.42, weight: .medium)).foregroundStyle(color)
            .frame(width: lado, height: lado)
            .background(sobreVerde ? Color(.secondarySystemGroupedBackground) : color.opacity(0.14), in: Circle())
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

/// **Sitio para la barra de «Listo».** Al subir el campo, el sistema cuenta el
/// teclado y no la barra que flota encima: con la letra muy grande le tapaba 34
/// puntos, y los centavos con ellos.
private struct SitioParaListo: ViewModifier {
    @State private var teclado = false
    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: teclado ? 52 : 0) }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in teclado = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in teclado = false }
    }
}

/// Un saldo que se escribe a mano: se formatea y se entrega al soltar el campo.
/// Un texto que no es dinero devuelve el de antes; vacío, lo borra.
private struct CampoSaldo: View {
    let titulo: String
    let valor: Centavos?
    let id: String
    let alSoltar: (Centavos?) -> Void
    @State private var texto: String
    @FocusState private var dentro: Bool

    init(_ titulo: String, _ valor: Centavos?, id: String, alSoltar: @escaping (Centavos?) -> Void) {
        self.titulo = titulo; self.valor = valor; self.id = id; self.alSoltar = alSoltar
        _texto = State(initialValue: valor.map(Money.saldo) ?? "")
    }

    var body: some View {
        EtiquetaCampo(titulo) {
            CampoDinero(texto: $texto, enfocado: $dentro).accessibilityLabel(titulo).accessibilityIdentifier(id)
        }
        .toolbar {
            if dentro {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(L.t("Listo", "Done")) { dentro = false }
                }
            }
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

/// En el iPad la hoja mide lo que su contenido; si no cabe, se desplaza.
private struct MedidaHoja: PresentationSizing {
    let ancho: CGFloat
    let alto: CGFloat
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: ancho, height: alto)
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
    var previo: (String, String, () -> Void)?
    var segundo: (String, String, () -> Void)?
    /// En el iPad cada hoja lleva el ancho de su dibujo.
    var ancho: CGFloat = 520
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
                        if let previo {
                            Button(action: previo.2) { RotuloBoton(previo.0, previo.1, estilo: .suave) }.buttonStyle(.plain)
                                .accessibilityIdentifier("verPDF")
                        }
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
        // Con la hoja fuera ya puede salir «Ruth ya cerró octubre» (C23).
        .onDisappear { CierreViewModel.compartido.avisarDelCierreAjeno() }
        .presentationDetents(alto > 0 && alto < 520 ? [.height(alto + 150)] : [.large])
        .presentationSizing(MedidaHoja(ancho: ancho, alto: max(alto, 200) + 150))
    }

    private func hacer() async {
        trabajando = true
        defer { trabajando = false }
        do { fallo = nil; try await accion() } catch FalloCierre.yaCerrado { cerrar() } catch { fallo = error.localizedDescription }
    }
}
