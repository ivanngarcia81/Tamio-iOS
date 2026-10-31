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
    private static let anchoCompleto: CGFloat = 48 + 320 + 120 + 130 + 90 + 120 + 6 * 17 + 32

    var body: some View {
        VStack(spacing: 14) {
            FranjaKPIMac(kpis: kpis)
                .task(id: estado.recarga) { await fondos.cargar() }
            ViewThatFits(in: .horizontal) {
                tabla(estrecha: false)
                    .frame(minWidth: 0, idealWidth: Self.anchoCompleto, maxWidth: .infinity, maxHeight: .infinity)
                tabla(estrecha: true)
            }
            .tablaEnTarjetaMac()
            // La tarjeta mide lo que sus filas (handoff 9: «ya no hay filas
            // vacías»); con muchas, llega abajo y la tabla se desplaza.
            .frame(maxHeight: AltoTablaMac.para(filas: filas.count, alto: max(estado.altoDeFila, 50)))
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

    }

    private func tabla(estrecha: Bool) -> some View {
        Table(filas, selection: $seleccion, sortOrder: $orden) {

            // **El día grande a la izquierda** (handoff 9): «MIÉ» y «7». Sin
            // rótulo, como en el diseño; se sigue ordenando por fecha.
            TableColumn("", value: \.fecha) { m in
                DiaMac(fecha: m.fecha)
                    // **El alto de fila se fija en la PRIMERA columna.**
                    // `Table` no tiene ajuste de alto de fila: la fila mide lo
                    // que mida su celda más alta, así que basta con una.
                    .frame(height: max(estado.altoDeFila, 50))
            }
            .width(min: 44, ideal: 48, max: 56)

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
            .width(min: 160, ideal: estrecha ? 220 : 320)

            // El método ya sale en el inspector: es la que se suelta.
            if !estrecha {
                TableColumn(L.t("Método", "Method"), value: \.metodo) { m in
                    Text(Catalogos.etiquetaDeMetodo(m.metodo)).font(.system(size: 13))
                }
                .width(min: 88, ideal: 120, max: 160)
            }

            // F3 nota 5: el fondo, con el General en gris. Solo si la iglesia
            // separa fondos, y se suelta en la ventana estrecha como el método.
            if !estrecha && fondos.hayFondos {
                TableColumn(L.t("Fondo", "Fund")) { m in
                    if let f = fondos.fondo(m.fondo) {
                        HStack(spacing: 4) {
                            if f.restringido { Image(systemName: "lock.fill").font(.system(size: 10)) }
                            Text(f.nombre)
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(f.restringido ? Paleta.morado : .primary)
                    } else {
                        Text(L.t("General", "General")).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .width(min: 80, ideal: 110, max: 160)
            }

            TableColumn(L.t("Estado", "Status"), value: \.ordenDeEstado) { m in
                let e = EstadoFila(m)
                PildoraMac(texto: e.texto, tono: e.tono)
            }
            .width(min: 104, ideal: estrecha ? 118 : 130, max: 180)

            if marcas.hayBanco && Permisos.vigentes(sesion).veBanco {
                TableColumn(L.t("Banco", "Bank")) { m in
                    CeldaBancoMac(linea: marcas.vistos[m.id], sinLlegar: marcas.sinLlegar.contains(m.id))
                }
                .width(min: 70, ideal: 90, max: 130)
            }

            TableColumn(L.t("Monto", "Amount"), value: \.monto) { m in
                // A la derecha y con cifras de ancho fijo: una columna de
                // dinero que no alinea las unidades no se puede recorrer con
                // la vista, que es justo para lo que se mira.
                Text(Money.firmado(m.monto, ingreso: m.esIngreso))
                    .font(.system(size: 14, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Money.color(ingreso: m.esIngreso))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 100, ideal: estrecha ? 112 : 120, max: 180)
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
        // **El menú contextual del handoff, con lo que de verdad funciona.**
        //
        // El diseño lista ocho órdenes: Aprobar ⌘R, Marcar depositado ⇧⌘B,
        // Devolver a la bandeja, Duplicar ⌘D, Copiar folio ⌘C, Eliminar… y
        // dos más. Las que mueven dinero o estado de revisión todavía no están
        // escritas; ponerlas apagadas o, peor, que no hagan nada, promete lo
        // que no hay. Entran las tres de copiar —las que se usan para cuadrar
        // contra el talonario sin soltar el teclado— y Duplicar, que no mueve
        // nada: solo rellena la captura rápida, y guardar sigue siendo ⌘S.
        .contextMenu(forSelectionType: Movimiento.ID.self) { ids in
            // **Aprobar ⌘R, solo si hay algo que aprobar.** Pasa por la misma
            // bandeja que Por revisar —el asunto de visto bueno del
            // movimiento—, así que aprueba igual, deja el mismo Deshacer y el
            // contador de la barra lateral baja a la vez. "Marcar depositado"
            // y "Devolver a la bandeja" no entran: el primero no existe en
            // ninguna plataforma y el segundo no se sabe si es devolver al
            // tesorero o volver a pendiente. Decidido por Iván el 23-sep.
            let aprobables = filas.filter { ids.contains($0.id) && $0.estadoRevision == .pendiente }
            if !aprobables.isEmpty {
                Button(aprobables.count == 1
                       ? L.t("Aprobar", "Approve")
                       : L.t("Aprobar \(aprobables.count)", "Approve \(aprobables.count)")) {
                    aprobar(aprobables)
                }
                .keyboardShortcut("r", modifiers: .command)
                Divider()
            }
            if let m = filas.first(where: { ids.contains($0.id) }) {
                // Solo con UNA fila: la captura rápida es de un apunte, y
                // duplicar seis a la vez tendría que elegir cuál sin decirlo.
                if ids.count == 1 {
                    Button(L.t("Duplicar", "Duplicate")) { duplicar(m) }
                        .keyboardShortcut("d", modifiers: .command)
                    Divider()
                }
                Button(L.t("Copiar folio", "Copy folio")) { copiar(m.folio) }
                Button(L.t("Copiar concepto", "Copy concept")) {
                    copiar([Catalogos.etiquetaDeCategoria(m.categoria), quien(m)].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                Button(L.t("Copiar importe", "Copy amount")) {
                    copiar(Money.fmt(m.monto))
                }
                if puedeEliminar {
                    Divider()
                    // **Con puntos suspensivos porque pregunta.** La convención
                    // del Mac, y aquí no es cortesía: borra dinero de un libro.
                    Button(L.t("Eliminar…", "Delete…"), role: .destructive) {
                        aEliminar = filas.filter { ids.contains($0.id) }
                    }
                }
            }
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
        estado.plantillaCaptura = .init(tipo: m.tipo, categoria: m.categoria,
                                        metodo: m.metodo, monto: m.monto)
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
        .sheet(item: $estado.traspasoPedido) { HojaTraspasoMac(pedido: $0) }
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
                .frame(maxHeight: AltoTablaMac.para(filas: filas.count, alto: max(estado.altoDeFila, 40)))
                Divider()
                pieSuma
            }
            .tablaEnTarjetaMac()
            Text(L.t("Los traspasos suman $0.00: mueven dinero entre fondos, no entran ni salen de la iglesia. Doble clic en un fondo abre su detalle.",
                     "Transfers add up to $0.00: they move money between funds; they don’t come into or leave the church. Double-click a fund to open it."))
                .font(.system(size: 12)).foregroundStyle(.secondary)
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

    private static let anchoCompleto: CGFloat = 200 + 120 + 4 * 110 + 120 + 7 * 17 + 32

    private func tabla(estrecha: Bool) -> some View {
        Table(filas, selection: $seleccion) {
            TableColumn(L.t("Fondo", "Fund")) { s in
                HStack(spacing: 6) {
                    Text(s.fondo?.nombre ?? vm.general).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if estrecha, s.fondo?.restringido == true {
                        Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Paleta.morado)
                            .help(L.t("Restringido", "Restricted"))
                    }
                    if s.restringidoEnNegativo {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso)
                            .help(L.t("Restringido en negativo", "Restricted fund below zero"))
                    }
                }
                .frame(height: max(estado.altoDeFila, 40))
            }
            .width(min: 120, ideal: estrecha ? 150 : 200)
            if !estrecha {
            TableColumn(L.t("Tipo", "Type")) { s in
                if let f = s.fondo {
                    if f.restringido {
                        Label(L.t("Restringido", "Restricted"), systemImage: "lock.fill")
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Paleta.morado)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Paleta.morado.opacity(0.15), in: Capsule())
                    } else {
                        PildoraMac(texto: L.t("Libre", "Unrestricted"), tono: .neu, chica: true)
                    }
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .width(min: 90, ideal: 120)
            }
            TableColumn(alEmpezar) { s in cifra(Money.saldo(s.anterior)) }.width(min: 84, ideal: estrecha ? 96 : 110)
            TableColumn(L.t("Entradas", "In")) { s in cifra(Money.fmt(s.entradas)) }.width(min: 80, ideal: estrecha ? 96 : 110)
            TableColumn(L.t("Salidas", "Out")) { s in cifra(Money.fmt(s.salidas)) }.width(min: 80, ideal: estrecha ? 96 : 110)
            TableColumn(L.t("Traspasos", "Transfers")) { s in
                cifra(s.traspasos == 0 ? "—" : (s.traspasos > 0 ? "+" : "−") + Money.fmt(abs(s.traspasos)), gris: true)
            }
            .width(min: 70, ideal: estrecha ? 84 : 110)
            TableColumn(L.t("Saldo", "Balance")) { s in
                Text(Money.saldo(s.final)).font(.system(size: 13, weight: .bold)).monospacedDigit()
                    .foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 90, ideal: 120)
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
            Text(L.t("Suma de los fondos", "Sum of funds")).font(.system(size: 13, weight: .bold))
            Spacer()
            Image(systemName: "checkmark").foregroundStyle(Paleta.brand)
                .help(L.t("Cuadra con el saldo de tesorería", "Matches the treasury balance"))
            Text(Money.saldo(periodo.reduce(0) { $0 + $1.final })).font(.system(size: 13, weight: .bold)).monospacedDigit()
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
                        .font(.system(size: 13, weight: .semibold))
                    BarrasCierreFondo(meses: vm.barrasDelAnio(fondo: fondoId, anio: anio, corto: false), alto: 180)
                }
                .padding(14)
                .frame(width: 300)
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
            Text(subtitulo).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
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
                    .frame(height: max(estado.altoDeFila, 40))
            }
            .width(min: 34, ideal: 40, max: 50)
            TableColumn(L.t("Concepto", "Description")) { r in concepto(r) }
                .width(min: 140, ideal: 200)
            TableColumn(L.t("Tipo", "Type")) { r in
                switch r {
                case .movimiento(let m):
                    Text(m.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                case .traspaso:
                    Text(L.t("Traspaso", "Transfer")).foregroundStyle(.secondary)
                }
            }
            .width(min: 64, ideal: 76)
            TableColumn(L.t("Monto", "Amount")) { r in
                let t = (r.monto > 0 ? "+" : "−") + Money.fmt(abs(r.monto))
                Group {
                    if case .movimiento(let m) = r, m.tipo == .ingreso {
                        Text(t).foregroundStyle(Paleta.brand)
                    } else {
                        Text(t)
                    }
                }
                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 84, ideal: 100)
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
                    .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
        case .traspaso(let t, let entra):
            HStack(spacing: 8) {
                IconoTraspaso(lado: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entra ? L.t("Traspaso desde \(vm.nombre(t.de))", "Transfer from \(vm.nombre(t.de))")
                               : L.t("Traspaso a \(vm.nombre(t.a))", "Transfer to \(vm.nombre(t.a))"))
                        .lineLimit(2)
                    if let folio = vm.folioActa(t.acta) {
                        Text(L.t("Acta \(folio)", "Minutes \(folio)")).font(.system(size: 11.5))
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
                faltan: faltan, intentoGuardar: intento, alGuardar: guardar) {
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
                    .labelsHidden().frame(maxWidth: 280, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        ForEach(vm.avisosTraspaso(de: de, monto: monto, original: original), id: \.self) { t in
            Label(t, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(Paleta.aviso)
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
                .labelsHidden().frame(maxWidth: 220)
                .accessibilityLabel(rotulo)
                Text(L.t("Tiene \(Money.saldo(tiene(valor.wrappedValue)))", "Has \(Money.saldo(tiene(valor.wrappedValue)))"))
                    .font(.system(size: 11.5))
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
                Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(.secondary)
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
