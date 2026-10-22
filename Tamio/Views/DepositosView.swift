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
        // En el teléfono el segmentado ya no va en el lugar del título: baja
        // bajo la barra con sus números y el título vuelve (handoff 8, 7b).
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

    /// **Dos cápsulas de cristal, y SOLO para la columna del iPad.**
    ///
    /// El teléfono tenía un `Picker` en `ToolbarItem(placement: .title)`, donde
    /// el sistema ya le pone su cápsula; desde el handoff 8 baja a la lista
    /// (`segmentadoTelefono`). Aquí: esto va dentro de `cabeceraLista`, que se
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

    /// **El segmentado, en los dos aparatos.** En el iPad, las dos cápsulas de
    /// la columna; en el teléfono, desde el handoff 8, el segmentado con sus
    /// números (antes vivía en el lugar del título y aquí iba solo la franja
    /// de lo pendiente, que ahora es la tarjeta «Por depositar»).
    ///
    /// Vive en la CABECERA y no detrás de la columna entera, donde no tenía
    /// nada que difuminar y se resolvía como gris plano.
    @ViewBuilder
    private var cabeceraLista: some View {
        if !compacto {
            selectorEstadoColumna
                .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)
        } else {
            segmentadoTelefono
                .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.hueco)
        }
    }

    /// **Pendientes | Depositados, cada uno con su número**, en una sola
    /// cápsula como el diseño. El dinero que espera, que vivía aquí, se va a
    /// la tarjeta «Por depositar» del principio de la lista.
    private var segmentadoTelefono: some View {
        HStack(spacing: 0) {
            segmento(.pendiente, L.t("Pendientes", "Pending"), vm.pendientesCount)
            segmento(.depositado, L.t("Depositados", "Deposited"), vm.depositadosTotal)
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
        .topeDeControl()
    }

    private func segmento(_ valor: EstadoDeposito, _ nombre: String, _ n: Int) -> some View {
        let activa = vm.estado == valor
        return Button { vm.estado = valor } label: {
            HStack(spacing: 6) {
                Text(nombre).fontWeight(.semibold)
                Text("\(n)").fontWeight(.medium).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
            // Con letra grande «Pendientes 2Depositados 2» se tocaban.
            .padding(.horizontal, 10)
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

    /// Lo que espera en caja, al principio de la lista: el dato por el que se
    /// abre esta pantalla, ahora en grande.
    private var tarjetaPorDepositar: some View {
        let n = vm.pendientesCount, e = vm.pendientesEntradas
        return HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Por depositar", "To deposit"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Text(Money.fmt(vm.pendientesMonto))
                    .font(.largeTitle.weight(.heavy)).monospacedDigit()
                    // En cero no avisa de nada: dos cortes vacíos ponían
                    // «$0.00» en naranja, como si hubiera dinero esperando.
                    .foregroundStyle(vm.pendientesMonto == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Paleta.aviso))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(L.t("\(n) corte\(n == 1 ? "" : "s")", "\(n) batch\(n == 1 ? "" : "es")"))
                    .font(.headline)
                Text(L.t("\(e) entrada\(e == 1 ? "" : "s")", "\(e) entr\(e == 1 ? "y" : "ies")"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(Paleta.superficieFila, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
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
                    if vm.estado == .pendiente && vm.pendientesCount > 0 {
                        tarjetaPorDepositar.tarjetaDeLista()
                    }
                    ForEach(items) { c in
                        tarjetaCorte(c, marcas: marcas)
                            .contentShape(Rectangle())
                            .onTapGesture { vm.seleccionId = c.id; abierto = c }
                            .tarjetaDeLista()
                    }
                }
            }
            if vm.estado == .pendiente {
                Section {
                    Text(L.t("Un corte queda pendiente hasta que registres la ficha del banco.",
                             "A batch stays pending until you record the bank slip."))
                        .font(.caption).foregroundStyle(.secondary)
                        .listRowBackground(Color(.clear))
                        .listRowSeparator(.hidden)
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

    /// **El corte en la tarjeta de Ingresos y Gastos** (handoff 8, 7b): el día
    /// y su estado arriba, el nombre del corte en grande con su cuenta debajo
    /// y el monto al lado; en la franja, cuántas entradas, a qué cuenta y si
    /// ya tiene la ficha del banco.
    private func tarjetaCorte(_ c: Corte,
                              marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>)) -> some View {
        // Un corte depositado sin ficha del banco (los importados) no tiene
        // estado en la fila del iPad; en la tarjeta dice «Depositado» igual.
        let estado = estadoVuelo(c, marcas: marcas)
            ?? (c.sinDepositar ? nil : EstadoFila(texto: L.t("Depositado", "Deposited"), color: .secondary))
        let cuenta = c.sinCuenta ? L.t("Sin cuenta asignada", "No account assigned") : c.registro.cuenta
        let n = c.cuantos
        let tono: TonoFranja = {
            if c.sinDepositar { return n == 0 ? .gris : .aviso }
            guard let d = c.deposito else { return .gris }
            if marcas.vistos[d.id] != nil { return .verde }
            return marcas.sinLlegar.contains(d.id) ? .aviso : .gris
        }()
        let colorEstado: Color = estado.map { $0.color == .secondary || $0.color == .primary
            ? CapsulaTarjeta.grisTerminal : $0.color } ?? CapsulaTarjeta.grisTerminal
        let ficha = c.deposito?.tieneRecibo == true ? L.t("Sí", "Yes") : L.t("Falta", "Missing")
        return TarjetaLista(
            cabecera: fechaTarjeta(c.registro.fecha),
            capsulas: estado.map { [CapsulaTarjeta(texto: [$0.prefijo, $0.texto].filter { !$0.isEmpty }.joined(separator: " "),
                                                   color: colorEstado)] } ?? [],
            icono: IconoTarjeta(simbolo: "building.columns.fill",
                                color: c.sinDepositar && n > 0 ? Paleta.aviso : (tono == .verde ? Paleta.brand : CapsulaTarjeta.grisTerminal)),
            titulo: c.titulo,
            detalle: cuenta,
            cifra: Money.fmt(c.montoTotal),
            colorCifra: c.montoTotal == 0 ? .secondary : .primary,
            franja: [.init(rotulo: L.t("Entradas", "Entries"), valor: "\(n)"),
                     .init(rotulo: L.t("Cuenta", "Account"), valor: c.sinCuenta ? "—" : Self.cuentaCorta(c.registro.cuenta)),
                     .init(rotulo: L.t("Ficha", "Slip"), valor: ficha)],
            tono: tono
        ) {
            Button { vm.seleccionId = c.id; abierto = c } label: {
                Label(L.t("Abrir el corte", "Open the batch"), systemImage: "banknote")
            }
        }
    }

    /// «Key Smart Checking ••3610» → «Key ••3610»: en la franja cabe la marca
    /// y la terminación; el nombre entero va debajo del título.
    static func cuentaCorta(_ cuenta: String) -> String {
        let partes = cuenta.split(separator: " ")
        guard let primera = partes.first, partes.count > 2,
              let cola = partes.last, cola.contains("•") || cola.contains("·") else { return cuenta }
        return "\(primera) \(cola)"
    }

    /// «Dom, 6 sep» · «Sun, Sep 6»; con el año si no es el de ahora. Como en
    /// las tarjetas de Ingresos.
    private func fechaTarjeta(_ clave: String) -> String {
        guard let d = Fechas.diaDeCalendario(clave) else { return clave }
        let cal = Calendar.current
        let esteAnio = cal.component(.year, from: d) == cal.component(.year, from: Date())
        let formato = esteAnio ? L.t("EEE, d MMM", "EEE, MMM d") : L.t("EEE, d MMM yyyy", "EEE, MMM d, yyyy")
        let s = L.formateador(formato).string(from: d).replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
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
            // Con título otra vez (handoff 8, 7b): el segmentado bajó a la
            // lista y el nombre de la pantalla ya no lo dice nadie más.
            content
                .encabezadoNav(L.t("Depósitos", "Deposits"),
                               L.t("Cortes por cuenta de banco", "Batches by bank account"))
                .navigationBarTitleDisplayMode(.inline)
        } else {
            content
                .encabezadoNav(L.t("Depósitos", "Deposits"), subtitulo)
                // En la barra y no debajo: con `.large` y la barra lateral
                // abierta el título no se veía (12-oct, ver `BancoView`).
                .toolbarTitleDisplayMode(.inlineLarge)
        }
    }
}
