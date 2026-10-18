import SwiftUI

/// **La ventana: barra lateral, contenido, inspector y pie.**
struct VentanaPrincipal: View {
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.openWindow) private var abrirVentana
    @State private var columnas: NavigationSplitViewVisibility = .all

    /// **Los dos viven en la ventana y no en la pantalla.**
    ///
    /// Si colgaran de la vista de Ingresos, saltar a Gastos y volver los
    /// destruiría y reconstruiría: se perdería el mes elegido, el filtro y la
    /// selección, y habría que volver a bajar del repositorio. Aquí sobreviven
    /// a moverse por la barra lateral, que es lo que espera cualquiera.
    @State private var ingresos = MovimientosViewModel(tipo: .ingreso)
    @State private var gastos = MovimientosViewModel(tipo: .gasto)
    @State private var registro = RegistroViewModel()
    /// **La misma instancia que cuenta el badge de la barra lateral.** Con dos
    /// `RevisarViewModel` distintos, la barra podría decir 7 y la pantalla
    /// enseñar 5 sin que nada estuviera roto.
    @State private var registroDeRevisiones = RevisarViewModel.compartido
    @State private var servicios = ServiciosViewModel()
    @State private var cartas = CartasViewModel()
    @State private var informes = InformesMembresiaViewModel()
    @State private var aportantes = MiembrosViewModel()
    @State private var depositos = DepositosViewModel()
    @State private var membresia = MembresiaViewModel()
    @State private var inicio = DashboardViewModel()
    @State private var actas = ActasViewModel()
    @State private var agenda = AgendaViewModel()
    @State private var reportes = ReportesViewModel()
    @State private var reporteEnHoja = false
    @State private var seccionAjustes: SeccionAjustes = .cuenta
    @State private var selActa: String?
    @State private var selIngresos: Set<Movimiento.ID> = []
    @State private var selGastos: Set<Movimiento.ID> = []
    @State private var selRegistro: Set<Apunte.ID> = []
    @State private var selServicios: String?
    /// **Una sola, no un conjunto.** Cartas no es una tabla: a la derecha hay
    /// una hoja, y una hoja solo puede enseñar un documento.
    @State private var selCarta: String?
    @State private var selAportantes: Set<Aportante.ID> = []
    @State private var selDepositos: Set<Corte.ID> = []
    /// Una sola: la lista de Membresía son tarjetas, no una tabla con
    /// selección múltiple.
    @State private var selMembresia: String?
    @State private var subMembresia: PantallaMembresia.SubMembresia = .miembros

    var body: some View {
        @Bindable var estado = estado

        NavigationSplitView(columnVisibility: $columnas) {
            BarraLateral(seleccion: $estado.seccion)
                .navigationSplitViewColumnWidth(min: 220, ideal: 252, max: 320)
        } detail: {
            VStack(spacing: 0) {
                FranjaSuscripcionMac()
                contenido
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // **El inspector flotando**, a media pantalla (handoff 8):
                    // encima del contenido y sin empujarlo. Es una capa, no
                    // un panel de la ventana, así que abrirlo no pliega ni
                    // despliega nada de AppKit.
                    .overlay(alignment: .trailing) {
                        if estado.inspectorFlotando && seccionAlimentaElInspector {
                            InspectorTamio(seccion: estado.seccion, ficha: ficha)
                                .frame(width: 312)
                                .frame(maxHeight: .infinity)
                                // El fondo, hecho de vista y no de un color suelto: un color subía
                                // por detrás de la barra de herramientas y tapaba sus botones.
                                .background {
                                    Rectangle()
                                        .fill(Color(nsColor: .windowBackgroundColor))
                                        .shadow(color: .black.opacity(0.22), radius: 18, x: -8)
                                }
                                // **El borde, una línea vertical y no `Divider()`.** Fuera de un
                                // `HStack` un `Divider` es horizontal y se centraba a media altura:
                                // una raya gris de lado a lado de la capa (24-sep).
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
                                }
                                .onKeyPress(.escape) { estado.inspectorFlotando = false; return .handled }
                                .transition(.move(edge: .trailing))
                        }
                    }
                // **Solo cuando hay algo que decir** (handoff 9: la ventana ya
                // no lleva pie). Se queda para «Cargando…» y los errores, que
                // no tienen otro sitio donde salir.
                if !textoEstado.isEmpty {
                    BarraEstado(estado: textoEstado)
                }
            }
            // El título del sistema se sigue declarando —es el del menú
            // Ventana y el de Misión Control—, pero no se dibuja: en la barra
            // va el grande con su subtítulo (handoff 9).
            .navigationTitle(estado.seccion.titulo)
            .navigationSubtitle(subtitulo)
            .toolbar(removing: .title)
            .toolbar { barraDeHerramientas }
        }
        // **El inspector está en todas las pantallas QUE LO ALIMENTAN.**
        //
        // Estuvo apagado en las de documento —Inicio, Cartas, Informes,
        // Servicios— por decisión propia, y se encendió con razón: el handoff
        // nunca lo apaga, le da CONTENIDO distinto en cada pantalla —tiene
        // entrada explícita para `memreports`, `services` y `home`— y deja que
        // sea quien mira, con ⌘I, el que decida si le estorba.
        //
        // **Pero hay dos donde la app no tiene nada que poner**, y ahí el
        // argumento se da la vuelta: en Reportes el inspector cae al `default`
        // del `switch` y enseña *"Nothing selected · This screen does not feed
        // the inspector yet"*, y en Configuración enseña el título de la
        // sección y *"Se edita en el panel de la izquierda"*, con cero campos.
        // Trescientos trece puntos de ventana para decir que no hay nada que
        // decir.
        //
        // **Y son justo las dos que no caben en media pantalla.** Medido el
        // 22-sep, con las columnas laterales en su mínimo: Reportes pasa de
        // 1249 a **729** quitándolo, o sea que cabe de sobra en los 900 de una
        // MacBook de 14"; Configuración baja de 1881 a 1101 y sigue sin caber,
        // pero eso ya es su `HSplitView` de tres columnas, no esto.
        //
        // No se apaga: no se ofrece donde no hay qué inspeccionar. La
        // preferencia de quien mira se respeta —si lo tenía abierto, al volver
        // a una pantalla que sí lo alimenta vuelve a salir—.
        .inspector(isPresented: Binding(
            get: { estado.inspectorAbierto && seccionAlimentaElInspector },
            set: { estado.inspectorAbierto = $0 }
        )) {
            InspectorTamio(seccion: estado.seccion, ficha: ficha)
        }
        .searchable(text: bindingFiltro, placement: .toolbar,
                    prompt: L.t("Filtrar", "Filter"))
        // **⌘K además del ⌘F que trae `searchable`.** El handoff manda las dos
        // al mismo sitio —`if (key === 'f' || key === 'k')`— y su barra lateral
        // dibuja un "Search Tamio ⌘K": quien lo lee ahí espera que funcione
        // desde cualquier pantalla.
        .background(AtajoBuscar())
        // **Lo que no se guardó por estar en solo lectura**, una vez y para
        // toda la app. Ver `SoloLectura`.
        .alert(L.t("Tamio está en solo lectura", "Tamio is read-only"),
               isPresented: Binding(get: { AvisoSoloLectura.compartido.mostrando },
                                    set: { AvisoSoloLectura.compartido.mostrando = $0 })) {
            Button(L.t("Entendido", "OK"), role: .cancel) {}
        } message: {
            Text(L.t("El plan de esta iglesia no está activo, así que no se guardó. Puedes ver y exportar todo; tus datos están a salvo.",
                     "This church’s plan isn’t active, so nothing was saved. You can still view and export everything; your data is safe."))
        }
        .task { await cargarTodo() }
        // Importar personas cuelga de la ventana: lo piden el menú, la
        // invitación, Membresía vacía y Configuración, estén donde estén.
        .modifier(ImportarPersonasMac(vm: aportantes))
        // Cuando la sincronización termina de escribir, releer.
        .onChange(of: estado.recarga) { Task { await cargarTodo() } }
        // El rol llega con el perfil, que puede bajar después del primer
        // `cargarTodo`: el recorte del Registro no puede esperar a la
        // siguiente sincronización.
        .onChange(of: sesion?.perfil.rol) {
            registro.areas = Permisos.vigentes(sesion).areasDelRegistro
        }
        // **La hoja de nota la presenta `TablaRegistro`**, como cada pantalla
        // presenta su alta. Estuvo aquí, disparada por un `onChange` que ponía
        // y quitaba `pidiendoAlta` en el mismo ciclo, y eso dejaba una ventana
        // huérfana de 280×168 fuera de la pantalla: invisible para quien usa la
        // app, pero una ventana de más por cada ⌥⌘N. Medido con `count of
        // windows` antes y después, solo en el Registro.
    }

    // MARK: - Contenido

    @ViewBuilder
    private var contenido: some View {
        switch estado.seccion {
        case .inicio:
            PantallaInicio(vm: inicio,
                           nombre: sesion?.perfil.firma ?? "",
                           ir: { estado.seccion = $0 })
        case .ingresos:
            TablaMovimientos(vm: ingresos, seleccion: $selIngresos)
        case .gastos:
            TablaMovimientos(vm: gastos, seleccion: $selGastos)
        case .registro:
            TablaRegistro(vm: registro, seleccion: $selRegistro)
        case .servicios:
            PantallaServicios(vm: servicios, seleccion: $selServicios)
        case .cartas:
            // Los traslados salen del padrón: son expedientes de una ficha, no
            // cartas. Se derivan aquí, que es donde están las dos cosas.
            PantallaCartas(vm: cartas, seleccion: $selCarta,
                           traslados: membresia.items.compactMap { m in
                               guard let t = m.trasladoSalida else { return nil }
                               return PantallaCartas.TrasladoEnLista(
                                   id: t.folio, folio: t.folio, persona: m.nombre,
                                   destino: t.iglesiaDestino, estado: t.estado,
                                   fecha: t.fechaSolicitud)
                           })
        case .informes:
            PantallaInformes(vm: informes)
        case .miembros:
            TablaAportantes(vm: aportantes, seleccion: $selAportantes)
        case .depositos:
            TablaDepositos(vm: depositos, seleccion: $selDepositos)
        case .banco:
            PantallaBanco()
        case .membresia:
            PantallaMembresia(vm: membresia, seleccion: $selMembresia, sub: $subMembresia)
        case .porRevisar:
            PantallaRevisar(vm: registroDeRevisiones)
        case .actas:
            PantallaActas(vm: actas, seleccion: $selActa)
        case .agenda:
            PantallaAgenda(vm: agenda)
        case .reportes:
            PantallaReportes(vm: reportes, verHoja: $reporteEnHoja)
        case .config:
            PantallaConfiguracion(seccion: $seccionAjustes)
        default:
            PantallaPorEscribir(seccion: estado.seccion)
        }
    }

    /// **Todas las que guardan datos, también las que se pintan con resumen.**
    /// Faltaban Inicio, Por revisar, Informes y Reportes: solo cargaban al
    /// aparecer. En un Mac recién estrenado se abre en Inicio mientras baja
    /// la primera sincronización, así que Inicio decía $0.00 y "No hay
    /// movimientos" con los cuatro ya en la base, hasta cambiar de sección y
    /// volver. Visto el 23-sep con la base apartada.
    private func cargarTodo() async {
        await inicio.cargar()
        await registroDeRevisiones.cargar()
        await informes.cargarPadron()
        await reportes.cargar()
        await ingresos.cargar()
        await gastos.cargar()
        // **El Registro, recortado al rol** antes de leerlo (QA, 12-oct): el
        // iPhone se lo ponía y el Mac no, así que el tesorero y la secretaria
        // leían en el Mac los apuntes del área que la barra lateral les cierra.
        registro.areas = Permisos.vigentes(sesion).areasDelRegistro
        await registro.cargar()
        await servicios.cargar()
        await cartas.cargar()
        await aportantes.cargar()
        await depositos.cargar()
        await membresia.cargar()
        await actas.cargar()
        await agenda.cargar()
    }

    // MARK: - Lo elegido

    /// El movimiento seleccionado, si la sección tiene tabla y hay UNO solo.
    ///
    /// Con varias filas marcadas el inspector no enseña ninguna: una ficha que
    /// dice los datos de la primera de ocho es una ficha que miente.
    private var ficha: FichaInspector {
        switch estado.seccion {
        case .ingresos:
            return unico(selIngresos, en: ingresos).map(FichaInspector.movimiento) ?? .nada
        case .gastos:
            return unico(selGastos, en: gastos).map(FichaInspector.movimiento) ?? .nada
        case .registro:
            guard selRegistro.count == 1, let id = selRegistro.first,
                  let a = registro.todos.first(where: { $0.id == id }) else { return .nada }
            return .apunte(a)
        case .servicios:
            guard let s = servicios.lista.first(where: { $0.id == selServicios })
                    ?? servicios.lista.first else { return .nada }
            return .resumen(.init(
                antetitulo: L.t("CULTO", "SERVICE"),
                titulo: s.titulo,
                subtitulo: s.fechaLegible,
                campos: [
                    (L.t("Asistencia", "Attendance"),
                     s.contraPadron.map { "\(Int($0.pct * 100))%" } ?? "—"),
                    (L.t("Presentes", "Present"),
                     s.contraPadron.map {
                        L.t("\($0.presentes) de \($0.total) en el padrón",
                            "\($0.presentes) of \($0.total) on the roster")
                     } ?? (s.totalAsistencia == 0 ? "—" : "\(s.totalAsistencia)")),
                    (L.t("Dirige", "Leads"), s.dirige.isEmpty ? "—" : s.dirige),
                    (L.t("Predica", "Preaches"), s.predica.isEmpty ? "—" : s.predica),
                    (L.t("Mensaje", "Message"),
                     s.tituloMensaje.isEmpty ? "—" : s.tituloMensaje),
                    (L.t("Texto", "Text"), s.textoBiblico.isEmpty ? "—" : s.textoBiblico),
                ]))

        case .informes:
            let r = informes.resumen
            return .resumen(.init(
                antetitulo: L.t("INFORME DE MEMBRESÍA", "MEMBERSHIP REPORT"),
                titulo: L.t("\(r.totalMiembros) personas", "\(r.totalMiembros) people"),
                subtitulo: r.periodo,
                campos: [
                    (L.t("Nuevos", "New"), "\(informes.cuenta(.nuevos))"),
                    (L.t("Expediente incompleto", "Incomplete records"),
                     "\(r.expedienteIncompleto)"),
                    (L.t("Con ausencias", "With absences"),
                     "\(informes.cuenta(.ausencias))"),
                ]))

        case .cartas:
            guard let c = cartas.emitidas.first(where: { $0.id == selCarta }) else {
                let n = cartas.emitidas.count
                return .resumen(.init(
                    antetitulo: L.t("CARTAS", "LETTERS"),
                    titulo: n == 1 ? L.t("1 carta", "1 letter")
                                   : L.t("\(n) cartas", "\(n) letters"),
                    subtitulo: L.t("Elige una para verla impresa",
                                   "Pick one to see it printed"),
                    campos: []))
            }
            return .resumen(.init(
                antetitulo: L.t("CARTA", "LETTER"),
                titulo: c.tipo.titulo,
                subtitulo: "\(c.folio) · \(Fechas.diaLegible(c.fechaEmision))",
                campos: [
                    (L.t("Destinatario", "Recipient"),
                     c.destinatarioNombre.isEmpty ? "—" : c.destinatarioNombre),
                    // **Traducido, no `.capitalized`.** La columna guarda la
                    // clave del web, así que el inspector decía "Emitida" con
                    // la app entera en inglés — y justo al lado de la pastilla
                    // de la lista, que sí decía "Issued".
                    (L.t("Estado", "Status"), c.estadoLegible),
                    (L.t("Lugar", "Place"),
                     c.lugarEmision.isEmpty ? "—" : c.lugarEmision),
                ]))

        case .config:
            return .resumen(.init(
                antetitulo: L.t("CONFIGURACIÓN", "SETTINGS"),
                titulo: seccionAjustes.titulo,
                // Literal del handoff: "Settings are edited in the panel on
                // the left".
                subtitulo: L.t("Se edita en el panel de la izquierda",
                               "Edited in the panel on the left"),
                campos: []))

        case .inicio:
            guard let d = inicio.data else { return .nada }
            return .resumen(.init(
                antetitulo: L.t("PERIODO", "PERIOD"),
                titulo: Money.fmt(d.saldoCaja),
                subtitulo: L.t("en caja hoy", "cash on hand today"),
                campos: [
                    (L.t("Ingresos", "Income"), Money.fmt(d.ingresos)),
                    (L.t("Gastos", "Expenses"), Money.fmt(d.gastos)),
                    (L.t("Balance", "Balance"), Money.fmt(d.balance)),
                    (L.t("Sin depositar", "Not deposited"), "\(d.sinDepositarCount)"),
                    (L.t("Por revisar", "To review"), "\(d.pendientes)"),
                ]))
        case .miembros:
            guard selAportantes.count == 1, let id = selAportantes.first,
                  let a = aportantes.items.first(where: { $0.id == id }) else { return .nada }
            return .aportante(a, anio: aportantes.anio)
        case .membresia:
            guard let id = selMembresia,
                  let m = membresia.items.first(where: { $0.id == id }) else { return .nada }
            return .miembro(m)
        case .depositos:
            guard selDepositos.count == 1, let id = selDepositos.first,
                  let c = depositos.items.first(where: { $0.id == id }) else { return .nada }
            return .corte(c)
        default:
            return .nada
        }
    }

    private func unico(_ sel: Set<Movimiento.ID>, en vm: MovimientosViewModel) -> Movimiento? {
        guard sel.count == 1, let id = sel.first else { return nil }
        return vm.items.first { $0.id == id }
    }

    private var vmActual: MovimientosViewModel? {
        switch estado.seccion {
        case .ingresos: return ingresos
        case .gastos:   return gastos
        default:        return nil
        }
    }

    // MARK: - Barra de herramientas

    /// **El rótulo del botón sigue a la pantalla**, como `newLabel()` del
    /// handoff: "Nuevo miembro", "Nueva acta", "Nueva actividad"… y "Nuevo"
    /// donde la sección no tiene alta propia. Sin los puntos suspensivos del
    /// menú: un botón de barra no los lleva.
    private var rotuloDelBotonNuevo: String {
        if estado.seccion == .registro { return L.t("Anotar", "Add note") }
        guard let t = estado.seccion.altaTitulo else { return L.t("Nuevo", "New") }
        return t.replacingOccurrences(of: "…", with: "")
    }

    @ToolbarContentBuilder
    private var barraDeHerramientas: some ToolbarContent {
        @Bindable var estado = estado

        // **El título grande con su subtítulo** (handoff 9, 8a–8m: «título
        // grande con subtítulo»): 20 pt en negrita y debajo de qué va la
        // pantalla, como en el iPad. Sin la cápsula de cristal que el sistema
        // pone a cada elemento de la barra: es un rótulo, no un botón.
        ToolbarItem(placement: .navigation) {
            VStack(alignment: .leading, spacing: 0) {
                Text(estado.seccion.titulo)
                    .font(.system(size: 20, weight: .bold))
                    .kerning(-0.3)
                if !subtitulo.isEmpty {
                    Text(subtitulo)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            // **Un hueco fijo y alineado a la izquierda.** Con `fixedSize` la
            // barra guardaba el ancho del título de la pantalla anterior: uno
            // más largo se salía por la izquierda, encima del botón de la
            // barra lateral (Aportantes), y uno más corto quedaba corrido.
            .frame(width: 340, alignment: .leading)
            .padding(.leading, 6)
        }
        .sharedBackgroundVisibility(.hidden)
        // Empuja lo demás a su sitio: sin selector de periodo en medio, los
        // botones se pegaban al título y se montaban encima (Aportantes).
        ToolbarSpacer(.flexible)

        // **El selector de periodo solo donde significa algo.** En Actas o en
        // Configuración no hay nada que encuadrar en un mes.
        if muestraPeriodo {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $estado.periodo) {
                    ForEach(EstadoVentana.Periodo.allCases) { p in
                        Text(p.titulo).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }

        // **El Registro se encuadra por ÁREA, no por mes.** Lo que se busca
        // aquí es "qué tocó Secretaría" o "qué notas hay", no "qué pasó en
        // septiembre": un registro de auditoría se lee entero.
        if estado.seccion == .registro {
            ToolbarItem(placement: .principal) {
                Picker("", selection: Binding(
                    get: { registro.filtro },
                    set: { registro.filtro = $0 }
                )) {
                    ForEach(registro.filtrosVisibles()) { f in
                        Text("\(f.etiqueta) (\(registro.count(f)))").tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                // **`fixedSize` y NO un ancho a mano.**
                //
                // Estaba en 340 pt, y con cuatro etiquetas más su recuento no
                // cabían: en una ventana estrecha se leía "Notes (" con el
                // paréntesis sin cerrar y "All" comido por la izquierda. Un
                // ancho fijo es una apuesta sobre cuánto ocupa un texto que
                // cambia con el idioma y con los números — y la pierde.
                //
                // Con esto el control pide lo que mide. Si la ventana no da,
                // macOS manda los elementos que sobran al menú de la doble
                // flecha, que es lo que hace cualquier barra del sistema:
                // esconderlos enteros, nunca cortarlos por la mitad.
                .fixedSize()
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                // **El botón "Nuevo" hace lo de la pantalla en la que estás**,
                // que es lo que dice el handoff con todas las letras: *"El
                // botón New de la barra sigue a la pantalla, como en una app de
                // Mac."* En el Registro, lo único que una persona puede añadir
                // es una nota: lo demás lo escribe la app sola y no se toca.
                if estado.seccion.altaTitulo != nil {
                    estado.pidiendoAlta = true
                } else {
                    abrirVentana(id: CapturaRapida.idVentana)
                }
            } label: {
                Label(rotuloDelBotonNuevo,
                      systemImage: estado.seccion == .registro ? "square.and.pencil" : "plus")
            }
            // **El atajo NO se declara aquí.** Vive en el menú Archivo, y
            // ponerlo en los dos sitios deja a SwiftUI con dos destinos para
            // el mismo ⌥⌘N.
            .help(!estado.seccion.tieneAlta
                  ? L.t("En esta pantalla no hay nada que crear", "There’s nothing to create on this screen")
                  : estado.seccion == .banco && !estado.bancoPuedeCrear
                  ? L.t("Elige una línea en «Sin apuntar» para crear su movimiento (⌥⌘N)",
                        "Pick a line in “Not in Tamio” to create its entry (⌥⌘N)")
                  : L.t("\(rotuloDelBotonNuevo) (⌥⌘N)", "\(rotuloDelBotonNuevo) (⌥⌘N)"))
            // Lo mismo que la orden del menú: solo lectura o un rol sin alta
            // aquí; y en Banco, solo si hay una línea con la que crear.
            .disabled(!Permisos.vigentes(sesion).escribe
                      || !estado.seccion.altaPermitida(Permisos.vigentes(sesion))
                      || (estado.seccion == .banco && !estado.bancoPuedeCrear))
        }

        // En Banco no: la bandeja trae su propio inspector, siempre a la vista,
        // y este botón salía apagado al lado del + (Iván, 7-oct).
        if estado.seccion != .banco {
        ToolbarItem(placement: .primaryAction) {
            Button {
                estado.alternarInspector()
            } label: {
                Label(L.t("Inspector", "Inspector"), systemImage: "sidebar.trailing")
            }
            // Apagado donde no hay qué inspeccionar. Un botón que se pulsa y no
            // pasa nada es la misma promesa incumplida que el panel vacío.
            .disabled(!seccionAlimentaElInspector)
            .help(seccionAlimentaElInspector
                  ? L.t("Inspector (⌘I)", "Inspector (⌘I)")
                  : L.t("Esta pantalla no tiene inspector",
                        "This screen has no inspector"))
        }
        }
    }

    /// Qué secciones tienen inspector: la regla vive en `SeccionMac` para que
    /// el menú Visualización pregunte lo mismo que este botón.
    private var seccionAlimentaElInspector: Bool { estado.seccion.alimentaInspector }

    private var muestraPeriodo: Bool {
        switch estado.seccion {
        case .inicio, .ingresos, .gastos, .reportes, .depositos: return true
        default: return false
        }
    }

    // MARK: - Textos

    /// **El filtro escribe donde de verdad filtra.**
    ///
    /// En las secciones con tabla va al `busqueda` del ViewModel, que es quien
    /// calcula `itemsFiltrados`; en las demás, a un cajón por sección de
    /// `EstadoVentana` para no perder lo escrito al ir y volver.
    private var bindingFiltro: Binding<String> {
        if let vm = vmActual {
            return Binding(get: { vm.busqueda }, set: { vm.busqueda = $0 })
        }
        if estado.seccion == .miembros {
            return Binding(get: { aportantes.busqueda }, set: { aportantes.busqueda = $0 })
        }
        if estado.seccion == .membresia {
            return Binding(get: { membresia.busqueda }, set: { membresia.busqueda = $0 })
        }
        let s = estado.seccion
        return Binding(get: { estado.filtro(s) }, set: { estado.ponerFiltro($0, en: s) })
    }

    /// **Aquí ya hay cifras de verdad**, y solo donde las hay.
    ///
    /// Salen de `itemsFiltrados` y de `total`, o sea que siguen al filtro y al
    /// mes elegido: si alguien escribe "diezmo", el recuento y la suma hablan
    /// de lo que está viendo y no de todo el mes. Las secciones sin tabla no
    /// inventan nada.
    private var subtitulo: String {
        if let vm = vmActual {
            let n = vm.itemsFiltrados.count
            let registros = n == 1 ? L.t("registro", "record") : L.t("registros", "records")
            // Sin el total: lo dicen las tarjetas de arriba de la tabla.
            let cuenta = "\(n) \(registros)"
            // **El periodo va DELANTE**, como en el handoff ("September 2026 ·
            // 14 records · $19,257.15"). Sin él, "14 registros · $19.257,15"
            // no dice de cuándo, y esta pantalla siempre está encuadrada en un
            // mes: es el dato que le da sentido a los otros dos.
            guard let mes = vm.mes else { return cuenta }
            // Con `Fechas.periodoLegible`, como Reportes y la Agenda: con el
            // `formatted` del sistema salía «octubre de 2026» aquí y «Octubre
            // 2026» allí, y en el idioma del Mac en vez del de la app (QA, 3-oct).
            return "\(Fechas.periodoLegible(Fechas.clavePeriodo(mes))) · \(cuenta)"
        }
        if estado.seccion == .registro {
            let n = registro.visibles.count
            return n == 1 ? L.t("1 apunte", "1 entry") : L.t("\(n) apuntes", "\(n) entries")
        }
        if estado.seccion == .servicios {
            let n = servicios.lista.count
            let cultos = n == 1 ? L.t("culto", "service") : L.t("cultos", "services")
            let sin = servicios.lista.filter { $0.estadoRoster == .sinAsignar }.count
            // Lo que falta por resolver, solo si falta algo.
            return sin == 0 ? "\(n) \(cultos)"
                            : L.t("\(n) \(cultos) · \(sin) sin equipo",
                                  "\(n) \(cultos) · \(sin) without a team")
        }
        if estado.seccion == .miembros {
            let n = aportantes.itemsFiltrados.count
            let atrasados = aportantes.atrasadosCount
            let p = n == 1 ? L.t("aportante", "contributor") : L.t("aportantes", "contributors")
            let base = "\(n) \(p)"
            return atrasados == 0 ? base
                : L.t("\(base) · \(atrasados) atrasados", "\(base) · \(atrasados) behind")
        }
        if estado.seccion == .membresia {
            // **Dos cifras, como en la maqueta** ("248 members · 12
            // candidates"). La segunda son los que están EN PROCESO de ser
            // recibidos: es la palabra del repo —`EstadoRegistro.enProceso`—
            // y no "candidatos", para que el iPad y el Mac no le pongan dos
            // nombres a lo mismo. Solo sale si hay alguno.
            let n = membresia.itemsFiltrados.count
            let enProceso = membresia.items.filter {
                !$0.estado.esBaja && $0.estado.registro == .enProceso
            }.count
            let base = n == 1 ? L.t("1 miembro", "1 member")
                              : L.t("\(n) miembros", "\(n) members")
            return enProceso == 0 ? base
                : L.t("\(base) · \(enProceso) en proceso",
                      "\(base) · \(enProceso) in process")
        }
        if estado.seccion == .depositos {
            let n = depositos.items.count
            let c = n == 1 ? L.t("corte", "batch") : L.t("cortes", "batches")
            let pend = depositos.pendientesCount
            // El handoff encabeza con lo DEPOSITADO ("$58,965.55 banked this
            // month"), que es la cifra que se busca aquí; lo que sigue en caja
            // se añade detrás y solo si queda algo.
            let banco = depositos.items
                .filter { $0.estado == .depositado }
                .reduce(0) { $0 + $1.suma }
            // Sin nada depositado no se dice «$0.00 en el banco»: es ruido
            // delante de lo que sí importa, lo que sigue en caja (QA, 3-oct).
            let base = banco == 0 ? "\(n) \(c)"
                : L.t("\(n) \(c) · \(Money.fmt(banco)) en el banco",
                      "\(n) \(c) · \(Money.fmt(banco)) banked")
            return pend == 0 ? base
                : L.t("\(base) · \(pend) en caja", "\(base) · \(pend) in the cash box")
        }
        if estado.seccion == .reportes {
            return reportes.esAnual ? reportes.anioSel : reportes.periodoEtiqueta
        }
        if estado.seccion == .banco {
            return estado.subtituloBanco
        }
        if estado.seccion == .porRevisar {
            let n = registroDeRevisiones.porRevisarCount
            return n == 0 ? L.t("Nada pendiente", "Nothing pending")
                : (n == 1 ? L.t("1 por revisar", "1 to review")
                          : L.t("\(n) por revisar", "\(n) to review"))
        }
        if estado.seccion == .actas {
            let n = actas.lista.count
            let sinFirmar = actas.lista.filter { a in a.firmas.contains { !$0.firmado } }.count
            let base = n == 1 ? L.t("1 acta", "1 record") : L.t("\(n) actas", "\(n) records")
            return sinFirmar == 0 ? base
                : L.t("\(base) · \(sinFirmar) sin firmar", "\(base) · \(sinFirmar) unsigned")
        }
        if estado.seccion == .agenda {
            return agenda.etiquetaMes.capitalized
        }
        if estado.seccion == .informes {
            return informes.resumen.periodo
        }
        if estado.seccion == .cartas {
            let n = cartas.emitidas.count
            let borradores = cartas.emitidas.filter { $0.estado == "borrador" }.count
            let c = n == 1 ? L.t("carta", "letter") : L.t("cartas", "letters")
            return borradores == 0 ? "\(n) \(c)"
                                   : L.t("\(n) \(c) · \(borradores) en borrador",
                                         "\(n) \(c) · \(borradores) in draft")
        }
        if estado.seccion == .config {
            return seccionAjustes.titulo
        }
        return ""
    }

    private var textoEstado: String {
        if let vm = vmActual {
            if vm.cargando { return L.t("Cargando…", "Loading…") }
            if let e = vm.error { return e }
        }
        // **Nada, y no un cartel de obra.** Decía «Andamiaje: esta pantalla
        // todavía no lee del motor» en todas las secciones sin contador
        // propio, que desde el 21-sep ya leen todas de la base: el cartel era
        // del principio, mentía, y lo habría visto el revisor de Apple. Lo
        // que cuenta cada sección lo dice el subtítulo de la ventana (`subtitulo`).
        return ""
    }
}

/// Lo que se ve en las secciones que aún no tienen pantalla de Mac.
struct PantallaPorEscribir: View {
    let seccion: SeccionMac

    var body: some View {
        ContentUnavailableView {
            Label(seccion.titulo, systemImage: seccion.icono)
        } description: {
            Text(L.t("""
                     Esta pantalla está por escribir para el Mac. El motor —los \
                     repositorios, la sincronización, los cálculos— ya compila \
                     y está disponible desde aquí.
                     """,
                     """
                     This screen is still to be written for the Mac. The engine \
                     — repositories, sync, calculations — already compiles and \
                     is available from here.
                     """))
        }
    }
}

/// **⌘K lleva el foco al filtro.**
///
/// `searchable` registra su ⌘F y no deja añadir un segundo atajo, así que este
/// va por debajo: un botón sin dibujo que solo existe para llevar el atajo y
/// que pide el mismo comando de sistema al que responde la lupa de la barra.
private struct AtajoBuscar: View {
    var body: some View {
        Button("") {
            // El campo de `searchable` responde a `startSearch:`, que es el
            // mismo mensaje que manda la lupa de la barra. Se pide a la cadena
            // de respuesta —`to: nil`— para no tener que dar con la vista.
            NSApp.sendAction(Selector(("startSearch:")), to: nil, from: nil)
        }
        .keyboardShortcut("k", modifiers: .command)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

/// **La suscripción, en una franja sobre el contenido** (26-sep-2026). Naranja
/// durante los días de gracia, rojo en solo lectura. Ver
/// `ConfiguracionIglesia.Vigencia`.
///
/// **No dice dónde se renueva, igual que la del iPhone.** Llevaba un
/// «Renovar en tamio.church» mientras el Mac solo se bajaba de la web; ahora va
/// también en la Mac App Store, en la misma ficha, y la 3.1.3(f) no deja
/// mandar a pagar fuera (`docs/APP-STORE.md`). Iván decidió quitarlo siempre,
/// también en el DMG (1-oct): una sola app, un solo texto.
private struct FranjaSuscripcionMac: View {
    private var cfg = ConfiguracionIglesiaViewModel.compartido

    var body: some View {
        if !ModoRevision.sinLogin {
            switch cfg.config.vigencia() {
            case .normal:
                EmptyView()
            case .gracia(_, let dias):
                franja(dias == 0
                       ? L.t("El plan de esta iglesia venció. Mañana Tamio pasa a solo lectura.",
                             "This church’s plan has expired. Tamio becomes read-only tomorrow.")
                       : L.t("El plan de esta iglesia venció. En \(dias + 1) días Tamio pasa a solo lectura.",
                             "This church’s plan has expired. Tamio becomes read-only in \(dias + 1) days."),
                       // `sobreRelleno` y no negro: sobre el naranja de claro
                       // el negro da 3.31:1 (ver `RootView.franjaAviso`).
                       fondo: Paleta.aviso, tinta: Paleta.sobreRelleno)
            case .soloLectura:
                franja(L.t("Solo lectura: el plan de esta iglesia no está activo. Puedes ver y exportar todo.",
                           "Read-only: this church’s plan isn’t active. You can still view and export everything."),
                       fondo: Paleta.negativo, tinta: Paleta.sobreRelleno)
            }
        }
    }

    private func franja(_ texto: String, fondo: Color, tinta: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
            Text(texto)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(tinta)
        .tint(tinta)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(fondo)
    }
}
