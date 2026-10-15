import SwiftUI

/// Pantalla Depósitos: lista de cortes (Pendientes/Depositados) + detalle del
/// corte. Reusa el mismo layout adaptativo que Movimientos (lado a lado en
/// amplio; empuja el detalle en compacto/portrait).
struct DepositosView: View {
    @State private var vm = DepositosViewModel()
    @State private var abierto: Corte?
    @State private var mostrarNuevo = false
    /// 4b: qué depósitos vio el banco y cuáles no llegaron. Vacío sin banco.
    @State private var marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>) = ([:], [])
    @Environment(Navegacion.self) private var nav: Navegacion?
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// **La rama del teléfono.** No es la misma pregunta que "¿caben la lista y
    /// el detalle a la vez?", que la decide el ancho contra
    /// `Esp.anchoMaestroDetalle`. Aquí se decide si los controles suben a la
    /// barra de navegación, y eso solo tiene sentido en el teléfono: en iPad la
    /// barra es de la pantalla entera, así que el segmentado acabaría lejos de
    /// la lista que filtra y compartiendo sitio con las acciones del detalle.
    private var compacto: Bool { sizeClass == .compact }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    // La columna de las demás listas con fila de vuelo
                    // (handoff 6, 4f): a 320 la fila de dos renglones no cabe.
                    listaColumna(wide: true)
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    if let c = vm.seleccion {
                        detalle(c)
                    } else {
                        ContentUnavailableView(
                            L.t("Selecciona un corte", "Select a batch"),
                            systemImage: "banknote"
                        )
                    }
                }
            } else {
                listaColumna(wide: false)
                    .navigationDestination(item: $abierto) { c in
                        // Siempre el corte fresco del VM, para reflejar las
                        // acciones (selección, cuenta, ficha) al instante.
                        detalle(vm.corte(c.id) ?? c)
                            // El H1 del detalle ya dice el título del corte.
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                    }
            }
        }
        .modifier(EncabezadoDepositos(compacto: compacto, subtitulo: subtituloBarra))
        .toolbar { barra }
        .sheet(isPresented: $mostrarNuevo) {
            NuevoCorteView(cuentas: vm.cuentas) { titulo, cuenta in
                Task { await vm.crearCorte(titulo: titulo, cuenta: cuenta) }
            }
        }
        .task { marcas = BancoRepository.marcasDeLista(); await vm.cargar() }
        .sincronizable { marcas = BancoRepository.marcasDeLista(); await vm.cargar() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in
            marcas = BancoRepository.marcasDeLista()
        }
        // "Ir al corte" de la bandeja señala CUÁL: se abre ese, no la lista.
        .onChange(of: nav?.corteDestacado) { _, id in abrirDestacado(id) }
        .onAppear { abrirDestacado(nav?.corteDestacado) }
    }

    // MARK: - Barra

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        // El segmentado ocupa el lugar del título: Pendientes/Depositados son
        // ESTADOS de un corte, no secciones distintas, así que nombran la
        // pantalla igual que el título y gana el control, que además se toca.
        // Mismo criterio que Ingresos/Gastos y Aportantes.
        if compacto {
            ToolbarItem(placement: .title) {
                pickerEstado.frame(maxWidth: 200)
            }
        }
        // Item PROPIO, no un `ToolbarItemGroup` compartido con "Nuevo": dentro
        // de un grupo los dos comparten UNA cápsula, y el de ordenar se quedaba
        // sin fondo propio, pegado al `+`. Es el mismo arreglo que ya se hizo
        // en Aportantes con Archivo y "Nuevo".
        ToolbarItem(placement: .topBarTrailing) { menuOrdenar }
        // **El `+` vuelve arriba**, como en Ingresos y Aportantes: abajo
        // flotaba sobre la lista y tapaba la última fila. Con dos opciones en
        // el segmentado y un solo menú al lado, aquí cabía de sobra.
        if !compacto { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
        ToolbarItem(placement: .topBarTrailing) { botonNuevo }
    }

    /// Lleva su nombre escrito. Era un `arrow.up.arrow.down.circle` mudo: un
    /// icono solo en la barra no dice que ordena la lista, y el orden vigente
    /// no se leía en ningún sitio hasta abrir el menú.
    private var menuOrdenar: some View {
        Menu {
            Picker(L.t("Ordenar", "Sort"), selection: $vm.orden) {
                ForEach(OrdenCorte.allCases) { Text($0.etiqueta).tag($0) }
            }
        } label: {
            // Texto explícito, no `Label`: dentro de la barra el sistema
            // colapsa un `Label` a solo icono —y `.labelStyle(.titleAndIcon)`
            // tampoco lo impide, medido en pantalla—, que es exactamente el
            // icono mudo que había antes. Mismo patrón que `selectorMes` de
            // Ingresos/Gastos: palabra + chevron.
            HStack(spacing: 4) {
                Text(L.t("Ordenar", "Sort")).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
        }
        .buttonStyle(.glass)
    }

    private var botonNuevo: some View {
        Button { mostrarNuevo = true } label: {
            Label(L.t("Nuevo", "New"), systemImage: "plus")
        }
        // **Sin `.buttonStyle(.glass)`: en una barra la cápsula la pone el
        // sistema.** Es la misma regla que ya obligaba a dejar el segmentado
        // como `Picker` en el `toolbar` —"glass dentro de glass es lo que Apple
        // desaconseja"—, escrita para los segmentados y nunca aplicada a los
        // botones. Lo cazó Iván en una captura, rodeando dos cápsulas donde
        // debía haber una.
        //
        // Comprobado quitándolo en una copia: sin él el símbolo queda dentro de
        // la cápsula del sistema, y con él aparece un segundo anillo dentro del
        // primero. También explica el "bulto gris más grande que el botón" al
        // pulsar, que estaba anotado como rareza de iOS 26: era la cápsula del
        // sistema asomando por detrás de la nuestra.
        //
        // El `.tint` SÍ se queda: es lo que colorea el símbolo.
        .tint(Paleta.brand)
    }

    private var pickerEstado: some View {
        Picker(L.t("Estado", "Status"), selection: $vm.estado) {
            Text(L.t("Pendientes", "Pending")).tag(EstadoDeposito.pendiente)
            Text(L.t("Depositados", "Deposited")).tag(EstadoDeposito.depositado)
        }
        .pickerStyle(.segmented)
    }

    /// **Dos cápsulas de cristal, y SOLO para la columna del iPad.**
    ///
    /// `pickerEstado` sigue existiendo y sigue siendo un `Picker`: en el
    /// teléfono vive en `ToolbarItem(placement: .title)`, donde el sistema ya le
    /// pone su cápsula —glass dentro de glass es lo que Apple desaconseja—. Ese
    /// no se toca. Aquí es al revés: esto va dentro de `cabeceraLista`, que se
    /// monta con `safeAreaBar`, y una `safeAreaBar` NO pone cápsula ninguna: el
    /// fondo opaco de UIKit del segmentado quedaba como un parche gris sobre el
    /// cristal.
    ///
    /// Es el mismo caso que cerró `c0804af` en Membresía y Aportantes. Quedaban
    /// este y el de Ingresos, los dos solo visibles en la columna del iPad.
    private var selectorEstadoColumna: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                chipEstado(.pendiente,  L.t("Pendientes", "Pending"))
                chipEstado(.depositado, L.t("Depositados", "Deposited"))
            }
        }
    }

    /// **Lo del tinte heredado ya no se reproduce en iOS 27.** La regla de la
    /// casa —`.glass` hereda el tinte del `TabView`, así que las no elegidas
    /// hay que bajarlas a `.tint(Color.primary)` o salen todas verdes— se midió
    /// sobre iOS 26. Vuelto a medir el 16-sep-2026 con `pixdiff` y
    /// `contraste.py`, quitando y poniendo el destinte y comprobando que el
    /// binario se recompilaba: **píxeles idénticos** en el iPad (58,58,60) y en
    /// el iPhone bajo `TabView` (31,31,31), en claro y en oscuro. Hoy quien
    /// distingue a la elegida es `.glassProminent`, no el destinte de las
    /// otras.
    ///
    /// Se conserva igualmente: cuesta cero, mantiene la receta uniforme y
    /// vuelve a hacer falta sola si Apple lo revierte o si estas cápsulas
    /// acaban bajo otro contenedor con tinte propio.
    /// La elegida va `.glassProminent` y teñida; la otra `.glass` destintada a
    /// `.primary`, que si no `.glass` hereda el verde del TabView y las dos se
    /// leen activas. Dos ramas y no un `buttonStyle` calculado: los estilos de
    /// botón no se pueden borrar de tipo. `isSelected` es lo que lee la prueba.
    @ViewBuilder
    private func chipEstado(_ valor: EstadoDeposito, _ nombre: String) -> some View {
        let activa = vm.estado == valor
        if activa {
            Button { vm.estado = valor } label: { etiquetaEstado(nombre, activa: true) }
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { vm.estado = valor } label: { etiquetaEstado(nombre, activa: false) }
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    private func etiquetaEstado(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            // No se parte: "Depositados" es larga y en la columna de 320 pt con
            // texto grande salía a dos renglones, creciendo el control entero.
            .font(.subheadline.weight(activa ? .semibold : .regular))
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }

    /// **La barra inferior del teléfono**, del mismo componente que Ingresos y
    /// Aportantes. A la izquierda el `+`; a la derecha lo que quedó huérfano al
    /// borrar el título: cuántos cortes esperan y CUÁNTO DINERO hay sin
    /// depositar, que es el dato por el que se abre esta pantalla.
    ///
    /// Sin lupa: Depósitos no tiene buscador ni lo tenía. Una lista de cortes
    /// pendientes es corta por definición —si crece, el problema es que nadie
    /// va al banco, no que falte un buscador—.
    /// El pie: anclado y del ancho de la columna, no una cápsula flotando
    /// sobre la última fila.
    /// Un `CorteDetalle` con todas sus acciones cableadas al ViewModel.
    private func detalle(_ c: Corte) -> some View {
        CorteDetalle(
            corte: c,
            cuentas: vm.cuentas,
            onNuevoCorte: { mostrarNuevo = true },
            libres: vm.libres,
            onAgregarAlCorte: { ids in Task { await vm.agregarAlCorte(corteId: c.id, ids: ids) } },
            onQuitarDelCorte: { movId in Task { await vm.quitarDelCorte(corteId: c.id, movimientoId: movId) } },
            onAsignarCuenta: { cta in Task { await vm.asignarCuenta(corteId: c.id, cuenta: cta) } },
            onAgregarCuenta: { nombre in Task { await vm.agregarCuenta(nombre, aCorte: c.id) } },
            onCambiarPeriodo: { p in Task { await vm.cambiarPeriodo(corteId: c.id, p) } },
            onCambiarFecha: { f in Task { await vm.cambiarFecha(corteId: c.id, f) } },
            onRegistrarDeposito: { dep in
                Task { await vm.registrarDeposito(corteId: c.id, dep) }
            },
            onIrAPorRevisar: irAPorRevisar,
            candidatosFirma: vm.candidatos(para: c),
            onFirmar: { nombre, rol, modo, conteo in
                Task { await vm.firmar(corteId: c.id, nombre: nombre, rol: rol,
                                       modo: modo, conteo: conteo) }
            },
            onDescuadre: { conteo in
                Task { await vm.registrarDescuadre(corteId: c.id, conteo: conteo) }
            },
            onQuitarFirma: { Task { await vm.quitarFirma(corteId: c.id) } },
            onPedirSegundaFirma: { pedida in
                Task { await vm.pedirSegundaFirma(corteId: c.id, pedida) }
            }
        )
    }

    private func abrirDestacado(_ id: String?) {
        guard let id else { return }
        nav?.corteDestacado = nil   // se consume: no debe reabrirse al volver
        Task {
            if let c = await vm.destacar(id), sizeClass == .compact { abierto = c }
        }
    }

    /// Mueve la sidebar en iPad y la pestaña en iPhone. Poner solo `seccion`
    /// no hacía nada en el teléfono, donde Depósitos vive dentro de la pila de
    /// Tesorería y "Por revisar" es otra pestaña.
    private func irAPorRevisar() {
        nav?.seccion = "porRevisar"
        nav?.pestana = .revisar
    }

    /// La cuenta solo se nombra si TODOS los cortes pendientes van a la misma.
    /// Era "· Banorte ··4821" escrito a mano, y seguía ahí con los pendientes
    /// repartidos entre dos bancos o sin cuenta asignada.
    private var subtituloBarra: String {
        let n = vm.pendientesCount
        let cortes = L.t("\(n) corte\(n == 1 ? "" : "s") pendiente\(n == 1 ? "" : "s")",
                         "\(n) pending batch\(n == 1 ? "" : "es")")
        guard let cuenta = vm.cuentaResumen else { return cortes }
        return "\(cortes) · \(cuenta)"
    }

    private func listaColumna(wide: Bool) -> some View {
        lista(wide: wide)
            // El desvanecido, en su variante suave, como en Informes: quien
            // lo hace aparecer es `safeAreaBar` —un `safeAreaInset` cualquiera
            // no es una barra y no hay borde bajo el que desvanecer— y esto
            // solo elige que sea un degradado y no un corte.
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaBar(edge: .top, spacing: 0) { cabeceraLista }
            // **Sin pie.** Apilaba una segunda barra sobre la de pestañas y
            // cortaba la última fila. Lo que decía —cuántos cortes esperan y
            // cuánto dinero es— sube a la cabecera: ese dato no se puede
            // perder, es dinero de la iglesia que todavía no está en el banco.
            .colchonInferior()
    }

    /// **Solo en iPad.** En el teléfono el segmentado se fue al lugar del
    /// título, y una cabecera con el material y nada dentro seguía comiéndose
    /// su franja de alto y empujando la primera fila hacia abajo: por eso la
    /// rama compacta no devuelve una cabecera vacía, sino ninguna.
    ///
    /// En iPad se queda, y ahí el material tiene sentido: es lo que la lista
    /// atraviesa al desplazarse. Vive en la CABECERA y no detrás de la columna
    /// entera, donde no tenía nada que difuminar y se resolvía como gris plano.
    @ViewBuilder
    private var cabeceraLista: some View {
        if !compacto {
            selectorEstadoColumna
                .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)
        } else if vm.pendientesCount > 0 {
            // **En el teléfono, lo que espera.** El segmentado se fue al lugar
            // del título y aquí no quedaba nada, pero el pie sí decía algo que
            // no está en ninguna otra parte de esta pantalla: cuánto dinero
            // hay contado y sin depositar. Sube aquí, donde no se apila sobre
            // la barra de pestañas ni corta la última fila.
            //
            // Con cero pendientes no se dibuja: una franja que dice "0" ocupa
            // el mismo alto que una que avisa, y esta pantalla existe para
            // avisar.
            HStack {
                Text(L.t("\(vm.pendientesCount) corte\(vm.pendientesCount == 1 ? "" : "s") pendiente\(vm.pendientesCount == 1 ? "" : "s")",
                         "\(vm.pendientesCount) pending batch\(vm.pendientesCount == 1 ? "" : "es")"))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Money.fmt(vm.pendientesMonto))
                    .fontWeight(.semibold)
                    .foregroundStyle(Paleta.aviso)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .font(.footnote)
            .monospacedDigit()
            .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.hueco)
        // **Cristal propio, por la regla del 16-sep.** `safeAreaBar` no pinta
        // nada: reserva sitio y marca el borde bajo el que desvanecer, pero la
        // superficie la trae el contenido. Esto es texto pelado —sin cápsulas
        // que traigan su cristal—, así que se pintaba directamente sobre las
        // filas que se desvanecen y los dos textos se peleaban.
        //
        // El §0.-4 dio esto por bueno —"comprobado que aguanta"— pero con los
        // datos de muestra de entonces NO HABÍA NADA QUE DESPLAZAR. Con la
        // lista desbordando, no aguanta: es el mismo fallo que se vio en los
        // pies de Membresía y Aportantes.
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, Esp.chip).padding(.vertical, 6)
        }
    }

    private func lista(wide: Bool) -> some View {
        // Leídas aquí y pasadas a la fila: `List` construye las filas fuera de
        // este `body` y SwiftUI no apuntaba la dependencia (ver `MovimientosView`).
        let marcas = marcas
        let items = vm.items
        return List {
            Section {
                if wide {
                    // **En el iPad, la fila de vuelo** (handoff 6, 4f), en un
                    // solo panel como Ingresos y el Banco.
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, c in
                        let sel = c.id == vm.seleccionId
                        let anteriorSel = i > 0 && items[i - 1].id == vm.seleccionId
                        filaVuelo(c, marcas: marcas)
                            .contentShape(Rectangle())
                            .onTapGesture { vm.seleccionId = c.id; abierto = c }
                            .filaDePanel(primera: i == 0, ultima: i == items.count - 1,
                                         raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
                    }
                } else {
                    ForEach(items) { c in
                        fila(c, wide: wide, marcas: marcas)
                    }
                }
            }
            if vm.estado == .pendiente {
                Section {
                    Text(L.t("Un corte queda pendiente hasta que registres la ficha del banco.",
                             "A batch stays pending until you record the bank slip."))
                        .font(.caption).foregroundStyle(.secondary)
                        .listRowBackground(Color(.clear))
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: wide))
        // Desvanecido de borde: la fila deja de aparecer y desaparecer de golpe
        // al cruzar por detrás de la cabecera.
        .scrollEdgeEffectStyle(.soft, for: .all)
        .overlay {
            if vm.items.isEmpty {
                ContentUnavailableView(
                    vm.estado == .pendiente
                        ? L.t("Sin cortes pendientes", "No pending batches")
                        : L.t("Sin depósitos registrados", "No deposits recorded"),
                    systemImage: "banknote",
                    description: Text(vm.estado == .pendiente
                        ? L.t("Crea un corte con «Nuevo» para juntar el dinero en caja de un culto.",
                              "Create a batch with “New” to gather a service's cash.")
                        : L.t("Los cortes aparecen aquí al marcarlos como depositados.",
                              "Batches show up here once you mark them deposited."))
                )
            }
        }
    }

    /// **La fila del iPad: el día del corte a la izquierda**, la cuenta arriba
    /// con el estado, el nombre del corte, y abajo el monto y cuántas entradas
    /// lleva. «Vacío» en vez de «Sin depositar» cuando no agrupa nada: un corte
    /// vacío no tiene dinero que llevar, y decir que está sin depositar lo
    /// confundía con uno que sí lo tiene.
    private func filaVuelo(_ c: Corte,
                           marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>)) -> some View {
        let fecha = Fechas.diaDeCalendario(c.registro.fecha)
        let dia = fecha.map { String(Calendar.current.component(.day, from: $0)) } ?? "—"
        let mes = fecha.map { L.formateador("MMM").string(from: $0).replacingOccurrences(of: ".", with: "").uppercased() } ?? ""
        let n = c.cuantos
        return FilaVuelo(
            grande: dia,
            rotuloGrande: mes,
            simboloArriba: "building.columns",
            arriba: c.sinCuenta ? L.t("Sin cuenta asignada", "No account assigned") : c.registro.cuenta,
            estados: estadoVuelo(c, marcas: marcas).map { [$0] } ?? [],
            titulo: c.titulo,
            dato1: DatoFila(simbolo: "dollarsign",
                            texto: Money.fmt(c.montoTotal),
                            colorTexto: c.montoTotal == 0 ? .secondary : .primary),
            dato2: DatoFila(simbolo: "square.stack",
                            texto: L.t("\(n) entrada\(n == 1 ? "" : "s")", "\(n) entr\(n == 1 ? "y" : "ies")"))
        )
    }

    private func estadoVuelo(_ c: Corte,
                             marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>)) -> EstadoFila? {
        if c.sinDepositar {
            return c.cuantos == 0
                ? EstadoFila(texto: L.t("Vacío", "Empty"), color: .secondary)
                : EstadoFila(texto: L.t("Sin depositar", "Not deposited"), color: Paleta.aviso)
        }
        guard let d = c.deposito else { return nil }
        if let linea = marcas.vistos[d.id] {
            return EstadoFila(prefijo: L.t("Banco", "Bank"), texto: Fechas.diaLegibleCorto(linea.fecha), color: Paleta.brand)
        }
        if marcas.sinLlegar.contains(d.id) {
            return EstadoFila(texto: L.t("Sin llegar al banco", "Not at the bank yet"), color: Paleta.aviso)
        }
        return EstadoFila(texto: L.t("Depositado", "Deposited"), color: .secondary)
    }

    private func fila(_ c: Corte, wide: Bool,
                      marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>)) -> some View {
        // Misma convención que Ingresos/Gastos y Aportantes: tarjeta solo en
        // compacto, y barra de selección solo donde la selección se ve (en
        // compacto se navega fuera, así que no hay nada seleccionado a la vista).
        let esSel = c.id == vm.seleccionId && wide
        return Button {
            vm.seleccionId = c.id
            abierto = c
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.titulo).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(c.subtitulo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Money.fmt(c.montoTotal)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    if c.sinDepositar {
                        Text(L.t("Sin depositar", "Not deposited"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Paleta.aviso)
                            .padding(.horizontal, Esp.hueco).padding(.vertical, 2)
                            .background(Paleta.avisoFill, in: Capsule())
                    } else if let d = c.deposito {
                        // 4b: el banco lo vio (y cuándo) o todavía no llegó.
                        MarcaBanco(linea: marcas.vistos[d.id], sinLlegar: marcas.sinLlegar.contains(d.id))
                    }
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // La selección persistente es idioma de iPad, donde la lista y el
        // detalle conviven. En el teléfono la fila NAVEGA, y al volver se
        // quedaba pintada como si siguiera abierta —y en la bitácora de cultos
        // encima prometía algo que el menú "Acciones" niega a propósito: sus
        // tres acciones se apagan porque no hay culto delante—. Misma línea que
        // ya llevan Ingresos y Aportantes.
        .filaDeLista(seleccionada: esSel && !compacto, columna: wide)
    }
}

/// El título de Depósitos existe SOLO en iPad.
///
/// En el teléfono el segmentado Pendientes/Depositados ocupa su sitio y dice lo
/// mismo, así que "Depósitos" sería el rótulo repetido encima del control que ya
/// nombra la pantalla. Lo que NO se pierde es el subtítulo: el conteo de cortes
/// pendientes baja a la barra inferior, con el monto al lado.
///
/// En iPad el título grande se queda como está: allí la barra es de la pantalla
/// entera y el segmentado vive en la columna, así que nada más nombra la vista.
private struct EncabezadoDepositos: ViewModifier {
    let compacto: Bool
    let subtitulo: String

    func body(content: Content) -> some View {
        if compacto {
            content.navigationBarTitleDisplayMode(.inline)
        } else {
            content
                .encabezadoNav(L.t("Depósitos", "Deposits"), subtitulo)
                // En la barra y no debajo: con `.large` y la barra lateral
                // abierta el título no se veía (12-oct, ver `BancoView`).
                .toolbarTitleDisplayMode(.inlineLarge)
        }
    }
}
