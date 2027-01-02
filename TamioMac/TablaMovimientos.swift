import SwiftUI
import AppKit

/// **La tabla de Ingresos y Gastos.**
///
/// Es un `Table` de verdad y no una lista de filas dibujadas a mano: en el Mac
/// se espera poder ordenar por una columna pulsando su cabecera, arrastrar el
/// borde para ensancharla y recorrer la selección con las flechas. Todo eso
/// sale gratis con `Table` y habría que escribirlo entero con una `List`.
struct TablaMovimientos: View {
    let vm: MovimientosViewModel
    @Environment(EstadoVentana.self) private var estado
    @Environment(\.openWindow) private var abrirVentana
    @Binding var seleccion: Set<Movimiento.ID>
    /// «Visto en el banco» (M4): la columna Banco, solo con un banco conectado.
    @State private var marcas = MarcasBancoMac.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var candado = CandadoDeMeses.compartido

    /// **Quién puede borrar, y por qué se pregunta.** El permiso vive en
    /// Supabase con un disparador que deshace la baja de un tesorero sin él;
    /// enseñar la orden igualmente haría que la fila desapareciera y volviera
    /// a la siguiente sincronización sin que nadie supiera por qué. Es la
    /// misma comprobación que hace `MovimientosView` en iOS.
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    private var puedeEliminar: Bool {
        Permisos(rol: sesion?.perfil.rol ?? .administrador,
                 iglesia: ConfiguracionIglesiaViewModel.compartido.config)
            .puedeEliminarMovimientos
    }

    /// Lo que espera confirmación. Vacío mientras no se pida nada.
    @State private var aEliminar: [Movimiento] = []

    /// **Por fecha y de la más reciente hacia abajo**, que es como se mira un
    /// libro: lo último que se capturó es lo que se está comprobando.
    @State private var orden = [KeyPathComparator(\Movimiento.fecha, order: .reverse)]

    private var filas: [Movimiento] { vm.itemsFiltrados.sorted(using: orden) }

    /// **A media pantalla la tabla suelta el Método y estrecha el resto**
    /// (handoff 9: «a 900 pt cada tabla suelta la columna que ya está en el
    /// inspector»). Sin eso, a 900 pt el Estado y el IMPORTE quedaban fuera de
    /// la vista y había que desplazarse para saber cuánto dinero era: `Table`
    /// nace en el ancho ideal de sus columnas y no las encoge.
    ///
    /// `ViewThatFits` y no medir el ancho: un `@State` con el ancho cambiaba la
    /// vista a mitad del layout de AppKit y tumbaba la app (`PantallaReportes`).
    /// El `idealWidth` es la suma de los anchos ideales de las seis columnas y
    /// sus márgenes: por debajo, la completa tendría que desplazarse.
    /// El Fondo suma lo suyo cuando la iglesia los separa.
    private var anchoCompleto: CGFloat { (48 + 320 + 120 + 130 + 90 + 120 + (fondos.hayFondos ? 110 + 17 : 0) + 6 * 17 + 32) * Letra.escala }
    private var conBanco: Bool { marcas.hayBanco && Permisos.vigentes(sesion).veBanco }

