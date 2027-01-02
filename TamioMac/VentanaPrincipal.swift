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
    @State private var selActa: String?
    @State private var selIngresos: Set<Movimiento.ID> = []
    @State private var selGastos: Set<Movimiento.ID> = []
    @State private var selRegistro: Set<Apunte.ID> = []
    @State private var selServicios: String?
    /// **Una sola, no un conjunto.** Cartas no es una tabla: a la derecha hay
    /// una hoja, y una hoja solo puede enseñar un documento.
    @State private var selCarta: String?
    @State private var selEvento: String?
    @State private var selAportantes: Set<Aportante.ID> = []
    @State private var selDepositos: Set<Corte.ID> = []
    /// Una sola: la lista de Membresía son tarjetas, no una tabla con
    /// selección múltiple.
    @State private var selMembresia: String?
    @State private var subMembresia: PantallaMembresia.SubMembresia = .miembros
    @State private var selRevision: String?
    /// Tesorería › Fondos: el fondo elegido ("" es el General), el que tiene el
    /// detalle abierto y el traspaso elegido dentro del detalle.
    @State private var selFondo: String?
    @State private var fondoAbierto: FondoElegido?
    @State private var selTraspaso: String?
    @State private var fondos = FondosViewModel.compartido
    @State private var selPresupuesto: String?
    @State private var presupuesto = PresupuestoViewModel.compartido

    var body: some View {
        @Bindable var estado = estado
        // **La ficha se lee aquí, en el cuerpo**, y no dentro de los cierres
        // del inspector: esos se evalúan aparte y no anotan lo que leen. Al
        // poner el secretario en el acta, el texto cambiaba y la ficha seguía
        // diciendo «Falta», con «Cerrar acta» apagado (18-oct).
        let ficha = ficha
        // El periodo de la barra, a los dos libros (ver `muestraPeriodo`).
        let intervalo = estado.intervalo

        NavigationSplitView(columnVisibility: $columnas) {
            BarraLateral(seleccion: $estado.seccion)
                .navigationSplitViewColumnWidth(min: Letra.pt(220), ideal: Letra.pt(252), max: Letra.pt(320))
        } detail: {
            VStack(spacing: 0) {
                FranjaSuscripcionMac()
                contenido
                    .modifier(BuscadorDeLaBarra(texto: estado.seccion == .cierre ? nil : bindingFiltro))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // **El inspector flotando**, a media pantalla (handoff 8):
                    // encima del contenido y sin empujarlo. Es una capa, no
                    // un panel de la ventana, así que abrirlo no pliega ni
                    // despliega nada de AppKit.
                    .overlay(alignment: .trailing) {
                        if estado.inspectorFlotando && seccionAlimentaElInspector {
                            InspectorTamio(seccion: estado.seccion, ficha: ficha)
                                .frame(width: Letra.pt(312))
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
            // macOS avisa de que la columna se fue también cuando la quita la
            // sección, no la persona. Guardarlo cerraba el inspector para
            // siempre con solo pasar por Reportes o por Cierre de mes.
            set: { if seccionAlimentaElInspector { estado.inspectorAbierto = $0 } }
        )) {
            InspectorTamio(seccion: estado.seccion, ficha: ficha)
        }
        // **La hoja de traspaso, de la ventana**: la piden Fondos, su
        // inspector y el aviso F10 de Por revisar.
        .sheet(item: $estado.traspasoPedido, onDismiss: {
            Task { await registroDeRevisiones.cargar() }
        }) { HojaTraspasoMac(pedido: $0) }
        .sheet(isPresented: $estado.pidiendoExportarQB) { HojaExportarQBMac() }
        .onChange(of: estado.ajustePedido) {
            guard let s = estado.ajustePedido else { return }
            estado.seccionAjustes = s
            estado.ajustePedido = nil
        }
        // «Cambiar el fondo del gasto»: a Gastos, en su mes, con el gasto
        // elegido y el inspector abierto, que trae el menú Fondo.
        .onChange(of: estado.abrirGasto?.id) {
            guard let m = estado.abrirGasto else { return }
            estado.periodo = .mes
            estado.ancla = m.fecha
            estado.seccion = m.tipo == .ingreso ? .ingresos : .gastos
            if m.tipo == .ingreso { selIngresos = [m.id] } else { selGastos = [m.id] }
            estado.inspectorAbierto = true
            estado.abrirGasto = nil
        }
        .onChange(of: estado.abrirCorte?.id) {
            guard let c = estado.abrirCorte else { return }
            estado.seccion = .depositos
            selDepositos = [c.id]
            estado.inspectorAbierto = true
            estado.abrirCorte = nil
        }
        .alert(L.t("No está en este aparato", "Not on this device"), isPresented: $estado.noEstaAqui) {
            Button(L.t("Entendido", "OK"), role: .cancel) {}
        }
        // «Ver movimientos» del presupuesto: la tabla con la categoría en el
        // buscador de la barra, que se ve y se borra (un filtro escondido
        // dejaría Gastos a medias sin decirlo). La clave guardada encuentra
        // también lo que se guardó con su nombre.
        .onChange(of: estado.categoriaPedida?.categoria) {
            guard let p = estado.categoriaPedida else { return }
            (p.seccion == .ingresos ? ingresos : gastos).busqueda = Catalogos.categoriaGuardable(p.categoria)
            estado.categoriaPedida = nil
        }
        .onChange(of: intervalo, initial: true) { _, i in
            ingresos.intervalo = i
            gastos.intervalo = i
        }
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
        case .fondos:
            PantallaFondosMac(seleccion: $selFondo, abierto: $fondoAbierto, selTraspaso: $selTraspaso)
        case .presupuesto:
            PantallaPresupuestoMac(seleccion: $selPresupuesto)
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
        case .cierre:
            PantallaCierreMac()
        case .membresia:
            PantallaMembresia(vm: membresia, seleccion: $selMembresia, sub: $subMembresia)
        case .porRevisar:
            PantallaRevisar(vm: registroDeRevisiones, seleccion: $selRevision)
        case .actas:
            PantallaActas(vm: actas, seleccion: $selActa)
        case .agenda:
            PantallaAgenda(vm: agenda, seleccion: $selEvento)
        case .reportes:
            PantallaReportes(vm: reportes, verHoja: $reporteEnHoja)
        case .config:
            PantallaConfiguracion(seccion: Binding(get: { estado.seccionAjustes },
                                                   set: { estado.seccionAjustes = $0 }))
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
            return serie(en: ingresos) ?? unico(selIngresos, en: ingresos).map(FichaInspector.movimiento) ?? .nada
        case .gastos:
            return serie(en: gastos) ?? unico(selGastos, en: gastos).map(FichaInspector.movimiento) ?? .nada
        case .registro:
            guard selRegistro.count == 1, let id = selRegistro.first,
                  let a = registro.todos.first(where: { $0.id == id }) else { return .nada }
            return .apunte(a)
        case .servicios:
            guard let s = servicios.lista.first(where: { $0.id == selServicios })
                    ?? servicios.lista.first else { return .nada }
            return fichaDeServicio(s)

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
            guard let c = cartas.emitidas.first(where: { $0.id == selCarta }) ?? cartas.emitidas.first else {
                return .resumen(.init(
                    antetitulo: L.t("CARTAS", "LETTERS"),
                    titulo: L.t("Ninguna carta", "No letters"),
                    subtitulo: L.t("Escribe la primera con «Nueva carta»", "Write the first with “New letter”"),
                    campos: []))
            }
            return fichaDeCarta(c)

        case .config:
            return .resumen(.init(
                antetitulo: L.t("CONFIGURACIÓN", "SETTINGS"),
                titulo: estado.seccionAjustes.titulo,
                // Literal del handoff: "Settings are edited in the panel on
                // the left".
                subtitulo: L.t("Se edita en el panel de la izquierda",
                               "Edited in the panel on the left"),
                campos: []))

        case .inicio:
            guard let d = inicio.data else { return .nada }
            return .resumen(.init(
                antetitulo: L.t("PERIODO", "PERIOD"),
                titulo: Money.saldo(d.saldoCaja),
                subtitulo: L.t("en caja hoy", "cash on hand today"),
                campos: [
                    (L.t("Ingresos", "Income"), Money.fmt(d.ingresos)),
                    (L.t("Gastos", "Expenses"), Money.fmt(d.gastos)),
                    (L.t("Balance", "Balance"), Money.saldo(d.balance)),
                    (L.t("Sin depositar", "Not deposited"), "\(d.sinDepositarCount)"),
                    (L.t("Por revisar", "To review"), "\(d.pendientes)"),
                ]))
        case .miembros:
            guard selAportantes.count == 1, let id = selAportantes.first,
                  let a = aportantes.items.first(where: { $0.id == id }) else { return .nada }
            return .aportante(a, anio: aportantes.anio)
        case .agenda:
            return fichaDeAgenda()
        case .porRevisar:
            let v = registroDeRevisiones.visibles
            guard let r = v.first(where: { $0.id == selRevision }) ?? v.first else { return .nada }
            return fichaDeRevision(r)
        case .actas:
            guard let a = actas.lista.first(where: { $0.id == selActa }) ?? actas.lista.first else { return .nada }
            return fichaDeActa(a)
        case .membresia:
            guard let id = selMembresia,
                  let m = membresia.items.first(where: { $0.id == id }) else { return .nada }
            return .miembro(m)
        case .depositos:
            guard selDepositos.count == 1, let id = selDepositos.first,
                  let c = depositos.todos.first(where: { $0.id == id }) else { return .nada }
            return .corte(c)
        case .fondos:
            return fichaDeFondos()
        case .presupuesto:
            return fichaDePresupuesto()
        default:
            return .nada
        }
    }

    /// **Presupuesto** (nota 6): la fila elegida, los meses que se pasaron (o
    /// los doce) y «Ver movimientos».
    private func fichaDePresupuesto() -> FichaInspector {
        let vista = estado.vistaPresupuesto
        guard presupuesto.presupuesto != nil else { return .nada }
        if estado.editandoPresupuesto {
            // En el editor: los totales y qué falta para aprobarlo.
            let i = presupuesto.lineas.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual }
            let g = presupuesto.lineas.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual }
            let descuadradas = presupuesto.lineas.filter(\.mesesDescuadrados).count
            return .resumen(.init(
                antetitulo: L.t("PRESUPUESTO \(String(presupuesto.anio))", "\(String(presupuesto.anio)) BUDGET"),
                titulo: presupuesto.reabierto ? L.t("Reabierto", "Reopened") : L.t("Borrador", "Draft"),
                subtitulo: L.t("Se guarda solo", "Saves itself"),
                campos: [(L.t("Ingresos", "Income"), Money.fmt(i)), (L.t("Gastos", "Expenses"), Money.fmt(g)),
                         (i >= g ? L.t("Sobra", "Left over") : L.t("Falta", "Short"), Money.fmt(abs(i - g))),
                         (L.t("Categorías", "Categories"), "\(presupuesto.lineas.count)")],
                tintas: i < g ? [L.t("Falta", "Short"): Paleta.negativo] : [:],
                nota: descuadradas > 0
                    ? L.t("\(descuadradas) línea\(descuadradas == 1 ? "" : "s") con meses que no suman el año.",
                          "\(descuadradas) line\(descuadradas == 1 ? "" : "s") whose months don’t add up to the year.")
                    : L.t("Cuando esté listo, «Aprobar…» (solo el administrador).", "When it’s ready, “Approve…” (administrator only).")))
        }
        guard let id = selPresupuesto, let f = presupuesto.resumen(vista).filas.first(where: { $0.id == id }) else {
            // Sin fila elegida, el año en cifras y cómo seguir.
            let r = presupuesto.resumen(vista)
            return .resumen(.init(
                antetitulo: L.t("PRESUPUESTO \(String(presupuesto.anio))", "\(String(presupuesto.anio)) BUDGET"),
                titulo: presupuesto.nombre(vista),
                subtitulo: presupuesto.estadoLegible,
                // Una cifra por fila: «real / presupuesto» en una sola no cabía
                // en el inspector con montos de cinco cifras y se partía en dos.
                campos: [(L.t("Gastos reales", "Actual expenses"), Money.fmt(r.gastosReales)),
                         (L.t("Gastos presupuestados", "Budgeted expenses"), Money.fmt(r.gastosPresupuestados)),
                         (L.t("Ingresos reales", "Actual income"), Money.fmt(r.ingresosReales)),
                         (L.t("Ingresos presupuestados", "Budgeted income"), Money.fmt(r.ingresosPresupuestados)),
                         (L.t("Se pasaron", "Over budget"), "\(r.sePasaron)")],
                tintas: r.sePasaron > 0 ? [L.t("Se pasaron", "Over budget"): Paleta.negativo] : [:],
                nota: L.t("Elige una categoría para ver su mes a mes y sus movimientos.",
                          "Pick a category to see its month by month and its transactions.")))
        }
        let meses = presupuesto.porMes(f)
        // «Se pasó» solo existe en los gastos: de un ingreso se ven siempre los
        // doce, que es lo que se quiere mirar (qué meses llegó y cuáles no).
        let doce = estado.verDoceMesesPresupuesto || f.tipo == .ingreso
        let mostrados = doce ? meses
            : meses.filter { $0.real > $0.presupuestado && $0.presupuestado > 0 }
        // Sin centavos: «$2,451.75 / $14,170.00» no cabía en el inspector y se
        // partía en dos líneas; el centavo está en la tabla y en el PDF.
        let pesos: (Centavos) -> String = { c in
            Money.fmt((c + (c >= 0 ? 50 : -50)) / 100 * 100).replacingOccurrences(of: ".00", with: "")
        }
        let nombreMes: (Int) -> String = { m in
            Calendar.current.date(from: DateComponents(year: presupuesto.anio, month: m)).map { L.mesSuelto($0).capitalized } ?? "\(m)"
        }
        var tintas: [String: Color] = [:]
        for m in mostrados where m.real > m.presupuestado && m.presupuestado > 0 && f.tipo == .gasto { tintas[nombreMes(m.mes)] = Paleta.negativo }
        let subtitulo: String = {
            switch f.estado {
            case .sePaso: return L.t("Se pasó \(Money.fmt(f.real - f.presupuestado)) de \(Money.fmt(f.presupuestado))",
                                     "Over by \(Money.fmt(f.real - f.presupuestado)) of \(Money.fmt(f.presupuestado))")
            case .porEncima: return L.t("Por encima \(Money.fmt(f.real - f.presupuestado)) de \(Money.fmt(f.presupuestado))",
                                        "Above by \(Money.fmt(f.real - f.presupuestado)) of \(Money.fmt(f.presupuestado))")
            case .sinPresupuesto: return L.t("Sin presupuesto", "No budget")
            default:
                if f.tipo == .ingreso {
                    return L.t("De \(Money.fmt(f.presupuestado)) · faltan \(Money.fmt(f.presupuestado - f.real))",
                               "Of \(Money.fmt(f.presupuestado)) · \(Money.fmt(f.presupuestado - f.real)) to go")
                }
                return L.t("De \(Money.fmt(f.presupuestado)) · queda \(Money.fmt(f.presupuestado - f.real))",
                           "Of \(Money.fmt(f.presupuestado)) · \(Money.fmt(f.presupuestado - f.real)) left")
            }
        }()
        return .resumen(.init(
            antetitulo: (f.tipo == .ingreso ? L.t("INGRESO", "INCOME") : L.t("GASTO", "EXPENSE")) + " · " + fondos.nombre(f.fondo).uppercased(),
            titulo: Catalogos.etiquetaDeCategoria(f.categoria),
            subtitulo: Money.fmt(f.real) + " · " + subtitulo,
            campos: [],
            estado: f.estado == .sePaso ? L.t("Se pasó", "Over") : f.estado == .cerca ? L.t("Cerca del tope", "Near the limit") : nil,
            tono: f.estado == .sePaso ? .neg : f.estado == .cerca ? .aviso : .ok,
            tintas: tintas,
            titulo2: L.t("MES A MES · PRES. / REAL", "MONTH BY MONTH · BUDGET / ACTUAL"),
            campos2: mostrados.map { (nombreMes($0.mes), "\(pesos($0.presupuestado)) / \(pesos($0.real))") },
            nota: doce ? nil
                : mostrados.isEmpty ? L.t("Ningún mes se pasó.", "No month went over.")
                : L.t("Solo los meses que se pasaron.", "Only the months that went over."),
            acciones: (f.tipo == .ingreso ? [] : [
                AccionInspector(titulo: estado.verDoceMesesPresupuesto ? L.t("Solo los que se pasaron", "Only the ones over")
                                                                       : L.t("Ver los 12", "See all 12")) {
                    estado.verDoceMesesPresupuesto.toggle()
                },
            ]) + [
                AccionInspector(titulo: L.t("Ver movimientos", "Show transactions"), principal: true) {
                    PantallaPresupuestoMac.verMovimientos(f, anio: presupuesto.anio, en: estado)
                },
            ]))
    }

    /// **Fondos**: con el detalle abierto y un traspaso elegido, el traspaso
    /// con quién y cuándo, y sus dos acciones (F5 nota 8); si no, el fondo.
    private func fichaDeFondos() -> FichaInspector {
        let escribe = Permisos.vigentes(sesion).escribe
        if fondoAbierto != nil, let sel = selTraspaso, sel.hasPrefix("t:"),
           let t = fondos.traspasos.first(where: { "t:" + $0.id == sel }) {
            let anotado = t.creadoEn.flatMap(Fechas.desdeISO).map {
                L.formateador(L.t("d MMM, h:mm a", "MMM d, h:mm a")).string(from: $0).replacingOccurrences(of: ".", with: "")
            }
            // C12e: el traspaso de un mes cerrado no se toca; se hace otro.
            let candado = CandadoDeMeses.compartido, p = CandadoDeMeses.periodo(delDia: t.fecha), cerrado = candado.bloqueado(periodo: p)
            let abierto = candado.mesAbierto.map(FechasCierre.mes) ?? ""
            let otro = !cerrado ? [] : [AccionInspector(titulo: L.t("Hacer un traspaso en \(abierto)", "Make a transfer in \(abierto)"), principal: true, activa: escribe) {
                estado.traspasoPedido = PedidoTraspaso(a: t.a)
            }]
            return .resumen(.init(
                antetitulo: L.t("TRASPASO", "TRANSFER"),
                titulo: Money.fmt(t.monto),
                subtitulo: "\(fondos.nombre(t.de)) → \(fondos.nombre(t.a))",
                campos: [
                    (L.t("Fecha", "Date"), Fechas.diaLegible(Fechas.claveDia(t.fecha))),
                    (L.t("Motivo", "Reason"), t.motivo ?? "—"),
                    (L.t("Acta", "Minutes"), fondos.folioActa(t.acta) ?? "—"),
                    (L.t("Lo hizo", "Made by"), t.registradoPor.flatMap { $0.isEmpty ? nil : $0 } ?? "—"),
                    (L.t("Anotado", "Recorded"), anotado ?? "—"),
                ],
                estado: cerrado ? FranjaMesCerradoMac.titulo(p) : nil,
                tono: .neu,
                nota: cerrado ? FranjaMesCerradoMac.texto(p, .traspaso) : L.t("Eliminarlo devuelve los \(Money.fmt(t.monto)) a \(fondos.nombre(t.de)). Queda en el Registro.",
                          "Deleting it returns the \(Money.fmt(t.monto)) to \(fondos.nombre(t.de)). It stays in the Log."),
                acciones: otro + [
                    AccionInspector(titulo: L.t("Editar traspaso…", "Edit transfer…"), activa: escribe && !cerrado) {
                        estado.traspasoPedido = PedidoTraspaso(original: t)
                    },
                    AccionInspector(titulo: L.t("Eliminar traspaso…", "Delete transfer…"), activa: escribe && !cerrado) {
                        estado.traspasoABorrar = t
                    },
                ]))
        }
        let id = fondoAbierto.map { $0.id } ?? selFondo.flatMap { $0.isEmpty ? nil : $0 }
        return .fondo(id, abrir: { fondoAbierto = FondoElegido(id: id) },
                      traspaso: escribe ? { estado.traspasoPedido = PedidoTraspaso(a: id) } : nil)
    }

    /// **La ficha de un asunto por revisar**: qué es, lo que se sabe de él
    /// (`campos`, y en un duplicado el otro movimiento) y las dos decisiones
    /// que el Mac ya toma en la tarjeta, Aprobar y Devolver.
    private func fichaDeRevision(_ r: Revision) -> FichaInspector {
        if r.tipo == .noEntro { return .noEntro(r) }
        let botones = r.acciones.filter { [.aprobar, .devolver, .traspaso, .cambiarFondo, .verPresupuesto, .enterado, .verCierre].contains($0.kind) }
        let escribe = Permisos.vigentes(sesion).escribe
        let tinta: (CampoRevision) -> Color? = {
            $0.resalte == .verde ? Paleta.brand : $0.resalte == .rojo ? Paleta.negativo : nil
        }
        var tintas: [String: Color] = [:]
        for c in r.campos + r.camposSecundarios { if let t = tinta(c) { tintas[c.label] = t } }
        return .resumen(.init(
            antetitulo: r.tipo.etiqueta.uppercased(),
            titulo: r.concepto,
            subtitulo: r.detalleLista,
            campos: r.campos.map { ($0.label, $0.valor) },
            estado: r.archivado ? L.t("Solo para enterarse", "Just so you know")
                                : L.t("Espera una decisión", "Needs a decision"),
            tono: r.archivado ? .neu : .aviso,
            tintas: tintas,
            titulo2: r.camposSecundarios.isEmpty ? nil : r.seccionSecundaria,
            campos2: r.camposSecundarios.map { ($0.label, $0.valor) },
            nota: r.notaPie,
            acciones: botones.map { ac in
                let deFondo = ac.kind == .traspaso || ac.kind == .cambiarFondo
                return AccionInspector(titulo: ac.label, principal: ac.kind == .aprobar || ac.kind == .traspaso || ac.kind == .verCierre,
                                       activa: (!deFondo && ac.kind != .enterado) || escribe) {
                    if deFondo || ac.kind == .verPresupuesto || ac.kind == .verCierre { PantallaRevisar.abrir(r, ac.kind, en: estado); return }
                    Task {
                        await registroDeRevisiones.resolver(r, kind: ac.kind)
                        await MotorSincronizacion.compartido.sincronizar()
                    }
                }
            }))
    }

    /// La ficha del acta (8h): quién preside y firma, y los dos pasos que le
    /// quedan — pedir las firmas y cerrarla.
    private func fichaDeActa(_ a: Acta) -> FichaInspector {
        let falta = L.t("Falta", "Missing")
        let firmable = PantallaActas.puedePedirFirmas(a)
        let completa = PantallaActas.datosQueFaltan(a).isEmpty
        let todas = PantallaActas.firmasHechas(a) == RolFirmaActa.allCases.count
        let cerrada = a.estado == .cerrada || a.estado == .archivada
        let fecha = Fechas.desdeTexto(a.fecha).map {
            let f = L.formateador(L.t("EEEE d MMM yyyy", "EEEE, MMM d, yyyy"))
            f.timeZone = TimeZone(identifier: "UTC")
            return f.string(from: $0)
        } ?? a.fecha
        return .resumen(.init(
            antetitulo: [a.folio, a.tipo.etiqueta.uppercased()].filter { !$0.isEmpty }.joined(separator: " · "),
            titulo: a.titulo,
            subtitulo: fecha,
            campos: [
                (L.t("Tipo", "Type"), a.tipo.etiqueta),
                (L.t("Preside", "Chair"), a.preside.isEmpty ? falta : a.preside),
                (L.t("Secretario", "Secretary"), a.secretario.isEmpty ? falta : a.secretario),
                (L.t("Presentes", "Present"), a.presentes.isEmpty ? L.t("Miembros convocados", "Members called")
                                                                   : "\(a.presentes.count)"),
                (L.t("Acuerdos", "Resolutions"), "\(a.items.count)"),
            ],
            estado: a.estado.etiqueta,
            tono: TonoMac(a.estado.estadoVisual),
            titulo2: L.t("FIRMAS", "SIGNATURES"),
            campos2: RolFirmaActa.allCases.map { rol in
                let f = a.firmas.first { $0.rol == rol && $0.firmado }
                return (PantallaActas.rolCorto(rol),
                        f.map { x in x.fecha.map { Fechas.diaLegible($0) } ?? L.t("Firmada", "Signed") }
                            ?? L.t("Pendiente", "Pending"))
            },
            acciones: [
                AccionInspector(titulo: L.t("Pedir firmas…", "Collect signatures…"), principal: true,
                                activa: firmable,
                                ayuda: PantallaActas.admiteFirmas(a) && !completa
                                    ? L.t("Primero quién presidió y el secretario", "First the chair and the secretary")
                                    : nil) { estado.pedido = .firmasActa },
                // Con los nombres y las tres firmas, la misma regla del iPad:
                // cerrar la deja de solo lectura, y sin secretario no se cierra.
                AccionInspector(titulo: L.t("Cerrar acta", "Close minutes"), activa: completa && todas && !cerrada,
                                ayuda: !completa ? L.t("Faltan quién presidió o el secretario",
                                                       "The chair or the secretary is missing")
                                    : todas ? nil : L.t("Primero hacen falta las tres firmas",
                                                        "All three signatures are needed first")) {
                    Task {
                        await actas.cerrarActa(id: a.id)
                        await MotorSincronizacion.compartido.sincronizar()
                    }
                },
            ]))
    }

    /// La ficha del culto (8i): quién dirige y predica, cuánta gente y cuánto
    /// del rol está cubierto, con los dos botones que lo completan.
    private func fichaDeServicio(_ s: Servicio) -> FichaInspector {
        let falta = L.t("Falta", "Missing")
        let filas = s.puestos.isEmpty ? Puestos.habituales.count : s.puestos.count
        let hechos = s.puestos.filter(\.asignado).count
        let fecha = Fechas.desdeTexto(s.fecha).map {
            let f = L.formateador(L.t("EEEE d MMM yyyy", "EEEE, MMM d, yyyy"))
            f.timeZone = TimeZone(identifier: "UTC")
            return f.string(from: $0)
        } ?? s.fechaLegible
        let rol = L.t("Rol", "Roster")
        return .resumen(.init(
            antetitulo: L.t("SERVICIO", "SERVICE"),
            titulo: s.titulo,
            subtitulo: fecha,
            campos: [
                (L.t("Dirige", "Leads"), s.dirige.isEmpty ? falta : s.dirige),
                (L.t("Predica", "Preaches"), s.predica.isEmpty ? falta : s.predica),
                (L.t("Asistencia", "Attendance"), s.totalAsistencia == 0 ? "—"
                    : L.t("\(s.totalAsistencia) personas", "\(s.totalAsistencia) people")),
                (rol, L.t("\(hechos) de \(filas)", "\(hechos) of \(filas)")),
                (L.t("Visitas", "Visitors"), "\(s.visitantes.count)"),
            ],
            estado: PantallaServicios.etiqueta(s.estadoRoster),
            tono: PantallaServicios.tono(s.estadoRoster),
            tintas: hechos < filas ? [rol: Paleta.aviso] : [:],
            acciones: [
                AccionInspector(titulo: L.t("Asignar equipo", "Assign team"), principal: true,
                                activa: hechos < filas) { estado.pedido = .equipoServicio },
                AccionInspector(titulo: L.t("Tomar asistencia…", "Take attendance…")) {
                    estado.pedido = .asistenciaServicio
                },
            ]))
    }

    /// La ficha de la carta (8k): a quién va, qué le falta para emitirse y
    /// los dos botones. Con huecos en el texto «Emitir» se apaga: saldría
    /// impresa con las llaves.
    private func fichaDeCarta(_ c: CartaEmitida) -> FichaInspector {
        let falta = L.t("Falta", "Missing")
        let huecos = PantallaCartas.huecos(c)
        let borrador = c.estado == "borrador"
        let firma = L.t("Firma", "Signature")
        var campos: [(String, String)] = [
            (L.t("Destinatario", "Recipient"), c.destinatarioNombre.isEmpty ? falta : c.destinatarioNombre),
        ]
        campos += huecos.map { (PantallaCartas.rotuloHueco($0), falta) }
        campos.append((firma, c.firmas.first ?? (borrador ? falta : "—")))
        if !c.lugarEmision.isEmpty { campos.append((L.t("Lugar", "Place"), c.lugarEmision)) }
        let faltan = huecos.count + (c.firmas.isEmpty ? 1 : 0)
        var nota: String? = nil
        if borrador {
            var partes: [String] = []
            if faltan > 0 {
                partes.append(faltan == 1 ? L.t("Falta 1 dato para emitir.", "1 detail missing to issue.")
                                          : L.t("Faltan \(faltan) datos para emitir.", "\(faltan) details missing to issue."))
            }
            // Si otra carta ya salió con los mismos huecos, se avisa (8k).
            if !huecos.isEmpty, let otra = cartas.emitidas.first(where: {
                $0.id != c.id && $0.estado != "borrador" && $0.destinatarioNombre == c.destinatarioNombre
                    && PantallaCartas.huecos($0) == huecos
            }) {
                partes.append(L.t("Ojo: la carta \(otra.folio) ya se emitió con esos mismos huecos.",
                                  "Note: letter \(otra.folio) was already issued with the same gaps."))
            }
            // Solo mientras el folio sea «P-N»: un borrador que ya subió trae
            // su CAR-2026-… y el aviso decía lo contrario de lo que se veía.
            if FolioCarta.seqProvisional(de: c.folio) != nil {
                partes.append(L.t("El folio definitivo lo asigna el servidor al sincronizar.",
                                  "The definitive folio is assigned by the server when this Mac syncs."))
            }
            nota = partes.isEmpty ? nil : partes.joined(separator: " ")
        }
        return .resumen(.init(
            antetitulo: [c.estadoLegible.uppercased(), c.folio].joined(separator: " · "),
            titulo: c.tipo.titulo,
            subtitulo: [c.destinatarioNombre, Fechas.diaLegible(c.fechaEmision)]
                .filter { !$0.isEmpty }.joined(separator: " · "),
            campos: campos,
            estado: c.estadoLegible,
            tono: PantallaCartas.tono(c.estado),
            nota: nota,
            acciones: (borrador && faltan > 0 ? [
                // El handoff (8k) dibuja «Falta» y «Emitir» apagado, pero no
                // dónde se llena: lo eligió Iván, botón y hoja (18-oct).
                AccionInspector(titulo: L.t("Completar datos…", "Fill in details…"),
                                principal: !huecos.isEmpty) {
                    estado.pedido = .completarCarta
                },
            ] : []) + (borrador ? [
                AccionInspector(titulo: L.t("Emitir carta…", "Issue letter…"), principal: huecos.isEmpty,
                                activa: huecos.isEmpty,
                                ayuda: huecos.isEmpty ? nil : L.t("Faltan datos en el texto de la carta",
                                                                  "The letter text has missing details")) {
                    estado.pedido = .emitirCarta
                },
            ] : []) + [
                AccionInspector(titulo: L.t("Vista previa PDF", "PDF preview")) { estado.pedido = .pdfCarta },
            ]))
    }

    /// La ficha de la actividad elegida (8l), o la del día si no tiene ninguna.
    private func fichaDeAgenda() -> FichaInspector {
        let delDia = agenda.eventos(dia: agenda.diaSeleccionado)
        let fechaDia = agenda.fechaSeleccionada
        guard let e = delDia.first(where: { $0.id == selEvento }) ?? delDia.first else {
            return .resumen(.init(
                antetitulo: L.formateador(L.t("EEEE d MMM", "EEEE, MMM d")).string(from: fechaDia).uppercased(),
                titulo: L.t("Sin actividades", "Nothing scheduled"),
                subtitulo: L.t("Nada anotado para este día", "Nothing on this day"),
                campos: [],
                acciones: [AccionInspector(titulo: L.t("Nueva actividad", "New activity"), principal: true) {
                    estado.pidiendoAlta = true
                }]))
        }
        let f = Fechas.desdeTexto(e.fecha) ?? fechaDia
        let utc: (String) -> String = { formato in
            let x = L.formateador(formato); x.timeZone = TimeZone(identifier: "UTC"); return x.string(from: f)
        }
        let hoy = Calendar.current.startOfDay(for: Date())
        let dias = Fechas.calendarioUTC.dateComponents([.day],
                       from: Fechas.desdeTexto(Fechas.claveDia()) ?? hoy, to: f).day ?? 0
        let cuando: String = {
            switch dias {
            case 0:  return L.t("Hoy", "Today")
            case 1:  return L.t("Mañana", "Tomorrow")
            case -1: return L.t("Ayer", "Yesterday")
            case let d where d > 1: return L.t("Dentro de \(d) días", "In \(d) days")
            default: return L.t("Hace \(-dias) días", "\(-dias) days ago")
            }
        }()
        let hora: String = {
            if e.todoDia { return L.t("Todo el día", "All day") }
            guard let h = e.hora, !h.isEmpty else { return L.t("Sin hora", "No time") }
            return [h, e.horaFin ?? ""].filter { !$0.isEmpty }.joined(separator: " – ")
        }()
        var campos: [(String, String)] = [
            (L.t("Fecha", "Date"), utc(L.t("EEE d MMM yyyy", "EEE, MMM d, yyyy"))),
            (L.t("Hora", "Time"), hora),
            (L.t("Responsable", "Owner"), e.responsable.isEmpty ? L.t("Sin asignar", "Unassigned") : e.responsable),
        ]
        if !e.lugar.isEmpty { campos.append((L.t("Lugar", "Place"), e.lugar)) }
        return .resumen(.init(
            antetitulo: utc(L.t("EEEE d MMM", "EEEE, MMM d")).uppercased(),
            titulo: e.titulo,
            subtitulo: cuando,
            campos: campos,
            estado: e.completado ? L.t("Hecha", "Done") : L.t("Sin hacer", "Not done"),
            tono: e.completado ? .ok : .aviso,
            nota: e.descripcion.isEmpty ? nil : e.descripcion,
            acciones: !e.completado ? [
                AccionInspector(titulo: L.t("Marcar como hecha", "Mark as done"), principal: true) {
                    Task {
                        await agenda.marcarHecha(e)
                        await MotorSincronizacion.compartido.sincronizar()
                    }
                },
            ] : e.estadoEvento != "cancelada" ? [
                // Un clic de más en «Marcar como hecha» no tenía vuelta atrás.
                AccionInspector(titulo: L.t("Desmarcar como hecha", "Mark as not done")) {
                    Task {
                        await agenda.desmarcarHecha(e)
                        await MotorSincronizacion.compartido.sincronizar()
                    }
                },
            ] : []))
    }

    private func serie(en vm: MovimientosViewModel) -> FichaInspector? {
        estado.serieElegida.flatMap { id in vm.recurrentes.first { $0.id == id } }.map(FichaInspector.serie)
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

        // La flecha atrás de lo que se abre dentro del cierre (C3, C7).
        if estado.seccion == .cierre && !estado.cierre.pila.isEmpty {
            ToolbarItem(placement: .navigation) {
                Button { estado.cierre.pila.removeLast() } label: { Label(L.t("Atrás", "Back"), systemImage: "chevron.left") }
                    .keyboardShortcut("[", modifiers: .command)
                    .help(L.t("Atrás (⌘[)", "Back (⌘[)"))
                    .accessibilityIdentifier("atrasCierre")
            }
        }

        // **El título grande con su subtítulo** (handoff 9, 8a–8m: «título
        // grande con subtítulo»): 20 pt en negrita y debajo de qué va la
        // pantalla, como en el iPad. Sin la cápsula de cristal que el sistema
        // pone a cada elemento de la barra: es un rótulo, no un botón.
        ToolbarItem(placement: .navigation) {
            VStack(alignment: .leading, spacing: 0) {
                Text(estado.seccion == .fondos ? (fondoAbierto.map { fondos.nombre($0.id) } ?? estado.seccion.titulo)
                     : estado.seccion == .presupuesto ? L.t("Presupuesto \(String(presupuesto.anio))", "\(String(presupuesto.anio)) budget")
                     : estado.seccion == .cierre ? estado.cierre.titulo
                     : estado.seccion.titulo)
                    .font(.sistema(size: 20, weight: .bold))
                    .kerning(-0.3)
                if !subtitulo.isEmpty {
                    Text(subtitulo)
                        .font(.sistema(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            // **Un hueco fijo y alineado a la izquierda.** Con `fixedSize` la
            // barra guardaba el ancho del título de la pantalla anterior: uno
            // más largo se salía por la izquierda, encima del botón de la
            // barra lateral (Aportantes), y uno más corto quedaba corrido.
            .frame(width: Letra.pt(340), alignment: .leading)
            .padding(.leading, 6)
        }
        .sharedBackgroundVisibility(.hidden)
        // Empuja lo demás a su sitio: sin selector de periodo en medio, los
        // botones se pegaban al título y se montaban encima (Aportantes).
        ToolbarSpacer(.flexible)

        // **El selector de periodo solo donde significa algo**: Ingresos y
        // Gastos, que es donde lo lee alguien (`MovimientosViewModel.intervalo`).
        // En Inicio, Reportes y Depósitos salía también y no hacía nada;
        // Reportes ya tiene el suyo.
        if muestraPeriodo {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Button { estado.moverPeriodo(-1) } label: { Image(systemName: "chevron.left") }
                        .help(L.t("Periodo anterior", "Previous period"))
                    Picker("", selection: $estado.periodo) {
                        ForEach(EstadoVentana.Periodo.allCases) { p in
                            Text(p.titulo).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Button { estado.moverPeriodo(1) } label: { Image(systemName: "chevron.right") }
                        .help(L.t("Periodo siguiente", "Next period"))
                    // Solo fuera del periodo de hoy: es el camino de vuelta.
                    if !estado.esPeriodoActual {
                        Button(L.t("Hoy", "Today")) { estado.ancla = Date() }
                    }
                }
            }
        }

        if estado.seccion == .cierre {
            ToolbarItem(placement: .primaryAction) { BarraCierreMac() }
                .sharedBackgroundVisibility(.hidden)
        }

        // El filtro del Registro por área va encima de su tabla (8m), no aquí.

        // «Constancias anuales…» en la barra de Aportantes (decisión 1.e).
        if estado.seccion == .miembros {
            ToolbarItem(placement: .primaryAction) {
                Button { estado.pidiendoConstancias = true } label: {
                    Label(L.t("Constancias anuales…", "Annual statements…"), systemImage: "doc.text.below.ecg")
                        .labelStyle(.titleAndIcon)
                }
                .help(L.t("Las constancias del año, para todos o para los elegidos", "The year’s statements, for everyone or the selected"))
            }
        }

        // **«Fondo: Todos»** a la izquierda del +, en Ingresos y Gastos (F12
        // nota 7), solo si la iglesia separa fondos. Los totales de arriba
        // salen de `itemsFiltrados`, así que siguen al filtro solos.
        if let vm = vmActual, fondos.hayFondos {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("", selection: Binding(get: { vm.filtroFondo }, set: { vm.filtroFondo = $0 })) {
                        Text(L.t("Todos", "All")).tag(String?.none)
                        Text(fondos.general).tag(Optional(""))
                        ForEach(fondos.fondos) { f in
                            if f.restringido {
                                Label(f.nombre, systemImage: "lock.fill").tag(Optional(f.id))
                            } else {
                                Text(f.nombre).tag(Optional(f.id))
                            }
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(L.t("Fondo: ", "Fund: ")
                         + (vm.filtroFondo.map { $0.isEmpty ? fondos.general : fondos.nombre($0) } ?? L.t("Todos", "All")))
                }
                .help(L.t("Filtrar por fondo", "Filter by fund"))
            }
        }

        // En el cierre no se crea nada: su barra lleva el año y «Revisar y cerrar».
        if estado.seccion != .cierre {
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
        }

        // En Banco no: la bandeja trae su propio inspector, siempre a la vista,
        // y este botón salía apagado al lado del + (Iván, 7-oct).
        if estado.seccion != .banco && estado.seccion != .cierre {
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
        case .ingresos, .gastos, .fondos: return true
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
        if estado.seccion == .fondos { return estado.tituloPeriodo }
        if estado.seccion == .presupuesto { return presupuesto.estadoLegible }
        if estado.seccion == .cierre { return estado.cierre.subtitulo }
        if let vm = vmActual {
            let n = vm.itemsFiltrados.count
            let registros = n == 1 ? L.t("registro", "record") : L.t("registros", "records")
            // Sin el total: lo dicen las tarjetas de arriba de la tabla.
            let cuenta = "\(n) \(registros)"
            // **El periodo va DELANTE**, como en el handoff ("September 2026 ·
            // 14 records · $19,257.15"). Sin él, "14 registros · $19.257,15"
            // no dice de cuándo, y esta pantalla siempre está encuadrada en un
            // mes: es el dato que le da sentido a los otros dos.
            if vm.intervalo != nil { return "\(estado.tituloPeriodo) · \(cuenta)" }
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
            let n = depositos.todos.count
            let c = n == 1 ? L.t("corte", "batch") : L.t("cortes", "batches")
            let pend = depositos.pendientesCount
            // El handoff encabeza con lo DEPOSITADO ("$58,965.55 banked this
            // month"), que es la cifra que se busca aquí; lo que sigue en caja
            // se añade detrás y solo si queda algo.
            // Del mes y no de siempre: con todos los cortes a la vista, la suma
            // de años no es dinero que esté hoy en el banco.
            let banco = Corte.depositadoEsteMes(depositos.todos)
            // Sin nada depositado no se dice «$0.00 en el banco»: es ruido
            // delante de lo que sí importa, lo que sigue en caja (QA, 3-oct).
            let base = banco == 0 ? "\(n) \(c)"
                : L.t("\(n) \(c) · \(Money.fmt(banco)) depositado este mes",
                      "\(n) \(c) · \(Money.fmt(banco)) banked this month")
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
            return estado.seccionAjustes.titulo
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
/// El campo «Filtrar» de la barra, menos en el cierre, donde no hay lista que
/// filtrar. Va en el contenido y no en la ventana entera: quitarlo cambia la
/// identidad de lo que envuelve, y así solo es la pantalla que ya cambiaba.
private struct BuscadorDeLaBarra: ViewModifier {
    let texto: Binding<String>?
    func body(content: Content) -> some View {
        if let texto { content.searchable(text: texto, placement: .toolbar, prompt: L.t("Filtrar", "Filter")) } else { content }
    }
}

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
/// **Al administrador le ofrece suscribirse** (12-nov), igual que la del
/// iPhone. Hasta entonces no decía dónde se renovaba: llevó un «Renovar en
/// tamio.church» mientras el Mac solo se bajaba de la web, y se quitó el 1-oct
/// porque la 3.1.3(f) no dejaba mandar a pagar fuera. Ahora la compra está
/// dentro (`SuscripcionApple`): un botón a la derecha, solo para quien
/// administra y solo si comprar tiene sentido (`compraEnLaApp`).
private struct FranjaSuscripcionMac: View {
    private var cfg = ConfiguracionIglesiaViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var comprando = false
    @State private var tienda = SuscripcionApple.compartido

    private var puedeSuscribir: Bool {
        sesion?.perfil.rol == .administrador && cfg.config.compraEnLaApp() == .ofrecer
    }

    var body: some View {
        if cfg.config.nuncaSuscrita && sesion?.perfil.rol == .administrador {
            invitacion
        } else if !ModoRevision.sinLogin {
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

    /// La de la iglesia que nunca se ha suscrito: verde e invitando, no roja.
    private var invitacion: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock").padding(.trailing, 4)
            Text(tienda.tituloDeInvitacion).fontWeight(.bold)
            Text("· " + L.t("Por ahora Tamio está en solo lectura", "For now, Tamio is read-only"))
                .fontWeight(.medium)
            Spacer(minLength: 0)
            Button(L.t("Suscribirse…", "Subscribe…")) { comprando = true }
                .buttonStyle(.plain)
                .fontWeight(.bold)
                .underline()
        }
        .font(.sistema(size: 12.5))
        .foregroundStyle(Paleta.sobreRelleno)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(Paleta.brand)
        .task { if tienda.pruebaDisponible == nil { await tienda.mirarPrueba() } }
        .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
    }

    private func franja(_ texto: String, fondo: Color, tinta: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
            Text(texto)
            Spacer(minLength: 0)
            if puedeSuscribir {
                Button(L.t("Suscribirse…", "Subscribe…")) { comprando = true }
                    .buttonStyle(.borderless)
                    .underline()
            }
        }
        .font(.sistema(size: 12, weight: .semibold))
        .foregroundStyle(tinta)
        .tint(tinta)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(fondo)
        .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
    }
}
