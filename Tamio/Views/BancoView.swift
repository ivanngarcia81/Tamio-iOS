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
    /// iPad: el «Parecido · Folio 83» de cada fila de Sin apuntar (solo el
    /// claro: mismo monto, ±3 días).
    @State private var parecidos: [String: BancoRepository.Candidato] = [:]
    @State private var elegida: Eleccion?
    /// iPad estrecho (Split View, iPad mini con la barra lateral): la ficha
    /// empujada encima de la lista. **Va aparte de `elegida`**, como `abierto`
    /// en Por revisar: `elegida` se pone sola en la primera línea para que la
    /// columna de detalle no salga vacía, y con un solo estado esa elección
    /// automática empujaba la ficha: se entraba al Banco directo a una línea y
    /// cada chip empujaba otra. Esta solo la pone el toque.
    @State private var empujada: Eleccion?
    /// iPhone: la línea o el apunte abiertos en su hoja (3a).
    @State private var hoja: Eleccion?
    /// La conciliación impresa de «Emparejados», ya repartida en páginas.
    @State private var conciliacion: ConciliacionEnPDF?
    @State private var verAjustesBanco = false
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
    /// Por qué no se deshizo una pareja desde la tarjeta del teléfono. La
    /// ficha de la línea lo dice en su sección; la tarjeta no tiene dónde.
    @State private var falloDeshacer: String?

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
        // **En iPad, título grande EN la barra, no debajo.** Con `.large` y la
        // barra lateral abierta la barra nacía recogida (54 pt en vez de 106)
        // y el título se quedaba invisible: no se veía «Banco» ni «KeyBank ·
        // actualizado hace…», la única forma de saber cuándo se actualizó.
        // Ocultando la barra lateral sí salía. Visto en el simulador el 12-oct.
        .toolbarTitleDisplayMode(esTelefono ? .inline : .inlineLarge)
        .toolbar { if esTelefono { barraTelefono } else { barra } }
        .navigationDestination(isPresented: $verAjustesBanco) {
            SeccionBanco()
                .navigationTitle(L.t("Banco", "Bank"))
                .navigationBarTitleDisplayMode(.inline)
        }
        .task { cargar() }
        .sincronizable { cargar() }
        .recargaAlSincronizar { cargar() }
        .onAppear { tomarDestino() }
        .onChange(of: nav?.bancoDestino) { _, _ in tomarDestino() }
        .sheet(item: $conciliacion) { c in
            DocumentoPDFSheet(titulo: L.t("Conciliación bancaria", "Bank reconciliation"),
                              nombreArchivo: ConciliacionHojaPDF.nombreArchivo(c.hoja.filtro)) {
                c.hoja
            }
        }
    }

    /// **Lo emparejado, en papel** (Iván, 13-oct): con la cuenta y el mes de
    /// arriba, lo mismo que enseña la lista. Imprimir está en Compartir.
    @ViewBuilder
    private var botonConciliacion: some View {
        if lista == .emparejados && !emparejados.isEmpty && !estado.trayendo {
            Button {
                conciliacion = ConciliacionEnPDF(hoja: ConciliacionHojaPDF(filtro: filtro))
            } label: {
                Label(L.t("Conciliación en PDF", "Reconciliation PDF"), systemImage: "printer")
            }
        }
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
                    .navigationDestination(item: $empujada) { e in
                        detalle(de: e)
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
        if !esTelefono { parecidos = BancoRepository.parecidosClaros(sinApuntar) }
        // Lo elegido puede haberse ido de la lista (se emparejó): se suelta.
        if case .linea(let id)? = elegida, linea(id) == nil { elegida = nil }
        if case .apunte(let id)? = elegida, !sinLlegar.contains(where: { $0.id == id }) { elegida = nil }
        if elegida == nil { elegida = primeraDeLaLista }
        // La empujada se quita sola si su línea se fue (se emparejó): se
        // vuelve a la lista y no a «Elige una línea».
        if let e = empujada, !sigue(e) { empujada = nil }
    }

    private func sigue(_ e: Eleccion) -> Bool {
        switch e {
        case .linea(let id): return linea(id) != nil
        case .apunte(let id): return sinLlegar.contains { $0.id == id }
        }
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
        if lista == .emparejados && !emparejados.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { botonConciliacion }
        }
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

    /// iPhone: **un solo ⋯ con la conciliación y los ajustes** (Iván, 13-oct).
    /// Con la impresora y el engrane a la derecha y solo el volver a la
    /// izquierda, el sistema ya no podía centrar «Banco» con su subtítulo: lo
    /// arrimaba a la izquierda y saltaba al cambiar de pestaña. Ajustes es el
    /// atajo a Ajustes › Banco (Iván, 30-sep), para no salir de Tesorería.
    @ToolbarContentBuilder
    private var barraTelefono: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                // La conciliación es de lo emparejado con la cuenta y el mes de
                // arriba, se esté en la pestaña que se esté.
                Section {
                    Button { imprimirConciliacion() } label: {
                        Label(L.t("Imprimir conciliación", "Print reconciliation"), systemImage: "printer")
                    }
                    Button {
                        conciliacion = ConciliacionEnPDF(hoja: ConciliacionHojaPDF(filtro: filtro))
                    } label: {
                        Label(L.t("Conciliación en PDF", "Reconciliation PDF"), systemImage: "doc.richtext")
                    }
                }
                .disabled(emparejados.isEmpty || estado.trayendo)
                Section {
                    Button { verAjustesBanco = true } label: {
                        Label(L.t("Ajustes del banco", "Bank settings"), systemImage: "gearshape")
                    }
                }
            } label: {
                Label(L.t("Más", "More"), systemImage: "ellipsis")
            }
        }
    }

    /// Directo a la hoja de impresión, sin pasar por la previa: el PDF es el
    /// mismo que el de «Conciliación en PDF».
    private func imprimirConciliacion() {
        let hoja = ConciliacionHojaPDF(filtro: filtro)
        guard let url = PDFExport.render(hoja, nombre: ConciliacionHojaPDF.nombreArchivo(filtro)) else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = L.t("Conciliación bancaria", "Bank reconciliation")
        info.outputType = .general
        let pc = UIPrintInteractionController.shared
        pc.printInfo = info
        pc.printingItem = url
        pc.present(animated: true)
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
                Section { filas(sinApuntar.map { .linea($0.id) }) { i in filaLinea(sinApuntar[i]) } }
                if !pendientes.isEmpty {
                    Section(L.t("PENDIENTES EN EL BANCO", "PENDING AT THE BANK")) {
                        filas(pendientes.map { .linea($0.id) }) { i in filaLinea(pendientes[i]).opacity(0.6) }
                    }
                }
                // F: el pago de la tarjeta no es gasto; va en su grupo con ⇄.
                let pagos = pagosTarjeta.filter { $0.monto > 0 && BancoRepository.cuenta($0.cuentaId)?.esTarjeta == true }
                if !pagos.isEmpty {
                    Section(L.t("PAGOS A LA TARJETA", "CARD PAYMENTS")) {
                        filas(pagos.map { .linea($0.id) }) { i in filaLinea(pagos[i], esPagoTarjeta: true) }
                    }
                }
            case .sinLlegar:
                Section { filas(sinLlegar.map { .apunte($0.id) }) { i in filaApunte(sinLlegar[i]) } }
                Section {
                    Text(L.t("El efectivo no se busca sobre por sobre: se espera el depósito con la suma del corte.",
                             "Cash isn’t matched envelope by envelope: the deposit with the count’s total is what arrives."))
                        .font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            case .emparejados:
                Section { filas(emparejados.map { .linea($0.id) }) { i in filaEmparejada(emparejados[i]) } }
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
            // Sin descripción: la explicación de la lista ya está arriba, en
            // su primera fila, y aquí salía repetida (como el iPhone, solo
            // «Nada aquí»).
            if listaVacia {
                ContentUnavailableView(L.t("Nada aquí", "Nothing here"), systemImage: "checkmark.circle")
            }
        }
        .onChange(of: lista) { elegida = primeraDeLaLista }
    }

    /// **Las filas del iPad, en un panel como Ingresos y Gastos** (handoff
    /// 4e): la de vuelos, con la selección de la casa y no la de `List`, que
    /// pintaba la fila entera de verde.
    private func filas<C: View>(_ elecciones: [Eleccion], @ViewBuilder _ contenido: @escaping (Int) -> C) -> some View {
        ForEach(Array(elecciones.enumerated()), id: \.element) { i, e in
            let sel = elegida == e
            let anteriorSel = i > 0 && elegida == elecciones[i - 1]
            Button { elegida = e; empujada = e } label: { contenido(i).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .filaDePanel(primera: i == 0, ultima: i == elecciones.count - 1,
                             raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
        }
    }

    /// El día grande de la fila: «8 / JUE», o «HOY».
    private func diaDeFila(_ d: Date?) -> (grande: String, rotulo: String) {
        guard let d else { return ("—", "") }
        if Calendar.current.isDateInToday(d) { return (String(Calendar.current.component(.day, from: d)), L.t("HOY", "TODAY")) }
        let semana = L.formateador("EEE").string(from: d).replacingOccurrences(of: ".", with: "")
        return (String(Calendar.current.component(.day, from: d)), semana.uppercased())
    }

    /// «Smart Checking ••3610»: el nombre de la cuenta sin el del banco, que ya
    /// está en el subtítulo.
    private func cuentaDeFila(_ l: BancoLineaFila) -> String {
        guard let c = BancoRepository.cuenta(l.cuentaId) else { return "" }
        let banco = estado.conexiones.first { $0.id == c.conexionId }?.institucion ?? ""
        let palabra = banco.split(separator: " ").first.map { String($0) + " " } ?? ""
        let nombre = !palabra.isEmpty && c.nombre.hasPrefix(palabra) ? String(c.nombre.dropFirst(palabra.count)) : c.nombre
        return c.mascara.isEmpty ? nombre : "\(nombre) ••\(c.mascara)"
    }

    private func montoDeFila(_ monto: Centavos, color: Color) -> DatoFila {
        DatoFila(simbolo: monto > 0 ? "arrow.down.left" : "arrow.up.right", texto: BancoTextos.monto(monto),
                 colorTexto: color, fondo: color, tintaIcono: Paleta.sobreRelleno)
    }

    /// Sin apuntar: la cuenta arriba y, si hay un apunte igual, su folio en verde.
    private func filaLinea(_ l: BancoLineaFila, esPagoTarjeta: Bool = false) -> some View {
        let (grande, rotulo) = diaDeFila(Fechas.diaDeCalendario(l.fecha))
        let categoria = BancoCategoria.info(l.categoria)
        var estados: [EstadoFila] = []
        if l.pendiente {
            estados = [EstadoFila(texto: L.t("Pendiente", "Pending"), color: .secondary)]
        } else if let p = parecidos[l.id] {
            let folio = p.apunte.folio.isEmpty ? p.apunte.titulo : "Folio " + p.apunte.folio.drop { $0 != "-" }.dropFirst()
            estados = [EstadoFila(prefijo: L.t("Parecido", "Similar"), texto: folio, color: Paleta.brand)]
        }
        return FilaVuelo(
            grande: grande, rotuloGrande: rotulo,
            simboloArriba: "building.columns", arriba: cuentaDeFila(l), estados: estados,
            titulo: esPagoTarjeta ? L.t("Pago a la tarjeta", "Card payment") : BancoTextos.titulo(l),
            dato1: montoDeFila(l.monto, color: esPagoTarjeta ? Paleta.traspaso : BancoTextos.color(de: l)),
            dato2: categoria.map { DatoFila(simbolo: $0.simbolo, texto: $0.nombre) },
            icono: AnyView(BancoIcono(linea: l, esPagoTarjeta: esPagoTarjeta, tamano: 28)))
    }

    /// Sin llegar: lo de Tamio que el banco no enseña, con los días que lleva.
    private func filaApunte(_ a: BancoRepository.Apunte) -> some View {
        let (grande, rotulo) = diaDeFila(a.dia)
        let dias = Calendar.current.dateComponents([.day], from: a.dia, to: Date()).day ?? 0
        let cheque = Catalogos.clave(deMetodo: a.metodo) == .cheque
        return FilaVuelo(
            grande: grande, rotuloGrande: rotulo,
            simboloArriba: a.tipo == .deposito ? "building.columns" : "number",
            arriba: a.tipo == .deposito ? L.t("Depósito", "Deposit") : (a.folio.isEmpty ? L.t("Sin folio", "No number") : "Folio " + a.folio.drop { $0 != "-" }.dropFirst()),
            estados: [EstadoFila(prefijo: L.t("Hace \(dias) días", "\(dias) days"),
                                 texto: cheque ? L.t("sin cobrar", "not cashed") : L.t("sin llegar", "not in bank"),
                                 color: Paleta.aviso)],
            titulo: a.titulo,
            dato1: montoDeFila(a.monto, color: BancoTextos.color(a.monto)),
            dato2: a.metodo.isEmpty ? nil : DatoFila(simbolo: SimboloMetodo.de(a.metodo), texto: Catalogos.etiquetaDeMetodo(a.metodo)),
            icono: AnyView(BancoIconoApunte(apunte: a)))
    }

    /// Emparejados: arriba quién emparejó o lo que pide atención (la
    /// diferencia, lo que no es de los libros); abajo con qué se emparejó.
    private func filaEmparejada(_ l: BancoLineaFila) -> some View {
        let (grande, rotulo) = diaDeFila(Fechas.diaDeCalendario(l.fecha))
        let pareja = BancoRepository.pareja(de: l)
        let esPago = l.emparejadoTipo == "linea"
        let dif = pareja.map { abs($0.monto) - abs(l.monto) } ?? 0
        let estado: EstadoFila
        if l.ignorado {
            estado = EstadoFila(texto: L.t("No es de los libros", "Not in the books"), color: Paleta.traspaso)
        } else if esPago {
            estado = EstadoFila(texto: L.t("Pago a la tarjeta", "Card payment"), color: Paleta.traspaso)
        } else if dif != 0 {
            estado = EstadoFila(prefijo: L.t("Diferencia", "Difference"), texto: Money.fmt(abs(dif)), color: Paleta.aviso)
        } else if l.emparejadoPor == "auto" {
            estado = EstadoFila(prefijo: L.t("Emparejó", "Matched by"), texto: "Tamio", color: Paleta.brand)
        } else {
            let por = l.emparejadoPor ?? ""
            let nombre = (por.contains("@") ? String(por.prefix { $0 != "@" && $0 != "+" }) : por)
                .split(separator: " ").first.map(String.init) ?? por
            estado = EstadoFila(prefijo: L.t("A mano", "By hand"), texto: nombre, color: .primary)
        }
        let con: DatoFila? = {
            if l.ignorado || esPago { return DatoFila(simbolo: "arrow.left.arrow.right", texto: L.t("Traspaso", "Transfer")) }
            guard let pareja else { return nil }
            let folio = pareja.folio.isEmpty ? "" : "Folio " + pareja.folio.drop { $0 != "-" }.dropFirst() + " · "
            return DatoFila(simbolo: "link", texto: folio + pareja.titulo)
        }()
        return FilaVuelo(
            grande: grande, rotuloGrande: rotulo,
            simboloArriba: "building.columns", arriba: cuentaDeFila(l), estados: [estado],
            titulo: BancoTextos.titulo(l),
            dato1: montoDeFila(l.monto, color: BancoTextos.color(de: l)),
            dato2: con,
            icono: AnyView(BancoIcono(linea: l, esPagoTarjeta: esPago, tamano: 28)))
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
            return L.t("En el banco y sin emparejar.", "In the bank, not matched yet.")
        case .sinLlegar:
            return L.t("Apuntado en Tamio hace más de 7 días y el banco todavía no lo muestra.",
                       "Recorded in Tamio over 7 days ago and the bank doesn’t show it yet.")
        case .emparejados:
            return L.t("En el banco y en los libros. Arriba, quién los emparejó.",
                       "In the bank and in the books. Top right: who matched them.")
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
            RepartoPorTexto(espacio: Esp.hueco) {
                chip(.sinApuntar, L.t("Sin apuntar", "Not in Tamio"), sinApuntar.count)
                chip(.sinLlegar, L.t("Sin llegar", "Not in bank"), sinLlegar.count)
                chip(.emparejados, L.t("Emparejados", "Matched"), nil)
            }
        }
    }

    @ViewBuilder
    private func chip(_ valor: Lista, _ nombre: String, _ n: Int?) -> some View {
        // Un solo `Text`: si la letra grande obliga a encoger, nombre y número
        // encogen juntos (separados, el «33» quedaba grande y el chip más alto).
        let cuenta = (n ?? 0) > 0 ? Text(" \(n ?? 0)").monospacedDigit().foregroundStyle(.secondary) : Text("")
        let etiqueta = (Text(nombre) + cuenta)
        .lineLimit(1).minimumScaleFactor(0.75)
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

    private var columnaDetalle: some View { detalle(de: elegida) }

    @ViewBuilder
    private func detalle(de eleccion: Eleccion?) -> some View {
        switch eleccion {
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
            .alert(L.t("No se deshizo la pareja", "The match wasn’t undone"),
                   isPresented: Binding(get: { falloDeshacer != nil }, set: { if !$0 { falloDeshacer = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(falloDeshacer ?? "")
            }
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
            .topeDeControl()
            // 2d: con las dos listas vacías el segmentado solo estorba.
            if !todoCuadra {
                segmentadoTelefono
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

    /// **La cápsula de Depósitos, no el `Picker(.segmented)` del sistema**
    /// (22-oct). El de UIKit no crece con la letra: con «Muy grande» seguía
    /// diminuto bajo los menús, que sí crecían. El número solo si hay algo,
    /// como antes.
    private var segmentadoTelefono: some View {
        HStack(spacing: 0) {
            segmento(.sinApuntar, L.t("Sin apuntar", "Not in Tamio"), sinApuntar.count)
            segmento(.sinLlegar, L.t("Sin llegar", "Not in bank"), sinLlegar.count)
            segmento(.emparejados, L.t("Emparejados", "Matched"), 0)
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
        .topeDeControl()
    }

    private func segmento(_ valor: Lista, _ nombre: String, _ n: Int) -> some View {
        let activa = lista == valor
        return Button { lista = valor } label: {
            HStack(spacing: 4) {
                Text(nombre).fontWeight(.semibold)
                if n > 0 {
                    Text("\(n)").fontWeight(.medium).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background {
                if activa {
                    Capsule().fill(Paleta.superficieFila)
                        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activa ? .isSelected : [])
    }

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
            // **Una tarjeta por pareja** (Iván, 13-oct): el banco arriba y lo
            // de Tamio en la franja. En una fila, el lado de Tamio era un
            // renglón cortado que casi nunca se leía entero.
            Section {
                ForEach(emparejados, id: \.id) { l in
                    let deshacer = puedeEmparejar && !sinRed
                    BancoTarjetaEmparejada(linea: l, puedeDeshacer: deshacer,
                                           detalle: { hoja = .linea(l.id) },
                                           deshacer: { Task { await deshacerTelefono(l) } })
                        .contentShape(Rectangle())
                        .onTapGesture { hoja = .linea(l.id) }
                        // 2c: deshacer también deslizando la tarjeta.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if deshacer {
                                Button(L.t("Deshacer", "Undo")) { Task { await deshacerTelefono(l) } }
                                    .tint(.gray)
                            }
                        }
                        .tarjetaDeLista()
                }
            } header: {
                leyendaEmparejados
            }
            // La lista agrupada mete su propio margen a los lados; sin
            // quitarlo, la tarjeta quedaba más estrecha que en Movimientos.
            .listSectionMargins(.horizontal, 0)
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
        } catch {
            // Antes se callaba: con la suscripción en solo lectura o sin
            // permiso, el ⋯ › Deshacer no hacía nada y no decía por qué.
            falloDeshacer = error.localizedDescription
        }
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

/// Los chips de lista del iPad. A partes iguales, «Not in Tamio 33» no cabía
/// en su tercio de la columna de 400 y el `minimumScaleFactor` lo encogía
/// mientras «Matched» tenía hueco de sobra. Si caben iguales, van iguales; si
/// no, cada uno toma lo que pide su texto y lo que sobra se reparte. Solo si
/// ni así caben (letra grande) se recortan en proporción y encoge la letra.
/// Es un `Layout` y no un ancho medido en `@State`: nada se vuelve a pintar.
private struct RepartoPorTexto: Layout {
    var espacio: CGFloat

    private func anchos(_ subvistas: Subviews, _ total: CGFloat?) -> [CGFloat] {
        let ideales = subvistas.map { $0.sizeThatFits(.unspecified).width }
        guard let total, !ideales.isEmpty else { return ideales }
        let n = CGFloat(ideales.count)
        let libre = max(total - espacio * (n - 1), 0)
        let suma = ideales.reduce(0, +)
        if (ideales.max() ?? 0) * n <= libre { return ideales.map { _ in libre / n } }
        if suma <= libre { return ideales.map { $0 + (libre - suma) / n } }
        return ideales.map { suma > 0 ? $0 * libre / suma : 0 }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = anchos(subviews, proposal.width)
        let alto = zip(subviews, w).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        let ancho = proposal.width ?? (w.reduce(0, +) + espacio * CGFloat(max(w.count - 1, 0)))
        return CGSize(width: ancho, height: alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (s, ancho) in zip(subviews, anchos(subviews, bounds.width)) {
            s.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                    proposal: ProposedViewSize(width: ancho, height: bounds.height))
            x += ancho + espacio
        }
    }
}

// MARK: - Textos compartidos

// `BancoTextos` vive en `BancoRepository.swift`: lo usa también la Mac.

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
        // Con letra de accesibilidad el monto y el día bajan de renglón: en
        // fila el nombre se quedaba en «Zell…» (AX3, 17-oct).
        FilaConCola(minimo: 6) {
            HStack(spacing: 12) {
                BancoIcono(linea: linea, esPagoTarjeta: esPagoTarjeta)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(esPagoTarjeta ? L.t("Pago a la tarjeta", "Card payment") : BancoTextos.titulo(linea))
                            .font(.subheadline.weight(.semibold)).renglones(ax: 2)
                        // La etiqueta nunca se parte en dos renglones (se montaba sobre
                        // el título con «IGLESIA ••1411»): cede el título, con «…».
                        // En azul, el de Banco, para que la tarjeta se distinga del texto.
                        if let etiquetaCuenta {
                            Text(etiquetaCuenta).font(.caption2.weight(.semibold)).foregroundStyle(Paleta.bancoTarjeta)
                                .lineLimit(1).fixedSize()
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Paleta.bancoTarjeta.opacity(0.12), in: Capsule())
                        }
                    }
                    if linea.pendiente {
                        Text(L.t("Pendiente · aún no se asienta", "Pending · not posted yet"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else if esPagoTarjeta || !BancoTextos.repiteTitulo(linea) {
                        Text(linea.nombre).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        } cola: {
            VStack(alignment: .trailing, spacing: 2) {
                // Lo que sale en rojo y lo que entra en verde, como en la Mac
                // (Iván, 1-oct: se distingue de un vistazo).
                Text(BancoTextos.monto(linea.monto))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(linea.pendiente ? Color.secondary : BancoTextos.color(linea.monto))
                Text(Fechas.diaLegibleCorto(linea.fecha)).font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize()
        }
        .padding(.vertical, 6)
        .opacity(linea.pendiente ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

extension BancoTextos {
    /// El color de un monto: rojo lo que sale, verde lo que entra, como en la
    /// Mac. Cero, el de siempre.
    static func color(_ c: Centavos) -> Color {
        c > 0 ? Paleta.brand : c < 0 ? Paleta.negativo : Color.primary
    }
}

/// Un apunte de Tamio que no llega al banco (2b).
struct BancoFilaApunte: View {
    let apunte: BancoRepository.Apunte

    var body: some View {
        let dias = Calendar.current.dateComponents([.day], from: apunte.dia, to: Date()).day ?? 0
        let cheque = Catalogos.clave(deMetodo: apunte.metodo) == .cheque
        FilaConCola(minimo: 6) {
            HStack(spacing: 12) {
                BancoIconoApunte(apunte: apunte)
                VStack(alignment: .leading, spacing: 2) {
                    Text(apunte.titulo).font(.subheadline.weight(.semibold)).renglones(ax: 2)
                    Text(L.t("Hace \(dias) días · \(cheque ? "sin cobrar" : "sigue sin llegar")",
                             "\(dias) days ago · \(cheque ? "not cashed" : "still not in bank")"))
                        .font(.caption).foregroundStyle(Paleta.aviso)
                }
            }
        } cola: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(BancoTextos.monto(apunte.monto)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(BancoTextos.color(apunte.monto))
                Text(apunte.detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// **La pareja del banco en tarjeta** (teléfono, Emparejados): arriba lo que
/// dice el banco con su logo de Plaid, abajo con qué se emparejó en Tamio.
/// Verde si cuadra al centavo, naranja si no, azul si no es de los libros.
struct BancoTarjetaEmparejada: View {
    let linea: BancoLineaFila
    let puedeDeshacer: Bool
    let detalle: () -> Void
    let deshacer: () -> Void

    var body: some View {
        let pareja = BancoRepository.pareja(de: linea)
        let esPago = linea.emparejadoTipo == "linea"
        let dif = pareja.map { abs($0.monto) - abs(linea.monto) } ?? 0
        TarjetaLista(cabecera: fecha,
                     capsulas: [capsula(esPago: esPago, dif: dif)],
                     icono: IconoBancoTarjeta(linea: linea, esPago: esPago),
                     titulo: BancoTextos.titulo(linea),
                     // La máscara primero: con la cifra al lado el renglón se
                     // corta, y lo que distingue dos cuentas es «••3610».
                     detalle: BancoRepository.cuenta(linea.cuentaId).map { c in
                         c.mascara.isEmpty ? c.nombre : "••\(c.mascara) · \(c.nombre)"
                     },
                     cifra: BancoTextos.monto(linea.monto),
                     colorCifra: BancoTextos.color(de: linea),
                     franja: franja(pareja, esPago: esPago, dif: dif),
                     tono: linea.ignorado || esPago ? .azul : dif != 0 ? .aviso : .verde,
                     renglonesTitulo: 2) {
            Button(L.t("Ver detalle", "View details"), systemImage: "info.circle", action: detalle)
            if puedeDeshacer {
                Button(L.t("Deshacer", "Undo"), systemImage: "arrow.uturn.backward", action: deshacer)
            }
        }
    }

    /// «Mié, 7 oct»; con el año si no es el de ahora.
    private var fecha: String {
        guard let d = Fechas.diaDeCalendario(linea.fecha) else { return linea.fecha }
        let esteAnio = Calendar.current.component(.year, from: d) == Calendar.current.component(.year, from: Date())
        let formato = esteAnio ? L.t("EEE, d MMM", "EEE, MMM d") : L.t("EEE, d MMM yyyy", "EEE, MMM d, yyyy")
        let s = L.formateador(formato).string(from: d).replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// El nombre de pila de quien emparejó, o «Tamio».
    private var quien: String {
        guard let por = linea.emparejadoPor, por != "auto" else { return "Tamio" }
        let base = por.contains("@") ? String(por.prefix { $0 != "@" && $0 != "+" }) : por
        return base.split(separator: " ").first.map(String.init) ?? base
    }

    /// Lo que manda va en la cápsula: no es de los libros, la diferencia, y si
    /// no hay nada de eso, quién emparejó.
    private func capsula(esPago: Bool, dif: Centavos) -> CapsulaTarjeta {
        if linea.ignorado { return .init(texto: L.t("No es de los libros", "Not in the books"), color: Paleta.traspaso) }
        if esPago { return .init(texto: L.t("Pago a la tarjeta", "Card payment"), color: Paleta.traspaso) }
        if dif != 0 {
            return .init(texto: L.t("Diferencia \(Money.fmt(abs(dif)))", "Difference \(Money.fmt(abs(dif)))"),
                         color: Paleta.aviso)
        }
        if linea.emparejadoPor == "auto" { return .init(texto: "Tamio", color: Paleta.brand) }
        return .init(texto: L.t("A mano · \(quien)", "By hand · \(quien)"), color: CapsulaTarjeta.grisTerminal)
    }

    private func franja(_ p: BancoRepository.Apunte?, esPago: Bool, dif: Centavos) -> [DatoFranja] {
        let cuando = linea.emparejadoEn.map { BancoTextos.dia($0, corto: true) } ?? "—"
        if linea.ignorado {
            return [.init(rotulo: L.t("Tipo", "Type"), valor: L.t("Traspaso", "Transfer")),
                    .init(rotulo: L.t("Marcó", "Marked by"), valor: quien),
                    .init(rotulo: L.t("Fecha", "Date"), valor: cuando)]
        }
        if esPago {
            let otra = BancoRepository.otraLinea(de: linea)
            let cuenta = otra.flatMap { BancoRepository.cuenta($0.cuentaId) }
            // Solo la máscara: «Key Online Savings ••8564» no cabía en un
            // tercio de franja y partía el monto de al lado en dos renglones.
            return [.init(rotulo: cuenta?.esTarjeta == true ? L.t("Tarjeta", "Card") : L.t("Cuenta", "Account"),
                          valor: cuenta.map { $0.mascara.isEmpty ? $0.nombre : "••\($0.mascara)" } ?? "—"),
                    .init(rotulo: L.t("Allí", "There"), valor: otra.map { BancoTextos.monto($0.monto) } ?? "—"),
                    .init(rotulo: L.t("Emparejó", "Matched by"), valor: quien)]
        }
        guard let p else {
            // El apunte se borró o aún no bajó a este aparato.
            return [.init(rotulo: L.t("En Tamio", "In Tamio"), valor: "—"),
                    .init(rotulo: L.t("Emparejó", "Matched by"), valor: quien),
                    .init(rotulo: L.t("Fecha", "Date"), valor: cuando)]
        }
        if p.tipo == .deposito {
            return [.init(rotulo: L.t("En Tamio", "In Tamio"), valor: L.t("Depósito", "Deposit")),
                    .init(rotulo: L.t("Registrado", "Recorded"), valor: Fechas.diaLegibleCorto(Fechas.claveDia(p.dia))),
                    .init(rotulo: L.t("Emparejó", "Matched by"), valor: quien)]
        }
        let categoria = Catalogos.etiquetaDeCategoria(p.categoria)
        // Con diferencia, lo que se apuntó en Tamio va en el sitio de la
        // categoría: es lo que hay que comparar con la cifra de arriba.
        // Sin persona (un ingreso sin aportante), la clase de apunte: poner la
        // categoría dos veces no decía nada.
        let que = p.esGasto ? L.t("Gasto", "Expense") : L.t("Ingreso", "Income")
        return [.init(rotulo: L.t("En Tamio", "In Tamio"), valor: p.quien.isEmpty ? que : p.quien),
                dif != 0 ? .init(rotulo: L.t("Apuntado", "Recorded"), valor: BancoTextos.monto(p.monto))
                         : .init(rotulo: L.t("Categoría", "Category"), valor: categoria),
                .init(rotulo: L.t("Folio", "Folio"), valor: p.folio.isEmpty ? "—" : p.folio)]
    }
}

/// El logo de Plaid (o el icono de la categoría) al tamaño de la tarjeta,
/// creciendo con la letra como `IconoTarjeta`.
private struct IconoBancoTarjeta: View {
    let linea: BancoLineaFila
    let esPago: Bool
    @ScaledMetric(relativeTo: .title2) private var lado: CGFloat = 44

    var body: some View {
        BancoIcono(linea: linea, esPagoTarjeta: esPago, tamano: lado)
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
