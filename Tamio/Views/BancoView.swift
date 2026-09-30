import SwiftUI

/// **Banco · la bandeja del iPad** (handoff `Banco iPad`, A, B, E, F y H;
/// `docs/PLAID.md`, fase 5).
///
/// No es un iPhone grande: lo que en el teléfono es una hoja aquí es la columna
/// de detalle. A la izquierda las tres listas en un segmentado; a la derecha
/// lo que se hace con la línea elegida. Los textos son los del iPhone.
///
/// **Lee de la base del aparato y empareja contra el servidor**
/// (`BancoRepository`): sin red se ve la bandeja de la última vez, y emparejar,
/// deshacer y «no es de los libros» se apagan.
struct BancoView: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(Navegacion.self) private var nav: Navegacion?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido

    @State private var estado = BancoRepository.Estado(conexiones: [], cuentas: [])
    @State private var lista: Lista = .sinApuntar
    @State private var filtro = BancoRepository.Filtro(cuentaId: nil, mes: Fechas.claveMes())
    @State private var sinApuntar: [BancoLineaFila] = []
    @State private var pendientes: [BancoLineaFila] = []
    @State private var pagosTarjeta: [BancoLineaFila] = []
    @State private var sinLlegar: [BancoRepository.Apunte] = []
    @State private var emparejados: [BancoLineaFila] = []
    @State private var elegida: Eleccion?
    /// iPhone: la línea o el apunte abiertos en su hoja (3a).
    @State private var hoja: Eleccion?
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// **El iPhone tiene su propia bandeja** (handoff `Banco iPhone`, 2a–2d):
    /// filtros y segmentado en el cuerpo, las líneas en tarjetas, y la línea se
    /// resuelve en una hoja. Teléfono de verdad, no solo ancho compacto: el
    /// iPad en Slide Over sigue con su lista y su columna (criterio de
    /// `ReportesView`).
    private var esTelefono: Bool {
        sizeClass == .compact && UIDevice.current.userInterfaceIdiom == .phone
    }

    /// La conexión con el banco, para las franjas de E.
    @State private var conexion: Conexion = .normal
    @State private var fallosSeguidos = 0

    enum Lista: Hashable { case sinApuntar, sinLlegar, emparejados }

    /// Lo que está abierto en la columna de detalle.
    enum Eleccion: Hashable, Identifiable {
        case linea(String)
        case apunte(String)
        var id: String {
            switch self {
            case .linea(let i): return "l" + i
            case .apunte(let i): return "a" + i
            }
        }
    }

    enum Conexion: Equatable {
        case normal, actualizando, sinInternet
        case fallo(Date)
    }

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }
    /// Empareja quien es tesorero o administrador y tiene el plan vigente. La
    /// secretaria y el plan vencido ven lo mismo, sin acciones (6a).
    private var puedeEmparejar: Bool {
        permisos.rol != .secretaria && permisos.escribe
    }
    private var sinRed: Bool { conexion == .sinInternet }

    var body: some View {
        Group {
            if esTelefono { telefono } else { tableta }
        }
        .encabezadoNav(L.t("Banco", "Bank"), subtitulo)
        .navigationBarTitleDisplayMode(esTelefono ? .inline : .large)
        .toolbar { if !esTelefono { barra } }
        .task { cargar() }
        .sincronizable { cargar() }
        .recargaAlSincronizar { cargar() }
        .onAppear { tomarDestino() }
        .onChange(of: nav?.bancoDestino) { _, _ in tomarDestino() }
    }

    private var tableta: some View {
        GeometryReader { geo in
            if estado.trayendo {
                trayendoMovimientos(ancho: geo.size.width)
            } else if todoCuadra {
                todoCuadraVista
            } else if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    columnaLista
                        .frame(width: Esp.columnaMaestraAncha)
                    Divider()
                    columnaDetalle
                        .frame(maxWidth: .infinity)
                }
            } else {
                columnaLista
                    .navigationDestination(item: $elegida) { _ in
                        columnaDetalle
                            .navigationBarTitleDisplayMode(.inline)
                    }
            }
        }
        .modifier(ConFranjas(hay: hayFranja) { franjas })
    }

    // MARK: - Cargar

    /// Viene de un renglón de «Banco y libros» (Reportes): esa lista, de esa
    /// cuenta y de todos los meses, porque lo que explica la diferencia puede
    /// ser de cualquier mes desde que el banco trae historia.
    private func tomarDestino() {
        guard let d = nav?.bancoDestino else { return }
        nav?.bancoDestino = nil
        switch d.lista {
        case "sinLlegar": lista = .sinLlegar
        case "emparejados": lista = .emparejados
        default: lista = .sinApuntar
        }
        filtro = BancoRepository.Filtro(cuentaId: d.cuentaId, mes: nil)
        elegida = nil
        cargar()
    }

    private func cargar() {
        estado = BancoRepository.estado()
        let s = BancoRepository.sinApuntar(filtro)
        sinApuntar = s.asentadas
        pendientes = s.pendientes
        let emp = BancoRepository.emparejados(filtro)
        pagosTarjeta = emp.filter { $0.emparejadoTipo == "linea" }
        emparejados = emp
        sinLlegar = BancoRepository.sinLlegar(filtro)
        // Lo elegido puede haberse ido de la lista (se emparejó): se suelta.
        if case .linea(let id)? = elegida, linea(id) == nil { elegida = nil }
        if case .apunte(let id)? = elegida, !sinLlegar.contains(where: { $0.id == id }) { elegida = nil }
        if elegida == nil { elegida = primeraDeLaLista }
    }

    private var primeraDeLaLista: Eleccion? {
        switch lista {
        case .sinApuntar:  return sinApuntar.first.map { .linea($0.id) }
        case .sinLlegar:   return sinLlegar.first.map { .apunte($0.id) }
        case .emparejados: return emparejados.first.map { .linea($0.id) }
        }
    }

    private func linea(_ id: String) -> BancoLineaFila? {
        (sinApuntar + pendientes + emparejados).first { $0.id == id }
    }

    /// B: con las dos listas vacías la bandeja no tiene nada que enseñar.
    private var todoCuadra: Bool {
        estado.hayBanco && sinApuntar.isEmpty && sinLlegar.isEmpty && lista != .emparejados
    }

    // MARK: - Encabezado y barra

    /// «Chase · actualizado hace 2 h», «Chase · datos del 24 sep» (volver a
    /// entrar), «Chase · se ve lo de hace 2 h» (sin internet), «conectado ahora».
    private var subtitulo: String? {
        guard let c = estado.pideLogin ?? estado.activas.first else { return nil }
        let banco = c.institucion.isEmpty ? L.t("Banco", "Bank") : c.institucion
        if estado.trayendo { return "\(banco) · " + L.t("conectado ahora", "connected now") }
        if estado.pideLogin != nil, let dia = c.sincronizadaEn {
            return "\(banco) · " + L.t("datos del \(BancoTextos.dia(dia, corto: true))",
                                        "data from \(BancoTextos.dia(dia, corto: true))")
        }
        let hace = BancoTextos.hace(c.sincronizadaEn)
        if sinRed { return "\(banco) · " + L.t("se ve lo de \(hace)", "showing \(hace)") }
        if conexion == .actualizando { return "\(banco) · " + L.t("actualizando…", "updating…") }
        return "\(banco) · " + L.t("actualizado \(hace)", "updated \(hace)")
    }

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        // H: mientras trae el historial, filtros apagados (el diseño): no hay
        // todavía nada que filtrar y cambiarlos no cambiaría la pantalla.
        ToolbarItem(placement: .topBarTrailing) { menuCuenta.disabled(estado.trayendo) }
        ToolbarItem(placement: .topBarTrailing) { menuMes.disabled(estado.trayendo) }
        // Actualizar lo puede pedir el tesorero; la secretaria solo ve (M11).
        if permisos.rol != .secretaria {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await actualizar() } } label: {
                    Label(L.t("Actualizar", "Update"), systemImage: "arrow.clockwise")
                }
                .disabled(conexion == .actualizando)
                .tint(Paleta.brand)
            }
        }
    }

    private var menuCuenta: some View {
        Menu {
            Picker(L.t("Cuenta", "Account"), selection: Binding(
                get: { filtro.cuentaId ?? "" },
                set: { filtro.cuentaId = $0.isEmpty ? nil : $0; elegida = nil; cargar() })) {
                Text(L.t("Todas las cuentas", "All accounts")).tag("")
                ForEach(estado.cuentasActivas, id: \.id) { c in
                    Text(BancoTextos.nombre(c)).tag(c.id)
                }
            }
        } label: {
            etiquetaMenu(filtro.cuentaId.flatMap(BancoRepository.cuenta).map(BancoTextos.nombre)
                         ?? L.t("Todas las cuentas", "All accounts"))
        }
        .buttonStyle(.glass)
    }

    /// El mes en curso y los cinco de antes, y «Todo».
    private var menuMes: some View {
        let meses = (0..<6).compactMap { Calendar.current.date(byAdding: .month, value: -$0, to: Date()) }
        return Menu {
            Picker(L.t("Mes", "Month"), selection: Binding(
                get: { filtro.mes ?? "" },
                set: { filtro.mes = $0.isEmpty ? nil : $0; elegida = nil; cargar() })) {
                ForEach(meses, id: \.self) { m in
                    Text(L.mesSuelto(m).capitalized).tag(Fechas.claveMes(m))
                }
                Text(L.t("Todos los meses", "All months")).tag("")
            }
        } label: {
            etiquetaMenu(filtro.mes.flatMap(Fechas.inicioDeMesDeClave).map { L.mesSuelto($0).capitalized }
                         ?? L.t("Todos los meses", "All months"))
        }
        .buttonStyle(.glass)
    }

    private func etiquetaMenu(_ texto: String) -> some View {
        HStack(spacing: 4) {
            Text(texto).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
    }

    // MARK: - Franjas (B y E)

    private var hayFranja: Bool {
        if estado.pideLogin != nil || sinRed { return true }
        if case .fallo = conexion { return true }
        return false
    }

    /// **Cuatro avisos de peso distinto, a propósito** (E): actualizando no
    /// interrumpe (va en el subtítulo), sin internet es gris y sin botón, el
    /// fallo del banco es blanco con punto rojo y «Reintentar», y volver a
    /// entrar es el único naranja porque pide que la persona haga algo.
    @ViewBuilder
    private var franjas: some View {
        VStack(spacing: 0) {
            if let c = estado.pideLogin {
                BancoFranja(estilo: .naranja,
                            texto: L.t("\(c.institucion) pide que vuelvas a entrar. Desde el \(BancoTextos.dia(c.sincronizadaEn, corto: true)) no llegan líneas nuevas; lo que ves puede estar incompleto.",
                                       "\(c.institucion) needs you to sign in again. No new lines since \(BancoTextos.dia(c.sincronizadaEn, corto: true)); what you see may be incomplete."),
                            boton: permisos.rol == .administrador ? L.t("Volver a entrar", "Sign in again") : nil) {
                    nav?.seccion = "config"
                }
            }
            if sinRed {
                BancoFranja(estilo: .gris,
                            texto: L.t("Sin internet. Ves la bandeja de \(BancoTextos.hace(estado.activas.first?.sincronizadaEn)). Emparejar vuelve cuando haya conexión.",
                                       "No internet. You’re seeing the inbox from \(BancoTextos.hace(estado.activas.first?.sincronizadaEn)). Matching comes back when you’re online."),
                            boton: nil) {}
            } else if case .fallo = conexion {
                let banco = estado.activas.first?.institucion ?? L.t("el banco", "the bank")
                BancoFranja(estilo: .error,
                            texto: fallosSeguidos >= 3
                                ? L.t("\(banco) tiene problemas; lo intentamos solos cada hora.",
                                      "\(banco) is having trouble; we’ll keep trying every hour.")
                                : L.t("No se pudo hablar con \(banco). Ves lo de \(BancoTextos.hace(estado.activas.first?.sincronizadaEn)).",
                                      "Couldn’t reach \(banco). You’re seeing \(BancoTextos.hace(estado.activas.first?.sincronizadaEn))."),
                            boton: L.t("Reintentar", "Retry")) {
                    Task { await actualizar() }
                }
            }
        }
    }

    private func actualizar() async {
        conexion = .actualizando
        do {
            try await BancoRepository.actualizar()
            conexion = .normal
            fallosSeguidos = 0
        } catch BancoRepository.Fallo.sinConexion {
            conexion = .sinInternet
        } catch {
            fallosSeguidos += 1
            conexion = .fallo(Date())
        }
        cargar()
    }

    // MARK: - La columna de la lista

    private var columnaLista: some View {
        List {
            Section {
                Text(explicacionLista)
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            switch lista {
            case .sinApuntar:
                ForEach(sinApuntar, id: \.id) { l in
                    fila(.linea(l.id)) { BancoFilaLinea(linea: l, etiquetaCuenta: etiquetaTarjeta(l)) }
                }
                if !pendientes.isEmpty {
                    Section(L.t("PENDIENTES EN EL BANCO", "PENDING AT THE BANK")) {
                        ForEach(pendientes, id: \.id) { l in
                            fila(.linea(l.id)) { BancoFilaLinea(linea: l, etiquetaCuenta: etiquetaTarjeta(l)) }
                        }
                    }
                }
                // F: el pago de la tarjeta no es gasto; va en su grupo con ⇄.
                let pagos = pagosTarjeta.filter { $0.monto > 0 && BancoRepository.cuenta($0.cuentaId)?.esTarjeta == true }
                if !pagos.isEmpty {
                    Section(L.t("PAGOS A LA TARJETA", "CARD PAYMENTS")) {
                        ForEach(pagos, id: \.id) { l in
                            fila(.linea(l.id)) {
                                BancoFilaLinea(linea: l, etiquetaCuenta: etiquetaTarjeta(l), esPagoTarjeta: true)
                            }
                        }
                    }
                }
            case .sinLlegar:
                ForEach(sinLlegar) { a in
                    fila(.apunte(a.id)) { BancoFilaApunte(apunte: a) }
                }
                Section {
                    Text(L.t("El efectivo no se busca sobre por sobre: se espera el depósito con la suma del corte.",
                             "Cash isn’t matched envelope by envelope: the deposit with the count’s total is what arrives."))
                        .font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            case .emparejados:
                ForEach(emparejados, id: \.id) { l in
                    fila(.linea(l.id)) { BancoFilaEmparejada(linea: l) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: true))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .safeAreaBar(edge: .top, spacing: 0) {
            selectorLista.padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)
        }
        .overlay {
            if listaVacia {
                ContentUnavailableView(L.t("Nada aquí", "Nothing here"), systemImage: "checkmark.circle",
                                       description: Text(explicacionLista))
            }
        }
        .onChange(of: lista) { elegida = primeraDeLaLista }
    }

    /// Una fila tocable, con la selección de la casa (`filaDeLista`) y no la
    /// de `List`, que pintaba la fila entera de verde.
    private func fila<C: View>(_ e: Eleccion, @ViewBuilder _ contenido: () -> C) -> some View {
        Button { elegida = e } label: { contenido().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .filaDeLista(seleccionada: elegida == e, columna: true)
    }

    private var listaVacia: Bool {
        switch lista {
        case .sinApuntar:  return sinApuntar.isEmpty && pendientes.isEmpty
        case .sinLlegar:   return sinLlegar.isEmpty
        case .emparejados: return emparejados.isEmpty
        }
    }

    private var explicacionLista: String {
        switch lista {
        case .sinApuntar:
            return L.t("En el banco y nada igual en Tamio.", "In the bank, and nothing like it in Tamio.")
        case .sinLlegar:
            return L.t("Apuntado en Tamio hace más de 7 días y el banco todavía no lo muestra.",
                       "Recorded in Tamio over 7 days ago and the bank doesn’t show it yet.")
        case .emparejados:
            return L.t("Punto lleno = lo emparejó Tamio; aro = una persona.",
                       "Filled dot = matched by Tamio; ring = matched by a person.")
        }
    }

    /// «VISA ••7702» en las líneas de tarjeta, con «Todas las cuentas». Si el
    /// filtro ya es la tarjeta, sobra (F).
    private func etiquetaTarjeta(_ l: BancoLineaFila) -> String? {
        guard filtro.cuentaId == nil, let c = BancoRepository.cuenta(l.cuentaId), c.esTarjeta else { return nil }
        return BancoTextos.etiquetaCorta(c)
    }

    private var selectorLista: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                chip(.sinApuntar, L.t("Sin apuntar", "Not in Tamio"), sinApuntar.count)
                chip(.sinLlegar, L.t("Sin llegar", "Not in bank"), sinLlegar.count)
                chip(.emparejados, L.t("Emparejados", "Matched"), nil)
            }
        }
    }

    @ViewBuilder
    private func chip(_ valor: Lista, _ nombre: String, _ n: Int?) -> some View {
        let etiqueta = HStack(spacing: 4) {
            Text(nombre).lineLimit(1).minimumScaleFactor(0.75)
            if let n, n > 0 { Text("\(n)").monospacedDigit().foregroundStyle(.secondary) }
        }
        .font(.subheadline.weight(lista == valor ? .semibold : .regular))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        if lista == valor {
            Button { lista = valor } label: { etiqueta }
                .buttonStyle(.glassProminent).tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { lista = valor } label: { etiqueta }
                .buttonStyle(.glass).tint(Color.primary)
        }
    }

    // MARK: - La columna del detalle

    @ViewBuilder
    private var columnaDetalle: some View {
        switch elegida {
        case .linea(let id)?:
            if let l = linea(id) {
                BancoDetalleLinea(linea: l, puedeEmparejar: puedeEmparejar, sinRed: sinRed,
                                  esSecretaria: permisos.rol == .secretaria,
                                  alTerminar: { cargar() },
                                  alSinRed: { conexion = .sinInternet })
                    .id(l.id)
            } else {
                vacioDetalle
            }
        case .apunte(let id)?:
            if let a = sinLlegar.first(where: { $0.id == id }) {
                BancoDetalleApunte(apunte: a) { abrirEnTamio(a) }
            } else {
                vacioDetalle
            }
        case nil:
            vacioDetalle
        }
    }

    private var vacioDetalle: some View {
        ContentUnavailableView(L.t("Elige una línea", "Pick a line"), systemImage: "building.columns")
    }

    /// «Sin llegar» no empareja: tocar abre el depósito o el movimiento.
    private func abrirEnTamio(_ a: BancoRepository.Apunte) {
        switch a.tipo {
        case .deposito:
            nav?.seccion = "depositos"
        case .movimiento:
            nav?.seccion = a.esGasto ? "gastos" : "ingresos"
        }
    }

    // MARK: - B · Todo cuadra

    @ViewBuilder
    private var todoCuadraVista: some View {
        let total = BancoRepository.emparejados(filtro).count
        let viejo = estado.pideLogin?.sincronizadaEn
        if total == 0 && pendientes.isEmpty {
            sinLineas
        } else {
            todoCuadraConLineas(total: total, viejo: viejo)
        }
    }

    /// **Un mes sin nada del banco no es «Todo cuadra».** Decía «Las 0 líneas
    /// del mes están en los libros» en agosto, en una iglesia cuyo banco trae
    /// desde el 1 de septiembre: cierto, pero no dice nada.
    private var sinLineas: some View {
        let desde = estado.activas.compactMap(\.historiaDesde).min()
        let antes = filtro.mes.map { mes in desde.map { mes < String($0.prefix(7)) } ?? false } ?? false
        return ContentUnavailableView {
            Label(L.t("Nada del banco", "Nothing from the bank"), systemImage: "tray")
        } description: {
            if antes, let desde {
                Text(L.t("El banco trae desde el \(Fechas.diaLegible(desde)): lo de antes ya está en su saldo.",
                         "The bank brings lines since \(Fechas.diaLegible(desde)): anything earlier is already in its balance."))
            } else {
                Text(L.t("No hay líneas del banco con estos filtros.", "No bank lines with these filters."))
            }
        }
    }

    private func todoCuadraConLineas(total: Int, viejo: String?) -> some View {
        ContentUnavailableView {
            Label(L.t("Todo cuadra", "All matched"), systemImage: "checkmark.seal")
                .foregroundStyle(Paleta.brand)
        } description: {
            if let viejo {
                Text(L.t("Hasta el \(Fechas.diaLegibleCorto(viejo)), las \(total) líneas están en los libros y todo lo apuntado llegó al banco.",
                         "Up to \(Fechas.diaLegibleCorto(viejo)), all \(total) lines are in the books and everything recorded reached the bank."))
            } else {
                Text(L.t("Las \(total) líneas \(filtro.mes == nil ? "" : "del mes ")están en los libros, y todo lo apuntado ya llegó al banco.",
                         "All \(total) lines \(filtro.mes == nil ? "" : "this month ")are in the books, and everything recorded reached the bank."))
            }
        } actions: {
            Button(L.t("Ver emparejados", "See matched")) { lista = .emparejados }
                .buttonStyle(.glass)
        }
    }

    // MARK: - H · Trayendo movimientos

    private func trayendoMovimientos(ancho: CGFloat) -> some View {
        let desde = estado.activas.compactMap(\.historiaDesde).min()
        let banco = estado.activas.first?.institucion ?? L.t("El banco", "The bank")
        return VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text(L.t("Trayendo movimientos…", "Bringing in transactions…")).font(.title3.weight(.semibold))
            Text(L.t("\(banco) está mandando las líneas desde el \(desde.map(Fechas.diaLegibleCorto) ?? "día 1"). Suele tardar menos de un minuto; puedes salir de aquí y te avisamos.",
                     "\(banco) is sending the lines since \(desde.map(Fechas.diaLegibleCorto) ?? "the 1st"). It usually takes under a minute; you can leave and we’ll let you know."))
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(estado.cuentasActivas, id: \.id) { c in
                    let n = BancoRepository.sinApuntar(.init(cuentaId: c.id, mes: nil)).asentadas.count
                        + BancoRepository.emparejados(.init(cuentaId: c.id, mes: nil)).count
                    Label(n > 0 ? "\(BancoTextos.nombre(c)) · " + L.plural(n, es: "línea", en: "line")
                                : BancoTextos.nombre(c),
                          systemImage: n > 0 ? "checkmark.circle.fill" : "circle.dotted")
                        .font(.subheadline)
                }
            }
            .padding(Esp.tarjeta)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(Esp.panel)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - iPhone · la bandeja (2a–2d, 6b)

extension BancoView {
    /// Una lista agrupada: arriba el aviso (6b), los filtros como cápsulas y
    /// el segmentado; debajo, las líneas en tarjetas. Tirar hacia abajo pide
    /// al banco lo nuevo.
    @ViewBuilder
    fileprivate var telefono: some View {
        if estado.trayendo {
            trayendoMovimientos(ancho: 390)
        } else {
            List {
                Section {
                    cabeceraTelefono
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if todoCuadra {
                    Section {
                        todoCuadraVista.frame(minHeight: 380)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    seccionesTelefono
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .refreshable { await actualizar() }
            .sheet(item: $hoja) { e in hojaTelefono(e) }
        }
    }

    private var cabeceraTelefono: some View {
        VStack(alignment: .leading, spacing: 12) {
            if hayFranja {
                franjas.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            HStack(spacing: 8) {
                menuCuenta
                menuMes
                Spacer(minLength: 0)
            }
            // 2d: con las dos listas vacías el segmentado solo estorba.
            if !todoCuadra {
                Picker(L.t("Lista", "List"), selection: $lista) {
                    Text(conCuenta(L.t("Sin apuntar", "Not in Tamio"), sinApuntar.count)).tag(Lista.sinApuntar)
                    Text(conCuenta(L.t("Sin llegar", "Not in bank"), sinLlegar.count)).tag(Lista.sinLlegar)
                    Text(L.t("Emparejados", "Matched")).tag(Lista.emparejados)
                }
                .pickerStyle(.segmented)
                // En Emparejados lo dice la leyenda de la sección (2c).
                if lista != .emparejados {
                    Text(explicacionLista).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
            }
        }
        // **Lejos de las esquinas de la fila.** La fila de la lista agrupada
        // recorta con su radio aunque su fondo sea transparente, y el texto
        // pegado a la esquina de abajo perdía la punta de la primera letra.
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private func conCuenta(_ nombre: String, _ n: Int) -> String { n > 0 ? "\(nombre) \(n)" : nombre }

    @ViewBuilder
    private var seccionesTelefono: some View {
        switch lista {
        case .sinApuntar:
            if !sinApuntar.isEmpty {
                Section {
                    ForEach(sinApuntar, id: \.id) { l in
                        filaTelefono(.linea(l.id)) { BancoFilaLinea(linea: l, etiquetaCuenta: etiquetaTarjeta(l)) }
                    }
                }
            }
            if !pendientes.isEmpty {
                Section(L.t("PENDIENTES EN EL BANCO", "PENDING AT THE BANK")) {
                    ForEach(pendientes, id: \.id) { l in
                        filaTelefono(.linea(l.id)) { BancoFilaLinea(linea: l, etiquetaCuenta: etiquetaTarjeta(l)) }
                    }
                }
            }
            let pagos = pagosTarjeta.filter { $0.monto > 0 && BancoRepository.cuenta($0.cuentaId)?.esTarjeta == true }
            if !pagos.isEmpty {
                Section(L.t("PAGOS A LA TARJETA", "CARD PAYMENTS")) {
                    ForEach(pagos, id: \.id) { l in
                        filaTelefono(.linea(l.id)) {
                            BancoFilaLinea(linea: l, etiquetaCuenta: etiquetaTarjeta(l), esPagoTarjeta: true)
                        }
                    }
                }
            }
        case .sinLlegar:
            Section {
                ForEach(sinLlegar) { a in
                    filaTelefono(.apunte(a.id)) { BancoFilaApunte(apunte: a) }
                }
            } footer: {
                Text(L.t("El efectivo no se busca sobre por sobre: se espera el depósito con la suma del corte.",
                         "Cash isn’t matched envelope by envelope: the deposit with the count’s total is what arrives."))
            }
        case .emparejados:
            Section {
                ForEach(emparejados, id: \.id) { l in
                    filaTelefono(.linea(l.id)) { BancoFilaEmparejada(linea: l) }
                        // 2c: deshacer también deslizando la fila.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if puedeEmparejar && !sinRed {
                                Button(L.t("Deshacer", "Undo")) { Task { await deshacerTelefono(l) } }
                                    .tint(.gray)
                            }
                        }
                }
            } header: {
                leyendaEmparejados
            }
        }
        if listaVacia {
            Section {
                ContentUnavailableView(L.t("Nada aquí", "Nothing here"), systemImage: "checkmark.circle")
            }
            .listRowBackground(Color.clear)
        }
    }

    /// «● Tamio · 31   ○ A mano · 4».
    private var leyendaEmparejados: some View {
        let auto = emparejados.filter { $0.emparejadoPor == "auto" }.count
        return HStack(spacing: 14) {
            Label("Tamio · \(auto)", systemImage: "circle.fill")
            Label(L.t("A mano · \(emparejados.count - auto)", "By hand · \(emparejados.count - auto)"), systemImage: "circle")
        }
        .labelStyle(LeyendaPunto())
        .font(.caption)
        .textCase(nil)
    }

    private func filaTelefono<C: View>(_ e: Eleccion, @ViewBuilder _ contenido: () -> C) -> some View {
        Button { hoja = e } label: { contenido().contentShape(Rectangle()) }
            .buttonStyle(.plain)
    }

    @ViewBuilder
    private func hojaTelefono(_ e: Eleccion) -> some View {
        switch e {
        case .linea(let id):
            if let l = linea(id) {
                HojaLineaBanco(linea: l, puedeEmparejar: puedeEmparejar, sinRed: sinRed,
                               esSecretaria: permisos.rol == .secretaria,
                               alTerminar: { hoja = nil; cargar() },
                               alSinRed: { hoja = nil; conexion = .sinInternet })
            }
        case .apunte(let id):
            if let a = sinLlegar.first(where: { $0.id == id }) {
                NavigationStack {
                    BancoDetalleApunte(apunte: a)
                        .navigationTitle(L.t("Sin llegar", "Not in bank"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button { hoja = nil } label: { Image(systemName: "xmark") }
                                    .accessibilityLabel(L.t("Cerrar", "Close"))
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    private func deshacerTelefono(_ l: BancoLineaFila) async {
        do {
            try await BancoRepository.deshacer(l)
        } catch BancoRepository.Fallo.sinConexion {
            conexion = .sinInternet
        } catch {}
        cargar()
    }
}

private struct LeyendaPunto: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 7)).foregroundStyle(Paleta.brand)
            configuration.title
        }
    }
}

// MARK: - Textos compartidos

enum BancoTextos {
    /// «Checking ••1234».
    static func nombre(_ c: BancoCuentaFila) -> String {
        c.mascara.isEmpty ? c.nombre : "\(c.nombre) ••\(c.mascara)"
    }

    /// «VISA ••7702», para la etiqueta de las líneas de tarjeta.
    static func etiquetaCorta(_ c: BancoCuentaFila) -> String {
        let primera = c.nombre.split(separator: " ").first.map(String.init) ?? c.nombre
        return c.mascara.isEmpty ? primera.uppercased() : "\(primera.uppercased()) ••\(c.mascara)"
    }

    /// «hace 2 h», desde un `timestamptz` del servidor.
    static func hace(_ iso: String?) -> String {
        guard let iso, let d = Fechas.desdeISO(iso) ?? Fechas.desdeTexto(iso) else {
            return L.t("hace un rato", "a while ago")
        }
        // El reloj del servidor va unos segundos por delante del aparato: recién
        // conectado decía «Actualizado dentro de 0 s». Lo del último minuto es
        // «ahora mismo», y nunca en futuro.
        let ahora = Date()
        if d > ahora.addingTimeInterval(-60) { return L.t("ahora mismo", "just now") }
        let f = RelativeDateTimeFormatter()
        f.locale = L.locale
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: ahora)
    }

    /// El día de un `timestamptz` del servidor (`sincronizada_en`,
    /// `creada_en`), en la zona del aparato. `Fechas.diaLegible` es para
    /// fechas de DÍA y lee en UTC a propósito: con un instante, conectar a las
    /// 8 PM de Houston decía «el 30 sept» un 29.
    static func dia(_ iso: String?, corto: Bool = false) -> String {
        guard let iso, let d = Fechas.desdeISO(iso) ?? Fechas.desdeTexto(iso) else { return iso ?? "" }
        let f = L.formateador(corto ? L.t("d MMM", "MMM d") : L.t("d MMM yyyy", "MMM d, yyyy"))
        f.timeZone = .current
        return f.string(from: d)
    }

    /// El título de una línea: el comercio si Plaid lo reconoce, si no el
    /// texto del banco. «Depósito» para una entrada sin comercio.
    static func titulo(_ l: BancoLineaFila) -> String {
        if !l.comercio.isEmpty { return l.comercio }
        // El pago de la tarjeta, visto desde la tarjeta: entra, pero no es un depósito.
        if l.emparejadoTipo == "linea" && l.monto > 0 { return L.t("Pago a la tarjeta", "Card payment") }
        if l.monto > 0 { return L.t("Depósito", "Deposit") }
        return l.nombre.capitalized
    }

    static func monto(_ c: Centavos) -> String {
        (c > 0 ? "+" : c < 0 ? "−" : "") + Money.fmt(abs(c))
    }

    /// «A mano · Iván García, 12 sep 18:40» o «Tamio».
    static func quien(_ l: BancoLineaFila) -> String {
        guard let por = l.emparejadoPor, por != "auto" else { return "Tamio" }
        guard let en = l.emparejadoEn, let d = Fechas.desdeISO(en) ?? Fechas.desdeTexto(en) else { return por }
        return "\(por), \(L.formateador(L.t("d MMM HH:mm", "MMM d HH:mm")).string(from: d))"
    }
}

// MARK: - Las filas

/// Una línea del banco en la lista: flecha de sentido, el nombre que reconoce
/// el banco arriba y el críptico debajo en monoespaciada (para cotejarlo con
/// el estado de cuenta), el monto y el día. Las pendientes, apagadas y con
/// círculo discontinuo.
struct BancoFilaLinea: View {
    let linea: BancoLineaFila
    var etiquetaCuenta: String? = nil
    var esPagoTarjeta = false

    var body: some View {
        HStack(spacing: 12) {
            BancoIcono(linea: linea, esPagoTarjeta: esPagoTarjeta)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(esPagoTarjeta ? L.t("Pago a la tarjeta", "Card payment") : BancoTextos.titulo(linea))
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let etiquetaCuenta {
                        Text(etiquetaCuenta).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                }
                Text(linea.pendiente ? L.t("Pendiente · aún no se asienta", "Pending · not posted yet") : linea.nombre)
                    .font(linea.pendiente ? .caption : .caption.monospaced())
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(BancoTextos.monto(linea.monto))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(linea.pendiente ? Color.secondary : linea.monto > 0 ? Paleta.brand : Color.primary)
                Text(Fechas.diaLegibleCorto(linea.fecha)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .opacity(linea.pendiente ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Un apunte de Tamio que no llega al banco (2b).
struct BancoFilaApunte: View {
    let apunte: BancoRepository.Apunte

    var body: some View {
        let dias = Calendar.current.dateComponents([.day], from: apunte.dia, to: Date()).day ?? 0
        let cheque = Catalogos.clave(deMetodo: apunte.metodo) == .cheque
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(apunte.titulo).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(L.t("Hace \(dias) días · \(cheque ? "sin cobrar" : "sigue sin llegar")",
                         "\(dias) days ago · \(cheque ? "not cashed" : "still not in bank")"))
                    .font(.caption).foregroundStyle(Paleta.aviso)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(BancoTextos.monto(apunte.monto)).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(apunte.detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Una línea emparejada (2c): con quién, y si lo hizo Tamio (punto lleno) o
/// una persona (aro, con su nombre).
struct BancoFilaEmparejada: View {
    let linea: BancoLineaFila

    var body: some View {
        let pareja = BancoRepository.pareja(de: linea)
        let auto = linea.emparejadoPor == "auto"
        HStack(spacing: 12) {
            Image(systemName: auto ? "circle.fill" : "circle")
                .font(.system(size: 9)).foregroundStyle(Paleta.brand)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(BancoTextos.titulo(linea)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Group {
                    if linea.ignorado {
                        Text(L.t("No es de los libros", "Not in the books") + " · " + BancoTextos.quien(linea))
                    } else if linea.emparejadoTipo == "linea" {
                        Text(L.t("Pago a la tarjeta · no es de los libros", "Card payment · not in the books"))
                    } else {
                        Text("↔ " + (pareja?.titulo ?? L.t("Apunte de Tamio", "Tamio record")) + " · " + BancoTextos.quien(linea))
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(BancoTextos.monto(linea.monto))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(linea.ignorado ? Color.secondary : linea.monto > 0 ? Paleta.brand : Color.primary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Las franjas

struct BancoFranja: View {
    enum Estilo { case naranja, gris, error }
    let estilo: Estilo
    let texto: String
    let boton: String?
    let accion: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if estilo == .error {
                Circle().fill(Paleta.negativo).frame(width: 8, height: 8)
            } else if estilo == .naranja {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.aviso)
            } else {
                Image(systemName: "wifi.slash").foregroundStyle(.secondary)
            }
            Text(texto).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let boton {
                Button(boton, action: accion)
                    .buttonStyle(.glassProminent)
                    .tint(estilo == .naranja ? Paleta.aviso : Paleta.brand)
            }
        }
        .padding(.horizontal, Esp.pantalla).padding(.vertical, 10)
        .background(fondo)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var fondo: Color {
        switch estilo {
        case .naranja: return Paleta.avisoFill
        case .gris:    return Color(.tertiarySystemFill)
        case .error:   return Color(.secondarySystemGroupedBackground)
        }
    }
}

/// **La franja solo cuando hay franja.** Un `safeAreaInset` puesto siempre,
/// aunque vacío, envolvía la pantalla y el título grande dejaba de dibujarse.
private struct ConFranjas<F: View>: ViewModifier {
    let hay: Bool
    @ViewBuilder let franjas: () -> F
    func body(content: Content) -> some View {
        if hay {
            content.safeAreaInset(edge: .top, spacing: 0) { franjas() }
        } else {
            content
        }
    }
}

/// **El icono de una línea**: el logo del comercio si Plaid lo reconoce; si
/// no, el icono de Tamio para su categoría; si tampoco, la flecha de entra o
/// sale. El pago de la tarjeta lleva ⇄ y la pendiente, el círculo discontinuo.
///
/// El logo baja de Plaid y se guarda en la caché de URLs del sistema: sin red
/// y sin caché, se ve el icono de la categoría, que no necesita red.
struct BancoIcono: View {
    let linea: BancoLineaFila
    var esPagoTarjeta = false
    var tamano: CGFloat = 28

    var body: some View {
        Group {
            if !esPagoTarjeta, !linea.pendiente, let texto = linea.logoUrl, let url = URL(string: texto) {
                AsyncImage(url: url) { fase in
                    if let imagen = fase.image {
                        imagen.resizable().scaledToFill()
                    } else {
                        simbolo
                    }
                }
                .frame(width: tamano, height: tamano)
                .clipShape(Circle())
            } else {
                simbolo
            }
        }
        .accessibilityHidden(true)
    }

    private var simbolo: some View {
        let categoria = BancoCategoria.info(linea.categoria)
        let nombre = esPagoTarjeta ? "arrow.left.arrow.right"
            : linea.pendiente ? "circle.dashed"
            : categoria?.simbolo ?? (linea.monto > 0 ? "arrow.down" : "arrow.up")
        return Image(systemName: nombre)
            .font(.system(size: tamano * 0.5, weight: .semibold))
            .foregroundStyle(esPagoTarjeta || linea.pendiente ? Color.secondary
                             : linea.monto > 0 ? Paleta.brand : Color.primary)
            .frame(width: tamano, height: tamano)
            .background(Color(.tertiarySystemFill), in: Circle())
    }
}