    var body: some View {
        @Bindable var estado = estado
        VStack(spacing: 14) {
            // C12: el mes que se mira, a la derecha del periodo.
            let mes = Fechas.clavePeriodo(estado.intervalo.start)
            if estado.periodo == .mes, candado.bloqueado(periodo: mes) {
                MarcaMac(candado.previo(mes) ? L.t("Mes bloqueado", "Month locked") : L.t("Mes cerrado", "Month closed"), "lock", Paleta.brand)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.bottom, -4)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("mesCerrado")
            }
            FranjaKPIMac(kpis: kpis)
                .task(id: estado.recarga) { await fondos.cargar() }
            if enCurso, !vm.recurrentes.isEmpty {
                RecurrentesMac(vm: vm)
                RotuloSeccionMac(estado.periodo == .mes ? FechasCierre.Mes(mes) : estado.tituloPeriodo)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4).padding(.bottom, -6)
            }
            ViewThatFits(in: .horizontal) {
                tabla(estrecha: false)
                    .frame(minWidth: 0, idealWidth: anchoCompleto, maxWidth: .infinity, maxHeight: .infinity)
                tabla(estrecha: true)
            }
            .tablaEnTarjetaMac()
            // La tarjeta mide lo que sus filas (handoff 9: «ya no hay filas
            // vacías»); con muchas, llega abajo y la tabla se desplaza.
            .frame(maxHeight: AltoTablaMac.para(filas: filas.count, alto: max(estado.altoDeFila, Letra.pt(50))))
            Spacer(minLength: 0)
        }
        .margenPantallaMac()
        // **El ⌘D tiene que funcionar sin abrir el menú.** Un atajo dentro de
        // un menú contextual solo responde mientras el menú está abierto; este
        // botón invisible es el que lo cumple con la fila seleccionada, igual
        // que el ⌘C de una tabla del Finder.
        .background {
            Button(L.t("Duplicar", "Duplicate")) {
                if let m = seleccionUnica { duplicar(m) }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(seleccionUnica == nil)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            // ⌘E, por lo mismo: un movimiento o un recurrente, el elegido.
            Button(L.t("Editar", "Edit")) {
                if let m = seleccionUnica { estado.editando = m } else { estado.editandoSerie = serieElegida }
            }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!escribe || (seleccionUnica.map { candado.bloqueado($0.fecha) } ?? (serieElegida == nil)))
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            // El ⌘R, por lo mismo que el ⌘D.
            Button(L.t("Aprobar", "Approve")) { aprobar(seleccionPendiente) }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(seleccionPendiente.isEmpty)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        // **Actúa sobre TODA la selección, no sobre la fila pulsada.** Una
        // tabla de Mac selecciona muchas y el menú sale de la selección; borrar
        // solo una de las seis marcadas sería la sorpresa, no lo contrario. Por
        // eso el aviso dice cuántas y cuánto dinero se lleva.
        .confirmationDialog(tituloDelBorrado,
                            isPresented: Binding(get: { !aEliminar.isEmpty },
                                                 set: { if !$0 { aEliminar = [] } }),
                            titleVisibility: .visible) {
            Button(L.t("Eliminar", "Delete"), role: .destructive) { eliminarConfirmados() }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { aEliminar = [] }
        } message: {
            Text(L.t("Se va del libro de la iglesia y de todos los aparatos. El Registro guarda quién lo hizo.",
                     "It leaves the church's books and every device. The Log keeps who did it."))
        }
        // La ficha de la derecha es una sola: elegir abajo suelta lo de arriba.
        .onChange(of: seleccion) { if !seleccion.isEmpty { estado.serieElegida = nil } }
        .onChange(of: estado.serieElegida) { if estado.serieElegida != nil { seleccion = [] } }
        .sheet(item: $estado.editando) { m in HojaEditarMovimientoMac(m: m, vm: vm) }
        .sheet(item: $estado.editandoSerie) { r in HojaEditarSerieMac(r: r, vm: vm) }
        .preguntaPararSerie($estado.parandoSerie, vm: vm)
    }

    private var escribe: Bool { Permisos.vigentes(sesion).escribe }
    private var serieElegida: MovimientoRecurrente? { vm.recurrentes.first { $0.id == estado.serieElegida } }
    /// Los recurrentes hablan de «este mes»: en otro periodo no salen.
    private var enCurso: Bool { estado.intervalo.contains(ModoRevision.hoy) }

    private func tabla(estrecha: Bool) -> some View {
        Table(filas, selection: $seleccion, sortOrder: $orden) {

            // **El día grande a la izquierda** (handoff 9): «MIÉ» y «7». Sin
            // rótulo, como en el diseño; se sigue ordenando por fecha.
            TableColumn("", value: \.fecha) { m in
                DiaMac(fecha: m.fecha)
                    // **El alto de fila se fija en la PRIMERA columna.**
                    // `Table` no tiene ajuste de alto de fila: la fila mide lo
                    // que mida su celda más alta, así que basta con una.
                    .frame(height: max(estado.altoDeFila, Letra.pt(50)))
            }
            .anchoTamio(min: 44, ideal: 48, max: 56)

            // **El concepto con su icono y el detalle debajo**: el folio y
            // quién está al otro lado, que antes eran dos columnas más.
            TableColumn(L.t("Concepto", "Concept"), value: \.categoria) { m in
                // El logo de Plaid, con la regla del iPhone: solo si la línea
                // emparejada lo trae y ya no está pendiente.
                CeldaPrincipalMac(glifo: m.esIngreso ? .ingreso : .gasto,
                                  titulo: Catalogos.etiquetaDeCategoria(m.categoria),
                                  detalle: detalle(m),
                                  logo: marcas.vistos[m.id].flatMap { l in
                                      l.pendiente ? nil : l.logoUrl.flatMap(URL.init(string:))
                                  })
            }
            // Con el banco conectado hay una columna más: a 1280 el Monto salía
            // sin su último centavo.
            .anchoTamio(min: 160, ideal: !estrecha ? 320 : conBanco ? 180 : 220)

            // El método ya sale en el inspector: es la que se suelta.
            if !estrecha {
                TableColumn(L.t("Método", "Method"), value: \.metodo) { m in
                    Text(Catalogos.etiquetaDeMetodo(m.metodo)).font(.sistema(size: 13))
                }
                .anchoTamio(min: 88, ideal: 120, max: 160)
            }

            // F3 nota 5: el fondo, con el General en gris. Solo si la iglesia
            // separa fondos, y se suelta en la ventana estrecha como el método.
            if !estrecha && fondos.hayFondos {
                TableColumn(L.t("Fondo", "Fund")) { m in
                    if let f = fondos.fondo(m.fondo) {
                        HStack(spacing: 4) {
                            if f.restringido { Image(systemName: "lock.fill").font(.sistema(size: 10)) }
                            Text(f.nombre)
                        }
                        .font(.sistema(size: 13))
                        .foregroundStyle(f.restringido ? Paleta.morado : .primary)
                    } else {
                        Text(L.t("General", "General")).font(.sistema(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .anchoTamio(min: 80, ideal: 110, max: 160)
            }

            TableColumn(L.t("Estado", "Status"), value: \.ordenDeEstado) { m in
                let e = EstadoFila(m)
                if ComprobantesMac.compartido.subiendo[m.id] != nil {
                    PildoraMac(texto: L.t("Subiendo…", "Uploading…"), tono: .neu)
                } else {
                    PildoraMac(texto: e.texto, tono: e.tono)
                }
            }
            .anchoTamio(min: 104, ideal: estrecha ? 118 : 130, max: 180)

            if conBanco {
                TableColumn(L.t("Banco", "Bank")) { m in
                    CeldaBancoMac(linea: marcas.vistos[m.id], sinLlegar: marcas.sinLlegar.contains(m.id))
                }
                .anchoTamio(min: 70, ideal: 90, max: 130)
            }

            TableColumn(L.t("Monto", "Amount"), value: \.monto) { m in
                // A la derecha y con cifras de ancho fijo: una columna de
                // dinero que no alinea las unidades no se puede recorrer con
                // la vista, que es justo para lo que se mira.
                Text(Money.firmado(m.monto, ingreso: m.esIngreso))
                    .font(.sistema(size: 14, weight: .bold))
                    .monospacedDigit()
                    .modifier(TintaEnFila(tinta: Money.color(ingreso: m.esIngreso)))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .anchoTamio(min: 100, ideal: estrecha ? 112 : 120, max: 180)
        }
        // **Sin rayas alternas, y no es capricho.**
        //
        // `alternatesRowBackgrounds` las pinta en TODO el alto de la tabla,
        // también donde no hay datos: con dos movimientos en pantalla, la
        // ventana se llenaba de cuarenta renglones rayados vacíos. El handoff
        // alterna solo las filas que existen y deja el resto limpio, y entre
        // las dos cosas la que más se parece es no alternar.
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        // **El menú del botón derecho** (Mac 1): Editar, Duplicar, Adjuntar y
        // Copiar; detrás, lo que mueve dinero de sitio o lo quita. Lo que no se
        // puede hacer sale apagado y no escondido, con el porqué delante.
        // "Marcar depositado" y "Devolver a la bandeja" no entran: el primero no
        // existe en ninguna plataforma y el segundo no se sabe si es devolver al
        // tesorero o volver a pendiente. Decidido por Iván el 23-sep.
        .contextMenu(forSelectionType: Movimiento.ID.self) { ids in
            let elegidas = filas.filter { ids.contains($0.id) }
            if let m = elegidas.first { ordenes(m, elegidas) }
        }
    }

    @ViewBuilder
    private func ordenes(_ m: Movimiento, _ elegidas: [Movimiento]) -> some View {
        let una = elegidas.count == 1
        // C12b: el porqué delante.
        let cerrado = elegidas.first { candado.bloqueado($0.fecha) }.map { CandadoDeMeses.periodo($0.fecha) }
        if let p = cerrado {
            let n = candado.nombre(p)
            Text(candado.previo(p) ? L.t("\(n) está bloqueado. Va antes del primer cierre.", "\(n) is locked. It’s before the first close.")
                 : L.t("\(n) está cerrado. Para cambiarlo, hay que reabrirlo.", "\(n) is closed. To change it, it has to be reopened."))
        }
        Button(L.t("Editar…", "Edit…")) { estado.editando = m }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(!una || cerrado != nil || !escribe)
        // Solo con UNA fila: la captura rápida es de un apunte. La copia nace
        // hoy: con el original en un mes cerrado, se dice en cuál.
        let hoy = FechasCierre.mes(CandadoDeMeses.periodo(ModoRevision.hoy))
        Button(cerrado == nil ? L.t("Duplicar", "Duplicate") : L.t("Duplicar en \(hoy)", "Duplicate in \(hoy)")) { duplicar(m) }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(!una || !escribe)
        Button((m.comprobante ?? "").isEmpty ? L.t("Adjuntar comprobante…", "Attach receipt…") : L.t("Reemplazar comprobante…", "Replace receipt…")) {
            ComprobantesMac.compartido.adjuntar(a: m, al: estado)
        }
        .disabled(!una || !escribe || ComprobantesMac.compartido.subiendo[m.id] != nil)
        Menu(L.t("Copiar", "Copy")) {
            Button(L.t("Folio", "Folio")) { copiar(m.folio) }
            Button(L.t("Concepto", "Description")) {
                copiar([Catalogos.etiquetaDeCategoria(m.categoria), quien(m)].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            Button(L.t("Importe", "Amount")) { copiar(Money.fmt(m.monto)) }
        }
        .disabled(!una)
        Divider()
        // **Aprobar ⌘R, solo si hay algo que aprobar.** Pasa por la misma
        // bandeja que Por revisar, así que aprueba igual y deja el mismo Deshacer.
        let aprobables = elegidas.filter { $0.estadoRevision == .pendiente }
        if !aprobables.isEmpty {
            Button(aprobables.count == 1 ? L.t("Aprobar", "Approve") : L.t("Aprobar \(aprobables.count)", "Approve \(aprobables.count)")) { aprobar(aprobables) }
                .keyboardShortcut("r", modifiers: .command)
        }
        if fondos.hayFondos {
            // Un submenú no se apaga con `.disabled`: en un mes cerrado salía
            // encendido y se abría. Apagado, es un renglón.
            if !una || cerrado != nil || !escribe {
                Button(L.t("Cambiar de fondo", "Change fund")) {}.disabled(true)
            } else {
                Menu(L.t("Cambiar de fondo", "Change fund")) {
                    Picker("", selection: Binding(get: { m.fondo ?? "" }, set: { cambiarFondo(m, $0) })) {
                        Text(L.t("Fondo general", "General fund")).tag("")
                        ForEach(fondos.activos + fondos.fondos.filter { !$0.activo && $0.id == m.fondo }) { Text($0.nombre).tag($0.id) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
            }
        }
        if puedeEliminar {
            // Con puntos suspensivos porque pregunta: borra dinero de un libro.
            Button(L.t("Eliminar…", "Delete…"), role: .destructive) { aEliminar = elegidas }
                .disabled(cerrado != nil)
        }
    }

    private func cambiarFondo(_ m: Movimiento, _ fondo: String) {
        var n = m
        n.fondo = fondo.isEmpty ? nil : fondo
        guard n.fondo != m.fondo else { return }
        Task {
            await vm.actualizar(n)
            estado.recargar()
            await fondos.cargarSaldos()
            await MotorSincronizacion.compartido.sincronizar()
        }
    }

    /// «Folio 25 · Ana Torres», o «sin aportante» si no hay nadie.
    private func detalle(_ m: Movimiento) -> String {
        let q = quien(m)
        return "\(L.t("Folio", "Folio")) \(m.folio) · "
            + (q.isEmpty ? (m.esIngreso ? L.t("sin aportante", "no contributor") : L.t("sin beneficiario", "no payee")) : q)
    }

    // MARK: Totales de arriba

    /// **Los totales que importan** (8a/8b): lo recibido o gastado, lo que
    /// queda por hacer y, con banco, cuánto ya se vio allí.
    private var kpis: [KPIMac] {
        let items = vm.itemsFiltrados
        let n = items.count
        let registros = n == 1 ? L.t("1 registro", "1 record") : L.t("\(n) registros", "\(n) records")
        var k: [KPIMac] = []
        if vm.tipo == .ingreso {
            k.append(KPIMac(rotulo: L.t("Recibido", "Received"), valor: Money.fmt(vm.total),
                            color: Paleta.brand, detalle: registros))
            let sin = items.filter(\.sinDepositar)
            let monto = sin.reduce(0) { $0 + $1.monto }
            k.append(KPIMac(rotulo: L.t("Sin depositar", "Not deposited"), valor: Money.fmt(monto),
                            color: monto > 0 ? Paleta.aviso : .primary,
                            detalle: monto > 0 ? L.t("Arma un depósito", "Build a deposit")
                                               : L.t("Todo depositado", "All deposited")))
        } else {
            k.append(KPIMac(rotulo: L.t("Gastado", "Spent"), valor: Money.fmt(vm.total),
                            color: Paleta.negativo, detalle: registros))
            let pendientes = items.filter(\.marcadoPendiente).count
            k.append(KPIMac(rotulo: L.t("Contabilizados", "Posted"),
                            valor: L.t("\(n - pendientes) de \(n)", "\(n - pendientes) of \(n)"),
                            detalle: pendientes > 0 ? L.t("\(pendientes) en revisión", "\(pendientes) in review") : nil,
                            colorDetalle: Paleta.aviso))
        }
        if marcas.hayBanco && Permisos.vigentes(sesion).veBanco {
            let vistos = items.filter { marcas.vistos[$0.id] != nil }.count
            let falta = items.sorted { $0.fecha > $1.fecha }.first { marcas.vistos[$0.id] == nil }
            k.append(KPIMac(rotulo: L.t("Visto en el banco", "Seen at the bank"),
                            valor: L.t("\(vistos) de \(n)", "\(vistos) of \(n)"),
                            detalle: falta.map {
                                L.t("\(Catalogos.etiquetaDeCategoria($0.categoria)) del \(L.formateador("d MMM").string(from: $0.fecha)) sin línea",
                                    "\(Catalogos.etiquetaDeCategoria($0.categoria)) on \(L.formateador("MMM d").string(from: $0.fecha)) not seen")
                            }))
        }
        return k
    }

    private var seleccionPendiente: [Movimiento] {
        filas.filter { seleccion.contains($0.id) && $0.estadoRevision == .pendiente }
    }

    /// Por la bandeja y no escribiendo el estado a mano: el id del asunto es
    /// `tx-<id>-vistoBueno` (`CalculadoraRevisiones.base`), y `resolver` es lo
    /// que ya usan Por revisar y el iPhone.
    private func aprobar(_ movs: [Movimiento]) {
        Task {
            let bandeja = RevisarViewModel.compartido
            await bandeja.cargar()
            for m in movs {
                if let r = bandeja.todos.first(where: { $0.id == "tx-\(m.id)-\(RevisionTipo.vistoBueno.rawValue)" }) {
                    await bandeja.resolver(r, kind: .aprobar)
                }
            }
            await vm.cargar()
            await MotorSincronizacion.compartido.sincronizar()
        }
    }

    private var tituloDelBorrado: String {
        guard aEliminar.count != 1 else {
            let m = aEliminar[0]
            let cat = Catalogos.etiquetaDeCategoria(m.categoria)
            return L.t("¿Eliminar \(cat) de \(Money.fmt(m.monto))?",
                       "Delete \(cat) for \(Money.fmt(m.monto))?")
        }
        let total = Money.fmt(aEliminar.reduce(0) { $0 + $1.monto })
        return L.t("¿Eliminar \(aEliminar.count) movimientos, \(total) en total?",
                   "Delete \(aEliminar.count) entries, \(total) in total?")
    }

    /// **Uno por uno y por el repositorio**, que es quien hace el borrado
    /// lógico —`borrado = 1` más el apunte en la cola de salida— y el apunte
    /// del Registro con copia de lo que decía la fila. Un `DELETE` de verdad no
    /// se podría sincronizar.
    private func eliminarConfirmados() {
        let cuales = aEliminar
        aEliminar = []
        Task {
            for m in cuales {
                await vm.eliminar(m)
                if vm.error != nil { break }
            }
            seleccion.subtract(Set(cuales.map(\.id)))
            estado.recargar()
            // Que el borrado SALGA, por lo mismo que la captura rápida: si la
            // app no se va al fondo, la vuelta de "volver al frente" no llega y
            // la baja se quedaría en la cola hasta el próximo arranque.
            await MotorSincronizacion.compartido.sincronizar()
        }
    }

    /// La fila elegida, si es una sola. Con varias no hay "el" movimiento que
    /// duplicar.
    private var seleccionUnica: Movimiento? {
        guard seleccion.count == 1, let id = seleccion.first else { return nil }
        return filas.first { $0.id == id }
    }

    /// **Duplicar no guarda: abre la captura rápida ya rellena.**
    ///
    /// Se copian el tipo, la categoría, el método y el importe, que es lo que
    /// se repite entre dos sobres iguales. La persona, la nota y la fecha NO:
    /// son de cada apunte, y heredarlas metería en el libro un aporte con el
    /// nombre y el día de otro. El folio lo asigna el repositorio al guardar,
    /// como siempre. La plantilla viaja por `EstadoVentana` porque la captura
    /// es otra escena y no hay otro sitio que vean las dos.
    private func duplicar(_ m: Movimiento) {
        estado.plantillaCaptura = .init(m)
        abrirVentana(id: CapturaRapida.idVentana)
    }

    private func copiar(_ texto: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(texto, forType: .string)
    }

    /// Quién está al otro lado: el aportante en un ingreso, el beneficiario en
    /// un gasto. La misma columna no significa lo mismo en las dos pantallas.
    private func quien(_ m: Movimiento) -> String {
        (m.esIngreso ? m.persona : m.pagadoA)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
}

// MARK: - Mac 1 y Mac 2 · Editar y los recurrentes

extension EstadoVentana.PlantillaCaptura {
    init(_ m: Movimiento) { self.init(tipo: m.tipo, categoria: m.categoria, metodo: m.metodo, monto: m.monto) }
}

/// «Editar» y «Duplicar» en la ficha.
struct BotonesMovimientoMac: View {
    let m: Movimiento
    @State private var candado = CandadoDeMeses.compartido
    @Environment(EstadoVentana.self) private var estado
    @Environment(\.openWindow) private var abrirVentana
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    var body: some View {
        let escribe = Permisos.vigentes(sesion).escribe
        HStack(spacing: 8) {
            BotonMac(L.t("Editar", "Edit"), "pencil", estilo: .suave, lleno: true, id: "editarMovimiento") { estado.editando = m }
                .disabled(!escribe || candado.bloqueado(m.fecha))
            BotonMac(L.t("Duplicar", "Duplicate"), estilo: .gris, lleno: true, id: "duplicarMovimiento") {
                estado.plantillaCaptura = .init(m)
                abrirVentana(id: CapturaRapida.idVentana)
            }
            .disabled(!escribe)
        }
    }
}

/// **Lo que se repite cada mes, encima de la tabla** (Mac 2). Todavía no cuenta
/// en el total: quien no sepa que le vienen 850 al terminar el mes está mirando
/// un saldo que no es el suyo.
private struct RecurrentesMac: View {
    let vm: MovimientosViewModel
    @AppStorage("mac.recurrentesPlegados") private var plegados = false
    @State private var candado = CandadoDeMeses.compartido
    @Environment(EstadoVentana.self) private var estado

    var body: some View {
        @Bindable var estado = estado
        let alto = max(estado.altoDeFila, Letra.pt(40))
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { plegados.toggle() } } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.down").font(.sistema(size: 11, weight: .semibold)).rotationEffect(.degrees(plegados ? -90 : 0))
                    RotuloSeccionMac(vm.tipo == .ingreso ? L.t("Ingresos fijos recurrentes", "Recurring fixed income") : L.t("Gastos fijos recurrentes", "Recurring fixed expenses"))
                    if plegados { Text("\(vm.recurrentes.count)").font(.sistema(size: 13)).foregroundStyle(.secondary).monospacedDigit() }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("plegarRecurrentes")
            .accessibilityValue(plegados ? L.t("Plegado", "Collapsed") : L.t("Desplegado", "Expanded"))
            if !plegados {
                Table(vm.recurrentes, selection: $estado.serieElegida) {
                    TableColumn(L.t("Concepto", "Concept")) { r in
                        // El mes que falta va con el nombre y no en una columna
                        // suya: con una más, el importe se salía de la tabla.
                        HStack(spacing: 8) {
                            CeldaPrincipalMac(glifo: GlifoMac(simbolo: "arrow.clockwise", tinta: tinta(r), relleno: tinta(r).opacity(0.14)), titulo: r.titularLegible)
                            if let s = candado.saltados(de: r).last {
                                PildoraMac(texto: L.t("Falta \(FechasCierre.mes(s.periodo))", "\(FechasCierre.Mes(s.periodo)) missing"), tono: .aviso).fixedSize()
                            }
                        }
                        .frame(height: alto)
                    }
                    .anchoTamio(min: 150, ideal: 240)
                    TableColumn(L.t("Día", "Day")) { r in Text(L.t("Día \(r.dia)", "Day \(r.dia)")).font(.sistema(size: 13)) }
                        .anchoTamio(min: 54, ideal: 70, max: 90)
                    TableColumn(L.t("Categoría", "Category")) { r in Text(Catalogos.etiquetaDeCategoria(r.categoria)).font(.sistema(size: 13)) }
                        .anchoTamio(min: 80, ideal: 110, max: 170)
                    TableColumn(L.t("Al mes", "Per month")) { r in
                        Text(Money.firmado(r.monto, ingreso: r.tipo == .ingreso)).font(.sistema(size: 14, weight: .bold)).monospacedDigit()
                            .modifier(TintaEnFila(tinta: Money.color(ingreso: r.tipo == .ingreso))).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .anchoTamio(min: 96, ideal: 112, max: 180)
                }
                .tableStyle(.inset).alternatingRowBackgrounds(.disabled)
                .contextMenu(forSelectionType: MovimientoRecurrente.ID.self) { ids in
                    if let r = vm.recurrentes.first(where: { ids.contains($0.id) }) { OrdenesSerieMac(r: r) }
                }
                .tablaEnTarjetaMac()
                // Con muchos se desplaza: la tabla del mes no puede quedarse sin sitio.
                .frame(height: AltoTablaMac.para(filas: min(vm.recurrentes.count, 5), alto: alto))
                Text(L.t("Aún no cuentan en el total de este mes. Se registran solos cuando el mes termina.",
                         "Not counted in this month’s total yet. They’re recorded on their own when the month ends."))
                    .font(.sistema(size: 11)).foregroundStyle(.secondary).lineLimit(2).padding(.horizontal, 14)
            }
        }
        .onChange(of: plegados) { if plegados { estado.serieElegida = nil } }
    }

    private func tinta(_ r: MovimientoRecurrente) -> Color { Paleta.categoria(Catalogos.clave(deEtiqueta: r.categoria), nombre: r.categoria) }
}

/// Un `TituloMac` de una línea. **Sin `fixedSize`**: esto va suelto en la
/// ventana y no en un `ScrollView`, y el alto mínimo de la ventana se mide con
/// el ancho mínimo — el texto se partía letra a letra y la estiraba a 1.960 pt.
private struct RotuloSeccionMac: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View { Text(t).font(.sistema(size: 15, weight: .semibold)).lineLimit(1).accessibilityAddTraits(.isHeader) }
}

private struct OrdenesSerieMac: View {
    let r: MovimientoRecurrente
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    var body: some View {
        Group {
            Button(L.t("Editar…", "Edit…")) { estado.editandoSerie = r }.keyboardShortcut("e", modifiers: .command)
            Button(L.t("Dejar de repetir…", "Stop repeating…")) { estado.parandoSerie = r }
        }
        .disabled(!Permisos.vigentes(sesion).escribe)
    }
}

extension MovimientoRecurrente {
    /// El concepto, o la categoría en el idioma de ahora y no su clave.
    var titularLegible: String { (nota ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? Catalogos.etiquetaDeCategoria(categoria) : nota! }

    /// Lo que no se edita. En la ficha, además, el día y el fondo.
    @MainActor func datosDeLaSerie(completos: Bool) -> [(String, String)] {
        let fondos = FondosViewModel.compartido
        var d: [(String, String)] = completos ? [(L.t("Día del mes", "Day of month"), "\(dia)")] : []
        d.append((L.t("Categoría", "Category"), [Catalogos.etiquetaDeCategoria(categoria), subcategoria ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")))
        if completos, fondos.hayFondos { d.append((L.t("Fondo", "Fund"), fondos.fondo(fondo)?.nombre ?? L.t("General", "General"))) }
        d.append((L.t("Método", "Method"), Catalogos.etiquetaDeMetodo(metodo)))
        if let pagadoA, !pagadoA.isEmpty { d.append((L.t("Pagado a", "Paid to"), pagadoA)) }
        d.append((L.t("Se repite desde", "Repeating since"), Fechas.periodoLegible(mesInicio)))
        d.append((L.t("Último mes registrado", "Last month recorded"), ultimoMesGenerado.map(Fechas.periodoLegible) ?? L.t("Ninguno todavía", "None yet")))
        return d
    }
}

/// La ficha de un recurrente: lo que es, el aviso del mes que le falta y lo que
/// se puede hacer con él.
struct FichaSerieMac: View {
    let r: MovimientoRecurrente
    @State private var candado = CandadoDeMeses.compartido
    @State private var ocupado = false
    @State private var fallo: String?
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let escribe = Permisos.vigentes(sesion).escribe, esIngreso = r.tipo == .ingreso
        VStack(alignment: .leading, spacing: 0) {
            Text(esIngreso ? L.t("INGRESO FIJO RECURRENTE", "RECURRING FIXED INCOME") : L.t("GASTO FIJO RECURRENTE", "RECURRING FIXED EXPENSE"))
                .font(.sistema(size: 11, weight: .bold)).kerning(0.55).foregroundStyle(.secondary)
            Text(r.titularLegible).font(.sistema(size: 17, weight: .bold)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            Text(Money.firmado(r.monto, ingreso: esIngreso)).font(.sistema(size: 30, weight: .heavy)).kerning(-0.8).monospacedDigit()
                .foregroundStyle(Money.color(ingreso: esIngreso)).padding(.top, 3)
            Text(L.t("al mes", "per month")).font(.sistema(size: 13)).foregroundStyle(.secondary)
            ForEach(candado.saltados(de: r)) { s in
                let mes = FechasCierre.mes(s.periodo), Mes = FechasCierre.Mes(s.periodo)
                AvisoMesCerradoMac(periodo: s.periodo,
                                   titulo: L.t("\(r.titularLegible) de \(mes) no se registró", "\(Mes)’s \(r.titularLegible) wasn’t recorded"),
                                   texto: L.t("\(Mes) se cerró antes de que Tamio la apuntara.", "\(Mes) was closed before Tamio recorded it."),
                                   boton: L.t("Registrarla el \(candado.diaAbiertoLegible)", "Record it on \(candado.diaAbiertoLegible)"),
                                   ocupado: ocupado || !escribe,
                                   otra: (L.t("No registrarla en \(mes)", "Don’t record it in \(Mes)"), { resolver { try await MaterializadorRecurrentes.noRegistrar(s, de: r) } })) {
                    guard let dia = candado.primerDiaAbierto else { return }
                    resolver { try await MaterializadorRecurrentes.registrar(s, de: r, el: dia, autor: sesion?.perfil.firma) }
                }
                .padding(.top, 14)
            }
            if let fallo { Text(fallo).font(.sistema(size: 12)).foregroundStyle(Paleta.negativo).padding(.top, 8) }
            HStack(spacing: 8) {
                BotonMac(L.t("Editar", "Edit"), "pencil", estilo: .suave, lleno: true, id: "editarSerie") { estado.editandoSerie = r }
                BotonMac(L.t("Dejar de repetir", "Stop repeating"), estilo: .gris, lleno: true, id: "pararSerie") { estado.parandoSerie = r }
            }
            .disabled(!escribe).padding(.top, 14)
            VStack(spacing: 0) {
                let datos = r.datosDeLaSerie(completos: true)
                ForEach(Array(datos.enumerated()), id: \.offset) { i, d in
                    FilaDatoMac(d.0, d.1).padding(.horizontal, 14)
                    if i < datos.count - 1 { Divider().padding(.horizontal, 14) }
                }
            }
            .tarjetaMac(14).padding(.top, 14)
        }
    }

    private func resolver(_ que: @escaping () async throws -> Void) {
        ocupado = true
        fallo = nil
        Task {
            defer { ocupado = false }
            do {
                try await que()
                estado.recargar()
                await MotorSincronizacion.compartido.sincronizar()
            } catch { fallo = error.localizedDescription }
        }
    }
}

struct FilaDatoMac: View {
    let rotulo: String
    let valor: String
    init(_ rotulo: String, _ valor: String) { self.rotulo = rotulo; self.valor = valor }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(rotulo).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            Text(valor).fontWeight(.semibold).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.sistema(size: 13)).padding(.vertical, 8).accessibilityElement(children: .combine)
    }
}

extension CandadoDeMeses {
    /// Los meses que se cerraron sin este recurrente, el último al final.
    func saltados(de r: MovimientoRecurrente) -> [MesSaltado] {
        saltados.filter { $0.recurrenteId == r.id && bloqueado(periodo: $0.periodo) }.sorted { $0.periodo < $1.periodo }
    }
}

extension View {
    /// **Parar no es borrar**: lo dice la pregunta, y por eso pregunta.
    func preguntaPararSerie(_ serie: Binding<MovimientoRecurrente?>, vm: MovimientosViewModel, despues: @escaping () -> Void = {}) -> some View {
        confirmationDialog(serie.wrappedValue.map { L.t("¿Dejar de repetir \($0.titularLegible)?", "Stop repeating \($0.titularLegible)?") } ?? "",
                           isPresented: Binding(get: { serie.wrappedValue != nil }, set: { if !$0 { serie.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: serie.wrappedValue) { r in
            Button(L.t("Dejar de repetir", "Stop repeating"), role: .destructive) {
                Task {
                    await vm.pararSerie(r)
                    despues()
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(L.t("Dejará de registrarse en los meses siguientes. Lo ya registrado se conserva.",
                     "It will stop being recorded in the months ahead. What’s already recorded stays."))
        }
    }
}

// MARK: - El estado de una fila

/// **Las tres situaciones que la maqueta pinta como píldora**, resueltas desde
/// lo que el modelo ya sabe. No hay campo "estado" en `Movimiento`: se deduce
/// de si espera visto bueno y de si algún corte depositado lo reclama.
struct EstadoFila {
    let texto: String
    let tinta: Color
    var tono: TonoMac { tinta == Paleta.aviso ? .aviso : .ok }

    init(_ m: Movimiento) {
        if m.marcadoPendiente {
            texto = L.t("En revisión", "In review")
            tinta = Paleta.aviso
        } else if m.esIngreso && m.sinDepositar {
            texto = L.t("Sin depositar", "Not deposited")
            tinta = Paleta.aviso
        } else if m.esIngreso {
            texto = L.t("Depositado", "Deposited")
            tinta = Paleta.brand
        } else {
            // «Contabilizado», como lo llama el handoff 9 (8b).
            texto = L.t("Contabilizado", "Posted")
            tinta = Paleta.brand
        }
    }
}

extension Movimiento {
    /// Para poder ORDENAR por la columna de estado.
    ///
    /// `Table` exige un `KeyPath` a algo comparable, y el estado es una píldora
    /// que se calcula. Vive en una extensión DENTRO del target de Mac a
    /// propósito: es una necesidad de esta tabla y no del modelo, y el iPhone
    /// no tiene por qué cargar con ella.
    ///
    /// El orden es el de urgencia, no el alfabético: primero lo que espera una
    /// decisión, luego lo que espera el banco, al final lo cerrado.
    var ordenDeEstado: Int {
        if marcadoPendiente { return 0 }
        if esIngreso && sinDepositar { return 1 }
        return 2
    }
}

// MARK: - Tesorería › Fondos (F4 · F5 · F6)

/// **F4 en el Mac**: cuatro totales arriba —tesorería, libres, restringidos y,
/// si hay alguno, en negativo, que filtra la tabla al pulsarlo— y la tabla del
/// periodo elegido en la barra. Doble clic abre el detalle (F5), que vuelve con
/// la flecha. El inspector enseña el fondo elegido (F4 nota 7).
struct PantallaFondosMac: View {
    /// El fondo elegido en la tabla; "" es el General.
    @Binding var seleccion: String?
    @Binding var abierto: FondoElegido?
    @Binding var selTraspaso: String?

    @Environment(EstadoVentana.self) private var estado
    @State private var vm = FondosViewModel.compartido
    @State private var soloNegativos = false

    private var periodo: [SaldoFondo] {
        let i = estado.intervalo
        return vm.periodo(desde: i.start, hasta: i.end)
    }
    private var filas: [SaldoFondo] { soloNegativos ? periodo.filter(\.restringidoEnNegativo) : periodo }

    var body: some View {
        @Bindable var estado = estado
        Group {
            if let a = abierto {
                DetalleFondoMac(fondoId: a.id, seleccion: $selTraspaso) {
                    abierto = nil
                    selTraspaso = nil
                }
            } else {
                lista
            }
        }
        .task(id: estado.recarga) { await vm.cargarSaldos(); await vm.cargarActas() }
        .sheet(isPresented: $estado.pidiendoAlta) {
            HojaTraspasoMac(pedido: PedidoTraspaso(a: abierto?.id ?? seleccion.flatMap { $0.isEmpty ? nil : $0 }))
        }
        .confirmationDialog(L.t("¿Eliminar este traspaso?", "Delete this transfer?"),
                            isPresented: Binding(get: { estado.traspasoABorrar != nil },
                                                 set: { if !$0 { estado.traspasoABorrar = nil } }),
                            presenting: estado.traspasoABorrar) { t in
            Button(L.t("Eliminar traspaso", "Delete transfer"), role: .destructive) {
                Task {
                    try? await vm.eliminar(t)
                    selTraspaso = nil
                    // Relee la ventana: el Registro tiene un apunte nuevo.
                    estado.recargar()
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        } message: { t in
            Text(L.t("Devuelve los \(Money.fmt(t.monto)) a \(vm.nombre(t.de)). Queda en el Registro.",
                     "It returns the \(Money.fmt(t.monto)) to \(vm.nombre(t.de)). It stays in the Log."))
        }
        .onChange(of: vm.enNegativo.isEmpty) { _, vacio in if vacio { soloNegativos = false } }
    }

    private var lista: some View {
        VStack(spacing: 14) {
            FranjaKPIMac(kpis: kpis)
            // **Estrecha, sin la columna Tipo**: con el inspector abierto la
            // tabla entera no cabía y cortaba el saldo. El candado va junto al
            // nombre, como en Ingresos y Gastos.
            VStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    tabla(estrecha: false)
                        .frame(minWidth: 0, idealWidth: Self.anchoCompleto, maxWidth: .infinity, maxHeight: .infinity)
                    tabla(estrecha: true)
                }
                .frame(maxHeight: AltoTablaMac.para(filas: filas.count, alto: max(estado.altoDeFila, Letra.pt(40))))
                Divider()
                pieSuma
            }
            .tablaEnTarjetaMac()
            Text(L.t("Los traspasos suman $0.00: mueven dinero entre fondos, no entran ni salen de la iglesia. Doble clic en un fondo abre su detalle.",
                     "Transfers add up to $0.00: they move money between funds; they don’t come into or leave the church. Double-click a fund to open it."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .margenPantallaMac()
    }

    private var kpis: [KPIMac] {
        let libres = periodo.filter { !($0.fondo?.restringido ?? false) }
        let restringidos = periodo.filter { $0.fondo?.restringido ?? false }
        func nombres(_ s: [SaldoFondo]) -> String {
            let n = s.map { $0.fondo?.nombre ?? vm.general }
            return n.count <= 2 ? n.joined(separator: L.t(" y ", " and ")) : L.t("\(n.count) fondos", "\(n.count) funds")
        }
        var k = [
            KPIMac(rotulo: L.t("Saldo de tesorería", "Treasury balance"), valor: Money.saldo(periodo.reduce(0) { $0 + $1.final }),
                   detalle: L.t("Igual al Estado financiero", "Same as the financial statement")),
            KPIMac(rotulo: L.t("En fondos libres", "In unrestricted funds"), valor: Money.saldo(libres.reduce(0) { $0 + $1.final }),
                   detalle: nombres(libres)),
            KPIMac(rotulo: L.t("En fondos restringidos", "In restricted funds"),
                   valor: Money.saldo(restringidos.reduce(0) { $0 + $1.final }),
                   detalle: restringidos.isEmpty ? nil : nombres(restringidos)),
        ]
        let negativos = periodo.filter(\.restringidoEnNegativo)
        if !negativos.isEmpty {
            k.append(KPIMac(rotulo: L.t("En negativo", "Below zero"), valor: "\(negativos.count)", color: Paleta.negativo,
                            detalle: nombres(negativos), elegido: soloNegativos,
                            accion: { soloNegativos.toggle() }))
        }
        return k
    }

    private static var anchoCompleto: CGFloat { (200 + 120 + 4 * 110 + 120 + 7 * 17 + 32) * Letra.escala }

    private func tabla(estrecha: Bool) -> some View {
        Table(filas, selection: $seleccion) {
            TableColumn(L.t("Fondo", "Fund")) { s in
                HStack(spacing: 6) {
                    Text(s.fondo?.nombre ?? vm.general).font(.sistema(size: 13, weight: .semibold)).lineLimit(1)
                    if estrecha, s.fondo?.restringido == true {
                        Image(systemName: "lock.fill").font(.sistema(size: 10)).foregroundStyle(Paleta.morado)
                            .help(L.t("Restringido", "Restricted"))
                    }
                    if s.restringidoEnNegativo {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso)
                            .help(L.t("Restringido en negativo", "Restricted fund below zero"))
                    }
                }
                .frame(height: max(estado.altoDeFila, Letra.pt(40)))
            }
            .anchoTamio(min: 100, ideal: estrecha ? 110 : 200)
            if !estrecha {
            TableColumn(L.t("Tipo", "Type")) { s in
                if let f = s.fondo {
                    if f.restringido {
                        Label(L.t("Restringido", "Restricted"), systemImage: "lock.fill")
                            .font(.sistema(size: 11.5, weight: .semibold)).foregroundStyle(Paleta.morado)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Paleta.morado.opacity(0.15), in: Capsule())
                    } else {
                        PildoraMac(texto: L.t("Libre", "Unrestricted"), tono: .neu, chica: true)
                    }
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .anchoTamio(min: 90, ideal: 120)
            }
            TableColumn(alEmpezar) { s in cifra(Money.saldo(s.anterior)) }.anchoTamio(min: 84, ideal: estrecha ? 88 : 110)
            TableColumn(L.t("Entradas", "In")) { s in cifra(Money.fmt(s.entradas)) }.anchoTamio(min: 80, ideal: estrecha ? 88 : 110)
            TableColumn(L.t("Salidas", "Out")) { s in cifra(Money.fmt(s.salidas)) }.anchoTamio(min: 80, ideal: estrecha ? 88 : 110)
            // **En la estrecha, sin Traspasos.** Con el inspector abierto la
            // tabla no cabía y el Saldo —la cifra que importa— quedaba fuera, en
            // «Normal» ya, y con «Muy grande» también Traspasos. Casi siempre es
            // «—», y los traspasos se ven en el detalle del fondo.
            if !estrecha {
            TableColumn(L.t("Traspasos", "Transfers")) { s in
                cifra(s.traspasos == 0 ? "—" : (s.traspasos > 0 ? "+" : "−") + Money.fmt(abs(s.traspasos)), gris: true)
            }
            .anchoTamio(min: 70, ideal: 110)
            }
            TableColumn(L.t("Saldo", "Balance")) { s in
                Text(Money.saldo(s.final)).font(.sistema(size: 13, weight: .bold)).monospacedDigit()
                    .modifier(TintaEnFila(tinta: s.final < 0 ? Paleta.negativo : .primary))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .anchoTamio(min: 90, ideal: 120)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .contextMenu(forSelectionType: String.self) { _ in } primaryAction: { ids in
            if let id = ids.first { abierto = FondoElegido(id: id.isEmpty ? nil : id) }
        }
    }

    /// «Al 1 de oct»: lo que había al empezar el periodo de la barra.
    private var alEmpezar: String {
        L.t("Al ", "As of ") + L.formateador(L.t("d 'de' MMM", "MMM d")).string(from: estado.intervalo.start)
            .replacingOccurrences(of: ".", with: "")
    }

    private func cifra(_ t: String, gris: Bool = false) -> some View {
        Text(t).monospacedDigit().foregroundStyle(gris ? .secondary : .primary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// La suma al pie, fuera de la selección: no es un fondo.
    private var pieSuma: some View {
        HStack(spacing: 8) {
            Text(L.t("Suma de los fondos", "Sum of funds")).font(.sistema(size: 13, weight: .bold))
            Spacer()
            Image(systemName: "checkmark").foregroundStyle(Paleta.brand)
                .help(L.t("Cuadra con el saldo de tesorería", "Matches the treasury balance"))
            Text(Money.saldo(periodo.reduce(0) { $0 + $1.final })).font(.sistema(size: 13, weight: .bold)).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

/// **F5 en el Mac**: arriba la flecha de volver, «Editar fondo» y
/// «Traspaso…»; las cinco cifras del periodo de la barra; el saldo al cierre de
/// cada mes del año y la tabla de lo que lo movió, con los traspasos en gris.
/// Elegir un traspaso lo lleva al inspector (F5 nota 8).
struct DetalleFondoMac: View {
    let fondoId: String?
    @Binding var seleccion: String?
    let volver: () -> Void

    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = FondosViewModel.compartido
    @State private var editando = false

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }
    private var fondo: Fondo? { vm.fondo(fondoId) }
    private var cifras: SaldoFondo? {
        let i = estado.intervalo
        return vm.periodo(desde: i.start, hasta: i.end).first { $0.id == (fondoId ?? "") }
    }
    private var renglones: [RenglonFondo] {
        let i = estado.intervalo
        return vm.renglones(fondo: fondoId, desde: i.start, hasta: i.end)
    }
    private var anio: Int { Calendar.current.component(.year, from: estado.intervalo.start) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            cabecera
            if let c = cifras { FranjaKPIMac(kpis: kpis(c)) }
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L.t("Saldo al cierre de cada mes", "Balance at each month’s close"))
                        .font(.sistema(size: 13, weight: .semibold))
                    BarrasCierreFondo(meses: vm.barrasDelAnio(fondo: fondoId, anio: anio, corto: false), alto: 180)
                }
                .padding(14)
                .frame(width: Letra.pt(300))
                .tarjetaMac(14)
                tabla.tablaEnTarjetaMac()
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .margenPantallaMac()
        .sheet(isPresented: $editando) { FichaFondoMac(original: fondo, puedeEscribir: puedeEscribir) }
    }

    private var cabecera: some View {
        HStack(spacing: 10) {
            Button(action: volver) { Image(systemName: "chevron.left") }
                .help(L.t("Volver a Fondos", "Back to Funds"))
                .keyboardShortcut("[", modifiers: .command)
            // El nombre ya va grande en la barra; aquí, de qué tipo es y para qué.
            Text(subtitulo).font(.sistema(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if fondo != nil {
                Button { editando = true } label: { Label(L.t("Editar fondo", "Edit fund"), systemImage: "pencil") }
                    .disabled(!puedeEscribir)
            }
            Button { estado.traspasoPedido = PedidoTraspaso(a: fondoId) } label: {
                Label(L.t("Traspaso…", "Transfer…"), systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.borderedProminent).tint(Paleta.brand)
            .disabled(!puedeEscribir)
        }
    }

    private var subtitulo: String {
        guard let f = fondo else { return L.t("Fondo libre · lo que no está apartado", "Unrestricted · what isn’t set aside") }
        let tipo = f.restringido ? L.t("Fondo restringido", "Restricted fund") : L.t("Fondo libre", "Unrestricted fund")
        return [tipo, f.proposito].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }

    private func kpis(_ c: SaldoFondo) -> [KPIMac] {
        let n = renglones.filter { if case .traspaso = $0 { return true } else { return false } }.count
        let inicio = L.formateador(L.t("d 'de' MMMM", "MMMM d")).string(from: estado.intervalo.start)
        return [
            KPIMac(rotulo: L.t("Al \(inicio)", "As of \(inicio)"), valor: Money.saldo(c.anterior)),
            KPIMac(rotulo: L.t("Entradas", "In"), valor: Money.fmt(c.entradas), color: Paleta.brand),
            KPIMac(rotulo: L.t("Salidas", "Out"), valor: Money.fmt(c.salidas)),
            KPIMac(rotulo: L.t("Traspasos", "Transfers"),
                   valor: c.traspasos == 0 ? Money.fmt(0) : (c.traspasos > 0 ? "+" : "−") + Money.fmt(abs(c.traspasos)),
                   detalle: n == 0 ? nil : (n == 1 ? L.t("1 traspaso", "1 transfer") : L.t("\(n) traspasos", "\(n) transfers"))),
            KPIMac(rotulo: L.t("Saldo", "Balance"), valor: Money.saldo(c.final),
                   color: c.final < 0 ? Paleta.negativo : .primary),
        ]
    }

    private var tabla: some View {
        Table(renglones, selection: $seleccion) {
            TableColumn(L.t("Día", "Day")) { r in
                Text(L.formateador("d").string(from: r.fecha)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(height: max(estado.altoDeFila, Letra.pt(40)))
            }
            .anchoTamio(min: 34, ideal: 40, max: 50)
            TableColumn(L.t("Concepto", "Description")) { r in concepto(r) }
                .anchoTamio(min: 140, ideal: 200)
            TableColumn(L.t("Tipo", "Type")) { r in
                switch r {
                case .movimiento(let m):
                    Text(m.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                case .traspaso:
                    Text(L.t("Traspaso", "Transfer")).foregroundStyle(.secondary)
                }
            }
            .anchoTamio(min: 64, ideal: 76)
            TableColumn(L.t("Monto", "Amount")) { r in
                let t = (r.monto > 0 ? "+" : "−") + Money.fmt(abs(r.monto))
                Group {
                    if case .movimiento(let m) = r, m.tipo == .ingreso {
                        Text(t).modifier(TintaEnFila(tinta: Paleta.brand))
                    } else {
                        Text(t)
                    }
                }
                .font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .anchoTamio(min: 84, ideal: 100)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .overlay {
            if renglones.isEmpty {
                Text(L.t("Nada movió este fondo en el periodo.", "Nothing moved this fund in the period."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func concepto(_ r: RenglonFondo) -> some View {
        switch r {
        case .movimiento(let m):
            VStack(alignment: .leading, spacing: 1) {
                Text(m.nota.flatMap { $0.isEmpty ? nil : $0 } ?? m.titular).lineLimit(1)
                Text("\(Catalogos.etiquetaDeCategoria(m.categoria)) · Folio \(m.folio)")
                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
        case .traspaso(let t, let entra):
            HStack(spacing: 8) {
                IconoTraspaso(lado: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entra ? L.t("Traspaso desde \(vm.nombre(t.de))", "Transfer from \(vm.nombre(t.de))")
                               : L.t("Traspaso a \(vm.nombre(t.a))", "Transfer to \(vm.nombre(t.a))"))
                        .lineLimit(2)
                    if let folio = vm.folioActa(t.acta) {
                        Text(L.t("Acta \(folio)", "Minutes \(folio)")).font(.sistema(size: 11.5))
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}

/// **F6 en el Mac**: los campos del iPhone dentro de `HojaMac` (respuesta del
/// diseño). Enseña cómo quedan los dos fondos y avisa sin impedir.
struct HojaTraspasoMac: View {
    let pedido: PedidoTraspaso

    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = FondosViewModel.compartido
    @State private var montoTexto = ""
    @State private var de: String? = nil
    @State private var a: String? = nil
    @State private var fecha = Date()
    @State private var motivo = ""
    @State private var acta: String? = nil
    @State private var intento = false

    private var original: TraspasoFondo? { pedido.original }
    private var monto: Centavos { Money.desdeTexto(montoTexto) ?? 0 }
    private var faltan: [String] {
        var f: [String] = []
        if monto <= 0 { f.append(L.t("el monto", "the amount")) }
        if de == a { f.append(L.t("dos fondos distintos", "two different funds")) }
        return f
    }
    private var opciones: [Fondo] {
        var o = vm.activos
        for id in [original?.de, original?.a].compactMap({ $0 }) where !o.contains(where: { $0.id == id }) {
            if let f = vm.fondo(id) { o.append(f) }
        }
        return o
    }

    private func tiene(_ id: String?) -> Centavos {
        var s = vm.saldo(id)?.final ?? 0
        if let o = original {
            if o.de == id { s += o.monto }
            if o.a == id { s -= o.monto }
        }
        return s
    }

    var body: some View {
        HojaMac(titulo: L.t("Traspaso entre fondos", "Transfer between funds"),
                rotuloGuardar: original == nil ? L.t("Hacer traspaso", "Make transfer") : L.t("Guardar cambios", "Save changes"),
                faltan: faltan, intentoGuardar: intento, alGuardar: guardar,
                apagado: CandadoDeMeses.compartido.bloqueado(periodo: CandadoDeMeses.periodo(delDia: fecha))) {
            Group { campos }.disabled(!Permisos.vigentes(sesion).escribe)
        }
        .task {
            await vm.cargarActas()
            if let o = original {
                montoTexto = Money.fmt(o.monto); de = o.de; a = o.a; fecha = o.fecha
                motivo = o.motivo ?? ""; acta = o.acta
            } else {
                de = pedido.de; a = pedido.a
                if de == a { de = nil; if a == nil { a = vm.activos.first?.id } }
                if let m = pedido.monto, m > 0 { montoTexto = Money.fmt(m) }
            }
        }
    }

    @ViewBuilder
    private var campos: some View {
        SeccionHoja(titulo: L.t("TRASPASO", "TRANSFER")) {
            FilaTexto(rotulo: L.t("Monto", "Amount"), valor: $montoTexto, marcador: "$0.00")
            filaFondo(L.t("De", "From"), $de)
            filaFondo(L.t("A", "To"), $a)
            FilaFecha(rotulo: L.t("Fecha", "Date"), valor: $fecha)
            FilaTexto(rotulo: L.t("Motivo", "Reason"), valor: $motivo, marcador: L.t("Para qué", "What for"))
            ArmazonFila {
                HStack(spacing: 12) {
                    RotuloFila(texto: L.t("Acta · opcional", "Minutes · optional"))
                    Picker("", selection: $acta) {
                        Text(L.t("Ninguna", "None")).tag(String?.none)
                        ForEach(vm.actas) { a in
                            Text("\(a.folio) · \(Fechas.diaLegible(a.fecha))").tag(Optional(a.id))
                        }
                    }
                    .labelsHidden().frame(maxWidth: Letra.pt(280), alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        AvisoFechaCerradaMac(fecha: $fecha, que: L.t("Un traspaso", "A transfer"), soloDia: true)
        ForEach(vm.avisosTraspaso(de: de, monto: monto, original: original), id: \.self) { t in
            Label(t, systemImage: "exclamationmark.triangle.fill")
                .font(.sistema(size: 12)).foregroundStyle(Paleta.aviso)
        }
        if de != a {
            SeccionHoja(titulo: L.t("CÓMO QUEDAN", "HOW THEY END UP"),
                        nota: L.t("El saldo de tesorería no cambia: \(Money.saldo(vm.saldoTesoreria)).",
                                  "The treasury balance doesn’t change: \(Money.saldo(vm.saldoTesoreria)).")) {
                comoQueda(de, -monto)
                comoQueda(a, monto)
            }
        }
    }

    private func filaFondo(_ rotulo: String, _ valor: Binding<String?>) -> some View {
        ArmazonFila {
            HStack(spacing: 12) {
                RotuloFila(texto: rotulo)
                Picker("", selection: valor) {
                    Text(vm.general).tag(String?.none)
                    ForEach(opciones) { f in
                        if f.restringido {
                            Label(f.nombre, systemImage: "lock.fill").tag(Optional(f.id))
                        } else {
                            Text(f.nombre).tag(Optional(f.id))
                        }
                    }
                }
                .labelsHidden().frame(maxWidth: Letra.pt(220))
                .accessibilityLabel(rotulo)
                Text(L.t("Tiene \(Money.saldo(tiene(valor.wrappedValue)))", "Has \(Money.saldo(tiene(valor.wrappedValue)))"))
                    .font(.sistema(size: 11.5))
                    .foregroundStyle(tiene(valor.wrappedValue) < 0 ? Paleta.negativo : .secondary)
                Spacer(minLength: 0)
            }
        }
    }

    private func comoQueda(_ id: String?, _ cambio: Centavos) -> some View {
        let antes = tiene(id)
        return ArmazonFila {
            HStack(spacing: 8) {
                RotuloFila(texto: vm.nombre(id))
                Spacer()
                Text(Money.saldo(antes)).foregroundStyle(antes < 0 ? Paleta.negativo : .secondary)
                Image(systemName: "arrow.right").font(.sistema(size: 10)).foregroundStyle(.secondary)
                Text(Money.saldo(antes + cambio)).fontWeight(.semibold)
                    .foregroundStyle(antes + cambio < 0 ? Paleta.negativo : .primary)
            }
            .monospacedDigit()
        }
    }

    private func guardar() -> Bool {
        intento = true
        guard faltan.isEmpty else { return false }
        let limpio = motivo.trimmingCharacters(in: .whitespaces)
        let t = TraspasoFondo(id: original?.id ?? UUID().uuidString, fecha: fecha, de: de, a: a, monto: monto,
                              motivo: limpio.isEmpty ? nil : limpio, acta: acta,
                              registradoPor: original?.registradoPor ?? (autorActual.isEmpty ? nil : autorActual),
                              registradoPorId: original?.registradoPorId,
                              creadoEn: original?.creadoEn ?? Fechas.iso())
        Task {
            try? await vm.guardar(t)
            await MotorSincronizacion.compartido.sincronizar()
        }
        return true
    }
}

// MARK: - Presupuesto (P1 · P3 · P4 · P5 en el Mac)

/// Una fila de la tabla de P1 en el Mac: una categoría o el total de su grupo.
struct RenglonPresupuestoMac: Identifiable {
    let id: String
    let nombre: String
    let restringido: Bool
    let presupuestado: Centavos
    let real: Centavos
    let estado: EstadoFilaPresupuesto
    let ingreso: Bool
    var esTotal = false
    var fila: FilaPresupuesto?
    var diferencia: Centavos { presupuestado - real }
    var proporcion: Double { presupuestado > 0 ? Double(real) / Double(presupuestado) : 0 }
}

/// **Presupuesto en el Mac** (P1 iPad y Mac): la franja de cifras, la tabla con
/// Gastos e Ingresos y el detalle de la fila elegida en el inspector. Sin
/// presupuesto del año, P5; con el editor abierto, P3.
struct PantallaPresupuestoMac: View {
    @Binding var seleccion: String?

    @Environment(EstadoVentana.self) private var estado
    @Environment(\.undoManager) private var deshacer
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var soloSePasaron = false
    @State private var orden: [KeyPathComparator<RenglonPresupuestoMac>] = []

    private var r: ResumenPresupuesto { vm.resumen(estado.vistaPresupuesto) }

    var body: some View {
        @Bindable var estado = estado
        VStack(spacing: 0) {
            barra
            if vm.presupuesto == nil {
                PresupuestoVacioMac()
            } else if estado.editandoPresupuesto {
                EditorPresupuestoMac()
            } else {
                lista
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: estado.recarga) {
            await vm.cargar(); await fondos.cargarSaldos(); await fondos.cargarActas()
            elegirPedida()
        }
        .onChange(of: vm.anio) { Task { await vm.cargar() } }
        .onChange(of: estado.presupuestoCategoria) { elegirPedida() }
        .onChange(of: vm.presupuesto == nil) { _, vacio in if vacio { estado.editandoPresupuesto = false } }
        // Aprobado (aquí o en otro aparato, al sincronizar), el editor se cierra:
        // aprobado ya no se edita sin reabrir.
        .onChange(of: vm.aprobado) { _, aprobado in if aprobado { estado.editandoPresupuesto = false } }
        .sheet(isPresented: $estado.pidiendoAprobarPresupuesto) { HojaAprobarPresupuestoMac() }
        .sheet(isPresented: $estado.pidiendoPDFPresupuesto) {
            VistaPreviaPresupuestoMac(
                hoja: PresupuestoHojaPDF(anio: vm.anio, periodo: vm.nombre(estado.vistaPresupuesto), resumen: r,
                                         estado: vm.estadoLegible, nombreFondo: fondos.nombre),
                nombre: L.t("Presupuesto-\(vm.anio)", "Budget-\(vm.anio)"))
        }
        .confirmationDialog(L.t("¿Reabrir el presupuesto \(String(vm.anio))?", "Reopen the \(String(vm.anio)) budget?"),
                            isPresented: $estado.pidiendoReabrirPresupuesto) {
            Button(L.t("Reabrir", "Reopen")) {
                Task {
                    try? await vm.reabrir()
                    estado.recargar()
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        } message: {
            Text(L.t("Reabrir el presupuesto \(String(vm.anio)) aprobado. Vuelve a borrador hasta que se apruebe otra vez, y queda en el Registro.",
                     "Reopen the approved \(String(vm.anio)) budget. It goes back to draft until it’s approved again, and it’s logged."))
        }
    }

    /// **La fila de arriba, como la de Reportes** (P1 nota 2): el año y las
    /// tres vistas; a la derecha, según el estado, Editar… y Aprobar… o
    /// Reabrir…, y el PDF. En la barra de la ventana no cabían con el
    /// inspector abierto: la ventana crecía de 1360 a 1532 pt.
    private var barra: some View {
        @Bindable var estado = estado
        let p = Permisos.vigentes(sesion)
        let edita = p.escribe && p.ve(.tesoreria)
        let esAdmin = (sesion?.perfil.rol ?? .administrador) == .administrador
        let ayudaAdmin = esAdmin ? "" : L.t("Solo el administrador", "Only the administrator")
        return HStack(spacing: 10) {
            Picker("", selection: $vm.anio) {
                let hoy = Calendar.current.component(.year, from: Date())
                ForEach([hoy - 2, hoy - 1, hoy, hoy + 1], id: \.self) { Text(String($0)).tag($0) }
            }
            .labelsHidden().fixedSize()
            if vm.presupuesto != nil && !estado.editandoPresupuesto {
                Picker("", selection: $estado.vistaPresupuesto) {
                    Text(vm.nombre(.mes(vm.mesActual))).tag(VistaPresupuesto.mes(vm.mesActual))
                    Text(L.t("En lo que va", "Year to date")).tag(VistaPresupuesto.acumulado)
                    Text(L.t("Año", "Year")).tag(VistaPresupuesto.anio)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Spacer(minLength: 8)
            if vm.presupuesto != nil {
                if estado.editandoPresupuesto {
                    // Reabierto, no: es el de este año ya aprobado, y copiar el
                    // del año pasado encima lo pisaría (repaso del 1-nov).
                    if vm.puedeCopiar && !vm.reabierto {
                        Button(L.t("Copiar de \(String(vm.anio - 1))…", "Copy from \(String(vm.anio - 1))…")) { estado.pidiendoCopiarPresupuesto = true }
                            .popover(isPresented: $estado.pidiendoCopiarPresupuesto, arrowEdge: .bottom) {
                                CopiarPresupuestoMac(deshacer: deshacer) {}
                            }
                    }
                    Button(L.t("Aprobar…", "Approve…")) { estado.pidiendoAprobarPresupuesto = true }
                        .disabled(!esAdmin || vm.lineas.isEmpty).help(ayudaAdmin)
                    Button { estado.editandoPresupuesto = false } label: { Text(L.t("Listo", "Done")).etiquetaSobreRelleno() }
                        .buttonStyle(.borderedProminent).tint(Paleta.brand)
                } else {
                    Button { estado.pidiendoPDFPresupuesto = true } label: { Label("PDF", systemImage: "doc.text") }
                        .help(L.t("Vista previa del PDF", "PDF preview"))
                    if edita && vm.aprobado {
                        Button(L.t("Reabrir…", "Reopen…")) { estado.pidiendoReabrirPresupuesto = true }
                            .disabled(!esAdmin).help(ayudaAdmin)
                    } else if edita {
                        Button(L.t("Editar…", "Edit…")) { estado.editandoPresupuesto = true }
                        Button { estado.pidiendoAprobarPresupuesto = true } label: { Text(L.t("Aprobar…", "Approve…")).etiquetaSobreRelleno() }
                            .buttonStyle(.borderedProminent).tint(Paleta.brand)
                            .disabled(!esAdmin || vm.lineas.isEmpty).help(ayudaAdmin)
                    }
                }
            }
        }
        .font(.sistema(size: 12))
        .padding(.leading, 22).padding(.trailing, 20)
        .padding(.top, 6).padding(.bottom, 8)
        .background(Color.suelo)
    }

    /// «Ver el presupuesto» de un aviso P8: la fila de esa categoría elegida,
    /// con el año completo a la vista.
    private func elegirPedida() {
        guard let c = estado.presupuestoCategoria else { return }
        estado.vistaPresupuesto = .anio
        seleccion = vm.resumen(.anio).filas.first { $0.tipo == .gasto && $0.categoria == c }?.id
        estado.presupuestoCategoria = nil
        estado.inspectorAbierto = true
    }

    private var lista: some View {
        VStack(spacing: 14) {
            FranjaKPIMac(kpis: kpis)
            VStack(spacing: 0) {
                tabla
                    .frame(maxHeight: AltoTablaMac.para(filas: grupos.reduce(0) { $0 + $1.1.count + 1 } + 1,
                                                        alto: max(estado.altoDeFila, Letra.pt(36))))
            }
            .tablaEnTarjetaMac()
            Text(notaPie)
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .margenPantallaMac()
    }

    private var notaPie: String {
        var t = L.t("Lo real es lo aprobado, igual que en Reportes. Diferencia = presupuesto − real.",
                    "Actual is what was approved, same as Reports. Difference = budget − actual.")
        if r.pendientes > 0 {
            t += " " + (r.pendientes == 1
                ? L.t("No incluye 1 pendiente por \(Money.fmt(r.pendientesSuma)).", "Excludes 1 pending for \(Money.fmt(r.pendientesSuma)).")
                : L.t("No incluye \(r.pendientes) pendientes por \(Money.fmt(r.pendientesSuma)).",
                      "Excludes \(r.pendientes) pending for \(Money.fmt(r.pendientesSuma))."))
        }
        return t
    }

    /// **Sin nada presupuestado, sin comparación** (Iván, 2-nov): decía «0 %» y
    /// «$X de $0.00». Sale solo lo que entró o se gastó.
    private func comparacion(_ rotulo: String, _ real: Centavos, _ presu: Centavos, color: Color = .primary) -> KPIMac {
        guard presu > 0 else { return KPIMac(rotulo: rotulo, valor: Money.fmt(real)) }
        return KPIMac(rotulo: rotulo, valor: "\(pct(real, presu)) %", color: color,
                      detalle: L.t("\(Money.fmt(real)) de \(Money.fmt(presu))", "\(Money.fmt(real)) of \(Money.fmt(presu))"))
    }

    private func pct(_ real: Centavos, _ presu: Centavos) -> Int {
        presu > 0 ? Int((Double(real) / Double(presu) * 100).rounded()) : 0
    }

    private var kpis: [KPIMac] {
        let pasadas = r.gastos.filter { $0.estado == .sePaso }
        let estG = CalculadoraPresupuesto.estado(ingreso: false, presupuestado: r.gastosPresupuestados, real: r.gastosReales, fraccion: r.fraccion)
        var k = [
            KPIMac(rotulo: L.t("Va del año", "Year gone by"), valor: "\(Int((vm.fraccionDelAnio * 100).rounded())) %",
                   detalle: L.t("\(vm.diasParaCerrar) días para cerrar", "\(vm.diasParaCerrar) days to close")),
            comparacion(L.t("Gastos", "Expenses"), r.gastosReales, r.gastosPresupuestados,
                        color: estG == .sePaso ? Paleta.negativo : .primary),
            comparacion(L.t("Ingresos", "Income"), r.ingresosReales, r.ingresosPresupuestados),
        ]
        if !pasadas.isEmpty {
            let n = pasadas.map { Catalogos.etiquetaDeCategoria($0.categoria) }
            k.append(KPIMac(rotulo: L.t("Se pasaron", "Over budget"), valor: "\(pasadas.count)", color: Paleta.negativo,
                            detalle: n.count <= 2 ? n.joined(separator: L.t(" y ", " and ")) : L.t("\(n.count) categorías", "\(n.count) categories"),
                            elegido: soloSePasaron, accion: { soloSePasaron.toggle() }))
        }
        return k
    }

    /// Gastos primero (es lo que pregunta la junta), con un grupo por fondo si
    /// alguna línea lo usa (nota 7); luego Ingresos. Cada grupo con su total.
    private var grupos: [(String, [RenglonPresupuestoMac])] {
        var out: [(String, [RenglonPresupuestoMac])] = []
        func renglones(_ fs: [FilaPresupuesto]) -> [RenglonPresupuestoMac] {
            var rs = fs.map { f in
                RenglonPresupuestoMac(id: f.id, nombre: Catalogos.etiquetaDeCategoria(f.categoria),
                                      restringido: fondos.fondo(f.fondo ?? "")?.restringido ?? false,
                                      presupuestado: f.presupuestado, real: f.real, estado: f.estado,
                                      ingreso: f.tipo == .ingreso, fila: f)
            }
            if !orden.isEmpty { rs.sort(using: orden) }
            return rs
        }
        func total(_ titulo: String, _ fs: [FilaPresupuesto], ingreso: Bool, id: String) -> RenglonPresupuestoMac {
            let p = fs.reduce(0) { $0 + $1.presupuestado }, re = fs.reduce(0) { $0 + $1.real }
            return RenglonPresupuestoMac(id: id, nombre: titulo, restringido: false, presupuestado: p, real: re,
                                         estado: CalculadoraPresupuesto.estado(ingreso: ingreso, presupuestado: p, real: re, fraccion: r.fraccion),
                                         ingreso: ingreso, esTotal: true)
        }
        let gastos = soloSePasaron ? r.gastos.filter { $0.estado == .sePaso } : r.gastos
        if fondos.hayFondos && gastos.contains(where: { $0.fondo != nil }) {
            let porFondo = Dictionary(grouping: gastos) { $0.fondo ?? "" }
            for k in porFondo.keys.sorted(by: { ($0.isEmpty ? 0 : 1, $0) < ($1.isEmpty ? 0 : 1, $1) }) {
                let fs = porFondo[k] ?? []
                out.append((L.t("GASTOS · \(fondos.nombre(k.isEmpty ? nil : k).uppercased())", "EXPENSES · \(fondos.nombre(k.isEmpty ? nil : k).uppercased())"),
                            renglones(fs) + [total(L.t("Total \(fondos.nombre(k.isEmpty ? nil : k))", "Total \(fondos.nombre(k.isEmpty ? nil : k))"),
                                                   fs, ingreso: false, id: "total-g-\(k)")]))
            }
        } else if !gastos.isEmpty {
            out.append((L.t("GASTOS", "EXPENSES"), renglones(gastos) + [total(L.t("Total gastos", "Total expenses"), gastos, ingreso: false, id: "total-g")]))
        }
        if !soloSePasaron && !r.ingresos.isEmpty {
            out.append((L.t("INGRESOS", "INCOME"),
                        renglones(r.ingresos) + [total(L.t("Total ingresos", "Total income"), r.ingresos, ingreso: true, id: "total-i")]))
        }
        return out
    }

    private var tabla: some View {
        Table(of: RenglonPresupuestoMac.self, selection: $seleccion, sortOrder: $orden) {
            TableColumn(L.t("Categoría", "Category"), value: \.nombre) { f in
                HStack(spacing: 6) {
                    Text(f.nombre).font(.sistema(size: 13, weight: f.esTotal ? .bold : .medium)).lineLimit(1)
                    if f.restringido {
                        Image(systemName: "lock.fill").font(.sistema(size: 10)).foregroundStyle(Paleta.morado)
                            .help(L.t("Restringido", "Restricted"))
                    }
                    if f.estado == .sinPresupuesto && !f.esTotal {
                        PildoraMac(texto: L.t("Sin presupuesto", "No budget"), tono: .neu, chica: true)
                    }
                }
                .frame(height: max(estado.altoDeFila, Letra.pt(36)))
            }
            .anchoTamio(min: 140, ideal: 180)
            TableColumn(L.t("Presupuesto", "Budget"), value: \.presupuestado) { f in
                celda(f.estado == .sinPresupuesto && !f.esTotal ? "—" : Money.fmt(f.presupuestado), negrita: f.esTotal, gris: true)
            }
            .anchoTamio(min: 90, ideal: 104)
            TableColumn(L.t("Real", "Actual"), value: \.real) { f in celda(Money.fmt(f.real), negrita: f.esTotal) }
                .anchoTamio(min: 90, ideal: 104)
            TableColumn(L.t("Diferencia", "Difference"), value: \.diferencia) { f in
                // Negativa en gastos: se pasó (rojo); en ingresos: entró de más
                // (verde). Positiva, lo que queda, sin color (nota 3).
                let sin = f.estado == .sinPresupuesto && !f.esTotal
                let c: Color = sin ? .secondary : f.diferencia >= 0 ? .primary : (f.ingreso ? Paleta.brand : Paleta.negativo)
                celda(sin ? "—" : Money.saldo(f.diferencia), negrita: f.esTotal, color: c)
            }
            .anchoTamio(min: 90, ideal: 104)
            TableColumn("%", value: \.proporcion) { f in
                celda(f.presupuestado > 0 ? "\(Int((f.proporcion * 100).rounded())) %" : "—", negrita: f.esTotal, gris: true)
            }
            .anchoTamio(min: 44, ideal: 56)
            TableColumn(L.t("Avance", "Progress")) { f in
                // Solo la barra: «Se pasó» ya lo dicen la diferencia en rojo y
                // el %, y con la palabra la tabla se salía a lo ancho.
                if f.estado != .sinPresupuesto && !f.esTotal {
                    BarraPresupuesto(proporcion: f.proporcion, estado: f.estado, fraccion: r.fraccion, alto: 6)
                        .help(f.fila?.leyenda ?? "")
                }
            }
            .anchoTamio(min: 80, ideal: 120)
        } rows: {
            ForEach(grupos, id: \.0) { g in
                Section {
                    ForEach(g.1) { TableRow($0) }
                } header: {
                    Text(g.0).font(.sistema(size: 11, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, let f = r.filas.first(where: { $0.id == id }) {
                Button(L.t("Ver movimientos", "Show transactions")) { PantallaPresupuestoMac.verMovimientos(f, anio: vm.anio, en: estado) }
            }
        }
    }

    private func celda(_ t: String, negrita: Bool = false, gris: Bool = false, color: Color? = nil) -> some View {
        Text(t).monospacedDigit()
            .font(.sistema(size: 13, weight: negrita ? .bold : .regular))
            .modifier(TintaEnFila(tinta: color ?? (gris && !negrita ? .secondary : .primary)))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// «Ver movimientos» (nota 6): Gastos o Ingresos filtrado por la categoría,
    /// en el año del presupuesto.
    static func verMovimientos(_ f: FilaPresupuesto, anio: Int, en estado: EstadoVentana) {
        estado.categoriaPedida = (f.tipo == .ingreso ? SeccionMac.ingresos : .gastos, f.categoria)
        estado.periodo = .ano
        estado.ancla = Calendar.current.date(from: DateComponents(year: anio, month: 6, day: 15)) ?? Date()
        estado.seccion = f.tipo == .ingreso ? .ingresos : .gastos
    }
}

/// **P5 en el Mac**: el año sin presupuesto, con «Empezar en blanco» y «Copiar
/// de 2026…»; y, si el año pasado tiene uno, cuánto era y un enlace para verlo.
struct PresupuestoVacioMac: View {
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.undoManager) private var deshacer
    @State private var vm = PresupuestoViewModel.compartido
    @State private var copiando = false

    private var puedeEditar: Bool { Permisos.vigentes(sesion).escribe && Permisos.vigentes(sesion).ve(.tesoreria) }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "gauge.with.dots.needle.33percent").font(.sistema(size: 38)).foregroundStyle(.secondary)
            Text(L.t("Aún no hay presupuesto para \(String(vm.anio))", "There’s no budget for \(String(vm.anio)) yet"))
                .font(.sistema(size: 22, weight: .bold))
            Text(L.t("Cuánto piensa la iglesia recibir y gastar en el año, por categoría. Después Tamio lo compara con lo real cada mes.",
                     "How much the church plans to receive and spend this year, by category. Then Tamio compares it with the actual figures each month."))
                .font(.sistema(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: Letra.pt(440))
            if puedeEditar {
                HStack(spacing: 10) {
                    Button(L.t("Empezar en blanco", "Start blank")) {
                        Task { try? await vm.empezarEnBlanco(); estado.editandoPresupuesto = true }
                    }
                    .controlTamio(.large)
                    if vm.puedeCopiar {
                        Button { copiando = true } label: {
                            Text(L.t("Copiar de \(String(vm.anio - 1))…", "Copy from \(String(vm.anio - 1))…")).etiquetaSobreRelleno()
                        }
                        .buttonStyle(.borderedProminent).tint(Paleta.brand).controlTamio(.large)
                        .popover(isPresented: $copiando, arrowEdge: .bottom) {
                            CopiarPresupuestoMac(deshacer: deshacer) { estado.editandoPresupuesto = true }
                        }
                    }
                }
                .padding(.top, 6)
            }
            if !vm.lineasAnteriores.isEmpty {
                let g = vm.lineasAnteriores.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual }
                HStack(spacing: 4) {
                    Text(L.t("\(String(vm.anio - 1)): presupuesto aprobado de \(Money.fmt(g)) en gastos.",
                             "\(String(vm.anio - 1)): approved budget of \(Money.fmt(g)) in expenses."))
                    Button(L.t("Verlo", "View it")) { vm.anio -= 1 }.buttonStyle(.link)
                }
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.suelo)
        .task(id: vm.anio) { await vm.cargarAnterior() }
    }
}

/// **P3 en el Mac**: la tabla del año, con las columnas del año pasado de
/// referencia en gris y la del año editable (Tab baja a la siguiente). Los
/// totales arriba. Se guarda solo, como borrador.
struct EditorPresupuestoMac: View {
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var repartiendo: LineaPresupuesto?
    @Environment(\.undoManager) private var deshacer

    private var ingresos: Centavos { vm.lineas.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual } }
    private var gastos: Centavos { vm.lineas.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual } }

    private func cambio(_ ahora: Centavos, _ antes: Centavos) -> String? {
        // Sin montos (en blanco, o tras deshacer la copia) decía «−100 % sobre 2025».
        guard antes > 0, ahora > 0 else { return nil }
        let p = Int(((Double(ahora) / Double(antes) - 1) * 100).rounded())
        return L.t("\(p >= 0 ? "+" : "")\(p) % sobre \(String(vm.anio - 1))", "\(p >= 0 ? "+" : "")\(p)% over \(String(vm.anio - 1))")
    }

    var body: some View {
        let presu = vm.referenciaAnterior
        let real = vm.realAnterior
        let antesI = vm.lineasAnteriores.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual }
        let antesG = vm.lineasAnteriores.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual }
        ScrollView {
            VStack(spacing: 14) {
                FranjaKPIMac(kpis: [
                    KPIMac(rotulo: L.t("Ingresos \(String(vm.anio))", "\(String(vm.anio)) income"), valor: Money.fmt(ingresos),
                           color: Paleta.brand, detalle: cambio(ingresos, antesI)),
                    KPIMac(rotulo: L.t("Gastos \(String(vm.anio))", "\(String(vm.anio)) expenses"), valor: Money.fmt(gastos),
                           detalle: cambio(gastos, antesG)),
                    KPIMac(rotulo: ingresos >= gastos ? L.t("Sobra", "Left over") : L.t("Falta", "Short"),
                           valor: Money.fmt(abs(ingresos - gastos)), color: ingresos >= gastos ? .primary : Paleta.negativo,
                           detalle: L.t("Ingresos − gastos", "Income − expenses")),
                ])
                if let c = vm.copiaDeshacible { avisoCopia(c) }
                if vm.reabierto {
                    Label(L.t("Reabierto: mientras lo editas, todo se compara con el aprobado.",
                              "Reopened: while you edit it, everything is compared with the approved one."), systemImage: "lock.open")
                        .font(.sistema(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: 0) {
                    cabecera
                    Divider()
                    grupo(.gasto, L.t("GASTOS", "EXPENSES"), presu: presu, real: real)
                    grupo(.ingreso, L.t("INGRESOS", "INCOME"), presu: presu, real: real)
                }
                .tarjetaMac(13)
                Text(L.t("* \(String(vm.anio - 1)) real va proyectado al año: lo aprobado ÷ la parte del año que ha pasado; si ya cerró, el año entero. Tab pasa a la siguiente celda de \(String(vm.anio)).",
                         "* \(String(vm.anio - 1)) actual is projected to the year: what was approved ÷ the share of the year gone by; if it closed, the full year. Tab moves to the next \(String(vm.anio)) cell."))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            // Dentro de un `ScrollView` el Mac toma el ancho ideal como mínimo
            // de la ventana, y la nota al pie en un renglón lo subía a 1436 pt.
            .frame(minWidth: 0, idealWidth: Letra.pt(520), maxWidth: .infinity)
            .margenPantallaMac()
        }
        .background(Color.suelo)
        .task { await vm.cargarAnterior(); await fondos.cargarSaldos() }
        .sheet(item: $repartiendo) { HojaRepartoMac(linea: $0) }
        // «Listo» cierra el editor: la copia ya no se deshace, ni con ⌘Z.
        .onDisappear { vm.olvidarCopia(); deshacer?.removeAllActions(withTarget: vm) }
    }

    /// **«Copiado de lo presupuestado en 2026, +5 %. Deshacer»**: el aviso del
    /// editor del iPhone también aquí, con el ⌘Z que promete el popover (P3).
    private func avisoCopia(_ c: PresupuestoViewModel.CopiaDeshacible) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.doc").foregroundStyle(Paleta.brand)
            Text(c.descripcion)
            Button(L.t("Deshacer", "Undo")) {
                deshacer?.removeAllActions(withTarget: vm)
                Task { try? await vm.deshacerCopia(c.id) }
            }
            .buttonStyle(.link)
            Text("⌘Z").foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .font(.sistema(size: 12.5))
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var cabecera: some View {
        HStack(spacing: 10) {
            col(L.t("Categoría", "Category"), nil, izquierda: true)
            if fondos.hayFondos { col(L.t("Fondo", "Fund"), 130, izquierda: true) }
            col(L.t("\(String(vm.anio - 1)) presup.", "\(String(vm.anio - 1)) budget"), 100)
            col(L.t("\(String(vm.anio - 1)) real", "\(String(vm.anio - 1)) actual"), 100)
            col(String(vm.anio), 130)
            col(L.t("Al mes", "Monthly"), 96)
            col(L.t("Reparto", "Spread"), 80, izquierda: true)
            Color.clear.frame(width: Letra.pt(20))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    private func col(_ t: String, _ ancho: CGFloat?, izquierda: Bool = false) -> some View {
        Text(t).font(.sistema(size: 11.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            .frame(width: ancho, alignment: izquierda ? .leading : .trailing)
            .frame(maxWidth: ancho == nil ? .infinity : nil, alignment: .leading)
    }

    private func grupo(_ tipo: TipoMovimiento, _ titulo: String, presu: [String: Centavos], real: [String: Centavos]) -> some View {
        let ls = vm.lineas.filter { $0.tipoMovimiento == tipo }
        let suma = ls.reduce(0) { $0 + $1.montoAnual }
        let sumaAntes = ls.reduce(0) { $0 + (presu["\($1.tipo)|\(Catalogos.categoriaGuardable($1.categoria))"] ?? 0) }
        return VStack(spacing: 0) {
            HStack {
                Text(titulo).font(.sistema(size: 11, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    ForEach(vm.sinLinea(tipo), id: \.self) { c in
                        Button(Catalogos.etiquetaDeCategoria(c)) { agregar(tipo, c) }
                    }
                } label: { Label(L.t("Agregar categoría", "Add category"), systemImage: "plus") }
                .menuStyle(.borderlessButton).fixedSize().font(.sistema(size: 12))
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
            ForEach(ls) { l in
                let k = "\(l.tipo)|\(Catalogos.categoriaGuardable(l.categoria))"
                FilaEditorPresupuestoMac(linea: l, presupuestoAnterior: presu[k], realAnterior: real[k]) { repartiendo = l }
                Divider().padding(.leading, 14)
            }
            HStack(spacing: 10) {
                Text(tipo == .ingreso ? L.t("Total ingresos", "Total income") : L.t("Total gastos", "Total expenses"))
                    .font(.sistema(size: 13, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                if fondos.hayFondos { Color.clear.frame(width: Letra.pt(130)) }
                Text(sumaAntes > 0 ? Money.fmt(sumaAntes) : "—").monospacedDigit().foregroundStyle(.secondary).frame(width: Letra.pt(100), alignment: .trailing)
                Text("—").foregroundStyle(.secondary).frame(width: Letra.pt(100), alignment: .trailing)
                Text(Money.fmt(suma)).font(.sistema(size: 13, weight: .bold)).monospacedDigit().frame(width: Letra.pt(130), alignment: .trailing)
                Text(Money.fmt(suma / 12)).monospacedDigit().foregroundStyle(.secondary).frame(width: Letra.pt(96), alignment: .trailing)
                Color.clear.frame(width: 80 + 20 + 10)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
    }

    private func agregar(_ tipo: TipoMovimiento, _ c: String) {
        let l = LineaPresupuesto(tipo: tipo, categoria: c, fondo: fondos.fondoPorOmision(categoria: c),
                                 montoAnual: 0, orden: vm.lineas.count)
        Task { try? await vm.guardar(l) }
    }
}

/// Una línea de P3 en el Mac: solo la celda del año se edita; el fondo, en su
/// columna; doble clic en «Reparto» abre los doce meses.
private struct FilaEditorPresupuestoMac: View {
    let linea: LineaPresupuesto
    let presupuestoAnterior: Centavos?
    let realAnterior: Centavos?
    let alRepartir: () -> Void
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var texto = ""
    @FocusState private var enfocado: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(Catalogos.etiquetaDeCategoria(linea.categoria)).font(.sistema(size: 13)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if fondos.hayFondos {
                Picker("", selection: Binding(get: { linea.fondo }, set: { f in
                    var l = linea; l.fondo = f; Task { try? await vm.guardar(l) }
                })) {
                    Text(fondos.general).tag(String?.none)
                    ForEach(fondos.activos) { Text($0.nombre).tag(Optional($0.id)) }
                }
                .labelsHidden().frame(width: Letra.pt(130))
            }
            Text(presupuestoAnterior.map { Money.fmt($0) } ?? "—").monospacedDigit().foregroundStyle(.secondary)
                .frame(width: Letra.pt(100), alignment: .trailing)
            Text(realAnterior.map { Money.fmt($0) + "*" } ?? "—").monospacedDigit().foregroundStyle(.secondary)
                .frame(width: Letra.pt(100), alignment: .trailing)
            TextField("$0.00", text: $texto)
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit()
                .font(.sistema(size: 13, weight: .semibold))
                .focused($enfocado)
                .frame(width: Letra.pt(130))
                .onChange(of: enfocado) { _, ahora in if !ahora { guardar() } }
                .onSubmit { guardar() }
                // **También tras una pausa al escribir**: solo al salir del
                // campo se perdía lo escrito si otra línea se agregaba antes
                // (la fila se redibuja y el campo ya no avisa al soltarse).
                .task(id: texto) {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { guardar() }
                }
            Text(linea.meses == nil ? Money.fmt(linea.mes(1)) : L.t("varía", "varies"))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: Letra.pt(96), alignment: .trailing)
            Button(action: alRepartir) {
                HStack(spacing: 3) {
                    Text(linea.meses == nil ? L.t("Igual", "Even") : L.t("A mano", "By hand"))
                    if linea.mesesDescuadrados {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.negativo)
                            .help(L.t("Los meses no suman el año", "The months don’t add up to the year"))
                    }
                }
                .font(.sistema(size: 12)).foregroundStyle(Paleta.brand)
                .frame(width: Letra.pt(80), alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.t("Los doce meses", "The twelve months"))
            Button { Task { try? await vm.eliminar(linea) } } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).frame(width: Letra.pt(20))
                .help(L.t("Quitar la línea", "Remove line"))
        }
        .padding(.horizontal, 14).frame(minHeight: Letra.pt(36))
        .onAppear { texto = linea.montoAnual == 0 ? "" : Money.fmt(linea.montoAnual) }
        .onChange(of: linea.montoAnual) { _, c in if !enfocado { texto = c == 0 ? "" : Money.fmt(c) } }
    }

    private func guardar() {
        let c = Money.desdeTexto(texto) ?? 0
        guard c != linea.montoAnual else { return }
        var l = linea
        l.montoAnual = c
        Task { try? await vm.guardar(l) }
    }
}

/// **El reparto en el Mac** (P3 nota 3): igual cada mes o a mano, los doce
/// meses en dos columnas, y si no suman el año, las dos salidas.
struct HojaRepartoMac: View {
    let linea: LineaPresupuesto
    @State private var vm = PresupuestoViewModel.compartido
    @State private var anual = ""
    @State private var aMano = false
    @State private var meses: [String] = Array(repeating: "", count: 12)

    private var anualC: Centavos { Money.desdeTexto(anual) ?? 0 }
    private var mesesC: [Centavos] { meses.map { Money.desdeTexto($0) ?? 0 } }
    private var suma: Centavos { mesesC.reduce(0, +) }

    var body: some View {
        HojaMac(titulo: "\(Catalogos.etiquetaDeCategoria(linea.categoria)) · \(String(vm.anio))",
                rotuloGuardar: L.t("Guardar", "Save"), faltan: [], intentoGuardar: false, alGuardar: guardar) {
            SeccionHoja(titulo: L.t("EL AÑO", "THE YEAR")) {
                FilaTexto(rotulo: L.t("En el año", "For the year"), valor: $anual, marcador: "$0.00")
            }
            Picker("", selection: $aMano) {
                Text(L.t("Igual cada mes", "Same each month")).tag(false)
                Text(L.t("A mano", "By hand")).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            if aMano {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    ForEach(0..<6, id: \.self) { i in
                        GridRow { mes(i); mes(i + 6) }
                    }
                }
                if suma != anualC {
                    Label(L.t("Los meses suman \(Money.fmt(suma)): \(suma < anualC ? "faltan" : "sobran") \(Money.fmt(abs(anualC - suma))) para el año.",
                              "The months add up to \(Money.fmt(suma)): \(Money.fmt(abs(anualC - suma))) \(suma < anualC ? "short of" : "over") the year."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.sistema(size: 12)).foregroundStyle(Paleta.aviso)
                    HStack {
                        Button(L.t("Dejar el año en \(Money.fmt(suma))", "Set the year to \(Money.fmt(suma))")) { anual = Money.fmt(suma) }
                        Button(L.t("Repartir los \(Money.fmt(abs(anualC - suma)))", "Spread the \(Money.fmt(abs(anualC - suma)))")) {
                            let dif = anualC - suma, cada = dif / 12
                            var ms = mesesC.map { $0 + cada }
                            ms[11] += dif - cada * 12
                            meses = ms.map { Money.fmt($0) }
                        }
                    }
                    .controlTamio(.small)
                }
            } else {
                Text(L.t("\(Money.fmt(anualC / 12)) cada mes; los centavos que sobran van a diciembre.",
                         "\(Money.fmt(anualC / 12)) each month; leftover cents go to December."))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            anual = linea.montoAnual == 0 ? "" : Money.fmt(linea.montoAnual)
            aMano = linea.meses != nil
            meses = (1...12).map { Money.fmt(linea.mes($0)) }
        }
    }

    private func mes(_ i: Int) -> some View {
        HStack(spacing: 8) {
            Text(Calendar.current.date(from: DateComponents(year: vm.anio, month: i + 1)).map { L.mesSuelto($0).capitalized } ?? "")
                .font(.sistema(size: 12.5)).frame(width: Letra.pt(84), alignment: .leading)
            TextField("$0.00", text: $meses[i]).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                .monospacedDigit().frame(width: Letra.pt(110))
        }
    }

    private func guardar() -> Bool {
        var l = linea
        l.montoAnual = anualC
        l.meses = aMano ? mesesC : nil
        Task { try? await vm.guardar(l) }
        return true
    }
}

/// **«Copiar del año pasado…» en el Mac** (P3 nota 6): un popover con lo
/// presupuestado o lo real proyectado, el ajuste y la vista previa.
struct CopiarPresupuestoMac: View {
    /// El de la VENTANA, que lo pasa quien abre el popover: el del popover
    /// muere con él, y el ⌘Z que promete la nota tiene que vivir en la ventana.
    let deshacer: UndoManager?
    let alTerminar: () -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var vm = PresupuestoViewModel.compartido
    @State private var loReal = false
    @State private var ajuste: Double = 0
    /// Encendido de entrada, como lo dibuja el diseño.
    @State private var redondear = true

    private var vista: [LineaPresupuesto] {
        CalculadoraPresupuesto.copiar(desdePresupuesto: loReal ? nil : vm.lineasAnteriores,
                                      movimientosDelAnio: vm.movimientos, anio: vm.anio - 1, ajuste: ajuste,
                                      redondear: redondear)
    }

    private func suma(_ ls: [LineaPresupuesto], _ ingreso: Bool) -> Centavos {
        ls.filter { $0.esIngreso == ingreso }.reduce(0) { $0 + $1.montoAnual }
    }

    var body: some View {
        let base = CalculadoraPresupuesto.copiar(desdePresupuesto: loReal ? nil : vm.lineasAnteriores,
                                                 movimientosDelAnio: vm.movimientos, anio: vm.anio - 1, ajuste: 0)
        let v = vista
        VStack(alignment: .leading, spacing: 12) {
            Text(L.t("Copiar de \(String(vm.anio - 1))", "Copy from \(String(vm.anio - 1))")).font(.sistema(size: 13, weight: .semibold))
            Picker("", selection: $loReal) {
                Text(L.t("Lo presupuestado", "The budget")).tag(false).disabled(vm.lineasAnteriores.isEmpty)
                Text(L.t("Lo real (proyectado al año)", "Actual (projected to the year)")).tag(true)
            }
            .pickerStyle(.radioGroup).labelsHidden()
            HStack {
                Text(L.t("Ajuste para todo", "Adjust everything"))
                Spacer()
                Stepper("\(ajuste >= 0 ? "+" : "")\(Int(ajuste)) %", value: $ajuste, in: -50...50, step: 1).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L.t("Gastos \(Money.fmt(suma(base, false))) → \(Money.fmt(suma(v, false)))",
                         "Expenses \(Money.fmt(suma(base, false))) → \(Money.fmt(suma(v, false)))"))
                Text(L.t("Ingresos \(Money.fmt(suma(base, true))) → \(Money.fmt(suma(v, true)))",
                         "Income \(Money.fmt(suma(base, true))) → \(Money.fmt(suma(v, true)))"))
            }
            .font(.sistema(size: 12)).monospacedDigit()
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Toggle(L.t("Redondear a $10", "Round to $10"), isOn: $redondear).toggleStyle(.checkbox)
            Text(vm.lineas.isEmpty
                 ? L.t("Se puede deshacer con ⌘Z.", "You can undo it with ⌘Z.")
                 : L.t("Reemplaza los montos de \(String(vm.anio)) que ya escribiste. Se puede deshacer con ⌘Z.",
                       "Replaces the \(String(vm.anio)) amounts you already wrote. You can undo it with ⌘Z."))
                .font(.sistema(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { cerrar() }.keyboardShortcut(.cancelAction)
                Button {
                    Task {
                        try? await vm.copiar(de: vm.anio - 1, loReal: loReal, ajuste: ajuste, redondear: redondear)
                        if let c = vm.copiaDeshacible, let deshacer {
                            let vm = vm
                            deshacer.registerUndo(withTarget: vm) { _ in
                                Task { @MainActor in try? await vm.deshacerCopia(c.id) }
                            }
                            deshacer.setActionName(L.t("Copiar de \(String(vm.anio - 1))", "Copy from \(String(vm.anio - 1))"))
                        }
                        cerrar()
                        alTerminar()
                    }
                } label: { Text(L.t("Copiar", "Copy")).etiquetaSobreRelleno() }
                .buttonStyle(.borderedProminent).tint(Paleta.brand).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: Letra.pt(320))
        .task { await vm.cargarAnterior(); if vm.lineasAnteriores.isEmpty { loReal = true } }
    }
}

/// **P4 en el Mac**: el resumen, el acta de tipo Presupuesto (opcional) y la
/// fecha, que por omisión es la del acta.
struct HojaAprobarPresupuestoMac: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(EstadoVentana.self) private var estado
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var acta: String?
    @State private var fecha = Date()
    @State private var propuesta = false

    private var actas: [Acta] { fondos.actas.filter { $0.tipo == .presupuesto } }

    var body: some View {
        HojaMac(titulo: L.t("Aprobar presupuesto \(String(vm.anio))", "Approve the \(String(vm.anio)) budget"),
                rotuloGuardar: L.t("Aprobar", "Approve"),
                faltan: (sesion?.perfil.rol ?? .administrador) == .administrador ? [] : [L.t("ser administrador", "being the administrator")],
                intentoGuardar: false, alGuardar: aprobar, cerrarArriba: false) {
            SeccionHoja(titulo: L.t("RESUMEN", "SUMMARY")) {
                fila(L.t("Ingresos", "Income"), Money.fmt(vm.lineas.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual }))
                fila(L.t("Gastos", "Expenses"), Money.fmt(vm.lineas.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual }))
                fila(L.t("Categorías", "Categories"), "\(vm.lineas.count)")
            }
            SeccionHoja(titulo: L.t("LO APROBÓ", "APPROVED BY"),
                        nota: L.t("Solo salen las actas de tipo Presupuesto. Si aún no hay acta, apruébalo sin ella y lígala después.",
                                  "Only Budget minutes show up. If there are no minutes yet, approve it without them and link them later.")) {
                ArmazonFila {
                    HStack(spacing: 12) {
                        RotuloFila(texto: L.t("Acta", "Minutes"))
                        Picker("", selection: $acta) {
                            Text(L.t("Sin acta por ahora", "No minutes for now")).tag(String?.none)
                            ForEach(actas) { a in Text("\(a.folio) · \(a.tipo.etiqueta)").tag(Optional(a.id)) }
                        }
                        .labelsHidden().frame(maxWidth: Letra.pt(280), alignment: .leading)
                        Spacer(minLength: 0)
                    }
                }
                FilaFecha(rotulo: L.t("Fecha", "Date"), valor: $fecha)
            }
            Label(L.t("Aprobado ya no se edita. Para cambiarlo hay que reabrirlo, y eso queda en el Registro.",
                      "Once approved it can’t be edited. To change it, reopen it, and that’s logged."), systemImage: "lock")
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            Button(L.t("Ver la propuesta en PDF", "See the proposal as PDF")) { propuesta = true }
        }
        .task {
            await fondos.cargarActas(); await vm.cargarAnterior()
            if let a = actas.first { acta = a.id; fecha = Fechas.desdeTexto(a.fecha) ?? Date() }
        }
        .onChange(of: acta) { _, a in
            if let f = a.flatMap({ id in actas.first { $0.id == id } }).flatMap({ Fechas.desdeTexto($0.fecha) }) { fecha = f }
        }
        .sheet(isPresented: $propuesta) {
            VistaPreviaPresupuestoMac(
                hoja: PresupuestoHojaPDF(propuesta: vm.anio, lineas: vm.lineas, anterior: vm.referenciaAnterior, nombreFondo: fondos.nombre),
                nombre: L.t("Propuesta-presupuesto-\(vm.anio)", "Budget-proposal-\(vm.anio)"))
        }
    }

    private func fila(_ r: String, _ v: String) -> some View {
        ArmazonFila {
            HStack { RotuloFila(texto: r); Spacer(); Text(v).monospacedDigit() }
        }
    }

    private func aprobar() -> Bool {
        let quien = sesion?.perfil.firma ?? ""
        Task {
            try? await vm.aprobar(acta: acta, fecha: fecha, quien: quien)
            estado.editandoPresupuesto = false
            estado.recargar()
            await MotorSincronizacion.compartido.sincronizar()
        }
        return true
    }
}

/// La hoja del presupuesto (P6) a tamaño de papel, con Compartir: lo que se
/// mira es lo que se comparte, como `VistaPreviaCorteMac`.
struct VistaPreviaPresupuestoMac: View {
    let hoja: PresupuestoHojaPDF
    let nombre: String
    @Environment(\.dismiss) private var dismiss
    @State private var ancla = AnclaCompartir()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L.t("Vista previa PDF", "PDF preview")).font(.sistema(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Button {
                    guard let url = PDFExport.render(hoja, nombre: nombre), let vista = ancla.vista else { return }
                    NSSharingServicePicker(items: [url]).show(relativeTo: vista.bounds, of: vista, preferredEdge: .minY)
                } label: { Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up") }
                .background(VistaAncla(ancla: ancla))
                Button(L.t("Cerrar", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .overlay(alignment: .bottom) { Divider() }
            ScrollView {
                VStack(spacing: 20) {
                    ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                        hoja.pagina(i).compositingGroup().shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    }
                }
                .padding(28).frame(maxWidth: .infinity)
            }
            .background(Color.suelo)
        }
        .frame(minWidth: PDFExport.anchoCarta + 56 + 40, idealWidth: Letra.pt(760), minHeight: Letra.pt(560), idealHeight: Letra.pt(820))
    }
}
